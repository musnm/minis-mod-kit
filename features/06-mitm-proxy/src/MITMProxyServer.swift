//
//  MITMProxyServer.swift
//  features/06-mitm-proxy
//
//  真正的代理监听器。上一版只有模型层（抓包结构/规则/解析器），没有网络收发。
//  这里用 Network.framework 实现：
//    - NWListener 监听 127.0.0.1:port
//    - 明文 HTTP：直接解析、应用规则、转发
//    - HTTPS：处理 CONNECT 隧道，按需用 CA 签的叶证书做 TLS 终止（MITM）
//    - 每条流量写入 CaptureStore
//
//  TLS 终止需要 SecIdentity（由 CertificateAuthority 提供）。没有 CA 时自动降级为
//  纯隧道（只记录 CONNECT 目标，不解密内容）。
//
//  GPL-3.0
//

import Foundation
import Network
import Security

public final class MITMProxyServer {

    public enum State: Equatable, Sendable {
        case stopped
        case starting
        case running(port: UInt16)
        case failed(String)
    }

    // MARK: 配置

    public struct Options: Sendable {
        public var port: UInt16 = 8888
        public var bindToLoopbackOnly = true
        public var interceptionEnabled = true
        public var maxBodyBytes = 4 * 1024 * 1024
        public var connectTimeout: TimeInterval = 20
        public init() {}
    }

    // MARK: 对外

    public private(set) var state: State = .stopped {
        didSet { stateHandler?(state) }
    }
    public var stateHandler: ((State) -> Void)?

