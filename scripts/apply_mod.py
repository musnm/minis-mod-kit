#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
apply_mod.py — 把 AzTuT 魔改版的"文件级增量"打到任意新版官方 Minis .app 上。

用法:
    unzip -o 官方新版.ipa -d out
    python3 scripts/apply_mod.py --kit ./kit --app out/Payload/Minis.app --out out/Payload/Minis.modded.app \
            --bundle-id com.aztut.app --display-name AzTuT --scheme aztut
    # 然后按提示用 ldid 签名（或直接 TrollStore 安装）

--kit 目录结构（二进制不随仓库分发，需从魔改 IPA 里提取）:
    kit/files/    AVCodec.dylib decrypt_helper.dylib FuckInjectRunner FuckKfdHelper
                  ct_bypass opainject insert_dylib optool ldid install_name_tool
                  trollstorehelper libcrypto.3.dylib libintl.8.dylib
                  libiosexec.1.dylib libxar.1.dylib CydiaSubstrate.framework.zip
                  cat chown cp mkdir mv rm icon.png icon@2x.png icon@3x.png
    kit/plugins/  AgentWidgetExtension.appex
提取命令:
    for f in <上面的文件名>; do cp <魔改解包>/Payload/Minis.app/$f kit/files/; done
"""
import argparse, os, plistlib, shutil, sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)

RUNTIME_FILES = [
    'AVCodec.dylib', 'decrypt_helper.dylib', 'FuckInjectRunner', 'FuckKfdHelper',
    'ct_bypass', 'opainject', 'insert_dylib', 'optool', 'ldid', 'install_name_tool',
    'trollstorehelper', 'libcrypto.3.dylib', 'libintl.8.dylib',
    'libiosexec.1.dylib', 'libxar.1.dylib', 'CydiaSubstrate.framework.zip',
    'cat', 'chown', 'cp', 'mkdir', 'mv', 'rm',
    'icon.png', 'icon@2x.png', 'icon@3x.png',
]


def log(msg):
    print('[*] ' + msg)


def copy_runtime(app, kit, force):
    src_dir = os.path.join(kit, 'files')
    n = 0
    for name in RUNTIME_FILES:
        src = os.path.join(src_dir, name)
        if not os.path.exists(src):
            continue
        dst = os.path.join(app, name)
        if os.path.exists(dst) and not force:
            continue
        shutil.copy2(src, dst)
        os.chmod(dst, 0o755)
        n += 1
    log('运行时文件写入 %d 个' % n)


def copy_plugins(app, kit, force):
    src_dir = os.path.join(kit, 'plugins')
    if not os.path.isdir(src_dir):
        return
    plugdir = os.path.join(app, 'PlugIns')
    os.makedirs(plugdir, exist_ok=True)
    n = 0
    for name in sorted(os.listdir(src_dir)):
        src, dst = os.path.join(src_dir, name), os.path.join(plugdir, name)
        if os.path.exists(dst) and not force:
            continue
        if os.path.exists(dst):
            shutil.rmtree(dst)
        shutil.copytree(src, dst)
        for root, _, files in os.walk(dst):
            for f in files:
                p = os.path.join(root, f)
                with open(p, 'rb') as fh:
                    if fh.read(4) in (b'\xcf\xfa\xed\xfe', b'\xca\xfe\xba\xbe'):
                        os.chmod(p, 0o755)
        n += 1
    log('App Extension 写入 %d 个' % n)


def patch_info(app, bundle_id, display_name, scheme):
    path = os.path.join(app, 'Info.plist')
    with open(path, 'rb') as f:
        info = plistlib.load(f)

    delta_path = os.path.join(REPO, 'manifests', 'Info.delta.plist')
    if os.path.exists(delta_path):
        with open(delta_path, 'rb') as f:
            delta = plistlib.load(f)
    else:
        delta = {}

    skip = {'CFBundleIdentifier', 'CFBundleDisplayName', 'CFBundleVersion',
            'CFBundleDocumentTypes', 'CFBundleURLTypes', 'CFBundleIcons',
            'CFBundleIcons~ipad', 'BGTaskSchedulerPermittedIdentifiers',
            'UTExportedTypeDeclarations', 'NSUserActivityTypes'}
    for k, v in delta.items():
        if k not in skip and k not in info:
            info[k] = v

    new_id = bundle_id or info.get('CFBundleIdentifier', 'com.openminis.app')
    info['CFBundleIdentifier'] = new_id
    if display_name:
        info['CFBundleDisplayName'] = display_name
        old = 'Minis'
        for k, v in list(info.items()):
            if k.startswith('NS') and k.endswith('UsageDescription') and isinstance(v, str):
                info[k] = v.replace(old, display_name)

    if scheme:
        for u in info.get('CFBundleURLTypes', []):
            schemes = list(u.get('CFBundleURLSchemes', []))
            schemes = [scheme if s == 'minis' else s for s in schemes]
            schemes = [new_id if s == 'com.openminis.app' else s for s in schemes]
            u['CFBundleURLSchemes'] = schemes

    info['CFBundleIconFiles'] = ['icon.png', 'icon@2x.png', 'icon@3x.png']
    info.pop('CFBundleIcons', None)
    info.pop('CFBundleIcons~ipad', None)
    # BGTask 必须与 bundle id 对齐，否则启动即崩
    info['BGTaskSchedulerPermittedIdentifiers'] = [new_id + '.liveactivity-refresh']

    with open(path, 'wb') as f:
        plistlib.dump(info, f)
    log('Info.plist 更新: %s' % new_id)


def patch_plugin_ids(app, new_id):
    plugdir = os.path.join(app, 'PlugIns')
    if not os.path.isdir(plugdir):
        return
    for x in sorted(os.listdir(plugdir)):
        p = os.path.join(plugdir, x, 'Info.plist')
        if not os.path.exists(p):
            continue
        with open(p, 'rb') as f:
            pi = plistlib.load(f)
        old = pi.get('CFBundleIdentifier', '')
        pi['CFBundleIdentifier'] = new_id + '.' + old.split('.')[-1]
        with open(p, 'wb') as f:
            plistlib.dump(pi, f)
        log('扩展 id: %s -> %s' % (old, pi['CFBundleIdentifier']))


def sign_hints(app, ent_path):
    info = plistlib.load(open(os.path.join(app, 'Info.plist'), 'rb'))
    exes = [os.path.join(app, info.get('CFBundleExecutable', 'Minis'))]
    plugdir = os.path.join(app, 'PlugIns')
    if os.path.isdir(plugdir):
        for x in sorted(os.listdir(plugdir)):
            p = os.path.join(plugdir, x, 'Info.plist')
            e = os.path.splitext(x)[0]
            if os.path.exists(p):
                e = plistlib.load(open(p, 'rb')).get('CFBundleExecutable', e)
            exes.append(os.path.join(plugdir, x, e))
    print('[!] 签名命令：')
    for e in exes:
        print('    ldid -S"%s" "%s"' % (ent_path, e))
    print('    或直接 TrollStore 安装（自动带 entitlements）')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--app', required=True)
    ap.add_argument('--kit', default=os.path.join(REPO, 'kit'))
    ap.add_argument('--out')
    ap.add_argument('--bundle-id')
    ap.add_argument('--display-name')
    ap.add_argument('--scheme')
    ap.add_argument('--force', action='store_true')
    args = ap.parse_args()

    if args.out:
        if os.path.exists(args.out):
            shutil.rmtree(args.out)
        shutil.copytree(args.app, args.out, symlinks=True)
    dst = args.out or args.app

    copy_runtime(dst, args.kit, args.force)
    copy_plugins(dst, args.kit, args.force)
    patch_info(dst, args.bundle_id, args.display_name, args.scheme)
    if args.bundle_id:
        patch_plugin_ids(dst, args.bundle_id)
    sign_hints(dst, os.path.join(REPO, 'manifests', 'mod.entitlements.plist'))
    log('完成 -> %s' % dst)


if __name__ == '__main__':
    main()
