# iOS 版（坚果遥控）设计说明

针对 JMGO M6 的 **iOS 手机遥控端**移植。本文说明：能复用哪些 Android 模块、如何复用
（共享 JSON 规格）、iOS 26 液态玻璃设计、以及边界与风险。

## 1. 结论

- **可复用**：所有与 UI / 平台无关的**纯逻辑模块**（Anymote 协议、UDP 发现、Agent HTTP
  客户端、能力判定、会话、命令码表）。其中命令码/设置项用**共享 JSON 规格**保证两端同源。
- **不可复用（需重写）**：全部 `*Activity` / `ui/*`（Android View）——iOS 用 SwiftUI 原生
  组件 + iOS 26 液态玻璃重写；`AppPrefs`→UserDefaults；线程样板→Swift `Task`/`.task`。
- **iOS 无法覆盖**：投影仪**本机设置**（替代原生设置页）。它依赖 Android 系统服务
  `HolatekOSManager`（反射）与 `SettingService`（AIDL），只能在投影仪上运行，iOS 访问不到。
  iOS 端只能通过投影仪上已运行的 Android Agent 服务，用 HTTP 9399 间接读写参数。

## 2. 模块复用映射

| Android 模块 | iOS（`ios/Sources/JmgoRemoteCore`） | 复用方式 |
|---|---|---|
| `remote/protocol/Anymote.kt` | `Protocol/Anymote.swift` | 逻辑手写移植，无平台依赖 |
| `remote/protocol/AnymoteClient.kt` | `Protocol/AnymoteClient.swift` | TCP 客户端改 NWConnection，协议不变 |
| `remote/connect/RemoteDiscovery.kt` | `Discovery/RemoteDiscovery.swift` | UDP 发现改 Darwin BSD socket（取源 IP） |
| `remote/agent/AgentClient.kt` | `Agent/AgentClient.swift` | HTTP 改 URLSession，X-Pin 不变 |
| `remote/pad/RemoteCapabilities.kt` | `Capability/RemoteCapabilities.swift` | 纯字符串判定，直接移植 |
| `remote/session/RemoteSession.kt` | `Session/RemoteSession.swift` | 数据持有，直接移植 |
| `holatek/HolatekCmd.kt` | `Spec/CommandCodes.swift` | 从 `shared/spec/commands.json` 加载 |
| `core/AppPrefs.kt` | `Models/AppSettings.swift` | UserDefaults |
| `ui/*`、`*Activity.kt` | `Views/*`（SwiftUI） | 重写 + 玻璃样式 |

## 3. 共享 JSON 数据规格（两端同源）

- 位置：`shared/spec/`（`commands.json` 命令码 / `txcodes.json` 事务码 / `settings.json` 设置项）。
- 约束：`tools/verify_shared_spec.py` 解析 Android Kotlin 常量并与 JSON 对比，不一致即报错，
  确保 Android ↔ iOS 不会跑偏。
- iOS 端 `CommandCodes.load(jsonData:)` 从该 JSON 加载；遥控工具箱按命令名查 `service/cmd`
  数值发 Agent 请求（如亮度 `LUMINANCE` = service 0 / cmd 100）。

## 4. iOS 26 液态玻璃设计

- 玻璃卡片：`Theme/Glass.swift` 的 `.glassCard()` = `ultraThinMaterial` 磨砂底 +
  `glassEffect(.regular, in:)` 原生液态玻璃高光 + 白色细描边 + 柔和投影。
- 图标圆底：`GlassIcon`（SF Symbol + `thinMaterial` 圆形底）。
- 背景：`BackgroundMaterial`（琥珀金→柔青渐变），呼应 Android 版 M3 琥珀金主色。
- 布局遵循 iOS HIG：根 Tab（遥控/连接/设置）、`NavigationStack`、`sheet` 输入弹窗、
  `Slider` 原生、触控板用 `DragGesture`（滑动方向 + 轻点确定）。

## 5. 页面清单

| 页面 | iOS 视图 | 对应 Android |
|---|---|---|
| 主界面（状态卡+入口） | `Views/HomeView` | `home/MainActivity`（遥控模式） |
| 连接/发现 | `Views/ConnectView` | `remote/connect/RemoteConnectActivity` |
| 遥控面板 | `Views/RemotePadView` | `remote/pad/RemotePadActivity` |
| 工具箱 | `Views/ToolboxView` | `remote/toolbox/RemoteToolboxActivity` |
| 设置 | `Views/SettingsView` | `settings/appsettings/AppSettingsActivity` |

## 6. 构建与验证现状

- 本机仅有 Command Line Tools（Swift 6.4.4），**无 iOS SDK**。
- ✅ `swift build`：`JmgoRemoteCore` 纯逻辑库编译通过。
- ✅ 纯逻辑自测（varint / keyMessage 往返 / 能力判定 / 命令码 JSON 加载）全部通过。
- ⚠️ XCTest 用例需完整 Xcode（Command Line Tools 不带 XCTest）。
- ⚠️ SwiftUI App 层需在 Xcode 中创建工程并引用本地 Package 才能编译（见 `ios/App/README.md`）。

## 7. 风险与限制

- **无法本地验证 UI**：液态玻璃效果、`glassEffect()` 可用性需真机 Xcode 26 验证；
  已做降级（无 `glassEffect` 时回落为磨砂玻璃）。
- **iOS 26 专属**：液态玻璃为 iOS 26 新特性；低版本自动降级为磨砂玻璃，不影响功能。
- **局域网权限**：iOS 14+ 需 `NSLocalNetworkUsageDescription`；低版本需 `NSAllowsLocalNetworking`。
- **遥控键值**：Anymote Key.Code 枚举（如设置键 145、静音 2009）与 Android 版完全一致，
  改动需两端同步（见 docs/remote-control.md §4）。
- **仅遥控端**：iOS 版不含本机设置；工具箱依赖投影仪端 Android Agent 服务在线。
