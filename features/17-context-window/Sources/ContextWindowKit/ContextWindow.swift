import Foundation

// Static evidence reconstruction, not original source.
public enum ContextLimitMode: String, CaseIterable { case inherit, custom, unlimited }
public struct ResolvedContextWindow {
    public let window: Int
    public let isUserCap: Bool
    public let autoCompactEnabled: Bool
}
public final class ContextWindowSettings {
    private let defaults: UserDefaults
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    public var globalMode: ContextLimitMode {
        get { ContextLimitMode(rawValue: defaults.string(forKey: "context.globalMode") ?? "inherit") ?? .inherit }
        set { defaults.set(newValue.rawValue, forKey: "context.globalMode") }
    }
    public var globalTokens: Int {
        get { let n = defaults.integer(forKey: "context.globalTokens"); return n > 0 ? n : 128000 }
        set { defaults.set(max(1, newValue), forKey: "context.globalTokens") }
    }
    private var overrides: [String: Int] {
        get { (defaults.dictionary(forKey: "context.sessionOverrides") ?? [:]).compactMapValues { ($0 as? NSNumber)?.intValue } }
        set { defaults.set(newValue, forKey: "context.sessionOverrides") }
    }
    public func mode(for session: String) -> ContextLimitMode {
        guard let n = overrides[session] else { return .inherit }; return n == 0 ? .unlimited : .custom
    }
    public func tokens(for session: String) -> Int? { overrides[session].flatMap { $0 > 0 ? $0 : nil } }
    public func set(_ mode: ContextLimitMode, tokens: Int? = nil, for session: String) {
        var next = overrides
        switch mode {
        case .inherit: next.removeValue(forKey: session)
        case .unlimited: next[session] = 0
        case .custom: next[session] = max(1, tokens ?? 1)
        }
        overrides = next
    }
    public func resolve(modelWindow: Int, session: String? = nil, groupWindow: Int? = nil) -> ResolvedContextWindow {
        func capped(_ limit: Int) -> ResolvedContextWindow {
            let cap = max(1, limit)
            return ResolvedContextWindow(window: modelWindow > 0 ? min(cap, modelWindow) : cap,
                                         isUserCap: modelWindow <= 0 || cap < modelWindow, autoCompactEnabled: true)
        }
        if let session, let value = overrides[session], value >= 0 {
            if value == 0 { return ResolvedContextWindow(window: modelWindow, isUserCap: false, autoCompactEnabled: false) }
            return capped(value)
        }
        switch globalMode {
        case .unlimited: return ResolvedContextWindow(window: modelWindow, isUserCap: false, autoCompactEnabled: false)
        case .custom: return capped(globalTokens)
        case .inherit:
            if let groupWindow, groupWindow > 0 { return capped(groupWindow) }
            return ResolvedContextWindow(window: modelWindow, isUserCap: false, autoCompactEnabled: true)
        }
    }
}
public struct ContextPolicy {
    public enum CheckResult { case ok, needsCompact, exhausted }
    public let offloadThreshold: Int
    public let offloadTarget: Int
    public let compactThreshold: Int
    public let exhaustedOnly: Bool
    public let manualCompactAllowed: Bool
    public init(contextWindow w: Int, isUserCap: Bool) {
        // Input bound is a reconstruction guard against Double->Int traps.
        let w = max(0, min(w, 1_000_000_000_000))
        if isUserCap {
            offloadThreshold = Int(Double(w) * 0.7); offloadTarget = Int(Double(w) * 0.55)
            compactThreshold = Int(Double(w) * 0.85); exhaustedOnly = false; manualCompactAllowed = true
        } else if w < 32000 {
            offloadThreshold = 0; offloadTarget = 0; compactThreshold = 0
            exhaustedOnly = true; manualCompactAllowed = false
        } else if w < 64000 {
            offloadThreshold = w - 10000; offloadTarget = w - 15000; compactThreshold = 0
            exhaustedOnly = true; manualCompactAllowed = true
        } else if w < 128000 {
            offloadThreshold = w - 20000; offloadTarget = w - 30000; compactThreshold = w - 10000
            exhaustedOnly = false; manualCompactAllowed = true
        } else {
            offloadThreshold = w - 40000; offloadTarget = w - 60000; compactThreshold = w - 20000
            exhaustedOnly = false; manualCompactAllowed = true
        }
    }
    public func check(estimatedTokens n: Int, contextWindow w: Int) -> CheckResult {
        // ARM64: x0=n, x1=w, x2=offloadThreshold, x3=offloadTarget,
        // x4=compactThreshold, x5 packs exhaustedOnly and manualCompactAllowed.
        if compactThreshold > 0 && n >= compactThreshold { return .needsCompact }
        if w > 0 && n >= w { return manualCompactAllowed ? .needsCompact : .exhausted }
        if exhaustedOnly {
            let threshold = offloadThreshold > 0 ? offloadThreshold : Int(Double(max(0, min(w, 1_000_000_000_000))) * 0.9)
            if n >= threshold { return .exhausted }
        }
        return .ok
    }
}
