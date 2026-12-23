# 坚果控制台 App（自研设置与遥控工具）

针对 JMGO M6（Android 7 / mt5863）的自研 Android 应用，一个 APK 同时提供
**本机模式**（在投影仪上替代原生设置界面）与**遥控模式**（在手机上遥控投影仪）。
源码位于本仓库 [`app/`](../app/)，由 GitHub Actions 自动构建（纯 Java/Kotlin，无原生库，
**单一 universal APK 适配全部架构**）。

## 1. 功能总览

### 本机模式（投影仪端）
- **一般设置**：光机亮度（0–100，带最低亮度阈值保护）、对比度、图像模式、自动梯形校正、
  投影方式（正投/吊装/背投/吊装背投）、开机自动对焦、声音模式、媒体音量/静音、信号源、
  定时关机、一键自动校正/对焦。
- **高级设置**：数码变焦、手动梯形校正、画面比例、开机默认信号源、SPDIF、声音输出通道、
  低功耗模式、蓝牙工作模式（只读）。
- **系统设置**（对齐官方桌面设置项，见 [settings-inventory.md](settings-inventory.md)）：
  - **无线网络**：开关、扫描附近 Wi-Fi、连接/保存、添加网络（标准 `WifiManager`）；
  - **蓝牙**：开关、扫描、配对（`BluetoothAdapter` + `createBond`）；
  - **系统升级**：检查更新、打开官方 `com.jmgo.update` 在线/本地升级、还原出厂
    （`com.jmgo.systemapi.SettingService` 事务码 7/8/2，见 [settings-inventory.md](settings-inventory.md) §4）；
  - **一键清理**：清理系统内存、应用缓存、无用安装包（事务码 42/33/34/35）；
  - **风扇管理**：自动档 / 1 档 / 2 档 / 3 档（`get/set(0,112)`）；
  - **语言和输入法**：系统语言（中文简/繁、英文）与默认输入法（事务码 1/9）；
  - **电源管理**：仅关闭光源（`set(0,120/121,0)`）、重启、关机（事务码 20/12）；
  - **关于设备**：型号、SN、系统/DLP/MCU 版本、内存、存储、MAC。
- **实验室设置**（默认隐藏）：
  - 解锁方式：遥控器按键序列 **上上下下左右左右 OK**，或快速连点「实验室解锁状态」行 7 次
    （见 应用设置）。重新上锁后入口再次隐藏。
  - 内容：RGB 增益（数组 109）、进入工厂模式、恢复默认设置、陀螺仪校准、立即关机、
    DLP/MCU 版本、SN、电池电量、供电状态。
  - **每一项操作前都有高风险二次确认**。
- **安全机制**：
  - 光机亮度永不写 0（最低亮度阈值可在应用设置中调整，默认 8）；
  - 可能导致黑屏/画面异常的设置（投影方式、梯形、信号源、画面比例、数码变焦、低功耗等）
    应用后弹出 **15 秒倒计时确认框**，超时不确认自动恢复原值。

### 遥控模式（手机端）
- **连接设备**：UDP 9101 局域网自动发现 + 手动 IP 直连，保存多台投影仪。
- **遥控面板**：方向键/确定（触摸板支持滑动与点击）、返回/主页/菜单、音量±/静音、电源、
  文本输入（commitText）、坚果键/一键3D/手动对焦±/设置等键（枚举值见 [remote-control.md](remote-control.md) §4；
  对焦键在不支持电子调焦的机型（如 M6）上自动置灰并拦截提示）。
- **工具箱**（截图使用 ADB，其他扩展功能按需连接远程助手）：
  - 光机亮度滑块（实时读取范围与当前值，阈值保护）；
  - 截取投影仪画面（保存到手机）；
  - 推送安装 APK（选择手机中的 APK → 上传到投影仪静默安装）；
  - 一键重置安装数量限制（清除系统安装器数据，详见 [install-limit.md](install-limit.md)）；
  - 远程文件管理（浏览投影仪目录、下载文件到手机、从手机上传文件）。

