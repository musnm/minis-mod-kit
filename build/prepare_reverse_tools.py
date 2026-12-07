#!/usr/bin/env python3
"""Linux Docker builds guest tools; macOS runs upstream fakefsify, never copies host Mach-O."""
import argparse
import hashlib
import json
from pathlib import Path
import posixpath
import shlex
import shutil
import subprocess
import tarfile
import tempfile
import zipfile


def run(*args, **kwargs):
    print('+', ' '.join(map(str, args)), flush=True)
    return subprocess.run(list(map(str, args)), check=True, **kwargs)


def validate(archive):
    required = ['usr/bin/radare2', 'usr/bin/nm', 'usr/bin/objdump',
                'usr/bin/readelf', 'usr/bin/strings', 'usr/bin/file',
                'usr/bin/sqlite3', 'usr/lib/radare2/5.9.8/core_ghidra.so']
    with tarfile.open(archive) as tf:
        entries = {m.name.removeprefix('./'): m for m in tf}
        for name in required:
            member = entries[name]
            for _ in range(10):
                if not (member.issym() or member.islnk()):
                    break
                target = member.linkname
                if member.issym() and not target.startswith('/'):
                    target = posixpath.join(posixpath.dirname(member.name), target)
                member = entries[posixpath.normpath(target).removeprefix('./').lstrip('/')]
            with tf.extractfile(member) as stream:
                header = stream.read(20)
            if header[:6] != b'\x7fELF\x02\x01' or header[18:20] != b'\xb7\x00':
                raise RuntimeError(f'{name}: expected little-endian aarch64 ELF')
        for name in ['usr/lib/radare2/5.9.8/r2ghidra_sleigh/AARCH64.sla',
                     'usr/share/reverse-tools/pdg-smoke.txt',
                     'usr/share/reverse-tools/runtime-smoke.txt']:
            if entries[name].size == 0:
                raise RuntimeError('empty required payload: ' + name)
        if not any('/capstone/__init__.py' in n for n in entries):
            raise RuntimeError('missing Python capstone module')
        for tool in ['llvm-otool', 'llvm-nm', 'llvm-objdump']:
            if 'usr/bin/' + tool not in entries:
                raise RuntimeError('missing ' + tool)


def convert(upstream, archive):
    validate(archive)
    deps = upstream / 'deps'
    script = deps / '.prepare_reverse_rootfs.sh'
    try:
        original = (deps / 'prepare_alpine_rootfs.sh').read_text()
        needle = 'local ROOTFS_PATH="$CACHE_DIR/$ROOTFS_FILE"'
        if original.count(needle) != 2:
            raise RuntimeError('upstream rootfs script changed: inspect ROOTFS_PATH')
        script.write_text(original.replace(needle, 'local ROOTFS_PATH=' + shlex.quote(str(archive))))
        run('bash', script)
        output = deps / 'resources/alpine-rootfs.zip'
        with zipfile.ZipFile(output) as zf:
            for name in ['alpine-rootfs/meta.db', 'alpine-rootfs/data/usr/bin/radare2',
                         'alpine-rootfs/data/usr/lib/radare2/5.9.8/core_ghidra.so']:
                if zf.getinfo(name).file_size == 0:
                    raise RuntimeError('empty fakefs output: ' + name)
        print('Tools bundled in', output, '(existing Xcode Resources entry)')
    finally:
        script.unlink(missing_ok=True)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--upstream', type=Path, required=True)
    ap.add_argument('--report-dir', type=Path, default=Path('logs'))
    ap.add_argument('--validate-tar', type=Path)
    ap.add_argument('--build-tar', type=Path)
    ap.add_argument('--input-tar', type=Path)
    args = ap.parse_args()
    if args.validate_tar:
        validate(args.validate_tar)
        return
    upstream = args.upstream.resolve()
    if args.input_tar:
        convert(upstream, args.input_tar.resolve())
        return
    if not args.build_tar:
        ap.error('choose --build-tar (Linux Docker) or --input-tar (macOS)')
    report = args.report_dir.resolve()
    report.mkdir(parents=True, exist_ok=True)
    base = upstream / 'deps/.cache/alpine-minirootfs-3.21.0-aarch64.tar.gz'
    base.parent.mkdir(parents=True, exist_ok=True)
    if not base.exists():
        run('curl', '--fail', '--location', '--retry', '3', '-o', base,
            'https://dl-cdn.alpinelinux.org/alpine/v3.21/releases/aarch64/' + base.name)
    run('docker', 'info')
    image = 'minis-reverse-base:alpine321'
    run('docker', 'import', '--platform=linux/arm64', base, image)
    container = subprocess.check_output(['docker', 'create', '--platform=linux/arm64',
        image, '/bin/sh', '/tmp/prepare_reverse_tools.sh'], text=True).strip()
    try:
        installer = Path(__file__).with_suffix('.sh')
        run('docker', 'cp', installer, container + ':/tmp/prepare_reverse_tools.sh')
        run('docker', 'start', '-a', container)
        state = json.loads(subprocess.check_output(['docker', 'inspect', container]))[0]
        if state['State']['ExitCode'] != 0:
            raise RuntimeError('guest install failed: see Docker output')
        with tempfile.TemporaryDirectory(dir=base.parent, prefix='reverse-') as tmp:
            archive = Path(tmp) / 'reverse-rootfs.tar'
            run('docker', 'export', '-o', archive, container)
            validate(archive)
            run('docker', 'cp', container + ':/usr/share/reverse-tools/.', report)
            with archive.open('rb') as stream:
                digest = hashlib.file_digest(stream, 'sha256').hexdigest()
            manifest = {'architecture': 'aarch64-linux-musl', 'rootfs_sha256': digest,
                        'installer_sha256': hashlib.sha256(installer.read_bytes()).hexdigest()}
            (report / 'reverse-tools.json').write_text(json.dumps(manifest, indent=2) + '\n')
            args.build_tar.resolve().parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(archive, args.build_tar.resolve())
    finally:
        run('docker', 'rm', '-f', container)


if __name__ == '__main__':
    main()
