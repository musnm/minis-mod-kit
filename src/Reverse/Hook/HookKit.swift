//
//  HookKit.swift
//  Reverse/Hook
//
//  Hook 配置模型 + __DATA,__fuckeng_hk 写入 + 预检路由。
//  对应魔改版：HookConfigBuilder / HookChatRouter / AIChatViewModel+HookTools
//  证据（字符串原文）：
//    hookType 合法值: logMethod | returnConstant | blockMethod | modifyProperty |
//                     flexOverride | methodSwizzle
//    "Error: 'hooks' is required. Pass a JSON array of hook objects"
//    "Error: 'hooks' is empty. Provide at least one hook"
//    "Error: 'hooks' is not a valid hook array: …"
//    "Expected each item to have className and methodName"
//    "… has unknown hookType '…'. Valid values: …"
//    "Error: invalid JSON arguments for hook_compile"
//    "__DATA,__fuckeng_hk section … 64KB"
//
//  GPL-3.0
//

import Foundation

// MARK: - 模型

public enum HookType: String, Codable, CaseIterable, Sendable {
    case logMethod
    case returnConstant
    case blockMethod
    case modifyProperty
    case flexOverride
    case methodSwizzle

    public var title: String {
        switch self {
        case .logMethod:      return "只记录调用"
        case .returnConstant: return "返回固定值"
        case .blockMethod:    return "替换实现（Block）"
        case .modifyProperty: return "修改属性"
        case .flexOverride:   return "FLEX 式覆写"
        case .methodSwizzle:  return "方法交换"
        }
    }
}

public struct HookSpec: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var className: String
    public var methodName: String
    public var isClassMethod: Bool
    public var hookType: HookType
    public var returnValue: String?
    public var property: String?
    public var blockBody: String?

    public init(className: String,
                methodName: String,
                isClassMethod: Bool = false,
                hookType: HookType,
                returnValue: String? = nil,
                property: String? = nil,
                blockBody: String? = nil) {
        self.className = className
        self.methodName = methodName
        self.isClassMethod = isClassMethod
        self.hookType = hookType
        self.returnValue = returnValue
        self.property = property
        self.blockBody = blockBody
    }

    enum CodingKeys: String, CodingKey {
        case className, methodName, isClassMethod, hookType, returnValue, property, blockBody
    }
}

public struct HookConfig: Codable, Sendable {
    public var version = 1
    public var engine = "FuckEngine"
    public var createdAt = Date()
    public var hooks: [HookSpec]

    public init(hooks: [HookSpec]) { self.hooks = hooks }
}

// MARK: - 校验

public enum HookConfigError: LocalizedError {
    case invalidJSON
    case notArray
    case empty
    case missingField(String)
    case unknownHookType(String)

    public var errorDescription: String? {
        switch self {
        case .invalidJSON:
            return "Error: invalid JSON arguments for hook_compile"
        case .notArray:
            return "Error: 'hooks' is not a valid hook array: expected a JSON array of hook objects"
        case .empty:
            return "Error: 'hooks' is empty. Provide at least one hook"
        case .missingField(let field):
            return "Expected each item to have \(field)"
        case .unknownHookType(let raw):
            return "… has unknown hookType '\(raw)'. Valid values: "
                + HookType.allCases.map(\.rawValue).joined(separator: ", ")
        }
    }
}

public enum HookConfigParser {