- **界面（Android 原生 Material Design 3 暗色）**：
  - **启动画面**：AndroidX SplashScreen（core-splashscreen），图标 + 深色底，随后无缝进入主页；
  - **侧边栏（NavigationView）**：模式切换（本机/遥控，单选高亮）、页面导航、实验室入口解锁后显示；
  - **底栏（BottomNavigationView）**：仅本机模式显示主页/一般/高级/系统/设置。遥控模式通过首页功能卡片进入各页；
  - **设计系统**：M3 暗色 tonal 色板（琥珀金主色 + 柔青点缀）、16/18dp 圆角卡片、分区标题
    （label-large 全大写灰字）、按压涟漪反馈、图标圆底（46dp 浅色圆）承载矢量图标；
  - **响应式**：竖屏（手机）单栏列表；横屏/宽屏（投影仪/平板/TV）双栏卡片，遥控面板双窗格（左触控板+D-pad、右功能键）。

## 2. 安装与使用

### 2.1 选择哪个 APK

CI/Release 中产出两个 APK（均使用与官方 ROM 相同的 AOSP testkey 平台签名）：

| 文件 | 用途 | 说明 |
|---|---|---|
| `JMGOControl-x.y.z-system.apk` | **投影仪**（本机模式 + 远程助手） | 声明系统级权限；在投影仪上与平台证书匹配 → 授予 INSTALL_PACKAGES、截屏、注入按键等 |
| `JMGOControl-x.y.z-standard.apk` | **手机**（遥控模式） | 不含系统级权限声明；普通 App |

> 两者同签名，可互相覆盖升级（同 applicationId）。

### 2.2 安装

1. 从 Releases 或 Actions 构件下载 APK；
2. 投影仪：U 盘拷贝后用文件管理器安装（或 `adb install -r JMGOControl-x.y.z-system.apk`）；
3. 手机：直接安装 `standard` 变体；
4. 首次启动时，触屏手机默认进入遥控模式。电视、无触摸屏设备和识别出的 M6 会显示模式选择，可选择「本机模式」。已有模式偏好会保留，也可在侧栏或应用设置中切换（见 `home/MainActivity.onCreate`）；
5. 如需工具箱扩展功能，投影仪端进入 应用设置 → 开启「远程助手服务」，记下 PIN；
6. 手机端点「工具箱 → 连接远程助手」，用数字键盘输入 6 位 PIN。切换到其他投影仪或删除当前设备后需重新输入。

### 2.3 权限说明

- 投影仪首次进入本机模式会请求存储权限（远程文件管理/APK 推送需要）；
- system 变体额外声明：INSTALL_PACKAGES、READ_FRAME_BUFFER、INJECT_EVENTS、
  WRITE_SECURE_SETTINGS、REBOOT 等（平台签名自动授予，无需手动授权）；
- 远程助手无云端依赖，仅在局域网内使用 PIN 鉴权；请勿在不受信任的网络中开启。

## 3. 构建

- 本机无 Android 环境也可构建：推送到 `main`（改动 `app/**`）自动触发
  [Build APK](../.github/workflows/android.yml) 工作流；
- **双端发布**：确认两端版本号后，从已推送的提交创建新标签并推送（例如 `git tag app-v0.11.0`，再执行 `git push origin app-v0.11.0`）。无需提前在网页创建 Release；
- [Build APK](../.github/workflows/android.yml) 的 `ios` 任务调用 [iOS Core](../.github/workflows/ios.yml)，与 Android 并行构建同一标签。两端成功后，`release` 任务校验产物并创建 GitHub Release，附上 `standard.apk`、`system.apk`、按 iOS 实际版本命名的 `unsigned.ipa` 和 `SHA256SUMS.txt`。IPA 安装前需自行签名；
- **发布演练**：在 Actions → Build APK → Run workflow 勾选 `preview_release`，或执行 `gh workflow run android.yml --ref main -f preview_release=true`。成功后可下载 `release-preview` 核对四个附件，不会创建标签或发布版本；
- 工作流会拉取 AOSP 公开 testkey 并与仓库内 `artifacts/certs/testkey.x509.pem`
  做公钥比对，确保与官方 ROM 平台证书一致后才签名；
