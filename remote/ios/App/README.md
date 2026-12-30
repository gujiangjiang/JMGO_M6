# iOS 版（坚果遥控）

iOS 6 老设备请看 [Classic 版](../../ios-legacy/README.md)：基本遥控无需 ADB、管家或 PIN，设备状态、静态截图、应用／文件管理和日志需授权 ADB，无需管家或 PIN。下文为 SwiftUI 版。

工具箱、状态和预览共用当前设备的 ADB 连接。回到前台检查原连接；断线时暂时锁定操作，重连失败可重试或退出至连接首页。恢复后请核对未完成操作，重连不会重复写入。授权失败需在投影仪确认后重试。实时日志进入即跟随底部，点停止后可翻阅历史。

适用于 iOS / iPadOS 26 及以上。手机和投影仪接入同一可信局域网，允许访问本地网络。基本遥控使用 M6 预装服务，工具箱需要在投影仪上授权网络 ADB。详见[架构与验证](../../../docs/ios.md)。

## 能力边界

| 功能 | iOS | 说明 |
|---|---|---|
| 遥控面板（Anymote TCP 9005） | ✅ | 方向键、触控板、相对鼠标、文字提交、方向连发、长按主页/菜单/确认和音量 |
| [画面同步](../../../docs/remote-preview.md) | ✅ | ADB 直连 H.264，标准/高清、暂停、全屏、画中画。完全访问照片时可保存至「坚果遥控器」相册；仅添加或有限访问时保存到图库 |
| 设备状态 | ✅ | ADB 直连，刷新失败时保留上次读数 |
| 自动发现 + 手动连接（UDP 9101） | ✅ | 已保存列表、SN 更新地址、左滑删除 |
| 工具箱（ADB） | ✅ | 截屏、文件传输、日志、应用管理（含 APK 安装）、重置安装限制、[投影仪设置](../../../docs/settings-inventory.md)。开机自启动进入独立页面后加载，右上角刷新。 |
| 高级设置（Agent HTTP 9399） | ✅ | 需要管家 0.13.0+ 和 PIN。0.18.0+ 增加图像及当前／开机信号源定位，M6 1.0.53 还可在手机选择新值、投影仪确认后刷新（`AdvancedSettingsView`） |
| 在本机运行投影管家 | ❌ | 管家是 Android 应用，需在投影仪运行 |

iOS 版是 Android **client**的移植。`ToolboxView` 使用 ADB，`AdvancedSettingsView` 按需连接投影仪端远程助手。

已拆电池的 M6 1.0.53 需手动部署一次[开关版桌面补丁](../../../docs/m6-power-label.md)。iOS 0.9.0 起在「工具箱 → 投影仪设置」点「桌面电源标识」即可切换。使用已授权的 ADB，无需管家 PIN。默认关闭，开启后仅在供电码 2、电量 0% 时显示「电源」。在管家上修改后可点右上角刷新。

## 目录结构

```
remote/ios/
├── Package.swift                 # 跨端可复用逻辑层（Swift Package，可 swiftc 编译）
├── project.yml                   # XcodeGen 工程配置
├── Sources/JmgoRemoteCore/       # Anymote/发现/ADB/Agent HTTP/能力判定/会话/命令码
├── Tests/                        # XCTest 用例（需完整 Xcode 环境运行）
└── App/JMGOControl/
    ├── JMGOControlApp.swift      # App 入口 + 环境注入
    ├── ContentView.swift         # NavigationStack，首页提供设备选择与设置弹窗
    ├── Info.plist                # 应用版本、权限说明、后台媒体模式
    ├── Models/                   # RemoteDeviceModel / AppSettings（UserDefaults）
    ├── Theme/                    # Glass.swift（iOS 26 液态玻璃）、Theme.swift
    └── Views/                    # Home / Connect / RemotePad / Toolbox / Settings
```

## 下载 IPA

