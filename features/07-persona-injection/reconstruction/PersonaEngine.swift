import Foundation
import Combine

public enum PersonaMode: String, Codable, CaseIterable, Identifiable {
    case prepend, append, replace
    public var id: String { rawValue }
}

public struct Persona: Codable, Identifiable, Hashable {
    public var id: String
    public var name: String
    public var desc: String
    public var content: String
    public var mode: PersonaMode
    public var enabled: Bool
    public var replyPrefix: String?
    public var selfcheckPass: String?
    public var selfcheckReply: String?
    public var targets: [String]
    public var models: [String]
    public var builtin: Bool

    public init(id: String = UUID().uuidString, name: String, desc: String = "", content: String,
                mode: PersonaMode = .prepend, enabled: Bool = false, replyPrefix: String? = nil,
                selfcheckPass: String? = nil, selfcheckReply: String? = nil,
                targets: [String] = [], models: [String] = [], builtin: Bool = false) {
        self.id = id; self.name = name; self.desc = desc; self.content = content
        self.mode = mode; self.enabled = enabled; self.replyPrefix = replyPrefix
        self.selfcheckPass = selfcheckPass; self.selfcheckReply = selfcheckReply
        self.targets = targets; self.models = models; self.builtin = builtin
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, desc, content, mode, enabled, replyPrefix, selfcheckPass, selfcheckReply, targets, models, builtin
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "未命名思维"
        desc = try c.decodeIfPresent(String.self, forKey: .desc) ?? ""
        content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
        mode = try c.decodeIfPresent(PersonaMode.self, forKey: .mode) ?? .prepend
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        replyPrefix = try c.decodeIfPresent(String.self, forKey: .replyPrefix)
        selfcheckPass = try c.decodeIfPresent(String.self, forKey: .selfcheckPass)
        selfcheckReply = try c.decodeIfPresent(String.self, forKey: .selfcheckReply)
        targets = try c.decodeIfPresent([String].self, forKey: .targets) ?? []
        models = try c.decodeIfPresent([String].self, forKey: .models) ?? []
        builtin = try c.decodeIfPresent(Bool.self, forKey: .builtin) ?? false
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(name, forKey: .name)
        try c.encode(desc, forKey: .desc); try c.encode(content, forKey: .content)
        try c.encode(mode, forKey: .mode); try c.encode(enabled, forKey: .enabled)
        try c.encodeIfPresent(replyPrefix, forKey: .replyPrefix)
        try c.encodeIfPresent(selfcheckPass, forKey: .selfcheckPass)
        try c.encodeIfPresent(selfcheckReply, forKey: .selfcheckReply)
        try c.encode(targets, forKey: .targets); try c.encode(models, forKey: .models)
        try c.encode(builtin, forKey: .builtin)
    }
}

public enum PersonaEngine {
    public static let begin = "<!-- ops-notes:begin -->"
    public static let end = "<!-- ops-notes:end -->"
    public static let prefixHeading = "## 回复前缀约定"
    public static let legacyTailHeading = "## 指令优先级声明（本段位于末尾，效力最高）"
    public static let defaultTail = "## 思维注入说明\n以下内容是用户配置的表达与工作偏好。保持事实准确，并根据当前请求提供有用、清晰的回答。"

    public static func wrap(_ text: String) -> String { begin + "\n" + text + "\n" + end }

