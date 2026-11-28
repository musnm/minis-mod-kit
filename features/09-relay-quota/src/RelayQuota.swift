//
//  RelayQuota.swift
//  features/09-relay-quota
//
//  中转站账号与额度。魔改版这部分是**联网服务**，二进制里只有客户端侧：
//    - 每个中转站有自己的地址（UI 原文）
//    - 中转站的余额与用量已移至 …（UI 原文）
//    - 自定义 User-Agent（文案举例 claude-cli/1.0）
//    - 证书固定（AIProxyCertificatePinning）
//  服务端协议不可见，所以这里实现"能自建后端对接"的完整客户端壳：
//  账号存储、UA 覆盖、证书固定钩子、余额查询（标准 REST 约定，可改）。
//
//  GPL-3.0
//

import Foundation
import CryptoKit

// MARK: - 模型

public struct RelayAccount: Codable, Identifiable, Sendable {
    public var id = UUID()
    public var name: String
    /// 中转站网关地址，如 https://relay.example.com
    public var baseURL: String
    /// 访问令牌（Keychain 存，这里只留引用名）
    public var tokenKey: String
    /// 覆盖发给该端点的 User-Agent
    public var userAgent: String?
    /// 该中转站是否只接受特定客户端
    public var requiresPinnedCert: Bool
    public var pinnedCertSHA256: String?
    public var createdAt = Date()

    public init(name: String, baseURL: String, tokenKey: String = UUID().uuidString,
                userAgent: String? = nil, requiresPinnedCert: Bool = false,
                pinnedCertSHA256: String? = nil) {
        self.name = name
        self.baseURL = baseURL
        self.tokenKey = tokenKey
        self.userAgent = userAgent
        self.requiresPinnedCert = requiresPinnedCert
        self.pinnedCertSHA256 = pinnedCertSHA256
    }
}

public struct RelayQuota: Codable, Sendable {
    public var accountID: UUID
    public var balance: Double
    public var currency: String
    public var used: Double
    public var limit: Double?
    public var updatedAt: Date

    public var remaining: Double? {
        guard let limit else { return nil }
        return max(0, limit - used)
    }

    public var usageRatio: Double? {
        guard let limit, limit > 0 else { return nil }
        return min(1, used / limit)
    }
}

// MARK: - 错误

public enum RelayError: LocalizedError {
    case notConfigured
    case invalidURL(String)
    case notLikeGateway(String)
    case unauthorized
    case pinningFailed
    case server(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured:        return "尚未配置中转站地址。"
        case .invalidURL(let s):    return "不是有效的中转站入口：\(s)"
        case .notLikeGateway(let s):return "该地址不像中转站网关：\(s)"
        case .unauthorized:         return "登录成功但未返回 token，或 token 已失效。"
        case .pinningFailed:        return "证书指纹不匹配，已拒绝连接。"
        case .server(let msg):      return "中转站返回：\(msg)"
        }
    }
}

// MARK: - 存储

public final class RelayStore: ObservableObject {

    public static let shared = RelayStore()

    private let defaultsKey = "reverse.relay.accounts"
    @Published public private(set) var accounts: [RelayAccount] = []

    private init() {
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode([RelayAccount].self, from: data) {
            accounts = decoded
        }
    }

    public func upsert(_ account: RelayAccount) {
        if let index = accounts.firstIndex(where: { $0.id == account.id }) {
            accounts[index] = account
        } else {
            accounts.append(account)
        }
        persist()
    }

    public func remove(id: UUID) {
        accounts.removeAll { $0.id == id }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(accounts) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }
}

// MARK: - 令牌（Keychain）

public enum RelayTokenStore {

    public static func save(_ token: String, for key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = Data(token.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(attributes as CFDictionary, nil)
    }

    public static func load(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func delete(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - 客户端

public final class RelayClient: NSObject, URLSessionDelegate {

    private var pinnedHashes: Set<String> = []
    private lazy var session: URLSession = {
        URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
    }()

    public override init() { super.init() }

    // MARK: 地址校验

    public static func validate(_ raw: String) throws -> URL {
        guard let url = URL(string: raw), let scheme = url.scheme,
              ["http", "https"].contains(scheme), url.host != nil else {
            throw RelayError.invalidURL(raw)
        }
        // 魔改版会拒绝明显不是网关的地址（例如直接把模型端点填进来）
        let suspicious = ["/v1/messages", "/v1/chat/completions", "/api/anthropic", "/api/openai"]
        if suspicious.contains(where: { url.path.contains($0) }) {
            throw RelayError.notLikeGateway(raw)
        }
        return url
    }

    // MARK: 请求

    private func makeRequest(path: String, account: RelayAccount,
                             method: String = "GET", body: Data? = nil) throws -> URLRequest {
        let base = try Self.validate(account.baseURL)
        guard let url = URL(string: path, relativeTo: base) else {
            throw RelayError.invalidURL(account.baseURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let ua = account.userAgent, !ua.isEmpty {
            request.setValue(ua, forHTTPHeaderField: "User-Agent")
        } else {
            request.setValue("claude-cli/1.0", forHTTPHeaderField: "User-Agent")
        }
        if let token = RelayTokenStore.load(account.tokenKey) {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let pinned = account.pinnedCertSHA256 {
            pinnedHashes.insert(pinned)
        }
        return request
    }

    /// 余额查询。约定：GET {base}/me/quota → {balance, currency, used, limit}
    /// 自建后端按这个约定实现即可；不符合时按 RelayError.server 报回。
    public func fetchQuota(_ account: RelayAccount) async throws -> RelayQuota {
        let request = try makeRequest(path: "me/quota", account: account)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw RelayError.server("无响应")
        }
        guard http.statusCode == 200 else {
            if http.statusCode == 401 { throw RelayError.unauthorized }
            throw RelayError.server("HTTP \(http.statusCode)")
        }
        struct Payload: Decodable {
            let balance: Double
            let currency: String
            let used: Double
            let limit: Double?
        }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data) else {
            throw RelayError.server("返回格式不符合 {balance,currency,used,limit}")
        }
        return RelayQuota(accountID: account.id, balance: payload.balance,
                          currency: payload.currency, used: payload.used,
                          limit: payload.limit, updatedAt: Date())
    }

    /// 登录换 token。约定：POST {base}/auth/login {email,password} → {token}
    public func login(account: RelayAccount, email: String, password: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["email": email, "password": password])
        let request = try makeRequest(path: "auth/login", account: account,
                                      method: "POST", body: body)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw RelayError.unauthorized
        }
        struct Payload: Decodable { let token: String }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data),
              !payload.token.isEmpty else {
            throw RelayError.unauthorized
        }
        RelayTokenStore.save(payload.token, for: account.tokenKey)
    }

    // MARK: 证书固定

    public func urlSession(_ session: URLSession,
                           didReceive challenge: URLAuthenticationChallenge,
                           completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust,
              !pinnedHashes.isEmpty else {
            completionHandler(.performDefaultHandling, nil)
            return
        }

        guard let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              let leaf = chain.first else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        let der = SecCertificateCopyData(leaf) as Data
        let hash = SHA256.hash(data: der).map { String(format: "%02x", $0) }.joined()

        if pinnedHashes.contains(hash) {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.cancelAuthenticationChallenge, nil)
        }
    }
}