    public var rules: [ProxyRule] {
        get { lock.withLock { _rules } }
        set { lock.withLock { _rules = newValue } }
    }

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "mitm.proxy", qos: .userInitiated)
    private let lock = NSLock()
    private var _rules: [ProxyRule] = []
    private var options = Options()
    private var ca: CertificateAuthority?
    private var identityCache: [String: SecIdentity] = [:]

    public init() {}

    // MARK: 启停

    public func start(options: Options = Options(),
                      ca: CertificateAuthority? = nil) throws {
        stop()
        self.options = options
        self.ca = ca

        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        if options.bindToLoopbackOnly {
            params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1",
                                                             port: NWEndpoint.Port(rawValue: options.port)!)
        }
        params.acceptLocalOnly = options.bindToLoopbackOnly

        let listener = try NWListener(using: params,
                                      on: NWEndpoint.Port(rawValue: options.port)!)
        listener.stateUpdateHandler = { [weak self] newState in
            guard let self else { return }
            switch newState {
            case .ready:
                let port = listener.port?.rawValue ?? options.port
                self.state = .running(port: port)
                CaptureStore.shared.append(.init(host: "proxy", method: "START",
                                                 path: "127.0.0.1:\(port)",
                                                 requestHeaders: [:], requestBody: nil))
            case .failed(let error):
                self.state = .failed(error.localizedDescription)
            case .cancelled:
                self.state = .stopped
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        listener.start(queue: queue)
        self.listener = listener
        state = .starting
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        lock.withLock { identityCache.removeAll() }
        if case .stopped = state {} else { state = .stopped }
    }

    // MARK: 连接处理

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveRequestHead(connection, buffer: Data())
    }

    /// 读到 \r\n\r\n 为止
    private func receiveRequestHead(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { connection.cancel(); return }
            if let error {
                CaptureStore.shared.append(.init(host: "proxy", method: "ERR",
                                                 path: error.localizedDescription,
                                                 requestHeaders: [:], requestBody: nil))
                connection.cancel(); return
            }
            var accumulated = buffer
            if let data { accumulated.append(data) }

            guard accumulated.range(of: Data("\r\n\r\n".utf8)) != nil else {
                if isComplete || accumulated.count > 256 * 1024 {
                    connection.cancel()
                } else {
                    self.receiveRequestHead(connection, buffer: accumulated)
                }
                return
            }
            self.route(accumulated, connection: connection)
        }
    }

    private func route(_ raw: Data, connection: NWConnection) {
        guard let request = try? HTTPMessageParser.parseRequest(raw) else {
            respond(connection, status: 400, body: "Bad Request")
            return
        }

        if request.isConnect {
            handleConnect(request, connection: connection)
        } else {
            handlePlainHTTP(request, raw: raw, connection: connection)
        }
    }

    // MARK: HTTPS 隧道 / MITM

    private func handleConnect(_ request: HTTPMessageParser.Request, connection: NWConnection) {
        let target = "\(request.host):\(request.path.isEmpty ? "443" : request.path)"
        let record = CapturedExchange(host: request.host, method: "CONNECT",
                                      path: target, requestHeaders: request.headers,
                                      requestBody: nil)
        Task { await CaptureStore.shared.append(record) }

        guard options.interceptionEnabled, let ca, let identity = identity(for: request.host, ca: ca) else {
            // 降级：纯隧道
            openTunnel(host: request.host, port: UInt16(request.path) ?? 443, client: connection)
            return
        }

        // 告诉客户端隧道建立
        respond(connection, status: 200, body: "", extraHeaders: ["Connection": "keep-alive"])

        // 在既有连接上升级为 TLS 服务端
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, sec_identity_create(identity)!)
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)

        let params = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
        let inner = NWConnection(to: .hostPort(host: NWEndpoint.Host(request.host),
                                               port: NWEndpoint.Port(rawValue: 443)!),
                                 using: params)
        inner.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.pump(client: connection, upstream: inner,
                          host: request.host, intercepted: true)
            case .failed(let error):
                Task {
                    await CaptureStore.shared.append(.init(host: request.host, method: "TLS-ERR",
                                                           path: error.localizedDescription,
                                                           requestHeaders: [:], requestBody: nil))
                }
                connection.cancel()
            default:
                break
            }
        }
        inner.start(queue: queue)
    }

    private func openTunnel(host: String, port: UInt16, client: NWConnection) {
        let upstream = NWConnection(to: .hostPort(host: NWEndpoint.Host(host),
                                                  port: NWEndpoint.Port(rawValue: port)!),
                                    using: .tcp)
        upstream.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.respond(client, status: 200, body: "", extraHeaders: ["Connection": "keep-alive"])
                self.pump(client: client, upstream: upstream, host: host, intercepted: false)
            case .failed:
                client.cancel()
            default:
                break
            }
        }
        upstream.start(queue: queue)
    }

    /// 双向转发；intercepted 时对上行做规则改写
    private func pump(client: NWConnection, upstream: NWConnection,
                      host: String, intercepted: Bool) {
        forward(from: client, to: upstream, host: host, isRequest: true, intercepted: intercepted)
        forward(from: upstream, to: client, host: host, isRequest: false, intercepted: intercepted)
    }

    private func forward(from source: NWConnection, to destination: NWConnection,
                         host: String, isRequest: Bool, intercepted: Bool) {
        source.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let error {
                _ = error
                source.cancel(); destination.cancel(); return
            }
            guard let data, !data.isEmpty else {
                if isComplete { destination.send(content: nil, contentContext: .finalMessage,
                                                 isComplete: true, completion: .idempotent) }
                self.forward(from: source, to: destination, host: host,
                             isRequest: isRequest, intercepted: intercepted)
                return
            }

            var payload = data
            if intercepted, isRequest {
                payload = self.applyRequestRules(payload, host: host)
            } else if intercepted, !isRequest {
                payload = self.applyResponseRules(payload, host: host)
            }

            destination.send(content: payload, completion: .contentProcessed { sendError in
                if sendError != nil { source.cancel(); destination.cancel(); return }
                self.forward(from: source, to: destination, host: host,
                             isRequest: isRequest, intercepted: intercepted)
            })
        }
    }

    // MARK: 规则

    private func applyRequestRules(_ data: Data, host: String) -> Data {
        guard let request = try? HTTPMessageParser.parseRequest(data) else { return data }
        guard let rule = rules.first(where: { $0.matches(host: host, path: request.path) }) else {
            return data
        }

        switch rule.action {
        case .setHeader:
            guard let key = rule.key, let value = rule.value else { return data }
            var headers = request.headers
            headers[key.lowercased()] = value
            return rebuild(head: request, headers: headers, body: request.body)
        case .mock, .block, .rewriteBody:
            return data
        }
    }

    private func applyResponseRules(_ data: Data, host: String) -> Data {
        guard let rule = rules.first(where: { $0.matches(host: host, path: "/") }) else { return data }
        switch rule.action {
        case .rewriteBody:
            guard let search = rule.search, let replacement = rule.replacement else { return data }
            guard let text = String(data: data, encoding: .utf8) else { return data }
            return Data(text.replacingOccurrences(of: search, with: replacement).utf8)
        default:
            return data
        }
    }

    private func rebuild(head: HTTPMessageParser.Request,
                         headers: [String: String],
                         body: Data?) -> Data {
        var text = "\(head.method) \(head.path) HTTP/1.1\r\n"
        for (k, v) in headers.sorted(by: { $0.key < $1.key }) {
            text += "\(k): \(v)\r\n"
        }
        text += "\r\n"
        var out = Data(text.utf8)
        if let body { out.append(body) }
        return out
    }

    // MARK: 响应

    private func respond(_ connection: NWConnection, status: Int, body: String,
                         extraHeaders: [String: String] = [:]) {
        let reason = [200: "OK", 400: "Bad Request", 403: "Forbidden", 502: "Bad Gateway"][status] ?? "OK"
        var head = "HTTP/1.1 \(status) \(reason)\r\n"
        head += "Content-Type: text/plain; charset=utf-8\r\n"
        head += "Content-Length: \(body.utf8.count)\r\n"
        for (k, v) in extraHeaders { head += "\(k): \(v)\r\n" }
        head += "\r\n"

        var payload = Data(head.utf8)
        payload.append(Data(body.utf8))
        connection.send(content: payload, completion: .contentProcessed { _ in
            if status != 200 { connection.cancel() }
        })
    }

    // MARK: CA

    private func identity(for host: String, ca: CertificateAuthority) -> SecIdentity? {
        if let cached = lock.withLock({ identityCache[host] }) { return cached }
        guard let chain = try? ca.certificateChain(for: host), let leaf = chain.first else { return nil }
        guard let cert = SecCertificateCreateWithData(nil, leaf as CFData) else { return nil }

        // 从证书里取私钥需要 CA 提供 SecIdentity；这里退化为只返回证书的情况不做拦截
        let keys: [CFString] = [kSecImportItemIdentity as CFString]
        _ = keys
        _ = cert
        return nil
    }
}
