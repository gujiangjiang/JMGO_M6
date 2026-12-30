# 坚果遥控 Classic · iOS 6

独立的 Objective-C / UIKit 客户端，目标为 iOS 6.0、armv7，应用版本和构建号见 [Info.plist](Info.plist)。不依赖 Swift 工程。

`Core/JMAnymote.m` 按[协议说明](../../docs/remote-control.md)编码按键、文字、鼠标和心跳。`JMDecoder` 每连接一份，限制单条应答为 64 KiB。macOS 上从仓库根运行 `bash remote/ios-legacy/Tests/run.sh`，测试会读取共享的鼠标向量。
