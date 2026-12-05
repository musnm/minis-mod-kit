import Foundation
import Security
import Combine

// Independent reconstruction from static evidence; not original source.
public enum GitHubError: Error { case noToken, invalidPath, invalidResponse, http(Int, String), keychain(OSStatus) }
public struct GitHubAccount: Codable {
    public let login: String
    public let name: String?
    public let publicRepos: Int
    public let privateRepos: Int?
    public let scopes: String?
}
public struct GitHubResponse {
    public let data: Data
    public let response: HTTPURLResponse
    public var text: String { String(decoding: data, as: UTF8.self) }
}
public struct GitHubTokenVault {
    public let service: String
    public let account: String
    public init(service: String, account: String = "personal-access-token") { self.service = service; self.account = account }
    private var query: [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account] }
    public func load() throws -> String? {
        var q = query; q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw GitHubError.keychain(status) }
        guard let data = item as? Data else { throw GitHubError.invalidResponse }
        return String(data: data, encoding: .utf8)
    }
    public func save(_ token: String?) throws {
        guard let token, !token.isEmpty else {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw GitHubError.keychain(status) }
            return
        }
        let values: [String: Any] = [kSecValueData as String: Data(token.utf8)]
        let status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            var q = query; q[kSecValueData as String] = Data(token.utf8)
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let added = SecItemAdd(q as CFDictionary, nil)
            guard added == errSecSuccess else { throw GitHubError.keychain(added) }
        } else if status != errSecSuccess { throw GitHubError.keychain(status) }
    }
}
@MainActor public final class GitHubService: ObservableObject {
    @Published public private(set) var account: GitHubAccount?
    @Published public private(set) var connected = false
    @Published public private(set) var lastError: String?
    private let vault: GitHubTokenVault
    private let defaults: UserDefaults
    private let session: URLSession
    private let cacheKey: String
    public init(keychainService: String, defaults: UserDefaults = .standard, session: URLSession = .shared) {
        vault = GitHubTokenVault(service: keychainService); self.defaults = defaults; self.session = session
        cacheKey = keychainService + ".accountCache"
        if let data = defaults.data(forKey: cacheKey) { account = try? JSONDecoder().decode(GitHubAccount.self, from: data) }
        // Cache is presentation only; verify before marking connected.
    }
    public func setToken(_ input: String) throws {
        try vault.save(input.trimmingCharacters(in: .whitespacesAndNewlines))
        connected = false; account = nil; lastError = nil; defaults.removeObject(forKey: cacheKey)
    }
    public func disconnect() throws { try setToken("") }
    @discardableResult public func verifyAndLoad() async throws -> GitHubAccount {
        struct User: Decodable { let login: String; let name: String?; let public_repos: Int; let total_private_repos: Int? }
        do {
            let r = try await request(method: "GET", path: "/user")
            let user = try JSONDecoder().decode(User.self, from: r.data)
            let value = GitHubAccount(login: user.login, name: user.name, publicRepos: user.public_repos, privateRepos: user.total_private_repos, scopes: r.response.value(forHTTPHeaderField: "X-OAuth-Scopes"))
            account = value; connected = true; lastError = nil
            defaults.set(try JSONEncoder().encode(value), forKey: cacheKey)
            return value
        } catch { connected = false; lastError = String(describing: error); throw error }
    }
    public func request(method: String = "GET", path: String, body: [String: Any]? = nil, accept: String = "application/vnd.github+json") async throws -> GitHubResponse {
        guard let token = try vault.load(), !token.isEmpty else { throw GitHubError.noToken }
        // Reconstruction restricts authenticated requests to api.github.com. Original accepts http-prefixed URLs.
        guard let url = URL(string: path.hasPrefix("/") ? "https://api.github.com" + path : path), url.scheme == "https", url.host == "api.github.com", url.user == nil, url.password == nil, url.port == nil || url.port == 443 else { throw GitHubError.invalidPath }
        var r = URLRequest(url: url); r.httpMethod = method; r.timeoutInterval = 60
        r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        r.setValue(accept, forHTTPHeaderField: "Accept")
        r.setValue("GitHubConnectionKit", forHTTPHeaderField: "User-Agent")
        if let body { r.httpBody = try JSONSerialization.data(withJSONObject: body); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (data, response) = try await session.data(for: r)
        guard let http = response as? HTTPURLResponse else { throw GitHubError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 { connected = false }
            throw GitHubError.http(http.statusCode, String(decoding: data.prefix(4096), as: UTF8.self))
        }
        return GitHubResponse(data: data, response: http)
    }
    public func json(method: String = "GET", path: String, body: [String: Any]? = nil) async throws -> Any {
        let r = try await request(method: method, path: path, body: body)
        if r.data.isEmpty { return NSNull() }
        return try JSONSerialization.jsonObject(with: r.data, options: [.fragmentsAllowed])
    }
}
