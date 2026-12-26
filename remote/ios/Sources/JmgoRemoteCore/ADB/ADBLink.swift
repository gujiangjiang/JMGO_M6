import Foundation

/// Serializes device selection and retry timers. Streams run outside this queue.
public final class ADBLink: @unchecked Sendable {
    public static let shared = ADBLink()
    public enum Event: Sendable { case reconnecting, restored, authorization, identity }
    private let queue = DispatchQueue(label: "jmgo.adb.link")
    private var target: String?
    private var foreground = true
    private var enabled = false
    private var failures = 0
    private var generation = 0
    private var wire: ADBWire?
    private var callback: (@Sendable (Event) -> Void)?
    private let approved = "adb.lastApprovedIP"
    private init() {}

    public func observe(_ handler: @escaping @Sendable (Event) -> Void) {
        queue.sync { callback = handler }
    }

    public func select(_ ip: String) {
        queue.sync {
            guard target != ip else { return }
            reset(); target = ip; enabled = false
        }
    }

    public func forget(_ ip: String) {
        queue.sync {
            if UserDefaults.standard.string(forKey: approved) == ip { UserDefaults.standard.removeObject(forKey: approved) }
            if target == ip { reset(); target = ""; enabled = false }
        }
    }

    public func remoteReady(_ ip: String) {
        queue.sync {
            guard target == ip, !ip.isEmpty, UserDefaults.standard.string(forKey: approved) == ip else { return }
            enabled = true
            if foreground && failures == 0 { _ = open(ip) }
        }
    }

    public func setForeground(_ active: Bool) {
        queue.sync {
            guard foreground != active else { return }
            foreground = active
            if !active { reset() }
            else if enabled, let target { _ = open(target) }
        }
    }

    private func reset() {
        generation += 1; failures = 0
        wire?.stop(); wire = nil
    }

    private func open(_ ip: String) -> ADBWire {
        if let wire { return wire }
        generation += 1
        let connection = ADBWire(ip: ip)
        wire = connection
        connection.start()
        return connection
    }

    func acquire(_ ip: String) throws -> ADBWire {
        try queue.sync {
            if target == nil { target = ip }
            guard foreground, target == ip, !ip.isEmpty else { throw ADBError.connection }
            enabled = true
            return open(ip)
        }
    }

    func connected(_ connection: ADBWire) {
        queue.sync {
            guard wire === connection else { return }
            UserDefaults.standard.set(connection.ip, forKey: approved)
            if failures > 0 { publish(.restored) }
            failures = 0
            heartbeat(connection)
        }
    }

    private func heartbeat(_ connection: ADBWire) {
        queue.asyncAfter(deadline: .now() + 15) { [weak connection] in
            guard let connection, self.wire === connection else { return }
            DispatchQueue.global(qos: .utility).async {
                do { try connection.pingIfIdle() }
                catch { connection.stop(error); return }
                self.heartbeat(connection)
            }
        }
    }

    private func publish(_ event: Event) {
        let ip = target
        DispatchQueue.main.async { [self] in
            let handler = queue.sync { foreground && target == ip ? callback : nil }
            handler?(event)
        }
    }

    func lost(_ connection: ADBWire, _ error: Error) {
        queue.sync {
            guard wire === connection else { return }
            wire = nil; generation += 1
            if let reason = error as? ADBError, reason == .authorization || reason == .identity {
                enabled = false; failures = 0
                UserDefaults.standard.removeObject(forKey: approved)
                publish(reason == .authorization ? .authorization : .identity)
                return
            }
            if failures == 0 { publish(.reconnecting) }
            let delay = min(30, 1 << min(failures, 5))
            failures += 1
            let token = generation
            queue.asyncAfter(deadline: .now() + .seconds(delay)) { [self] in
                guard generation == token, enabled, foreground, let target else { return }
                _ = open(target)
            }
        }
    }
}
