#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
integrate.py — 把 14 个功能装进上游 OpenMinis 源码树，让它能被 xcodebuild 编出来。

    python3 build/integrate.py --upstream /path/to/OpenMinis --repo /path/to/minis-mod-kit

做四件事：
  1. 把 features/*/src 拷进 src/ios/Terminal/Reverse/（Terminal 是 Xcode 16 的
     fileSystemSynchronizedRootGroup，落进去就自动编进 Minis target）
  2. 把 build/ReverseRegistry.swift + build/ReverseBootstrap.m 一起拷过去
  3. 打两处外科补丁（带锚点校验，找不到就报错而不是静默跳过）：
       a) AIChatViewModel+ToolDefinitions.swift: makeAgentTools() 里追加 tools +=
       b) AIChatViewModel+ConcurrentTools.swift: switch tu.name 后加我们的 case
  4. 把 shared/bin 里的二进制塞进 App bundle 的资源目录（会被 Copy Bundle Resources 带上）

退出码：0 成功；2 锚点缺失（说明上游改了结构，需要人工看）
"""
import argparse, json, os, shutil, sys

MARK_TOOLS = '// [minis-mod-kit] reverse tools'
MARK_DISPATCH = '// [minis-mod-kit] reverse dispatch'


def log(msg):
    print('[*] ' + msg, flush=True)


def copy_tree(features_root, dest):
    count = 0
    for name in sorted(os.listdir(features_root)):
        fdir = os.path.join(features_root, name)
        src = os.path.join(fdir, 'src')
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
    return count


def patch_tools(path):
    s = open(path, encoding='utf-8').read()
    if MARK_TOOLS in s:
        log('工具注册已打过补丁，跳过')
        return True

    anchor = 'return tools'
    idx = s.rfind(anchor)
    if idx < 0:
        log('! 在 %s 里找不到 "return tools"' % os.path.basename(path))
        return False

    insert = '%s\n        tools += ReverseRegistry.toolDefinitions()\n        ' % MARK_TOOLS
    s = s[:idx] + insert + s[idx:]
    open(path, 'w', encoding='utf-8').write(s)
    log('已注入工具注册（%s）' % os.path.basename(path))
    return True


def patch_dispatch(path):
    s = open(path, encoding='utf-8').read()
    if MARK_DISPATCH in s:
        log('工具分发已打过补丁，跳过')
        return True

    anchor = 'switch tu.name {'
    idx = s.find(anchor)
    if idx < 0:
        log('! 在 %s 里找不到 "switch tu.name {"' % os.path.basename(path))
        return False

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

    s = s[:end] + case + s[end:]
    open(path, 'w', encoding='utf-8').write(s)
    log('已注入工具分发（%s）' % os.path.basename(path))
    return True


def copy_binaries(repo, app_dir):
    src = os.path.join(repo, 'shared', 'bin')
    if not os.path.isdir(src):
        return 0
    dst = os.path.join(app_dir, 'ReverseBin')
    os.makedirs(dst, exist_ok=True)
    n = 0
    for f in sorted(os.listdir(src)):
        shutil.copy2(os.path.join(src, f), os.path.join(dst, f))
        n += 1
    return n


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

    n = copy_tree(os.path.join(args.repo, 'features'), dest)
    log('拷入 %d 个源文件 -> Terminal/Reverse/' % n)

    for f in ['ReverseRegistry.swift', 'ReverseBootstrap.m']:
        src = os.path.join(args.repo, 'build', f)
        if os.path.exists(src):
            shutil.copy2(src, os.path.join(dest, f))
            log('拷入 %s' % f)

    ok = True
    ok &= patch_tools(os.path.join(ios, 'Agent/Chat/AIChatViewModel+ToolDefinitions.swift'))
    ok &= patch_dispatch(os.path.join(ios, 'Agent/Chat/AIChatViewModel+ConcurrentTools.swift'))

    # 桥接头
    bridging = os.path.join(ios, 'MinisApp-Bridging-Header.h')
    if os.path.exists(bridging):
        s = open(bridging, encoding='utf-8').read()
        if 'FuckDynamicInjector.h' not in s:
            s += '\n// [minis-mod-kit]\n#import "FuckDynamicInjector.h"\n'
            open(bridging, 'w', encoding='utf-8').write(s)
            log('已更新桥接头')

    # 二进制进 bundle（资源阶段会被带上）
    n = copy_binaries(args.repo, os.path.join(ios, 'Resources'))
    log('拷入 %d 个运行时二进制 -> Resources/ReverseBin/' % n)

    if not ok:
        log('! 有补丁没打上，上游结构可能变了')
        return 2
    log('集成完成')
    return 0


if __name__ == '__main__':
    sys.exit(main())
