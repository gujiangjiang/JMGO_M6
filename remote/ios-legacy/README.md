# 坚果遥控 Classic · iOS 6

独立的 Objective-C / UIKit 客户端，目标为 iOS 6.0、armv7，应用版本和构建号见 [Info.plist](Info.plist)。不依赖 Swift 工程。

`App/JMMetal.m` 用 Core Graphics 绘制金属按键、方向盘与连接状态灯。按下时键帽下沉，滑出所在扇区即结束按键。

`App/JMPicker.m` 提供 9 秒广播搜索、手动输入 IP 和最近连接列表。`Core/JMDevices.m` 按有效序列号或 IP 去重，最多记录 20 台。左滑可删除历史记录。

`Core/JMRemote.m` 在同一可信局域网使用 UDP 9101 发现设备，使用应答来源 IPv4 和固定的 TCP 9005 连接 M6。收到 `sysconfig` 才允许发送按键。基本遥控无需 ADB、管家或 PIN。该协议为明文，请避免输入敏感内容。

`Core/JMAnymote.m` 按[协议说明](../../docs/remote-control.md)编码按键、文字、鼠标和心跳。`JMDecoder` 每连接一份，限制单条应答为 64 KiB。macOS 上从仓库根运行 `bash remote/ios-legacy/Tests/run.sh`，测试会读取共享的鼠标向量。
