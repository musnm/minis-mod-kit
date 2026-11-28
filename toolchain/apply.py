#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
apply.py — 按功能往官方 .app 上打增量。只装你选的功能。

    python3 toolchain/apply.py --list
    python3 toolchain/apply.py --app Minis.app --features 03
    python3 toolchain/apply.py --app Minis.app --features 01,04
    python3 toolchain/apply.py --app Minis.app --all

行为：
  - 只拷贝被选中功能声明的二进制 / appex
  - 只合并它们需要的 entitlements（输出到 build/entitlements-merged.plist）
  - 只改它们需要的 Info.plist 键（如 14 的图标）
  - 自动补依赖（选 04 会带上 01）
  - 打印 apk 安装命令、ldid 签名命令、每个功能的验证方法
"""
import argparse, json, os, plistlib, shutil, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
FEATURE_DIR = os.path.join(ROOT, 'features')
SHARED_BIN = os.path.join(ROOT, 'shared', 'bin')
SHARED_APPEX = os.path.join(ROOT, 'shared', 'appex')


def load_features():
    features = {}
    for name in sorted(os.listdir(FEATURE_DIR)):
        manifest_path = os.path.join(FEATURE_DIR, name, 'feature.json')
        if not os.path.isfile(manifest_path):
            continue
        with open(manifest_path, encoding='utf-8') as f:
            data = json.load(f)
        data['_dir'] = os.path.join(FEATURE_DIR, name)
        features[data['id'][:2]] = data
    return features


def resolve(selected, features):
    """自动补依赖，返回按编号排序的列表"""
    out, queue = set(), list(selected)
    while queue:
        fid = queue.pop()
        if fid in out:
            continue
        if fid not in features:
            raise SystemExit('未知功能编号: %s（用 --list 查看）' % fid)
        out.add(fid)
        for dep in features[fid].get('requires', []):
            dep_id = dep[:2]
            if dep_id not in out:
                print('  + 依赖：%s 需要 %s，一并加入' % (fid, dep_id))
                queue.append(dep_id)
    return sorted(out)


def cmd_list(features):
    print('%-4s %-26s %-8s %s' % ('编号', '功能', '依赖', '说明'))
    print('-' * 100)
    for fid, f in features.items():
        deps = ','.join(d[:2] for d in f.get('requires', [])) or '—'
        print('%-4s %-26s %-8s %s' % (fid, f['title'], deps, f['summary'][:52]))
    print()
    print('用法: --features 01,04   （逗号分隔；会自动补依赖）')


def collect(features, ids):
    binaries, appexes, ent, plist, apk, notes = [], [], {}, {}, [], []
    for fid in ids:
        f = features[fid]
        binaries += f.get('binaries', [])
        appexes += f.get('appex', [])
        apk += f.get('apk', [])
        plist.update(f.get('plist', {}))
        ent_path = os.path.join(f['_dir'], 'entitlements.plist')
        if f.get('entitlements') and os.path.isfile(ent_path):
            with open(ent_path, 'rb') as fh:
                for k, v in plistlib.load(fh).items():
                    if k in ent and isinstance(v, list) and isinstance(ent[k], list):
                        ent[k] = sorted(set(ent[k]) | set(v))
                    else:
                        ent[k] = v
        notes.append((fid, f['title'], f.get('verify', '')))
    return binaries, appexes, ent, plist, apk, notes


def copy_binaries(app, binaries):
    copied = []
    for name in sorted(set(binaries)):
        src = os.path.join(SHARED_BIN, name)
        if not os.path.isfile(src):
            print('  ! shared/bin 缺 %s，跳过' % name)
            continue
        dst = os.path.join(app, name)
        shutil.copy2(src, dst)
        os.chmod(dst, 0o755)
        copied.append(name)
    return copied


def copy_appex(app, appexes):
    if not appexes:
        return []
    plugdir = os.path.join(app, 'PlugIns')
    os.makedirs(plugdir, exist_ok=True)
    copied = []
    for name in appexes:
        src = os.path.join(SHARED_APPEX, name)
        if not os.path.isdir(src):
            print('  ! shared/appex 缺 %s，跳过' % name)
            continue
        dst = os.path.join(plugdir, name)
        if os.path.exists(dst):
            shutil.rmtree(dst)
        shutil.copytree(src, dst)
        for root, _, files in os.walk(dst):
            for f in files:
                p = os.path.join(root, f)
                with open(p, 'rb') as fh:
                    if fh.read(4) in (b'\xcf\xfa\xed\xfe', b'\xca\xfe\xba\xbe'):
                        os.chmod(p, 0o755)
        copied.append(name)
    return copied


def patch_info(app, keys, bundle_id=None, display_name=None, scheme=None):
    path = os.path.join(app, 'Info.plist')
    if not os.path.exists(path):
        return
    with open(path, 'rb') as f:
        info = plistlib.load(f)

    if bundle_id:
        old_id = info.get('CFBundleIdentifier', '')
        info['CFBundleIdentifier'] = bundle_id
        info['BGTaskSchedulerPermittedIdentifiers'] = [bundle_id + '.liveactivity-refresh']
    if display_name:
        info['CFBundleDisplayName'] = display_name
        for k, v in list(info.items()):
            if k.startswith('NS') and k.endswith('UsageDescription') and isinstance(v, str):
                info[k] = v.replace('Minis', display_name)
    if scheme:
        for u in info.get('CFBundleURLTypes', []):
            s = list(u.get('CFBundleURLSchemes', []))
            s = [scheme if x == 'minis' else x for x in s]
            s = [bundle_id if (bundle_id and x == 'com.openminis.app') else x for x in s]
            u['CFBundleURLSchemes'] = s

    for k, v in keys.items():
        info[k] = v
        if k == 'CFBundleIconFiles':
            info.pop('CFBundleIcons', None)
            info.pop('CFBundleIcons~ipad', None)

    with open(path, 'wb') as f:
        plistlib.dump(info, f)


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
    for e in exes:
        print('    ldid -S"%s" "%s"' % (ent_path, e))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--list', action='store_true')
    ap.add_argument('--app')
    ap.add_argument('--out')
    ap.add_argument('--features')
    ap.add_argument('--all', action='store_true')
    ap.add_argument('--bundle-id')
    ap.add_argument('--display-name')
    ap.add_argument('--scheme')
    ap.add_argument('--dry-run', action='store_true')
    args = ap.parse_args()

    features = load_features()

    if args.list or not args.app:
        cmd_list(features)
        return

    if args.all:
        selected = list(features.keys())
    elif args.features:
        selected = [x.strip().zfill(2) for x in args.features.split(',') if x.strip()]
    else:
        raise SystemExit('要么 --features，要么 --all（--list 看清单）')

    ids = resolve(selected, features)
    binaries, appexes, ent, plist, apk, notes = collect(features, ids)

    print('[*] 选中功能：%s' % ', '.join(ids))
    print('[*] 二进制：%s' % (', '.join(sorted(set(binaries))) or '无'))
    if apk:
        print('[*] rootfs 包：apk add %s' % ' '.join(sorted(set(apk))))
    print('[*] entitlements：%d 键' % len(ent))

    if args.dry_run:
        print('[*] dry-run，未修改任何文件')
        return

    app = args.app
    if args.out:
        if os.path.exists(args.out):
            shutil.rmtree(args.out)
        shutil.copytree(app, args.out, symlinks=True)
        app = args.out

    copied = copy_binaries(app, binaries)
    appex_copied = copy_appex(app, appexes)
    patch_info(app, plist, args.bundle_id, args.display_name, args.scheme)

    build = os.path.join(ROOT, 'build')
    os.makedirs(build, exist_ok=True)
    ent_path = os.path.join(build, 'entitlements-merged.plist')
    if ent:
        with open(ent_path, 'wb') as f:
            plistlib.dump(ent, f)
    else:
        ent_path = '(无)'

    print('[*] 已拷贝：%d 个二进制%s' % (
        len(copied), ('，%d 个扩展' % len(appex_copied)) if appex_copied else ''))
    print('[*] 合并后的 entitlements：%s' % ent_path)
    print()
    print('[!] 签名：')
    if ent:
        sign_hints(app, ent_path)
    else:
        print('    本组合不需要特殊 entitlements，正常签名即可')
    print()
    print('[*] 验证方法：')
    for fid, title, verify in notes:
        print('    %s %s' % (fid, title))
        if verify:
            print('        %s' % verify)


if __name__ == '__main__':
    main()
