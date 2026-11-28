#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
integrate.py — 把 features/ 装进上游 OpenMinis 源码树。

    python3 build/integrate.py --upstream /path/OpenMinis --repo /path/minis-mod-kit

1. features/*/src + core/ + build/Reverse*.swift → src/ios/Terminal/Reverse/
   （Terminal 是 Xcode 16 的 fileSystemSynchronizedRootGroup，落进去自动编）
2. 三处补丁，锚点找不到就返回 2，不静默跳过：
   a) makeAgentTools() 末尾 → tools += ReverseRegistry.toolDefinitions()
   b) switch tu.name 开头   → 7 个工具 case
   c) 设置页 ToolsSettingsView 所在 Section 之前 → 「逆向功能」入口
3. 桥接头 #import "FuckDynamicInjector.h"
4. shared/bin → src/ios/Resources/ReverseBin/
"""
import argparse, os, re, shutil, sys

MARK_TOOLS = '// [minis-mod-kit] reverse tools'
MARK_DISPATCH = '// [minis-mod-kit] reverse dispatch'
MARK_SETTINGS = '// [minis-mod-kit] reverse settings'
OURS = 'Reverse'


def log(m):
    print('[*] ' + m, flush=True)


def copy_sources(features, core, build, dest):
    n = 0
    for name in sorted(os.listdir(features)):
        src = os.path.join(features, name, 'src')
        if not os.path.isdir(src):
            continue
        for root, _, files in os.walk(src):
            for f in files:
                if f.endswith(('.swift', '.m', '.h')):
                    rel = os.path.relpath(os.path.join(root, f), src)
                    out = os.path.join(dest, name.replace('-', '_'), rel)
                    os.makedirs(os.path.dirname(out), exist_ok=True)
                    shutil.copy2(os.path.join(root, f), out)
                    n += 1
    if os.path.isdir(core):
        for f in sorted(os.listdir(core)):
            if f.endswith(('.swift', '.m', '.h')):
                shutil.copy2(os.path.join(core, f), os.path.join(dest, f))
                n += 1
    for f in ('ReverseRegistry.swift', 'ReverseSettings.swift', 'ReverseBootstrap.m'):
        p = os.path.join(build, f)
        if os.path.exists(p):
            shutil.copy2(p, os.path.join(dest, f))
            n += 1
    return n


def patch_tools(path):
    if not os.path.exists(path):
        return 'FAILED (missing)'
    s = open(path, encoding='utf-8').read()
    if MARK_TOOLS in s:
        return 'skipped'
    i = s.rfind('return tools')
    if i < 0:
        return 'FAILED (anchor "return tools")'
    ins = '%s\n        tools += ReverseRegistry.toolDefinitions()\n        ' % MARK_TOOLS
    open(path, 'w', encoding='utf-8').write(s[:i] + ins + s[i:])
    return 'patched'


def patch_dispatch(path):
    if not os.path.exists(path):
        return 'FAILED (missing)'
    s = open(path, encoding='utf-8').read()
    if MARK_DISPATCH in s:
        return 'skipped'
    anchor = 'switch tu.name {'
    i = s.find(anchor)
    if i < 0:
        return 'FAILED (anchor switch)'
    end = i + len(anchor)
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


def patch_settings(ios):
    """在设置页里 ToolsSettingsView 所在 Section 之前插一个新 Section。"""
    target = None
    for root, dirs, files in os.walk(ios):
        dirs[:] = [d for d in dirs if d not in (OURS, 'MinisTests', 'MinisUITests')]
        for f in files:
            if not f.endswith('.swift'):
                continue
            p = os.path.join(root, f)
            try:
                s = open(p, encoding='utf-8').read()
            except Exception:
                continue
            if 'ToolsSettingsView()' in s and 'NavigationLink' in s:
                target = (p, s)
                break
        if target:
            break

    if not target:
        return 'SKIPPED (no ToolsSettingsView anchor)'
    path, s = target
    if MARK_SETTINGS in s:
        return 'skipped'

    m = re.search(r'NavigationLink\s*\{\s*\n\s*ToolsSettingsView\(\)', s)
    if not m:
        return 'FAILED (ToolsSettingsView not in NavigationLink)'
    sec = re.search(r'^([ \t]*)Section[^\n]*\{\s*$', s[:m.start()], re.M)
    if not sec:
        return 'FAILED (no enclosing Section)'

    ind = sec.group(1)
    block = (
        '%s%s\n'
        '%sSection {\n'
        '%s    NavigationLink {\n'
        '%s        ReverseSettingsView()\n'
        '%s    } label: {\n'
        '%s        Label("逆向功能", systemImage: "wrench.adjustable.fill")\n'
        '%s    }\n'
        '%s}\n\n'
    ) % (ind, MARK_SETTINGS, ind, ind, ind, ind, ind, ind, ind)
    open(path, 'w', encoding='utf-8').write(s[:sec.start()] + block + s[sec.start():])
    return 'patched (%s)' % os.path.basename(path)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--upstream', required=True)
    ap.add_argument('--repo', default=os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    a = ap.parse_args()

    ios = os.path.join(a.upstream, 'src/ios')
    if not os.path.isdir(ios):
        log('! bad upstream: %s' % ios)
        return 2

    dest = os.path.join(ios, 'Terminal/Reverse')
    os.makedirs(dest, exist_ok=True)
    n = copy_sources(os.path.join(a.repo, 'features'), os.path.join(a.repo, 'core'),
                     os.path.join(a.repo, 'build'), dest)
    log('copied %d source files -> Terminal/Reverse/' % n)

    r = {
        'tools': patch_tools(os.path.join(ios, 'Agent/Chat/AIChatViewModel+ToolDefinitions.swift')),
        'dispatch': patch_dispatch(os.path.join(ios, 'Agent/Chat/AIChatViewModel+ConcurrentTools.swift')),
        'settings': patch_settings(ios),
    }

    bridging = os.path.join(ios, 'MinisApp-Bridging-Header.h')
    if os.path.exists(bridging):
        s = open(bridging, encoding='utf-8').read()
        if 'FuckDynamicInjector.h' not in s:
            open(bridging, 'w', encoding='utf-8').write(
                s + '\n// [minis-mod-kit]\n#import "FuckDynamicInjector.h"\n')
            r['bridging'] = 'patched'
        else:
            r['bridging'] = 'skipped'
    else:
        r['bridging'] = 'MISSING'

    src_bin = os.path.join(a.repo, 'shared', 'bin')
    dst_bin = os.path.join(ios, 'Resources', 'ReverseBin')
    if os.path.isdir(src_bin):
        os.makedirs(dst_bin, exist_ok=True)
        for f in sorted(os.listdir(src_bin)):
            shutil.copy2(os.path.join(src_bin, f), os.path.join(dst_bin, f))
        r['binaries'] = str(len(os.listdir(src_bin)))

    print()
    for k, v in r.items():
        log('%-9s %s' % (k, v))

    bad = [k for k, v in r.items() if str(v).startswith('FAILED') or v == 'MISSING']
    if bad:
        log('! failed: ' + ', '.join(bad))
        return 2
    log('done')
    return 0


if __name__ == '__main__':
    sys.exit(main())