可在 [Releases](https://github.com/gujiangjiang/JMGO_M6/releases) 下载带 iOS 版本号的 `JMGOControl-<版本>-unsigned.ipa`。也可打开 [Actions → iOS Core](https://github.com/gujiangjiang/JMGO_M6/actions/workflows/ios.yml)，从成功运行的 **Artifacts** 下载 `JMGOControl-unsigned`，解压外层 ZIP 得到 `JMGOControl-unsigned.ipa`。两种产物安装前都需要自己的证书和描述文件签名。Android 与 iOS 的版本号独立。

## 在 Xcode 中构建

1. 安装 Xcode 26+ 和 XcodeGen，在 `remote/ios/` 下运行 `xcodegen generate`，打开生成的 `JMGOControl.xcodeproj`。
2. [`project.yml`](../project.yml) 已配置本地 `JmgoRemoteCore` 包、`Info.plist`、`remote/shared/spec/commands.json` 和 `remote/shared/i18n/messages.json`。在 Signing & Capabilities 中选择开发团队并按需修改 Bundle ID。
3. 真机 UDP 广播发现需要 Apple 批准的 Multicast Networking 权限，并在签名配置中启用 `com.apple.developer.networking.multicast`。没有此权限时，可在允许本地网络访问后输入投影仪 IP 直连。

`Views/HomeView.swift` 连接成功后直接显示 `RemotePadView`，点顶栏中间的设备名可重新选择，右上角「更多」提供工具箱、高级设置、设备状态和刷新。`Views/ConnectView.swift` 搜索 9 秒后停止，保留上次设备和手动连接。画面同步、全屏防误触和系统画中画的操作与验收见[画面同步](../../../docs/remote-preview.md)。

## iOS 26 液态玻璃

- `Theme/Glass.swift` 的 `.remoteList()` 统一系统分组列表和导航标题，操作按钮使用原生玻璃样式。
- `BackgroundMaterial` 在系统分组背景上叠加琥珀金和柔青渐变；开启「降低透明度」后只显示系统底色。
- 首页与关于页使用透明 SVG `ProjectorLogo`，启动图标保留底色。设置、PIN 和文本编辑使用系统 sheet。

## 与 Android 端的模块复用映射

| Android | iOS（JmgoRemoteCore） |
|---|---|
| `remote/protocol/Anymote.kt` | `Sources/JmgoRemoteCore/Protocol/Anymote.swift` |
| `remote/protocol/AnymoteClient.kt` | `Sources/JmgoRemoteCore/Protocol/AnymoteClient.swift` |
| `remote/connect/RemoteDiscovery.kt` | `Sources/JmgoRemoteCore/Discovery/RemoteDiscovery.swift` |
| `remote/agent/AgentClient.kt` | `Sources/JmgoRemoteCore/Agent/AgentClient.swift` |
| `remote/pad/RemoteCapabilities.kt` | `Sources/JmgoRemoteCore/Capability/RemoteCapabilities.swift` |
| `remote/session/RemoteSession.kt` | `Sources/JmgoRemoteCore/Session/RemoteSession.swift` |
| `holatek/HolatekCmd.kt`（命令码） | `Sources/JmgoRemoteCore/Spec/CommandCodes.swift` ← `remote/shared/spec/commands.json` |
| `remote/adb/DirectAdb.kt`、`AdbTool.kt` | `Sources/JmgoRemoteCore/ADB/DirectADB.swift`、`ADBTools.swift` |
| `ui/Dialogs.kt`、`threading/UiThread.kt` | SwiftUI `sheet`/`.task` 原生机制 |
| `*Activity.kt`、`ui/*` | SwiftUI `Views/`（玻璃样式） |
| `core/AppPrefs.kt` | Swift `AppSettings`（UserDefaults） |

> 双端 ADB 命令由 `remote/tools/render_adb_tools.py` 生成。校验范围及本地测试命令见 [iOS 架构与验证](../../../docs/ios.md)。
