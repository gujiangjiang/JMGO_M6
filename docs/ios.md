# iOS 坚果遥控：架构与验证

iOS 6 设备见独立的 [Classic 客户端](../remote/ios-legacy/README.md)。`remote/ios-legacy/App/JMPad.m` 使用 UIKit，基本操作直连 M6 的 Anymote，无需 ADB、管家或 PIN；「工具箱」由 `App/JMTools.m` 路由到设备状态、静态截图、应用、文件和日志页，通过 `Core/JMADB.m` 直连授权 ADB 5555，无需管家或 PIN。文件传输上限 32 MiB，日志最多缓存 128 KiB，不支持实时视频或高级设置。下文描述 Swift 版。

Classic 的 `JMPicker` 是搜索区、独立滚动结果列表、固定手动连接区的 UIKit 页面；打开不自动广播，点顶部放大镜后显示雷达和单一搜索提示。`Core/JMLayout.h` 按可用高度及键盘遮挡布局，底部 IPv4 和连接键不会随结果滚出。未连接的遥控输入只保留本地反馈，不自动打开选择页；上述交互由 `Tests/check_ui.py` 静态守卫及 `PickerLayoutTests.m` 几何测试覆盖，真机触摸／键盘仍需验收。

安装、签名和权限见 [iOS 构建说明](../remote/ios/App/README.md)。iOS 对应 Android `client`；投影仪本机管理由 Android `server` 提供。两端独立编号，Android 版本见 [build.gradle](../remote/android/app/build.gradle)，iOS 版本见 [Info.plist](../remote/ios/App/JMGOControl/Info.plist)。

## 连接与功能

| 场景 | 通道 | 代码位置（相对 `remote/ios/`） |
|---|---|---|
| 发现、连接、按键、文字、鼠标 | UDP 9101 发现，TCP 9005 连接 M6 预装服务；也可手动输入 IP | `Sources/JmgoRemoteCore/Discovery`、`Protocol`、`Session`、`Capability` |
| 画面同步、截图（优先复用同一 IP 最近 3 秒的预览帧）、设备状态 | 授权的传统网络 ADB，TCP 5555 | `Sources/JmgoRemoteCore/ADB`、`App/JMGOControl/Views/ScreenPreview.swift`、`LivePicture.swift`、`StatusView.swift` |
| 工具箱 | 同一套 ADB 客户端，支持文件传输（`RemoteFilesView` 在更名、删除、复制成功后刷新，复制前检查同名目标）、日志、应用管理、安装 APK、重置安装限制及[部分投影仪设置](settings-inventory.md)；应用管理按包名或已加载的名称筛选，显示名称与图标（投影仪助手 `/apps`，需 server 0.15.0+，助手不可用时仅显示包名） | `ADBTools.swift`、`ToolboxView.swift`、`ProjectorSettingsView.swift`、`AdbAppsView.swift` |
| 高级设置 | 投影仪安装管家并开启远程助手；HTTP 9399，使用 PIN 鉴权 | `Sources/JmgoRemoteCore/Agent/AgentClient.swift`、`ToolboxView.swift` 中的 `AdvancedSettingsView` |

`AdbLogsView` 打开后自动采集。`LogOutput.TailView` 排版后按实际内容高度定位底部，即使达到 400 行上限后换行数变化也重新计算。点停止可上下翻阅最近 400 行。

`ProjectorSettingsView` 先显示固定列表，硬件档位先于屏保加载，进入独立的 `StartupView` 后查询自启动。两页和已连接的高级设置均在右上角刷新。`DirectADB.adjust` 只检查和回读本次修改的档位。写入失败时清除该项，点顶部刷新可重新读取。

iOS 0.9.0 起，「工具箱 → 投影仪设置 → 桌面电源标识」对已拆除电池的 M6 1.0.53 提供开关。需先手动部署[开关版补丁](m6-power-label.md)。`ProjectorSettingsView.powerLabel` 直接通过授权 ADB 调用 `adjust("label", value:)`，无需管家或 PIN。仅 0/1 可操作，其余值提示检查补丁或存储。回读只确认开关状态，真机尚未验证修改后的显示。

