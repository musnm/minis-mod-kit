import Foundation

@MainActor public struct GitHubTool {
    public let service: GitHubService
    public init(service: GitHubService) { self.service = service }
    private func component(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? ""
    }
    public func execute(action: String, args: [String: Any]) async throws -> Any {
        func str(_ key: String) -> String? { args[key] as? String }
        func need(_ key: String) throws -> String {
            guard let s = str(key), !s.isEmpty else { throw NSError(domain: "GitHubTool", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing parameter: " + key]) }; return s
        }
        func query(_ path: String, _ values: [String: String?]) -> String {
            var c = URLComponents(); c.path = path
            c.queryItems = values.compactMap { k, v in v.map { URLQueryItem(name: k, value: $0) } }
            return c.string ?? path
        }
        let limit = String(min(100, max(1, args["limit"] as? Int ?? 30)))
        switch action {
        case "whoami":
            let a = try await service.verifyAndLoad()
            return ["login": a.login, "name": a.name ?? "", "scopes": a.scopes ?? ""]
        case "list_repos":
            let path = str("owner").map { "/users/" + component($0) + "/repos" } ?? "/user/repos"
            return try await service.json(path: query(path, ["per_page": limit, "sort": "updated"]))
        case "search":
            let kind = str("kind") ?? "repositories"
            guard ["repositories", "code", "issues", "commits", "users"].contains(kind) else { throw GitHubError.invalidPath }
            return try await service.json(path: query("/search/" + kind, ["q": try need("query"), "per_page": limit]))
        case "api":
            let method = (str("method") ?? "GET").uppercased()
            guard ["GET", "POST", "PATCH", "PUT", "DELETE"].contains(method) else { throw GitHubError.invalidPath }
            var body = args["body"] as? [String: Any]
            if let text = str("body") { body = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] }
            return try await service.json(method: method, path: try need("path"), body: body)
        default: break
        }
        let parts = try need("repo").split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ !$0.isEmpty }) else { throw GitHubError.invalidPath }
        let base = "/repos/" + parts.map { component(String($0)) }.joined(separator: "/")
        func contentsPath() -> String {
            base + "/contents/" + (str("path") ?? "").split(separator: "/").map { component(String($0)) }.joined(separator: "/")
        }
        switch action {
        case "get_repo": return try await service.json(path: base)
        case "list_files", "read_file":
            let path = query(contentsPath(), ["ref": str("ref")])
            if action == "list_files" { return try await service.json(path: path) }
            return try await service.request(path: path, accept: "application/vnd.github.raw").text
        case "write_file", "delete_file":
            _ = try need("path")
            let path = contentsPath(); var body: [String: Any] = ["message": str("message") ?? "Update via GitHubConnectionKit"]
            if let branch = str("branch") { body["branch"] = branch }
            do {
                let existing = try await service.json(path: query(path, ["ref": str("branch")])) as? [String: Any]
                if let sha = existing?["sha"] as? String { body["sha"] = sha }
            } catch GitHubError.http(let status, _) where status == 404 && action == "write_file" {
                // New file: no SHA required. Other failures propagate.
            }
            if action == "write_file" { body["content"] = Data(try need("content").utf8).base64EncodedString() }
            else if body["sha"] == nil { throw GitHubError.invalidResponse }
            return try await service.json(method: action == "write_file" ? "PUT" : "DELETE", path: path, body: body)
        case "list_commits": return try await service.json(path: query(base + "/commits", ["per_page": limit, "sha": str("branch")]))
        case "create_branch":
            var source = str("from")
            if source == nil { source = (try await service.json(path: base) as? [String: Any])?["default_branch"] as? String }
            guard let source else { throw GitHubError.invalidResponse }
            let ref = try await service.json(path: base + "/git/ref/heads/" + component(source)) as? [String: Any]
            guard let object = ref?["object"] as? [String: Any], let sha = object["sha"] as? String else { throw GitHubError.invalidResponse }
            return try await service.json(method: "POST", path: base + "/git/refs", body: ["ref": "refs/heads/" + (try need("branch")), "sha": sha])
        case "list_issues": return try await service.json(path: query(base + "/issues", ["state": str("state") ?? "open", "per_page": limit]))
        case "create_issue": return try await service.json(method: "POST", path: base + "/issues", body: ["title": try need("title"), "body": str("body") ?? ""])
        case "comment_issue":
            guard let n = args["number"] as? Int, n > 0 else { throw GitHubError.invalidPath }
            return try await service.json(method: "POST", path: base + "/issues/\(n)/comments", body: ["body": try need("body")])
        default: throw NSError(domain: "GitHubTool", code: 2, userInfo: [NSLocalizedDescriptionKey: "Unknown action: " + action])
        }
    }
}