    public static func parse(_ raw: String) throws -> [HookSpec] {
        guard let data = raw.data(using: .utf8) else { throw HookConfigError.invalidJSON }
        guard let object = try? JSONSerialization.jsonObject(with: data) else {
            throw HookConfigError.invalidJSON
        }

        let array: [[String: Any]]
        if let list = object as? [[String: Any]] {
            array = list
        } else if let dict = object as? [String: Any], let list = dict["hooks"] as? [[String: Any]] {
            array = list
        } else if object is [Any] {
            throw HookConfigError.notArray
        } else {
            throw HookConfigError.invalidJSON
        }

        guard !array.isEmpty else { throw HookConfigError.empty }

        return try array.map { item in
            guard let className = item["className"] as? String, !className.isEmpty else {
                throw HookConfigError.missingField("className")
            }
            guard let methodName = item["methodName"] as? String, !methodName.isEmpty else {
                throw HookConfigError.missingField("methodName")
            }
            let rawType = (item["hookType"] as? String) ?? HookType.methodSwizzle.rawValue
            guard let hookType = HookType(rawValue: rawType) else {
                throw HookConfigError.unknownHookType(rawType)
            }
            return HookSpec(
                className: className,
                methodName: methodName,
                isClassMethod: (item["isClassMethod"] as? Bool) ?? false,
                hookType: hookType,
                returnValue: item["returnValue"] as? String,
                property: item["property"] as? String,
                blockBody: item["blockBody"] as? String
            )
        }
    }
}

// MARK: - Mach-O 写入

public enum MachOEditor {

    public struct SectionLocation {
        public let offset: Int
        public let size: Int
    }

    public static let segmentName = "__DATA"
    public static let sectionName = "__fuckeng_hk"

    /// 定位 __DATA,__fuckeng_hk
    public static func findHookSection(in data: Data) -> SectionLocation? {
        guard data.count > 32 else { return nil }
        return data.withUnsafeBytes { raw -> SectionLocation? in
            let magic = raw.load(fromByteOffset: 0, as: UInt32.self)
            guard magic == 0xfeed_facf else { return nil }   // MH_MAGIC_64

            let ncmds = Int(raw.load(fromByteOffset: 16, as: UInt32.self))
            let sizeofcmds = Int(raw.load(fromByteOffset: 20, as: UInt32.self))
            let commandsEnd = 32 + sizeofcmds
            guard commandsEnd <= data.count else { return nil }

            var cursor = 32
            for _ in 0..<ncmds {
                guard cursor + 8 <= commandsEnd else { break }
                let cmd = raw.load(fromByteOffset: cursor, as: UInt32.self)
                let cmdsize = Int(raw.load(fromByteOffset: cursor + 4, as: UInt32.self))
                guard cmdsize >= 8, cursor + cmdsize <= commandsEnd else { break }

                if cmd == 0x19 {   // LC_SEGMENT_64
                    let segName = String(bytes: raw[cursor + 8 ..< cursor + 24], encoding: .utf8)?
                        .trimmingCharacters(in: .controlCharacters) ?? ""
                    let nsects = Int(raw.load(fromByteOffset: cursor + 64, as: UInt32.self))
                    var section = cursor + 72
                    for _ in 0..<nsects {
                        guard section + 80 <= cursor + cmdsize else { break }
                        let sectName = String(bytes: raw[section ..< section + 16], encoding: .utf8)?
                            .trimmingCharacters(in: .controlCharacters) ?? ""
                        let sectSeg = String(bytes: raw[section + 16 ..< section + 32], encoding: .utf8)?
                            .trimmingCharacters(in: .controlCharacters) ?? ""
                        let size = Int(raw.load(fromByteOffset: section + 40, as: UInt64.self))
                        let fileOffset = Int(raw.load(fromByteOffset: section + 48, as: UInt32.self))

                        if sectName == sectionName, sectSeg == segmentName {
                            guard fileOffset + size <= data.count else { return nil }
                            return SectionLocation(offset: fileOffset, size: size)
                        }
                        section += 80
                    }
                    _ = segName
                }
                cursor += cmdsize
            }
            return nil
        }
    }

    /// 把 JSON 写进 section，剩余补 0
    public static func writeConfiguration(_ config: HookConfig, into data: inout Data) throws {
        guard let location = findHookSection(in: data) else {
            throw ToolError("模板缺少 __DATA,__fuckeng_hk section。请先编译 FuckEngine 模板（见 docs/02-porting.md）。")
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var payload = try encoder.encode(config)

        guard payload.count <= location.size else {
            throw ToolError("Hook 配置 \(payload.count) 字节，超过 section 容量 \(location.size) 字节")
        }
        while payload.count < location.size { payload.append(0) }
        data.replaceSubrange(location.offset ..< location.offset + location.size, with: payload)
    }
}

// MARK: - 构建

public enum HookConfigBuilder {

