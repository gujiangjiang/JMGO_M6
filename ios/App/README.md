# iOS 版（坚果遥控）

iOS 端「坚果遥控」App，针对 **JMGO M6** 的**手机遥控端**移植。
本机无完整 Xcode（仅有 Command Line Tools），故 **UI 层（SwiftUI）无法在本机编译**；
纯逻辑层（`../Sources/JmgoRemoteCore`）已用 `swiftc` 编译并通过全部逻辑自测。

## 能力边界

| 功能 | iOS | 说明 |
|---|---|---|
| 遥控面板（Anymote TCP 9005） | ✅ | 方向键、触控板、相对鼠标、文字提交、长按音量 |
| [画面同步](../../docs/remote-preview.md) | ✅ | ADB 直连 H.264 流畅模式、兼容截图或助手，暂停、全屏、导出原图 PNG |
| 设备状态 | ✅ | ADB 直连或助手 0.6.0 以上，专有硬件信息依赖助手 |
| 自动发现 + 手动连接（UDP 9101） | ✅ | 用本地网络权限 |
| 工具箱（Agent HTTP 9399） | ✅ | 亮度/截屏/推送安装/重置安装限制 |
| 投影仪本机设置（替代原生设置） | ❌ | 依赖 Android 系统服务 `HolatekOSManager`，iOS 无法访问 |

iOS 版是 Android **遥控模式**的移植。工具箱走投影仪端已运行的 Android 版 Agent 服务。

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

## 在 Xcode 中构建

1. 新建 Xcode iOS App 工程，语言选 Swift，界面选 SwiftUI。
2. 把 `App/JMGOControl/` 下源文件拖入工程（保持目录结构）。
3. 添加本地 Swift Package：`File → Add Package Dependencies → Add Local…`，选 `ios/`（即 `JmgoRemoteCore`）。
4. 把 `shared/spec/commands.json` 加入 **Copy Bundle Resources**。`ToolboxView` 读取 `LUMINANCE` 的服务号与命令码；缺失时会提示并隐藏亮度滑块。
5. SwiftUI App 的 Deployment Target 设 **iOS 26.0**（Xcode 26+）；核心包保留独立的最低版本。
6. 用仓库内 `Info.plist`（已含局域网/相册权限）。
7. 真机 UDP 广播发现需要 Apple 批准的 Multicast Networking 权限，并在签名配置中启用 `com.apple.developer.networking.multicast`。没有此权限时，可在允许本地网络访问后输入投影仪 IP 直连。

`Views/HomeView.swift` 只在收到 `sysconfig` 后显示功能菜单；点右上角设备名可重新选择。`Views/ConnectView.swift` 搜索 9 秒后停止，保留上次设备和手动连接。交互参考 [Apple TV 遥控器的设备选择流程](https://support.apple.com/zh-cn/108778)。`.github/workflows/ios.yml` 使用 iPhoneOS SDK 对 App 做类型检查，未签名或生成 IPA。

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
