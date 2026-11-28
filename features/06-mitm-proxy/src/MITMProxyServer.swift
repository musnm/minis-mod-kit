//
//  MITMProxyServer.swift
//  features/06-mitm-proxy
//
//  真正的代理监听器（上一版只有模型层，没有网络收发）。
//    - NWListener 监听 127.0.0.1:port
//    - 明文 HTTP：解析、应用规则、转发
//    - HTTPS：CONNECT 隧道；CA 能签发叶证书时做 TLS 终止（MITM），否则纯隧道
//    - 每条流量写入 CaptureStore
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

    public struct Options: Sendable {
        public var port: UInt16 = 8888
        public var loopbackOnly = true
        public var interceptionEnabled = true
        public var maxHeadBytes = 256 * 1024
        public init() {}
    }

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

    public init() {}

    // MARK: 启停

    public func start(options: Options = Options(), ca: CertificateAuthority? = nil) throws {
        stop()
        self.options = options
        self.ca = ca

        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 15
        let params = NWParameters(tls: nil, tcp: tcp)
        params.allowLocalEndpointReuse = true
        params.acceptLocalOnly = options.loopbackOnly

        guard let port = NWEndpoint.Port(rawValue: options.port) else {
            throw ProxyError.portInUse(options.port)
        }
        let listener = try NWListener(using: params, on: port)

        listener.stateUpdateHandler = { [weak self] newState in
            guard let self else { return }
            switch newState {
            case .ready:
                let actual = listener.port?.rawValue ?? options.port
                self.state = .running(port: actual)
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
        if case .stopped = state {} else { state = .stopped }
    }

    // MARK: 连接

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        readHead(connection, buffer: Data())
    }

    private func readHead(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { connection.cancel(); return }
            if error != nil { connection.cancel(); return }

            var accumulated = buffer
            if let data { accumulated.append(data) }

            if accumulated.range(of: Data("\r\n\r\n".utf8)) != nil {
                self.route(accumulated, connection: connection)
            } else if isComplete || accumulated.count > self.options.maxHeadBytes {
                connection.cancel()
            } else {
                self.readHead(connection, buffer: accumulated)
            }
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

    // MARK: 明文 HTTP

    private func handlePlainHTTP(_ request: HTTPMessageParser.Request, raw: Data,
                                 connection: NWConnection) {
        // 规则：block / mock 直接在本地应答
        if let rule = rules.first(where: { $0.matches(host: request.host, path: request.path) }) {
            switch rule.action {
            case .block:
                respond(connection, status: 403, body: "Blocked by rule")
                record(request, status: 403)
                return
            case .mock:
                let body = rule.value ?? ""
                respond(connection, status: 200, body: body)
                record(request, status: 200)
                return
            default:
                break
            }
        }

        var payload = raw
        if let rule = rules.first(where: { $0.matches(host: request.host, path: request.path) }),
           rule.action == .setHeader, let key = rule.key, let value = rule.value {
            var headers = request.headers
            headers[key.lowercased()] = value
            payload = rebuild(request, headers: headers, body: request.body)
        }

        let port = UInt16(request.headers["x-forwarded-port"] ?? "80") ?? 80
        let upstream = NWConnection(
            to: .hostPort(host: NWEndpoint.Host(request.host),
                          port: NWEndpoint.Port(rawValue: port) ?? 80),
            using: .tcp)

        upstream.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                upstream.send(content: payload, completion: .contentProcessed { error in
                    if error != nil { connection.cancel(); upstream.cancel(); return }
                    self.pump(from: upstream, to: connection, host: request.host,
                              isRequest: false, path: request.path)
                })
                self.pump(from: connection, to: upstream, host: request.host,
                          isRequest: true, path: request.path)
            case .failed:
                self.respond(connection, status: 502, body: "Bad Gateway")
                self.record(request, status: 502)
            default:
                break
            }
        }
        upstream.start(queue: queue)
        record(request, status: nil)
    }

    // MARK: HTTPS

    private func handleConnect(_ request: HTTPMessageParser.Request, connection: NWConnection) {
        let port = UInt16(request.path) ?? 443
        record(request, status: 200)

        // 尝试拿叶证书做 MITM
        var identity: SecIdentity?
        if options.interceptionEnabled, let ca {
            identity = try? ca.identity(for: request.host)
        }

        guard let identity else {
            // 纯隧道
            let upstream = NWConnection(
                to: .hostPort(host: NWEndpoint.Host(request.host),
                              port: NWEndpoint.Port(rawValue: port) ?? 443),
                using: .tcp)
            upstream.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                if case .ready = state {
                    self.respond(connection, status: 200, body: "",
                                 extra: ["Connection": "keep-alive"])
                    self.pump(from: connection, to: upstream, host: request.host,
                              isRequest: true, path: "/")
                    self.pump(from: upstream, to: connection, host: request.host,
                              isRequest: false, path: "/")
                } else if case .failed = state {
                    connection.cancel()
                }
            }
            upstream.start(queue: queue)
            return
        }

        // TLS 终止：先回 200，再把客户端连接升级成 TLS 服务端
        respond(connection, status: 200, body: "", extra: ["Connection": "keep-alive"])

        let tlsOptions = NWProtocolTLS.Options()
        if let secIdentity = sec_identity_create(identity) {
            sec_protocol_options_set_local_identity(tlsOptions.securityProtocolOptions, secIdentity)
        }
        sec_protocol_options_set_min_tls_protocol_version(tlsOptions.securityProtocolOptions, .TLSv12)

        let params = NWParameters(tls: tlsOptions, tcp: NWProtocolTCP.Options())
        let secure = NWConnection(to: .hostPort(host: NWEndpoint.Host(request.host),
                                                port: NWEndpoint.Port(rawValue: port) ?? 443),
                                  using: params)
        secure.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            if case .ready = state {
                self.pump(from: connection, to: secure, host: request.host,
                          isRequest: true, path: "/")
                self.pump(from: secure, to: connection, host: request.host,
                          isRequest: false, path: "/")
            } else if case .failed = state {
                connection.cancel()
            }
        }
        secure.start(queue: queue)
    }

    // MARK: 双向转发

    private func pump(from source: NWConnection, to destination: NWConnection,
                      host: String, isRequest: Bool, path: String) {
        source.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if error != nil { source.cancel(); destination.cancel(); return }

            guard let data, !data.isEmpty else {
                if isComplete {
                    destination.send(content: nil, contentContext: .finalMessage,
                                     isComplete: true, completion: .idempotent)
                } else {
                    self.pump(from: source, to: destination, host: host,
                              isRequest: isRequest, path: path)
                }
                return
            }

            var payload = data
            if !isRequest, let rule = self.rules.first(where: {
                $0.action == .rewriteBody && $0.matches(host: host, path: path)
            }), let search = rule.search, let replacement = rule.replacement,
               let text = String(data: data, encoding: .utf8) {
                payload = Data(text.replacingOccurrences(of: search, with: replacement).utf8)
            }

            destination.send(content: payload, completion: .contentProcessed { sendError in
                if sendError != nil { source.cancel(); destination.cancel(); return }
                self.pump(from: source, to: destination, host: host,
                          isRequest: isRequest, path: path)
            })
        }
    }

    // MARK: 辅助

    private func rebuild(_ request: HTTPMessageParser.Request,
                         headers: [String: String], body: Data?) -> Data {
        var text = "\(request.method) \(request.path) HTTP/1.1\r\n"
        for (k, v) in headers.sorted(by: { $0.key < $1.key }) {
            text += "\(k): \(v)\r\n"
        }
        text += "\r\n"
        var out = Data(text.utf8)
        if let body { out.append(body) }
        return out
    }

    private func respond(_ connection: NWConnection, status: Int, body: String,
                         extra: [String: String] = [:]) {
        let reason = [200: "OK", 400: "Bad Request", 403: "Forbidden", 502: "Bad Gateway"][status] ?? "OK"
        var head = "HTTP/1.1 \(status) \(reason)\r\n"
        head += "Content-Type: text/plain; charset=utf-8\r\n"
        head += "Content-Length: \(body.utf8.count)\r\n"
        for (k, v) in extra { head += "\(k): \(v)\r\n" }
        head += "\r\n"

        var payload = Data(head.utf8)
        payload.append(Data(body.utf8))
        connection.send(content: payload, completion: .contentProcessed { _ in
            if status != 200 { connection.cancel() }
        })
    }

    private func record(_ request: HTTPMessageParser.Request, status: Int?) {
        let exchange = CapturedExchange(host: request.host, method: request.method,
                                        path: request.path, requestHeaders: request.headers,
                                        requestBody: request.body, statusCode: status)
        Task { await CaptureStore.shared.append(exchange) }
    }
}