iOS 0.7.0 的 `ADBLink` 在选中设备后为上次成功授权的地址预连接，首次使用仍需投影仪授权。`DirectADB` 是每个操作的取消句柄；`ADBWire` 在一个 TCP 连接内按流 ID 分发数据。进入后台保留连接，返回前台立即探测，系统挂起或回收进程时无法保证连接存活。切换或忘记当前设备时关闭连接。`ContentView` 在重连时锁定输入，遥控页顶部显示进度，其他页面虚化；三次自动重试失败或授权、密钥出错后可重试或退出至连接首页。恢复后重新读取当前页数据和恢复实时日志、播放中的预览，不重复提交写入。

高级设置读取 `/info` 的 `settingsPages` 标志，受支持时通过 `POST /settings/open` 打开管家页面。iOS 0.5.0 起若管家 0.18.0+ 返回 `displayPages=true`，可定位亮度、宽高比、数字变焦、梯形、投影模式和当前／开机信号源。M6 1.0.53 的 `displayControls` 支持在手机查看和选择数值，投影仪确认后在手机刷新。工具箱仍能经授权 ADB 直接调节亮度、风扇和开机信号源。见[应用说明](app.md)。仅在可信局域网内使用。

## 界面与状态

- `JMGOControlApp.swift` 注入设备与偏好对象，`@AppStorage` 保存语言和外观。`ContentView.swift` 使用 `NavigationStack`；`HomeView.swift` 按连接状态显示设备入口或 `RemotePadView`，设备选择与设置通过弹窗呈现。
- `Theme/Glass.swift` 统一原生分组列表、导航标题和玻璃卡片，导航继承 App 的自适应琥珀色，降低透明度时去掉背景渐变。首页和关于页共用透明矢量图 `ProjectorLogo`，与桌面图标分开生成。App 的 [XcodeGen 配置](../remote/ios/project.yml) 要求 iOS 26.0，支持 iPhone 与 iPad；[Swift Package](../remote/ios/Package.swift) 的 iOS 15 / macOS 12 最低版本只适用于核心库。
- 画中画、全屏锁定、相册权限、播放失败处理和真机验收步骤见[画面同步](remote-preview.md)。

## 共享数据与构建

Android 与 iOS 分别实现网络和界面逻辑。`remote/tools/render_adb_tools.py` 从 `remote/shared/spec/commands.json` 取命令码，结合脚本中的可选值和页面映射生成 `AdbCommands.kt`、`ADBCommands.swift`。`remote/shared/i18n/messages.json` 随 iOS App 打包，`Models/Language.swift` 负责读取。

从仓库根目录运行：

```bash
swift build --package-path remote/ios
python3 remote/tools/check_ios_ui.py
python3 remote/tools/verify_shared_spec.py
python3 remote/tools/render_languages.py --check
python3 remote/tools/render_adb_tools.py --check
python3 -B -m unittest remote.tools.test_direct_adb
```

`verify_shared_spec.py` 检查命令码、事务码及部分画面和鼠标规格。`settings.json` 与 Android `SettingsPages.kt` 的页面、选项和风险标记需要另行核对。macOS 离线测试通过 `socketpair` 模拟 ADB 对端，无法验证真机权限或硬件响应。

`check_ios_ui.py` 做 Swift 语法、静态文案键和图片资源检查。本机 Command Line Tools 缺少 XCTest 和 iOS SDK。完整 Xcode 可执行 `swift test --package-path remote/ios`；[iOS Core](../.github/workflows/ios.yml) 还会生成 Xcode 工程并构建未签名 IPA，校验打包的命令、文案和图片资源。核心库构建或 Swift 语法检查通过，仍需单独验证 App 编译、签名、真机发现与交互。

[构建 51757735603](https://github.com/gujiangjiang/JMGO_M6/actions/runs/51757735603) 和 [51759070367](https://github.com/gujiangjiang/JMGO_M6/actions/runs/51759070367) 在 ARM 托管池未分配到构建机。工作流默认使用 [macos-26-intel](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-Readme.md)，可将仓库 Actions 变量 `IOS_RUNNER` 设为 `macos-26` 切回 ARM。构建目标仍是 iOS 真机。
