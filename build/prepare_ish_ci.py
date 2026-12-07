#!/usr/bin/env python3
"""Keep macOS fakefsify/libarchive detection out of the iOS cross build.

Upstream probes Homebrew paths even with pkg-config=false in the iOS cross
file. Native prepare_alpine_rootfs.sh still builds fakefsify with libarchive.
This fixes that source defect; the first failed run's truncated log does not
establish whether this is its only failure.
"""
import argparse
from pathlib import Path

ap = argparse.ArgumentParser(description=__doc__)
ap.add_argument('--upstream', required=True, type=Path)
args = ap.parse_args()
path = args.upstream / 'deps/ish/tools/meson.build'
text = path.read_text()
marker = '# ModKit: fakefsify is a build-host tool, never an iOS target.'
if marker not in text:
    needle = "libarchive = dependency('libarchive', required: false)"
    if text.count(needle) != 1:
        raise SystemExit('iSH tools/meson.build changed: inspect libarchive detection')
    before, block = text.split(needle)
    path.write_text(before + marker + '\nif not meson.is_cross_build()\n' +
                    '\n'.join('    ' + line for line in (needle + block).splitlines()) +
                    '\nendif\n')
print('iSH: native-only libarchive/fakefsify probe applied')