    public static let outputDirectory = "/var/mobile/Documents/DynamicLibraries"
    public static let templateName = "FuckEngine"

    public static func build(hooks: [HookSpec], name: String = "HookPayload") throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)

        let template = try templateURL()
        var data = try Data(contentsOf: template)
        try MachOEditor.writeConfiguration(HookConfig(hooks: hooks), into: &data)

        let output = URL(fileURLWithPath: outputDirectory)
            .appendingPathComponent("\(name).dylib")
        try data.write(to: output)

        try sign(output)
        return output
    }

    public static func templateURL() throws -> URL {
        let fm = FileManager.default
        let bundle = Bundle.main.bundlePath as NSString
        var candidates = [
            bundle.appendingPathComponent("\(templateName).dylib"),
            "\(outputDirectory)/\(templateName).dylib",
        ]
        if let root = HostAccessManager.shared.jailbreakRoot {
            candidates.append("\((root as NSString).appendingPathComponent("usr/lib/\(templateName).dylib"))")
        }
        for path in candidates where fm.fileExists(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        throw ToolError("未找到 \(templateName).dylib 模板")
    }

    static func findLdid() -> String? {
        let fm = FileManager.default
        let bundle = Bundle.main.bundlePath as NSString
        var candidates = [bundle.appendingPathComponent("ldid")]
        if let root = HostAccessManager.shared.jailbreakRoot {
            candidates.append("\((root as NSString).appendingPathComponent("usr/bin/ldid"))")
        }
        candidates.append("/var/jb/usr/bin/ldid")
        candidates.append("/usr/bin/ldid")
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    static func sign(_ url: URL) throws {
        guard let ldid = findLdid() else { return }   // 没 ldid 就交给调用方用 TrollStore 签
        let process = Process()
        process.executableURL = URL(fileURLWithPath: ldid)
        process.arguments = ["-S", url.path]
        try process.run()
        process.waitUntilExit()
    }

    public static func deepLink(bundleID: String) -> String {
        "kytut-inject://inject?bundleId=\(bundleID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? bundleID)"
    }
}

// MARK: - 预检路由

public enum HookChatRouter {

    public static let pendingBundleKey = "hook.pending.bundleID"
    public static let pendingPromptKey = "hook.pending.prompt"
    public static let pendingSinceKey = "hook.pending.since"

    /// 交给模型的第一步提示词（与魔改版一致）
    public static func preflightPrompt(bundlePath: String, isEncrypted: Bool) -> String {
        """
        帮我为下面这个 App 生成并注入 Hook。
        Bundle 路径：\(bundlePath)
        \(isEncrypted ? "带 FairPlay 加密（磁盘为密文）" : "已解密（可直接静态分析）")

        请按这个顺序来做：
        1. 先用已有工具分析目标 App（r2 / binutils / strings），找出关键类与方法
        2. 把你想 Hook 的类名、方法名、Hook 类型和期望效果列出来，等我确认
        3. 我确认后，调用 hook_compile 生成 dylib
        4. 生成成功后调用 dylib_inject 注入，注入模式默认无痕

        注意：不要凭空猜测类名与方法名，必须以分析结果为依据。
        """
    }

    public static func markPending(bundleID: String, prompt: String) {
        let defaults = UserDefaults.standard
        defaults.set(bundleID, forKey: pendingBundleKey)
        defaults.set(prompt, forKey: pendingPromptKey)
        defaults.set(Date(), forKey: pendingSinceKey)
    }

    public static func clearPending() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: pendingBundleKey)
        defaults.removeObject(forKey: pendingPromptKey)
        defaults.removeObject(forKey: pendingSinceKey)
    }

    public static var pendingBundleID: String? {
        UserDefaults.standard.string(forKey: pendingBundleKey)
    }
}
