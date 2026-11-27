//
//  MITMProxyCore.swift
//  Reverse/Proxy
//
//  HTTP/HTTPS 中间人代理的核心（抓包 + 改写规则）。
//  对应魔改版：Endpoint+AIProxy / AIProxyCertificatePinning / CaptureView 的抓包部分。
//  证据（UI 文案）："HTTP/HTTPS 中间人代理" / "HTTPS 抓包" / "启动代理" /
//                  "可查看流量并改写请求/响应" / "规则对经过代理的流量即时生效" /
//                  "查看 CA 证书" / "清空抓包记录"
//
//  说明：TLS 终止需要一张能签叶证书的 CA。证书铸造交给 CertificateAuthority 协议，
//       默认实现只做「加载预置 CA」，真正的 X.509 签发请接 swift-certificates 或在
//       构建期预生成叶证书。没有 CA 时代理退化为 CONNECT 隧道 + 明文 HTTP 抓包。
//
//  GPL-3.0
//

import Foundation

// MARK: - 抓包模型

public struct CapturedExchange: Identifiable, Sendable {
    public let id = UUID()
    public let timestamp = Date()
    public let host: String
    public let method: String
    public let path: String
    public let requestHeaders: [String: String]
    public let requestBody: Data?
    public var statusCode: Int?
    public var responseHeaders: [String: String] = [:]
    public var responseBody: Data?

    public var summary: String {
        "\(method) \(host)\(path) → \(statusCode.map(String.init) ?? "…")"
    }
}

// MARK: - 改写规则

public struct ProxyRule: Codable, Identifiable, Sendable {
    public enum Action: String, Codable, Sendable {
        case block          // 直接 403
        case mock           // 返回固定 body
        case setHeader      // 加/改请求头
        case rewriteBody    // 正则替换响应体
    }

    public var id = UUID()
    public var pattern: String          // 匹配 host+path 的正则
    public var action: Action
    public var key: String?             // setHeader 用
    public var value: String?           // setHeader / mock 用
    public var search: String?          // rewriteBody 用
    public var replacement: String?

    public func matches(host: String, path: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return false }
        let target = host + path
        return regex.firstMatch(in: target, range: NSRange(target.startIndex..., in: target)) != nil
    }
}

// MARK: - 流量存储

public actor CaptureStore {
    public static let shared = CaptureStore()
    private var items: [CapturedExchange] = []
    private let limit = 500

    public func append(_ exchange: CapturedExchange) {
        items.append(exchange)
        if items.count > limit { items.removeFirst(items.count - limit) }
    }

    public func update(id: UUID, mutate: (inout CapturedExchange) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        mutate(&items[index])
    }

    public func snapshot() -> [CapturedExchange] { items }
    public func clear() { items.removeAll() }
}

// MARK: - CA

public protocol CertificateAuthority: Sendable {
    /// 返回可用于该 host 的 leaf 证书链（DER）
    func certificateChain(for host: String) throws -> [Data]
    /// 供用户安装的根证书（DER）
    func rootCertificate() throws -> Data
}

public struct BundledCertificateAuthority: CertificateAuthority {
    private let rootPEM: Data?
    private let leafProvider: (@Sendable (String) throws -> [Data])?

    public init(rootPEM: Data?, leafProvider: (@Sendable (String) throws -> [Data])? = nil) {
        self.rootPEM = rootPEM
        self.leafProvider = leafProvider
    }

    public func rootCertificate() throws -> Data {
        guard let rootPEM else { throw ProxyError.caMissing }
        return rootPEM
    }

    public func certificateChain(for host: String) throws -> [Data] {
        guard let leafProvider else { throw ProxyError.caMissing }
        return try leafProvider(host)
    }
}

// MARK: - 错误

public enum ProxyError: LocalizedError {
    case caMissing
    case notConnected
    case badRequest

    public var errorDescription: String? {
        switch self {
        case .caMissing:  return "尚未配置 CA 证书。请先在 设置 → 代理 中生成或导入 CA。"
        case .notConnected: return "代理未启动。"
        case .badRequest: return "无法解析请求。"
        }
    }
}

// MARK: - 代理配置

public struct ProxyConfiguration: Sendable {
    public var port: UInt16 = 8888
    public var allowsTLSInterception = true
    public var rules: [ProxyRule] = []
    public var rewriteEnabled = true

    public init() {}

    public func rule(for host: String, path: String) -> ProxyRule? {
        rules.first { $0.matches(host: host, path: path) }
    }
}

// MARK: - HTTP 解析（最小可用）

public enum HTTPMessageParser {

    public struct Request {
        public let method: String
        public let path: String
        public let headers: [String: String]
        public let body: Data?
        public let isConnect: Bool
        public let host: String
    }

    public static func parseRequest(_ data: Data) throws -> Request {
        guard let headerEnd = data.range(of: Data("\r\n\r\n".utf8)) else {
            throw ProxyError.badRequest
        }
        let headerText = String(data: data[..<headerEnd.lowerBound], encoding: .utf8) ?? ""
        var lines = headerText.components(separatedBy: "\r\n")
        guard !lines.isEmpty else { throw ProxyError.badRequest }

        let requestLine = lines.removeFirst().split(separator: " ")
        guard requestLine.count >= 2 else { throw ProxyError.badRequest }
        let method = String(requestLine[0])
        var path = String(requestLine[1])

        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon]).lowercased()
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }

        var host = headers["host"] ?? ""
        if let url = URL(string: path), let urlHost = url.host {
            host = urlHost
            path = url.path.isEmpty ? "/" : url.path
        }
        let body = data.count > headerEnd.upperBound ? data[headerEnd.upperBound...] : nil

        return Request(method: method, path: path, headers: headers,
                       body: body.map { Data($0) }, isConnect: method == "CONNECT", host: host)
    }
}