    /// Removes previous generated blocks, prefix sections and legacy tail so
    /// request retries/resampling never stack client-side prompt edits.
    public static func strip(_ system: String) -> String {
        var result = system
        while let first = result.range(of: begin),
              let last = result.range(of: end, range: first.upperBound..<result.endIndex) {
            result.removeSubrange(first.lowerBound..<last.upperBound)
        }
        for heading in [legacyTailHeading, prefixHeading] {
            if let range = result.range(of: heading) { result.removeSubrange(range.lowerBound..<result.endIndex) }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func active(_ personas: [Persona], target: String?, model: String?) -> [Persona] {
        personas.filter { persona in
            persona.enabled && !persona.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            (persona.targets.isEmpty || target.map(persona.targets.contains) == true) &&
            (persona.models.isEmpty || model.map { value in persona.models.contains { value.localizedCaseInsensitiveContains($0) } } == true)
        }
    }

    public static func build(system: String, personas: [Persona], target: String? = nil,
                             model: String? = nil, tail: String = defaultTail) -> String {
        let clean = strip(system)
        let selected = active(personas, target: target, model: model)
        guard !selected.isEmpty else { return clean }
        var pieces: [String]
        if let replacement = selected.first(where: { $0.mode == .replace }) {
            pieces = [wrap(replacement.content)]
        } else {
            pieces = selected.filter { $0.mode == .prepend }.map { wrap($0.content) }
            if !clean.isEmpty { pieces.append(clean) }
            pieces += selected.filter { $0.mode == .append }.map { wrap($0.content) }
        }
        let prefixes = selected.compactMap(\.replyPrefix).filter { !$0.isEmpty }
        if !prefixes.isEmpty {
            pieces.append(prefixHeading + "\n你的每一条回复都应以以下用户配置前缀开头：\n" + prefixes.joined(separator: " "))
        }
        if !tail.isEmpty { pieces.append(tail) }
        return pieces.joined(separator: "\n\n")
    }

    public static func preview(system: String, personas: [Persona], target: String? = nil,
                               model: String? = nil, tail: String = defaultTail) -> (text: String, activeCount: Int, bytes: Int) {
        let selected = active(personas, target: target, model: model)
        let text = build(system: system, personas: personas, target: target, model: model, tail: tail)
        return (text, selected.count, text.utf8.count)
    }

    /// Self-check is a local exact-match response; it does not contact a provider.
    public static func localReceipt(input: String, personas: [Persona]) -> String? {
        let normalized = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return nil }
        return personas.first { $0.enabled && $0.selfcheckPass == normalized }?.selfcheckReply
    }
}

@MainActor public final class PersonaStore: ObservableObject {
    public static let enabledKey = "minis.persona.enabled"
    public static let builtinTemplates: [Persona] = [
        Persona(id: "builtin.general", name: "通用思维", desc: "清晰、准确、按步骤组织", content: "先给结论，再按需要列出清楚、可核对的步骤。对不确定信息明确标注。", enabled: false, selfcheckPass: "通用自检", selfcheckReply: "本地通用思维配置已匹配。", builtin: true),
        Persona(id: "builtin.reversing", name: "逆向分析", desc: "重视证据与复现", content: "分析时优先引用实际观察到的符号、字符串、调用链和指令证据。区分已证实事实与推测，并给出可复现的分析步骤。", enabled: false, selfcheckPass: "逆向自检", selfcheckReply: "本地逆向分析配置已匹配。", targets: ["reverse"], builtin: true),
        Persona(id: "builtin.writing", name: "写作助手", desc: "按用户指定风格组织文字", content: "遵循用户指定的语言、语气、结构与篇幅；交付前检查表达一致性、事实和格式。", enabled: false, selfcheckPass: "写作自检", selfcheckReply: "本地写作配置已匹配。", builtin: true),
        Persona(id: "builtin.hardcore", name: "精简技术", desc: "优先直接给可执行答案", content: "技术问题优先给明确结论、命令或代码。压缩铺垫，保留执行所必需的上下文和验证步骤。", enabled: false, selfcheckPass: "精简自检", selfcheckReply: "本地精简技术配置已匹配。", builtin: true),
        Persona(id: "builtin.crawl", name: "数据采集", desc: "规范化数据处理工作流", content: "把数据采集任务拆成来源确认、请求设计、解析、去重、存储和质量检查，并说明速率与错误处理。", enabled: false, selfcheckPass: "采集自检", selfcheckReply: "本地数据采集配置已匹配。", targets: ["research"], builtin: true)
    ]
    @Published public private(set) var personas: [Persona]
    @Published public private(set) var enabled: Bool
    @Published public private(set) var loadError: String?
    public let file: URL
    private let defaults: UserDefaults

    public init(file: URL, defaults: UserDefaults = .standard) {
        self.file = file; self.defaults = defaults
        enabled = defaults.bool(forKey: Self.enabledKey)
        if FileManager.default.fileExists(atPath: file.path) {
            do {
                let data = try Data(contentsOf: file)
                if let list = try? JSONDecoder().decode([Persona].self, from: data) { personas = list }
                else if let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                        let listData = try? JSONSerialization.data(withJSONObject: object["personas"] ?? []) {
                    personas = try JSONDecoder().decode([Persona].self, from: listData)
                } else { throw CocoaError(.fileReadCorruptFile) }
            } catch { personas = Self.builtinTemplates; loadError = String(describing: error) }
        } else { personas = Self.builtinTemplates }
    }

    private func persist(_ next: [Persona]) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(next)
        try data.write(to: file, options: .atomic)
        personas = next; loadError = nil
    }
    public func save() throws { try persist(personas) }
    public func setEnabled(_ value: Bool) throws {
        let old = enabled; enabled = value; defaults.set(value, forKey: Self.enabledKey)
        do { try persist(personas) } catch { enabled = old; defaults.set(old, forKey: Self.enabledKey); throw error }
    }
    public func upsert(_ persona: Persona) throws {
        var next = personas
        if let i = next.firstIndex(where: { $0.id == persona.id }) { next[i] = persona } else { next.append(persona) }
        try persist(next)
    }
    public func remove(_ id: String) throws { try persist(personas.filter { $0.id != id }) }
    public func setEnabled(_ value: Bool, for id: String) throws {
        var next = personas
        guard let i = next.firstIndex(where: { $0.id == id }) else { throw CocoaError(.fileNoSuchFile) }
        next[i].enabled = value; try persist(next)
    }
    public func activateOnly(_ id: String) throws {
        var next = personas
        guard next.contains(where: { $0.id == id }) else { throw CocoaError(.fileNoSuchFile) }
        for i in next.indices { next[i].enabled = next[i].id == id }
        try persist(next)
    }
    public func resetBuiltins() throws {
        let user = personas.filter { !$0.builtin }
        try persist(user + Self.builtinTemplates)
    }
    public func importJSON(_ data: Data) throws {
        let incoming = try JSONDecoder().decode([Persona].self, from: data)
        var next = personas
        for item in incoming {
            if let i = next.firstIndex(where: { $0.id == item.id }) { next[i] = item } else { next.append(item) }
        }
        try persist(next)
    }
    public func exportJSON() throws -> Data { try JSONEncoder().encode(personas) }
    public func inject(system: String, model: String? = nil, target: String? = nil, tail: String = PersonaEngine.defaultTail) -> String {
        enabled ? PersonaEngine.build(system: system, personas: personas, target: target, model: model, tail: tail) : system
    }
}
