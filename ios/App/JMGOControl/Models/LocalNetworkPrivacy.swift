import Darwin

// Apple TN3179：在前台连接链路本地 UDP 地址，交由系统决定是否提示。
// 不发送数据，也不根据 connect 的返回值推断用户的授权状态。
func requestLocalNetworkAccess() {
    var head: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&head) == 0, let first = head else { return }
    defer { freeifaddrs(first) }
    for item in sequence(first: first, next: { $0.pointee.ifa_next }) {
        let interface = item.pointee
        let flags = UInt32(IFF_UP | IFF_BROADCAST)
        guard interface.ifa_flags & flags == flags, let address = interface.ifa_addr,
              address.pointee.sa_family == AF_INET6 else { continue }
        var target = address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee }
        let linkLocal = withUnsafeBytes(of: target.sin6_addr) { $0[0] == 0xfe && $0[1] & 0xc0 == 0x80 }
        guard linkLocal else { continue }
        target.sin6_scope_id = if_nametoindex(interface.ifa_name)
        target.sin6_port = UInt16(9).bigEndian
        withUnsafeMutableBytes(of: &target.sin6_addr) { bytes in
            for i in 8..<16 { bytes[i] = UInt8.random(in: .min ... .max) }
        }
        let fd = socket(AF_INET6, SOCK_DGRAM, 0)
        guard fd >= 0 else { continue }
        defer { close(fd) }
        withUnsafePointer(to: target) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                _ = connect(fd, $0, socklen_t($0.pointee.sa_len))
            }
        }
    }
}
