import Foundation

/// Serializes device selection and retry timers. Streams run outside this queue.
public final class ADBLink: @unchecked Sendable {
    public static let shared = ADBLink()
    public enum Event: Sendable, Equatable { case reconnecting, restored, authorization, identity, failed }
    private var event: Event = .restored
    private var ready = false
    public var blocked: Bool { queue.sync { event != .restored } }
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
        queue.sync { callback = handler; if event != .restored { publish(event) } }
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
            guard event == .restored, target == ip, !ip.isEmpty, UserDefaults.standard.string(forKey: approved) == ip else { return }
            enabled = true
            if foreground && failures == 0 { _ = open(ip) }
        }
    }

    public func setForeground(_ active: Bool) {
        queue.sync {
            guard foreground != active else { return }
            foreground = active
            guard active, enabled, let target else { return }
            if let wire, ready {
                DispatchQueue.global(qos: .userInitiated).async {
                    do { try wire.pingIfIdle(force: true) } catch { wire.stop(error) }
                }
            } else if wire == nil { _ = open(target) }
        }
    }

    public func retry() {
        queue.sync {
            guard foreground, let target, !target.isEmpty, wire == nil else { return }
            enabled = true; failures = 1
            publish(.reconnecting)
            _ = open(target)
        }
    }

    private func reset() {
        generation += 1; failures = 0; ready = false; event = .restored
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
            guard foreground, event == .restored, target == ip, !ip.isEmpty else { throw ADBError.connection }
            enabled = true
            return open(ip)
        }
    }

    func connected(_ connection: ADBWire) {
        queue.sync {
            guard wire === connection else { return }
            ready = true
            UserDefaults.standard.set(connection.ip, forKey: approved)
            if failures > 0 { publish(.restored) }
            failures = 0
            heartbeat(connection)
        }
    }

    private func heartbeat(_ connection: ADBWire) {
        queue.asyncAfter(deadline: .now() + 15) { [weak connection] in
            guard let connection, self.wire === connection else { return }
            guard self.foreground else { self.heartbeat(connection); return }
            DispatchQueue.global(qos: .utility).async {
                do { try connection.pingIfIdle() }
                catch { connection.stop(error); return }
                self.heartbeat(connection)
            }
        }
    }

    private func publish(_ event: Event) {
        self.event = event
        let ip = target
        DispatchQueue.main.async { [self] in
            let handler = queue.sync { target == ip ? callback : nil }
            handler?(event)
        }
    }

    func lost(_ connection: ADBWire, _ error: Error) {
        queue.sync {
            guard wire === connection else { return }
            wire = nil; generation += 1; ready = false
            if let reason = error as? ADBError, reason == .authorization || reason == .identity {
                enabled = false; failures = 0
                UserDefaults.standard.removeObject(forKey: approved)
                publish(reason == .authorization ? .authorization : .identity)
                return
            }
            if failures == 0 { publish(.reconnecting) }
            if failures >= 3 { enabled = false; publish(.failed); return }
            let delay = 1 << failures
            failures += 1
            let token = generation
            queue.asyncAfter(deadline: .now() + .seconds(delay)) { [self] in
                guard generation == token, enabled, foreground, let target else { return }
                _ = open(target)
            }
        }
    }
}
