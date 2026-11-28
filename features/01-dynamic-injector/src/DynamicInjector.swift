//
//  DynamicInjector.swift
//  Reverse/Inject
//
//  Swift 侧桥接层。对应魔改版符号：
//    JailbreakInjector.inject(bundleID:bundleURL:executableName:dylibPath:mode:progress:completion:)
//    DynamicInjectMode / InjectOutcome
//
//  GPL-3.0
//

import Foundation

public enum DynamicInjectMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case standard
    case clean

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .standard: return "普通注入"
        case .clean:    return "无痕注入"
        }
    }

    public var detail: String {
        switch self {
        case .standard: return "以当前应用身份运行，只能访问沙盒与已挂载的目录。最安全。"
        case .clean:    return "采用无痕注入通道，保持目标 App 干净防闪退。"
        }
    }
}

public enum InjectOutcome: Equatable, Sendable {
    case success
    case targetNotRunning
    case dylibMissing(String)
    case opainjectMissing
    case failed(String)

    public var isSuccess: Bool { self == .success }

    public var message: String {
        switch self {
        case .success:                    return "注入成功"
        case .targetNotRunning:           return "注入失败：目标 App 未运行"
        case .dylibMissing(let path):     return "dylib 文件不存在：\(path)"
        case .opainjectMissing:           return "注入失败：未找到 opainject"
        case .failed(let detail):         return "注入失败：\(detail)"
        }
    }
}

public enum DynamicInjector {

    /// App 启动时调用一次：处理 root 自举后的 `-FuckInject <dylib> <bundle> <mode>` 参数。
    /// 返回 true 表示本进程是注入子进程，调用方应直接退出（exit code 由注入器决定）。
    @discardableResult
    public static func handleLaunchArguments() -> Bool {
        let args = ProcessInfo.processInfo.arguments
        guard let flagIndex = args.firstIndex(of: "-FuckInject"),
              args.count >= flagIndex + 4 else { return false }

        let dylib = args[flagIndex + 1]
        let bundleID = args[flagIndex + 2]
        let mode = DynamicInjectMode(rawValue: args[flagIndex + 3]) ?? .clean
        let code = FuckDynamicInjector.cliInjectWithDylibPath(
            dylib, bundleID: bundleID, mode: mode == .clean ? .clean : .standard)
        exit(Int32(code))
    }

    /// 主入口。progress / completion 都在主线程回调。
    public static func inject(dylibPath: String,
                              bundleID: String,
                              bundleURL: URL? = nil,
                              executableName: String? = nil,
                              mode: DynamicInjectMode = .clean,
                              progress: ((String) -> Void)? = nil,
                              completion: ((InjectOutcome) -> Void)? = nil) {
        FuckDynamicInjector.injectDylib(
            dylibPath,
            intoBundleID: bundleID,
            mode: mode == .clean ? .clean : .standard,
            progress: progress
        ) { ok, detail in
            guard let completion else { return }
            if ok {
                completion(.success)
            } else if detail.contains("未运行") {
                completion(.targetNotRunning)
            } else if detail.contains("dylib") {
                completion(.dylibMissing(dylibPath))
            } else if detail.contains("opainject") {
                completion(.opainjectMissing)
            } else {
                completion(.failed(detail))
            }
        }
    }

    /// 环境自检：用于设置页展示"当前注入能力"。
    public struct Capability: Sendable {
        public let isRoot: Bool
        public let jailbreakRoot: String?
        public let hasOpainject: Bool
        public let hasLdid: Bool
        public let hasKFD: Bool
    }

    public static func probe() -> Capability {
        let root = FuckScanJailbreakRoot()
        let fm = FileManager.default
        let bundle = Bundle.main.bundlePath as NSString

        let opainjectCandidates = [
            bundle.appendingPathComponent("opainject"),
            root.map { ($0 as NSString).appendingPathComponent("basebin/opainject") },
            "/var/jb/basebin/opainject",
            "/usr/bin/opainject",
        ].compactMap { $0 }

        let ldidCandidates = [
            bundle.appendingPathComponent("ldid"),
            root.map { ($0 as NSString).appendingPathComponent("usr/bin/ldid") },
            "/var/jb/usr/bin/ldid",
            "/usr/bin/ldid",
        ].compactMap { $0 }

        return Capability(
            isRoot: geteuid() == 0,
            jailbreakRoot: root,
            hasOpainject: opainjectCandidates.contains { fm.isExecutableFile(atPath: $0) },
            hasLdid: ldidCandidates.contains { fm.isExecutableFile(atPath: $0) },
            hasKFD: fm.isExecutableFile(atPath: bundle.appendingPathComponent("FuckKfdHelper"))
        )
    }
}
