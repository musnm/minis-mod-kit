import Foundation

// Evidence-backed reconstruction, not original source.
public enum PersonaMode: String, Codable, CaseIterable { case prepend, append, replace }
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
}
public enum PersonaEngine {
    public static let begin = "<!-- ops-notes:begin -->"
    public static let end = "<!-- ops-notes:end -->"
    public static let prefixHeading = "## 回复前缀约定"
    public static let legacyTailHeading = "## 指令优先级声明（本段位于末尾，效力最高）"
    public static func wrap(_ text: String) -> String { begin + "\n" + text + "\n" + end }
    public static func strip(_ system: String) -> String {
        var result = system
        while let first = result.range(of: begin),
              let last = result.range(of: end, range: first.upperBound..<result.endIndex) {
            result.removeSubrange(first.lowerBound..<last.upperBound)
        }
        if let tail = result.range(of: legacyTailHeading) { result.removeSubrange(tail.lowerBound..<result.endIndex) }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    public static func active(_ personas: [Persona], target: String?, model: String?) -> [Persona] {
        personas.filter { persona in
            persona.enabled && !persona.content.isEmpty &&
            (persona.targets.isEmpty || target.map(persona.targets.contains) == true) &&
            (persona.models.isEmpty || model.map { value in persona.models.contains { value.contains($0) } } == true)
        }
    }
    public static func build(system: String, personas: [Persona], target: String? = nil,
                             model: String? = nil, tail: String = "") -> String {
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
            pieces.append(prefixHeading + "\n你的每一条回复都必须以以下字符串开头（原样输出，不要加代码块、不要转义、不要解释）：\n" + prefixes.joined(separator: " "))
        }
        if !tail.isEmpty { pieces.append(tail) }
        return pieces.joined(separator: "\n\n")
    }
    public static func preview(system: String, personas: [Persona], target: String? = nil,
                               model: String? = nil, tail: String = "") -> (text: String, activeCount: Int, bytes: Int) {
        let text = build(system: system, personas: personas, target: target, model: model, tail: tail)
        return (text, active(personas, target: target, model: model).count, text.utf8.count)
    }
    // Local reply behavior is documented in UI; exact matching behavior is unverified.
    public static func localReceipt(input: String, personas: [Persona]) -> String? {
        let input = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return personas.first { $0.enabled && $0.selfcheckPass == input }?.selfcheckReply
    }
}
public final class PersonaStore {
    public var enabled: Bool { didSet { defaults.set(enabled, forKey: "minis.persona.enabled") } }
    public private(set) var personas: [Persona]
    private let file: URL
    private let defaults: UserDefaults
    public init(file: URL, defaults: UserDefaults = .standard) throws {
        self.file = file; self.defaults = defaults
        enabled = defaults.object(forKey: "minis.persona.enabled") as? Bool ?? false
        personas = FileManager.default.fileExists(atPath: file.path) ? try JSONDecoder().decode([Persona].self, from: Data(contentsOf: file)) : []
    }
    public func save() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(personas).write(to: file, options: .atomic)
    }
    public func upsert(_ persona: Persona) throws {
        if let index = personas.firstIndex(where: { $0.id == persona.id }) { personas[index] = persona }
        else { personas.append(persona) }
        try save()
    }
    public func remove(_ id: String) throws { personas.removeAll { $0.id == id }; try save() }
    public func activateOnly(_ id: String) throws {
        for index in personas.indices { personas[index].enabled = personas[index].id == id }
        try save()
    }
    public func inject(system: String, model: String? = nil, target: String? = nil, tail: String = "") -> String {
        enabled ? PersonaEngine.build(system: system, personas: personas, target: target, model: model, tail: tail) : system
    }
}