- 手动本地构建：`cd app && gradle assembleStandardRelease assembleSystemRelease`
  （需 JDK 17 + Android SDK 34；APK 为未签名产物，用 `apksigner` + testkey 签名）。
- 最低支持 **Android 6.0（API 23）**（官方固件为 Android 7.0/API 24）；无原生库，单 APK 适配 arm64/arm32/x86_64。

## 3.1 源码模块结构（feature-first 多级分包）

Kotlin 源码按「功能模块 → 通用组件」组织，每个功能独立成模块，便于按模块修复/扩展：

```
com.gujiangjiang.jmgocontrol/
├── App.kt                       # Application（per-app locale 初始化）
├── core/                        # 跨功能公共基础（AppPrefs/BaseActivity/Locale/Lab 解锁）
├── threading/                   # 主线程投递 + 生命周期守卫（onUi/postUi）
├── ui/                          # 通用 UI 组件（RowBuilder/About/Dialogs/Formatters/Ui.span）
├── systemapi/                   # 官方 SettingService 绑定客户端（SettingApi + SettingBinder）
├── holatek/                     # 本机 HolatekOSManager 反射封装（HolatekApi + 命令码）
├── home/                        # 主界面与模式选择（MainActivity/ModeSelectActivity/HomeEntry）
├── settings/
│   ├── LocalSettingsActivity.kt # 一般/高级/实验室页（spec 驱动）
│   ├── spec/                    # 设置项清单（SettingSpec/SettingsPages）
│   ├── appsettings/             # 应用设置
│   └── system/                  # 系统设置：wifi/bluetooth/update/clean/fan/language/power/device
├── remote/
│   ├── connect/                 # 连接与发现（RemoteConnectActivity/RemoteDiscovery）
│   ├── pad/                     # 遥控面板（RemotePadActivity/RemoteCapabilities）
│   ├── protocol/                # Anymote 协议（Anymote/AnymoteClient）
│   ├── toolbox/                 # 远程工具箱/文件管理（RemoteToolbox/RemoteFiles）
│   ├── session/                 # 远程会话共享（RemoteSession）
│   └── agent/                   # 远程助手 HTTP 客户端（AgentClient）
└── agent/
    ├── AgentService.kt          # 投影仪端远程助手服务
    └── http/                    # 极简 HTTP 协议解析（AgentHttp）
```

通用组件收纳了此前在多个 Activity 中重复的样板：`SettingBinder`（SettingService
绑定生命周期）、`Dialogs`（输入/确认对话框）、`onUi`（主线程守卫投递）、
`Formatters`（字节大小格式化）、`RemoteSession`（ip/name 与会话客户端工厂）。
新增功能只需在其对应子包下加一个独立模块，不需要改动整份代码。

## 4. 实现要点（与固件逆向结论的对应）

| 功能 | 依据 |
|---|---|
| 本机设置读写 | `android.app.HolatekOSManager` 反射（[settings-api.md](settings-api.md)） |
| 命令码/取值 | 实测命令表（[holatek-commands.txt](../artifacts/settings/holatek-commands.txt)） |
| 遥控协议 | Anymote（UDP 9101 发现 + TCP 9005，protobuf length-delimited，[remote-control.md](remote-control.md)） |
| 远程助手 | 自研 HTTP（9399，PIN 鉴权）+ UDP 9188 发现；截屏走 `SurfaceControl.screenshot`（系统权限） |
| 重置安装限制 | `pm clear com.android.packageinstaller`（[install-limit.md](install-limit.md)） |

## 5. 常见问题（FAQ）

**Q1：遥控面板点按键没反应？**
v0.2.0 存在一个已在 v0.2.1 修复的 Bug：Android 禁止在主线程写 socket，
发送被 `NetworkOnMainThreadException` 静默拦截，表现为“已连接但所有按键无效”。
v0.2.1 起所有发送走后台发送队列。

v0.2.5 修复了另一个真正导致“能发现、能收 sysconfig、但所有按键无反应”的 Bug：
`Anymote.keyMessage()` 把 `KeyEvent` 的字段号写反了（应为 字段1=keycode、字段2=action，
原实现是 字段1=action、字段2=keycode），设备端把按键全部忽略；同时修正了静音/坚果键/
一键3D/对焦± 的枚举值（不能直接用 Android keycode，见 remote-control.md §4）。
若仍无反应：确认右上角显示目标设备，且投影仪已开机并与手机处于同一局域网。

