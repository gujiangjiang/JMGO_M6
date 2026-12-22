import Foundation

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
        self.session = URLSession(configuration: cfg)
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

    public func read(_ path: String) async -> Result {
        await withCheckedContinuation { continuation in
            get(path, timeout: 5) { continuation.resume(returning: $0) }
        }
    }

    public func post(_ path: String, body: Data, timeout: TimeInterval = 300,
                     completion: @escaping (Result) -> Void) {
        request(method: "POST", path: path, body: body, timeout: timeout, completion: completion)
    }
}
