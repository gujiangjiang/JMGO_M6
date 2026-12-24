import Foundation

private final class DirectOnly: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// 手机端 → 投影仪远程助手（Agent）的 HTTP 客户端。
/// 对应 Android 端 `remote/agent/AgentClient.kt`。用 URLSession 实现，X-Pin 鉴权。
public final class AgentClient {

    public static let defaultPort: Int = 9399

    public struct Result {
        public let ok: Bool
        public let code: Int
        public let body: Data
        public let error: String?

        public func text() -> String { String(decoding: body, as: UTF8.self) }
        public func json() -> [String: Any]? {
            try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        }
    }

    private let ip: String
    private let port: Int
    private let pin: String
    private let session: URLSession

    public init(ip: String, port: Int = AgentClient.defaultPort, pin: String = "") {
        self.ip = ip
        self.port = port
        self.pin = pin
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 300
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: cfg, delegate: DirectOnly(), delegateQueue: nil)
    }

    private func request(method: String, path: String, body: Data?, timeout: TimeInterval,
                         completion: @escaping (Result) -> Void) {
        guard let url = URL(string: "http://\(ip):\(port)\(path)") else {
            completion(Result(ok: false, code: -1, body: Data(), error: "bad_url"))
            return
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        req.setValue(pin, forHTTPHeaderField: "X-Pin")
        if let body = body {
            req.httpBody = body
            req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        }
        session.dataTask(with: req) { data, resp, err in
            if let err = err {
                completion(Result(ok: false, code: -1, body: Data(), error: err.localizedDescription))
                return
            }
            let http = resp as? HTTPURLResponse
            let code = http?.statusCode ?? -1
            let body = data ?? Data()
            completion(Result(ok: (200...299).contains(code), code: code, body: body, error: nil))
        }.resume()
    }

    public func get(_ path: String, timeout: TimeInterval = 10,
                    completion: @escaping (Result) -> Void) {
        request(method: "GET", path: path, body: nil, timeout: timeout, completion: completion)
    }

    /// 已装应用名称与图标（PNG base64），供应用管理显示；拿不到助手时返回空表（仅显示包名）。
    public struct AppMeta: Sendable {
        public let id: String
        public let label: String
        public let iconBase64: String?
    }

    public func appMeta(ip: String, pin: String) async -> [String: AppMeta] {
        let result = await AgentClient(ip: ip, pin: pin).read("/apps", timeout: 15)
        guard result.ok, let json = result.json(), let arr = json["apps"] as? [[String: Any]] else { return [:] }
        var out = [String: AppMeta]()
        for item in arr {
            guard let id = item["id"] as? String, !id.isEmpty else { continue }
            let label = item["label"] as? String ?? id
            let icon = item["icon"] as? String
            out[id] = AppMeta(id: id, label: label.isEmpty ? id : label, iconBase64: icon)
        }
        return out
    }

    public func read(_ path: String, timeout: TimeInterval = 8) async -> Result {
        guard let url = URL(string: "http://\(ip):\(port)\(path)") else {
            return Result(ok: false, code: -1, body: Data(), error: "bad_url")
        }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.setValue(pin, forHTTPHeaderField: "X-Pin")
        do {
            let (body, response) = try await session.data(for: req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            return Result(ok: (200...299).contains(code), code: code, body: body, error: nil)
        } catch {
            return Result(ok: false, code: -1, body: Data(), error: error.localizedDescription)
        }
    }

    deinit { session.finishTasksAndInvalidate() }

    public func post(_ path: String, body: Data, timeout: TimeInterval = 300,
                     completion: @escaping (Result) -> Void) {
        request(method: "POST", path: path, body: body, timeout: timeout, completion: completion)
    }
}