**Q2：工具箱提示连不上远程助手？**
遥控面板**不需要**在投影仪安装任何应用（直接使用官方预装遥控服务，与坚果官方
遥控器相同）。但工具箱的亮度 / APK 推送 / 文件管理 / 重置安装限制属于扩展能力，
官方协议中并不存在，必须在投影仪上运行本应用（system 变体、本机模式）并开启
「远程助手服务」后才能使用。投影仪端的 PIN 可以在 应用设置 → 远程助手服务 中查看。

**Q3：连接流程是什么样的？**
点「连接设备」可从「已保存的投影仪」「自动搜索」「手动连接」选择。无保存记录时自动搜索 9 秒，有记录时点「开始搜索」再扫描。iOS 左滑删除，Android 长按确认删除，删至空列表会重新搜索。连接成功后首页显示型号，列表显示 `IP（型号）`。

双端 `AnymoteClient.probe` 从 `sysconfig.product_model` 读取型号，`RemoteDiscovery.identify` 向目标 IP 单播查询厂商 SN（[协议字段](remote-control.md#2-设备发现udp-9101)）。搜索结果或手动 IP 连接成功后，`AppPrefs.remember` / `RemoteSession.swift` 以相同 SN 更新地址；无有效 SN 时只能按 IP 保存。单播未获应答时，可从搜索结果连接以补充 SN。旧版本仅保存 IP 和名称，首次需在设备地址仍有效时重连才能补齐身份。

实现见 `home/MainActivity.render`、`remote/connect/RemoteConnectActivity` 和 `remote/protocol/AnymoteClient.test`。两端沿用 [Apple TV 遥控器的设备选择流程](https://support.apple.com/zh-cn/108778)，iOS 26 的原生弹窗和本地网络权限见 [iOS 说明](../ios/App/README.md)。工具箱亮度指令取自 `shared/spec/commands.json` 的 `LUMINANCE`，Android 端使用 `HolatekCmd`，可用 `python3 tools/verify_shared_spec.py` 校验。

**Q4：界面语言？**
应用设置 → 通用 → 语言，可选 跟随系统 / 简体中文 / English。
实现说明：v0.2.3 起采用「双保险」——AppCompat 官方 per-app locale 向下兼容实现
（`AppCompatDelegate.setApplicationLocales`，API 14+ 可用，配合 manifest 中必须声明的
`AppLocalesMetadataHolderService`）+ BaseActivity 注入 Locale 兜底。
语言项右侧会显示当前实际生效的区域（如 `English · en`），便于核对。

**Q5：实验室解锁了但主界面没有入口？**
「实验室设置」是**本机专属**功能（直接读写投影仪硬件参数），只在**本机模式**下出现在主界面。
v0.2.2 起在遥控模式下若已解锁，主界面会显示实验室入口，点击可一键切回本机模式并打开。

**Q6：界面版本与适配？**
投影仪官方最后固件为 Android 7.0（API 24）；应用 minSdk 已降至 23（Android 6.0），
兼容更早批次的设备。布局针对手机竖屏与投影仪/平板横屏分别优化：横屏/宽屏下
主页、设备列表、文件列表自动变为双栏，遥控面板为左侧触控板+D-pad、右侧功能键的双窗格。

## 6. 风险与限制

- 实验室设置为工厂级参数，误操作可能影响设备稳定；应用已做二次确认，仍请谨慎；
- 部分未实测命令（画面比例枚举序、定时关机单位等）以真机读回值为准，文档中已标注；
- 遥控面板的「对焦±」按投影仪能力自适应：连接后根据 sysconfig.device（ro.product.device）
  按设备端 `isSupportFocus()` 同一套判据判定（JmGo M6 / mt5863 等不支持电子调焦），
  不支持时按钮置灰，点击拦截并提示「该投影仪不支持电子调焦」；其它坚果投影仪默认保留可用。
  「一键3D」「坚果键」「静音」等已验证可用（见 remote-control.md §4）。
