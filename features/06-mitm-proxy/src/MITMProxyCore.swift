//
//  MITMProxyCore.swift
//  features/06-mitm-proxy
//
//  抓包模型 / 改写规则 / CA 协议 / HTTP 解析。网络收发见 MITMProxyServer.swift。
//
//  GPL-3.0
//

import Foundation
import Security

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

    public init(host: String, method: String, path: String,
                requestHeaders: [String: String], requestBody: Data?,
                statusCode: Int? = nil) {
        self.host = host
        self.method = method
        self.path = path
        self.requestHeaders = requestHeaders
        self.requestBody = requestBody
        self.statusCode = statusCode
    }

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
    public var pattern: String
    public var action: Action
    public var key: String?
    public var value: String?
    public var search: String?
    public var replacement: String?

    public init(pattern: String, action: Action, key: String? = nil,
                value: String? = nil, search: String? = nil, replacement: String? = nil) {
        self.pattern = pattern
        self.action = action
        self.key = key
        self.value = value
        self.search = search
        self.replacement = replacement
    }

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

/// 证书铸造。实现方负责用根 CA 为任意 host 签叶证书，并交出可用的 SecIdentity。
public protocol CertificateAuthority: Sendable {
    /// 为 host 签一张叶证书（DER）
    func certificateChain(for host: String) throws -> [Data]
    /// 供用户安装/信任的根证书（DER）
    func rootCertificate() throws -> Data
    /// 叶证书 + 私钥，供 NWProtocolTLS 使用。返回 nil 表示该 host 不做拦截。
    func identity(for host: String) throws -> SecIdentity?
}

/// 只带一张预置根证书、不铸造叶证书的实现 —— 此时代理退化为纯隧道。
public struct BundledCertificateAuthority: CertificateAuthority {
    private let rootDER: Data?

    public init(rootDER: Data?) { self.rootDER = rootDER }

    public func rootCertificate() throws -> Data {
        guard let rootDER else { throw ProxyError.caMissing }
        return rootDER
    }

    public func certificateChain(for host: String) throws -> [Data] {
        throw ProxyError.caMissing
    }

    public func identity(for host: String) throws -> SecIdentity? { nil }
}

// MARK: - 错误

public enum ProxyError: LocalizedError {
    case caMissing
    case notConnected
    case badRequest
    case portInUse(UInt16)

    public var errorDescription: String? {
        switch self {
        case .caMissing:        return "尚未配置 CA 证书。请先在 设置 → 代理 中生成或导入 CA。"
        case .notConnected:     return "代理未启动。"
        case .badRequest:       return "无法解析请求。"
        case .portInUse(let p): return "端口 \(p) 已被占用。"
        }
    }
}

// MARK: - HTTP 解析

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
        if method == "CONNECT" {
            // CONNECT host:port
            let parts = path.split(separator: ":")
            host = String(parts.first ?? "")
            path = parts.count > 1 ? String(parts[1]) : "443"
        } else if let url = URL(string: path), let urlHost = url.host {
            host = urlHost
            path = url.path.isEmpty ? "/" : url.path
        }

        let body = data.count > headerEnd.upperBound ? data[headerEnd.upperBound...] : nil

        return Request(method: method, path: path, headers: headers,
                       body: body.map { Data($0) }, isConnect: method == "CONNECT", host: host)
    }
}
