// swift-tools-version:5.9
import PackageDescription

// 跨端共享「纯逻辑层」Swift Package。
// 对应 Android 端 remote/protocol、remote/agent、remote/connect、remote/pad、
// remote/session 与 shared/spec 中与 UI/平台无关的部分；UI 层（SwiftUI）在 ios/App 内另行组织。
// 本包不依赖 UIKit/SwiftUI，可用本机 swiftc/swift build 直接编译与单测验证。
let package = Package(
    name: "JmgoRemoteCore",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [
        .library(name: "JmgoRemoteCore", targets: ["JmgoRemoteCore"])
    ],
    targets: [
        .target(name: "JmgoRemoteCore", path: "Sources/JmgoRemoteCore"),
        .testTarget(name: "JmgoRemoteCoreTests", dependencies: ["JmgoRemoteCore"], path: "Tests/JmgoRemoteCoreTests")
    ]
)
