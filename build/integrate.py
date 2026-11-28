#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
integrate.py — 把 14 个功能装进上游 OpenMinis 源码树，让它能被 xcodebuild 编出来。

    python3 build/integrate.py --upstream /path/to/OpenMinis --repo /path/to/minis-mod-kit

做五件事：
  1. features/*/src + core/ + build/ReverseRegistry.swift 拷进 src/ios/Terminal/Reverse/
     （Terminal 是 Xcode 16 的 fileSystemSynchronizedRootGroup，落进去自动编进 Minis target）
  2. 打三处外科补丁（带锚点校验，找不到就报错退出）：
       a) makeAgentTools() 末尾        → tools += ReverseRegistry.toolDefinitions()
       b) switch tu.name 开头          → 7 个工具的 case
       c) 上游设置页的 List           → NavigationLink 到 ReverseSettingsView
  3. 桥接头追加 #import "FuckDynamicInjector.h"
  4. shared/bin 拷进 src/ios/Resources/ReverseBin/
  5. 打印每处补丁结果

退出码：0 成功；2 锚点缺失
"""
import argparse, os, re, shutil, sys

MARK_TOOLS = '// [minis-mod-kit] reverse tools'
MARK_DISPATCH = '// [minis-mod-kit] reverse dispatch'
MARK_SETTINGS = '// [minis-mod-kit] reverse settings'

OUR_DIR_NAME = 'Reverse'          # 我们自己拷贝进去的目录，搜索时要跳过


def log(msg):
    print('[*] ' + msg, flush=True)


def copy_sources(features_root, core_root, build_root, dest):
    count = 0
    for name in sorted(os.listdir(features_root)):
        src = os.path.join(features_root, name, 'src')
        if not os.path.isdir(src):
            continue
        for root, _, files in os.walk(src):
            for f in files:
                if not f.endswith(('.swift', '.m', '.h')):
                    continue
                rel = os.path.relpath(os.path.join(root, f), src)
                target = os.path.join(dest, name.replace('-', '_'), rel)
                os.makedirs(os.path.dirname(target), exist_ok=True)
                shutil.copy2(os.path.join(root, f), target)
                count += 1
    if os.path.isdir(core_root):
        for f in sorted(os.listdir(core_root)):
            if f.endswith(('.swift', '.m', '.h')):
                shutil.copy2(os.path.join(core_root, f), os.path.join(dest, f))
                count += 1
    for f in ['ReverseRegistry.swift', 'ReverseSettings.swift', 'ReverseBootstrap.m']:
        src = os.path.join(build_root, f)
        if os.path.exists(src):
            shutil.copy2(src, os.path.join(dest, f))
            count += 1
    return count


def patch_tools(path):
    if not os.path.exists(path):
        return 'FAILED (file missing: %s)' % os.path.basename(path)
    s = open(path, encoding='utf-8').read()
    if MARK_TOOLS in s:
        return 'skipped (already patched)'
    idx = s.rfind('return tools')
    if idx < 0:
        return 'FAILED (anchor "return tools" not found)'
    insert = '%s\n        tools += ReverseRegistry.toolDefinitions()\n        ' % MARK_TOOLS
    open(path, 'w', encoding='utf-8').write(s[:idx] + insert + s[idx:])
    return 'patched'


def patch_dispatch(path):
    if not os.path.exists(path):
        return 'FAILED (file missing: %s)' % os.path.basename(path)
    s = open(path, encoding='utf-8').read()
    if MARK_DISPATCH in s:
        return 'skipped (already patched)'
    anchor = 'switch tu.name {'
    idx = s.find(anchor)
    if idx < 0:
        return 'FAILED (anchor "switch tu.name {" not found)'
    end = idx + len(anchor)
    case = '''
        %s
        case "host_file", "host_access", "r2_execute", "binutils_query",
             "file_query", "hook_compile", "dylib_inject":
            do {
                toolOutput = try await ReverseRegistry.handle(name: tu.name, argsJSON: argsJson)
                toolSuccess = true
            } catch {
                toolOutput = error.localizedDescription
                toolSuccess = false
            }''' % MARK_DISPATCH
    open(path, 'w', encoding='utf-8').write(s[:end] + case + s[end:])
    return 'patched'


def find_settings_sheet(ios):
    """找上游的设置页文件（排除我们自己拷进去的 Reverse 目录）"""
    preferred = []
    fallback = []
    for root, dirs, files in os.walk(ios):
        dirs[:] = [d for d in dirs if d not in (OUR_DIR_NAME, 'MinisTests', 'MinisUITests')]
        for f in files:
            if not f.endswith('.swift'):
                continue
            p = os.path.join(root, f)
            try:
                s = open(p, encoding='utf-8').read()
            except Exception:
                continue
            if 'struct SettingsSheet' in s or 'SettingsSheet:' in s:
                preferred.append((p, s))
            elif 'SettingsView' in f and 'List' in s and 'Section' in s:
                fallback.append((p, s))
    if preferred:
        return preferred[0]
    if fallback:
        return fallback[0]
    return (None, None)


def patch_settings(ios):
    path, s = find_settings_sheet(ios)
    if path is None:
        return 'SKIPPED (未找到上游设置页；请在设置 List 里手动加 NavigationLink("逆向功能") { ReverseSettingsView() })'
    if MARK_SETTINGS in s:
        return 'skipped (already patched)'
    m = re.search(r'List\s*(?:\([^)]*\))?\s*\{', s)
    if not m:
        return 'FAILED (设置页里找不到 List {)'
    insert_at = m.end()
    snippet = '''
            %s
            Section {
                NavigationLink("逆向功能") { ReverseSettingsView() }
            }''' % MARK_SETTINGS
    open(path, 'w', encoding='utf-8').write(s[:insert_at] + snippet + s[insert_at:])
    return 'patched (%s)' % os.path.relpath(path, ios)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--upstream', required=True)
    ap.add_argument('--repo', default=os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    args = ap.parse_args()

    ios = os.path.join(args.upstream, 'src/ios')
    if not os.path.isdir(ios):
        log('! 上游路径不对：%s' % ios)
        return 2

    dest = os.path.join(ios, 'Terminal/Reverse')
    os.makedirs(dest, exist_ok=True)

    n = copy_sources(os.path.join(args.repo, 'features'),
                     os.path.join(args.repo, 'core'),
                     os.path.join(args.repo, 'build'), dest)
    log('拷入 %d 个源文件 -> Terminal/Reverse/' % n)

    results = {}
    results['tools'] = patch_tools(os.path.join(ios, 'Agent/Chat/AIChatViewModel+ToolDefinitions.swift'))
    results['dispatch'] = patch_dispatch(os.path.join(ios, 'Agent/Chat/AIChatViewModel+ConcurrentTools.swift'))
    results['settings'] = patch_settings(ios)

    bridging = os.path.join(ios, 'MinisApp-Bridging-Header.h')
    if os.path.exists(bridging):
        s = open(bridging, encoding='utf-8').read()
        if 'FuckDynamicInjector.h' not in s:
            s += '\n// [minis-mod-kit]\n#import "FuckDynamicInjector.h"\n'
            open(bridging, 'w', encoding='utf-8').write(s)
            results['bridging'] = 'patched'
        else:
            results['bridging'] = 'skipped'
    else:
        results['bridging'] = 'MISSING'

    src_bin = os.path.join(args.repo, 'shared', 'bin')
    dst_bin = os.path.join(ios, 'Resources', 'ReverseBin')
    if os.path.isdir(src_bin):
        os.makedirs(dst_bin, exist_ok=True)
        for f in sorted(os.listdir(src_bin)):
            shutil.copy2(os.path.join(src_bin, f), os.path.join(dst_bin, f))
        results['binaries'] = '%d 个' % len(os.listdir(src_bin))

    print()
    for k, v in results.items():
        log('%-10s %s' % (k, v))

    failed = [k for k, v in results.items() if str(v).startswith('FAILED') or v == 'MISSING']
    if failed:
        log('! 未打上的补丁：%s' % ', '.join(failed))
        return 2
    log('集成完成')
    return 0


if __name__ == '__main__':
    sys.exit(main())
