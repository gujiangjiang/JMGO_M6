# iOS 版（坚果遥控）

iOS 端「坚果遥控」App，针对 **JMGO M6** 的**手机遥控端**移植。
本机无完整 Xcode（仅有 Command Line Tools），故 **UI 层（SwiftUI）无法在本机编译**；
纯逻辑层（`../Sources/JmgoRemoteCore`）可用 `swift build` 编译；XCTest 用例需完整 Xcode。

## 能力边界

| 功能 | iOS | 说明 |
|---|---|---|
| 遥控面板（Anymote TCP 9005） | ✅ | 方向键、触控板、相对鼠标、文字提交、方向连发、长按主页/菜单/确认和音量 |
| [画面同步](../../docs/remote-preview.md) | ✅ | ADB 直连 H.264 流畅模式，暂停、全屏、截图原图保存到「坚果遥控器」相册（需完全访问照片） |
| 设备状态 | ✅ | ADB 直连，刷新失败时保留上次读数 |
| 自动发现 + 手动连接（UDP 9101） | ✅ | 已保存列表、SN 更新地址、左滑删除 |
| 工具箱（ADB） | ✅ | 截屏、文件传输、实时日志、应用管理（含 APK 安装）、重置安装限制 |
| 高级设置（Agent HTTP 9399） | ✅ | 投影管家专用功能 |
| 投影仪本机设置（替代原生设置） | ❌ | 依赖 Android 系统服务 `HolatekOSManager`，iOS 无法访问 |

iOS 版是 Android **client**的移植。`ToolboxView` 使用 ADB，`AdvancedSettingsView` 按需连接投影仪端远程助手。

## 目录结构

```
ios/
├── Package.swift                 # 跨端可复用逻辑层（Swift Package，可 swiftc 编译）
├── Sources/JmgoRemoteCore/       # 纯逻辑：Anymote/发现/Agent HTTP/能力判定/会话/命令码
├── Tests/                        # XCTest 用例（需完整 Xcode 环境运行）
└── App/JMGOControl/
    ├── JMGOControlApp.swift      # App 入口 + 环境注入
    ├── ContentView.swift         # NavigationStack，首页提供设备选择与设置弹窗
    ├── Models/                   # RemoteDeviceModel / AppSettings（UserDefaults）
    ├── Theme/                    # Glass.swift（iOS 26 液态玻璃）、Theme.swift
    └── Views/                    # Home / Connect / RemotePad / Toolbox / Settings
```

## 下载 IPA

打开 [Actions → iOS Core](https://github.com/gujiangjiang/JMGO_M6/actions/workflows/ios.yml)，选择更新工作流后成功的运行记录，在 **Artifacts** 下载 `JMGOControl-unsigned`，解压外层 ZIP 得到 `JMGOControl-unsigned.ipa`。也可以点击 **Run workflow** 手动构建。该包面向 iOS 26 及以上真机，安装前需要使用自己的证书和描述文件签名。

## 在 Xcode 中构建

1. 安装 Xcode 26+ 和 XcodeGen，在 `ios/` 下运行 `xcodegen generate`，打开生成的 `JMGOControl.xcodeproj`。
2. `project.yml` 已配置本地 `JmgoRemoteCore` 包、`Info.plist` 和亮度控制所需的 `shared/spec/commands.json`。在 Signing & Capabilities 中选择开发团队并按需修改 Bundle ID。
3. 真机 UDP 广播发现需要 Apple 批准的 Multicast Networking 权限，并在签名配置中启用 `com.apple.developer.networking.multicast`。没有此权限时，可在允许本地网络访问后输入投影仪 IP 直连。

`Views/HomeView.swift` 连接成功后直接显示 `RemotePadView`，点顶栏中间的设备名可重新选择，右上角「更多」提供工具箱、高级设置、设备状态和刷新。`Views/ConnectView.swift` 搜索 9 秒后停止，保留上次设备和手动连接。画面同步、全屏防误触和系统画中画的操作与验收见[画面同步](../../docs/remote-preview.md)。

## iOS 26 液态玻璃

- 玻璃卡片统一由 `Theme/Glass.swift` 的 `.glassCard()` 提供：`ultraThinMaterial` 磨砂底 +
  `glassEffect(.regular, in:)` 原生液态玻璃高光 + 细描边 + 柔和投影。
- 背景 `BackgroundMaterial` 用琥珀金→柔青的柔和渐变，呼应 Android 版 M3 暗色主色。
- 图标用 `GlassIcon`（SF Symbol + `thinMaterial` 圆底）。

## 与 Android 端的模块复用映射

| Android | iOS（JmgoRemoteCore） |
|---|---|
| `remote/protocol/Anymote.kt` | `Sources/JmgoRemoteCore/Protocol/Anymote.swift` |
| `remote/protocol/AnymoteClient.kt` | `Sources/JmgoRemoteCore/Protocol/AnymoteClient.swift` |
| `remote/connect/RemoteDiscovery.kt` | `Sources/JmgoRemoteCore/Discovery/RemoteDiscovery.swift` |
| `remote/agent/AgentClient.kt` | `Sources/JmgoRemoteCore/Agent/AgentClient.swift` |
| `remote/pad/RemoteCapabilities.kt` | `Sources/JmgoRemoteCore/Capability/RemoteCapabilities.swift` |
| `remote/session/RemoteSession.kt` | `Sources/JmgoRemoteCore/Session/RemoteSession.swift` |
| `holatek/HolatekApi.kt` 中的 `HolatekCmd`（命令码） | `Sources/JmgoRemoteCore/Spec/CommandCodes.swift` ← `shared/spec/commands.json` |
| `ui/Dialogs.kt`、`threading/UiThread.kt` | SwiftUI `sheet`/`.task` 原生机制 |
| `*Activity.kt`、`ui/*` | SwiftUI `Views/`（玻璃样式） |
| `core/AppPrefs.kt` | Swift `AppSettings`（UserDefaults） |

> 共享 JSON 规格位于仓库根 `shared/spec/`，由 `tools/verify_shared_spec.py` 保证与 Android 常量一致；
> iOS 端 `CommandCodes` 从该 JSON 加载，命令码数值两端共用同一份真相。
