# 坚果遥控与坚果投影管家

Android 手机安装 `client`，投影仪安装 `server`。两份 APK 分别编译，启动后直接进入各自首页。iPhone 和 iPad 使用 [iOS 客户端](../remote/ios/App/README.md)。基本遥控使用 M6 预装的 GoogleRemote 服务，无需额外安装。

iOS 6 的 iPhone、iPod touch 和 iPad 另有 [Classic 版](../remote/ios-legacy/README.md)，提供按键、触控板、鼠标和文字输入，基本遥控无需 ADB、管家或 PIN。`0.2.0 (3)` 的「工具箱」通过授权 ADB 5555 提供设备状态、静态截图与导出、应用管理、文件管理及实时日志，无需管家或 PIN。实现见 `remote/ios-legacy/App/JMTools.m`；单文件传输上限 32 MiB，应用列表显示包名，修改用户应用、删除文件和安装 APK 均需确认。下文的实时视频、扩展工具和高级设置适用于现代客户端。

Classic `0.2.1 (4)` 的遥控输入在未连接时不再自动弹出设备选择，方向键及按钮仍保留本地按压反馈，点击触控板／鼠标板不发送命令。连接请点顶部「设备」或状态窗，见 `remote/ios-legacy/App/JMPad.m` 的 `available`。选择页默认显示搜索图标，点图标才广播扫描；结果在中间列表滚动，底部固定手动连接输入，键盘出现时上移，不被搜索结果挤占（`JMPicker.m`、`JMLayout.h`）。

## 1. 功能总览

### server（投影仪端）
**文件管理**：`FilesActivity` 在主共享存储内浏览。选中条目可进入文件夹、查看属性、重命名、复制、剪切或确认永久删除；顶部「文件操作」可新建文件／目录、粘贴或取消选择，返回键回上级。`LocalFiles` 排除根下 Android 目录和符号链接，不覆盖重名项，粘贴可改名。剪切在粘贴时才移动。目录复制或递归删除中断可能留下部分结果。Android 11+ 需用户在系统设置授予管家所有文件访问权，权限作用于整个管家进程，包括已启用的远程助手；仅在可信网络使用。

**应用管理**：首页可按全部、系统、非系统应用筛选，查看包名、状态和系统详情，启动有入口的应用。`AppsActivity` 请求包可见性；停用／启用第三方应用需要系统授予组件管理权限，拒绝时转到应用详情。系统应用交给系统详情页管理，管家自身不提供停用或卸载快捷操作。卸载第三方应用会请求系统确认。

**系统设置**：`SystemSettingsActivity` 提供光机亮度、风扇、屏保、主题壁纸和自启动。亮度和风扇需要 Holatek。已获 `WRITE_SECURE_SETTINGS` 的兼容管家可调整屏保开关、休眠／底座触发条件及已安装的 Dream 服务，否则尝试系统页面。坚果主题壁纸进入官方设置后再选择。自启动仅列第三方开机广播接收器，切换需要组件管理权限，可能影响该组件的其他功能。以上本机操作无需手机或远程助手。

**图像设置与信号源（0.18.0 起）**：兼容 Holatek 的设备首页可直接进入两页。图像页集中亮度、宽高比、数字变焦、自动和手动梯形、投影模式（正投、吊装正投、背投、吊装背投）及画质选项。变焦和手动梯形仅在固件给出有效上下限时可调。M6 当前及开机信号源只列本地、HDMI 1、HDMI 2；即时切源需在 15 秒内确认保留。

手机「高级设置」在 PIN 连接后根据 `displayPages` 显示分组。M6 1.0.53 返回 `displayControls` 后，可在手机查看当前值、选定新值，在投影仪弹窗确认；有倒计时的项目需再确认保留。调整后在手机点刷新。没有枚举数据时打开对应行，用遥控面板调整。旧管家保留原入口。实现见 `AgentService.buildInfo`、`SettingsPages.shortcut` 和 `LocalSettingsActivity.confirmProposal`。

**远程推送（0.17.0 起）**：在首页打开「远程推送」，手机或电脑连接同一可信局域网，在浏览器输入完整的 `http://内网IPv4:端口`，填写屏幕上的 6 位验证码，选择单个已签名 APK（最大 256 MiB），点「上传并安装」。请保持推送页在前台。无需 ADB 或远程助手 PIN。验证码输错 5 次后需刷新；刷新、退出或成功接收后，原地址失效。HTTP 未加密，请勿在公共网络使用。

网页（`server/assets/push.html`）的「选择 APK 安装包」区域会显示文件名和大小，上传前可再次点击更换文件。上传时显示进度，传输结束后显示校验状态。

`push/PushActivity.kt` 和 `PushServer.kt` 使用当前 Wi-Fi 或以太网私有 IPv4 的临时端口。`ApkTransfer.kt` 检查接收长度、清单、ZIP 条目长度与 CRC（展开总量最多 1 GiB），再由 `PackageManager` 解析包和签名信息。校验通过后通过只读 `FileProvider` 调起系统安装器。请核对来源并按系统提示确认；Android 8+ 可能需允许管家安装未知应用。校验无法保证应用安全，安装结果仍受系统签名、兼容性及固件安装限制影响。安装器返回后删除临时包。

普通 Android 手机也可打开管家。`settings/system/Platform.kt` 检查坚果 `SettingService`，缺失时清理、升级、语言、输入法和电源页提供 Android 设置入口，具体页面取决于厂商，缺少对应入口时尝试系统设置首页。普通应用不能代替系统清除其他应用缓存、重启或恢复出厂。

首页「关于管家」和「应用设置 → 关于」均进入 `home/AboutManagerActivity.kt`，显示当前版本、构建号、作者、功能简介和包名，可打开项目主页。查看硬件及固件信息，请从首页或系统设置进入「设备详情」。

0.16.0 界面预览（Robolectric Android 14 原生渲染，无坚果服务）：[横屏深色首页](images/manager-wide.png) · [手机浅色首页](images/manager-phone.png) · [系统设置](images/manager-settings.png)。以下功能清单包含 M6 专用入口。

- **画面与声音**：M6 1.0.53 光机亮度（自动、低、中、高）、对比度、图像模式、自动梯形校正、
  投影方式（正投/吊装/背投/吊装背投）、声音模式、媒体音量/静音、信号源、
  定时关机、一键自动校正/对焦。M6 隐藏开机自动对焦；无 Holatek 服务时该页改为「媒体声音」，只保留音量与静音。
- **高级设置**：数码变焦、手动梯形校正、画面比例、开机默认信号源、SPDIF、声音输出通道、
  低功耗模式、蓝牙工作模式（只读）。M6 1.0.53 开机信号源与工具箱一致，仅提供本地和 HDMI 1/2。
- **操作方式**：`LocalSettingsActivity.build` 按图像、投影校正、声音输出、信号源与电源分组。滑条可触摸拖动或用遥控左右键调整，松开后提交。`syncAudio` 在页面前台每 250 毫秒检查媒体音量和静音状态，操作音量滑条期间暂停回填滑块。实验室优先展示只读状态，再列校准和高风险操作。
- **系统设置**（对齐官方桌面设置项，见 [settings-inventory.md](settings-inventory.md)）：
  - **无线网络**：点击扫描时申请精确位置权限，Android 9+ 还需开启系统定位。`WifiSettingsActivity.render` 将扫描结果放在操作卡片下方的「附近网络」列表，分列显示网络名称、加密方式和信号强度。扫描限流或 15 秒未收到结果会提示，缓存单独标注。Android 10+ 由系统 Wi-Fi 页面开关、添加和连接网络；旧系统保留本机连接入口；
  - **蓝牙**：Android 12+ 使用系统蓝牙设置；旧版本在发现设备时申请定位权限，使用 `BluetoothAdapter` + `createBond`；
  - **系统升级**：检查更新、打开官方 `HolaUpdateActivity`、还原出厂（事务码 7、2）。管家未直接调用事务 8 刷包；本地升级需从官方页面进入；
  - **一键清理**：显示可用空间；确认后请求结束后台任务和清缓存（42/33）。请求提交不代表已释放指定空间，不删除安装包；
  - **风扇管理**：自动档 / 1 档 / 2 档 / 3 档（`get/set(0,112)`）；
  - **语言和输入法**：系统语言（中文简/繁、英文）与默认输入法（事务码 1/9）；
  - **电源管理**：M6 1.0.53 可切换下文的桌面电源标识。另有仅关闭光源（`set(0,120/121,0)`）、重启、关机（事务码 20/12）；
  - **设备详情**：型号、Android 与系统构建、内存、存储；可用时显示 SN、DLP/MCU 版本。不读取受限的蓝牙地址。
- **实验室设置**（默认隐藏）：
  - 从 0.17.1 起，在「关于坚果投影管家」中连续点击版本／作者区域 **8 次**，也可聚焦后连按遥控器确认键。前 3 次无提示，第 4～7 次提示剩余次数，兼容设备第 8 次直接进入实验室。相邻点击间隔超过 2 秒或离开页面会重新计数（`AboutManagerActivity.onVersionClick`、`onPause`）。
  - 首页和应用设置不再增加入口，旧版解锁状态和方向键序列不再生效。0.17.2 起，第 8 次点击时 `AboutManagerActivity` 先调用 `HolatekApi.create`。无法识别为兼容的坚果投影仪时弹窗提示，关闭后停留在关于页。`LocalSettingsActivity` 也会校验高级设置和实验室入口，包含远程助手打开的高级设置。普通设备仍可调节媒体音量。
  - 内容：RGB 增益（数组 109）、进入工厂模式、恢复默认设置、陀螺仪校准、立即关机、
    DLP/MCU 版本、SN、电池电量、供电状态。
  - **每一项操作前都有高风险二次确认**。
- **安全机制**：
  - M6 1.0.53 写入亮度 `0` 表示自动；值 `4` 为用户模式，仅识别。其他版本 M6 只读，非 M6 的滑条才使用最低亮度保护（`LocalSettingsActivity.build`）；
  - 可能导致黑屏/画面异常的设置（投影方式、梯形、信号源、画面比例、数码变焦、低功耗等）
    管家读取原值后才会应用，随后弹出 **15 秒倒计时确认框**。可立即恢复；超时或未确认便离开页面时尝试恢复并回读。进程被强制结束时无法保证回退。此机制不覆盖手机工具箱的 ADB 写入。
- **投影仪首页**：`home/MainActivity` 按宽度和字体大小排成 1–4 列。横屏 `layout-land/item_entry.xml` 将图标和标题并排，副标题单独一行。风扇和设备详情在系统设置内。顶部显示型号、可用存储占比和助手开关。未检测到 Holatek 时隐藏图像、信号源、高级设置和风扇管理，提供媒体声音、蓝牙和语言快捷入口。

### client（手机端）
- **连接设备**：UDP 9101 局域网自动发现 + 手动 IP 直连，保存多台投影仪。
- **遥控面板**：方向键/确定（触摸板支持滑动与点击）、返回/主页/菜单、音量±/静音、电源、
  文本输入（commitText）、坚果键/一键3D/手动对焦±/设置等键（枚举值见 [remote-control.md](remote-control.md) §4；
  对焦键在不支持电子调焦的机型（如 M6）上自动隐藏）。
- **投影仪设置**：手机 `AdbTool.adjust` / `DirectADB.adjust` 在同一连接内只读取目标项、写入并回读确认，失败清除该项。管家本机 `LocalSettingsActivity` 和 `FanSettingsActivity` 直接调用 `HolatekApi.set`，无需 ADB；档位回读不能证明实际转速已经稳定。
- **加载顺序**：`ProjectorSettingsActivity` / `ProjectorSettingsView` 先显示固定行（`…` 读取中、`—` 无可用值），后台先读亮度、风扇、声音和开机源，另行加载屏保。点「开机自启动」进入独立页面后自动查询接收器。投影仪设置、自启动、文件、应用和已连接助手的高级设置均从右上角刷新当前页。
- **ADB 长连接**：`AdbLink` / `ADBLink` 为当前投影仪维护一条 ADB 连接。首次使用 ADB 功能时授权，之后遥控连接成功可对上次授权地址预连接。切换或忘记当前设备时关闭连接。调档检查、写入和回读绑定同一连接；中断的操作不会在新连接上继续，请先核对结果。
- **Android 0.20.0 / iOS 0.7.0**：后台保留套接字，回前台主动探测。断线按 1、2、4 秒间隔自动重试，期间遥控页顶部显示进度，工具页遮罩阻止交互（Android 12+ 支持模糊，旧版降低亮度）。三次失败或授权、密钥错误时可重试或退出至连接首页，保留设备记录。见 `RecoveryOverlay`、`MainActivity.onResume` 和 iOS `ContentView`、`RemoteDeviceModel.exitDevice`。
- **工具箱**：通过已授权的 ADB 截图、浏览和传输 `/sdcard` 文件（单文件上限 128 MiB，上传及复制会检查同名目标，Android 新建目录使用 `mkdir`）、查看实时日志、管理应用。`AdbLogsActivity` / `AdbLogsView` 进入即采集，每 350 毫秒检查更新，按接收顺序从旧到新排列，实时跟随底部；点停止后可翻阅和选择历史。日志按缓冲区、最低级别和关键词筛选，保留最近 400 行，清空只影响本页，导出仅包含筛选结果。
- **远程文件管理**：卡片式文件列表，长按可删除/重命名/复制，底部栏可新建文件夹、粘贴到当前目录（同目录复制自动生成 `(copy)` 名）、上传与刷新。路径限定在 `/sdcard` 下。
- **截图**：优先使用同一 IP 最近 3 秒的预览帧；回退到 ADB 取图时显示可取消的进度弹窗。成功后预览缩略图，PNG 存入「坚果遥控器」相册。
- **应用管理**：可按包名或已加载的应用名筛选。显示应用名称、图标、包名、版本、大小和安装时间，安装 APK。名称与图标由投影仪助手（`/apps`，需 server 0.15.0+，见下文）提供；助手不可用或未配对时退回仅显示包名。对用户应用可启用、停用、清空数据或卸载，操作前核对包名与投影仪 IP。系统应用和本项目应用在详情页只读。实现见 `AdbTool.kt`、`ADBTools.swift`。
- **安装管理**：APK 安装在「工具箱 → 应用管理」，[重置安装数量限制](install-limit.md)在工具箱内单独确认。两项都使用 ADB，分别见 `AdbTool.kt` 和 `ADBTools.swift`，不需要 root 或助手连接。重置将清除安装器的全部应用数据。
- **外观**：应用设置可选择跟随系统、浅色或深色，见 `Appearance.kt` 和 `JMGOControlApp.swift`。

- **遥控与画面**：在方向键、触控板、鼠标间切换，支持全屏遥控、画中画和状态刷新。方向键/触控板/鼠标共用固定高度内容区，切换不跳动。详见[操作和真机验收](remote-preview.md)。
- **投影仪设置**：工具箱直连 ADB，可在 M6 1.0.53 调整亮度、风扇、声音、开机信号源、系统屏保及第三方开机接收器。每次修改在单条 ADB 连接内完成「写入 + 按需回读」，只重读受影响的状态，反馈更快。具体范围见[功能对照](settings-inventory.md)。
- **高级设置**：管家 0.13.0+ 的 `/info` 返回 `settingsPages` 能力，PIN 鉴权后通过 `POST /settings/open?page=...` 在投影仪打开对应页面，再用手机遥控。

### 拆除电池的 M6：桌面电源标识

Android 0.22.0 / iOS 0.9.0 起。仅适用于 `JmGO_M6` 1.0.53。先由机主手动部署一次[开关版桌面库](m6-power-label.md)并让桌面加载新库。原版和旧固定版均无法切换，App 不安装系统补丁。

- **手机**：在「更多 → 工具箱 → 投影仪设置」点「桌面电源标识」。Android 点整行，iOS 点开关。需要投影仪授权网络 ADB，无需管家或 PIN。`ProjectorSettingsActivity` 和 `ProjectorSettingsView` 调用现有的 `adjust`，只接受 0/1，操作后回读。连接中断请刷新核对。
- **管家**：在「系统设置 → 电源管理」选中「桌面电源标识」按确认。`PowerSettingsActivity` 和 `PowerLabel` 使用管家已有的共享存储权限，无需 ADB 或远程助手。权限不足时先点该行授权，再操作开关。
- **效果**：两边读写同一个空目录。默认关闭，开启后仅在供电码 2、电量 0% 时将官方桌面红框和百分比换成「电源」。关闭恢复原显示。切换后回到桌面等电量刷新；在另一端查看时，刷新手机页面或重新进入管家电源页。回读确认的是保存的选择，实际画面需另行核对。不会修改电量、控制供电或覆盖播放器。

## 2. 安装与使用

### 2.1 选择哪个 APK

CI/Release 中产出两个 APK（均使用与官方 ROM 相同的 AOSP testkey 平台签名）：

| 文件 | 用途 | 说明 |
|---|---|---|
| `JMGOControl-x.y.z-server.apk` | **投影仪**（本机管理 + 远程助手） | 声明系统级权限，实际授权取决于系统签名和策略 |
| `JMGOControl-x.y.z-client.apk` | **手机**（客户端） | 不含系统级权限声明；普通 App |

> 从 0.12.0 起，`client` 保留 `com.gujiangjiang.jmgocontrol`，`server` 使用 `com.gujiangjiang.jmgocontrol.server`（见 `remote/android/app/build.gradle`），两者可共存。新服务端不会覆盖旧包或迁移偏好。升级前关闭旧版远程助手，避免端口冲突，再打开青蓝色图标的新版管家，重新设置并配对。

### 2.2 安装

1. 从 Releases 或 Actions 构件下载 APK；
2. 仅需本机管理或手机高级设置时，在投影仪安装 `server`（U 盘或手机工具箱安装 APK）；
3. 手机：直接安装 `client` 变体；
4. 在手机端搜索设备或输入投影仪 IP；
5. 如需高级设置，投影仪端进入 应用设置 → 开启「远程助手服务」，记下 PIN；
6. 手机端点「更多 → 高级设置 → 连接远程助手」，用数字键盘输入 6 位 PIN。切换到其他投影仪或删除当前设备后需重新输入。

#### Android 13 手机停在「正在安装」

先确认下载的是 `*-client.apk`，将文件的 SHA-256 与同一次构建的 `SHA256SUMS.txt` 对照。若不一致，请重新下载。若一致，打开 Google Play 商店 → 头像 → Play 保护机制，查看扫描状态与警告，检查网络连接。建议保持扫描开启；如有风险警告，请暂停安装并核实来源。

本次用户在同一台 Android 13 手机上实测：0.13 可全新安装和升级，0.15、0.16 仅升级成功，0.17 两种方式都停在「正在安装」。关闭 Play Protect 应用扫描后各版本均能安装。这个对照提示安装等待与扫描流程有关；具体阻塞点仍需安装日志确认。再次遇到时，请记录手机型号、系统版本、安装入口、全新或升级安装、扫描提示和发生时间。

曾将卡顿归因于重复执行 `zipalign` 导致签名块损坏。复核 `59a1f33` [修改前](https://github.com/gujiangjiang/JMGO_M6/actions/runs/51757942998)和[修改后](https://github.com/gujiangjiang/JMGO_M6/actions/runs/51759070367)的 0.15.0 客户端，两个 APK 的 SHA-256 均为 `bc9c492325bd179cf3b2cec9d452014639003dc3369ec5fc3d8417839aeaa54f`，签名块首尾长度字段均为 4088，v2、v3 签名均验证通过。这两份产物不支持原先的判断。

### 2.3 权限说明

- Android 10 及以下首次打开管家会请求存储权限。手机工具箱的文件传输、安装和重置单独使用 ADB 授权；
- `server` 额外声明 INSTALL_PACKAGES、READ_FRAME_BUFFER、INJECT_EVENTS、WRITE_SECURE_SETTINGS、REBOOT 等，声明不代表已获授权；
- 远程助手无云端依赖，仅在局域网内使用 PIN 鉴权；请勿在不受信任的网络中开启。

## 3. 构建

- 推送到 `main` 且改动 `remote/android/**`、`remote/shared/**`、`remote/tools/**` 或 Android 工作流时自动触发
  [Build APK](../.github/workflows/android.yml) 工作流；
- **双端发布**：核对两端独立版本后推送新的 `app-v<Android 版本>` 标签；无需提前创建 Release；
- [Build APK](../.github/workflows/android.yml) 的 `ios` 任务调用 [iOS Core](../.github/workflows/ios.yml)，与 Android 并行构建同一标签。两端成功后，`release` 任务校验产物并创建 GitHub Release，附上 `client.apk`、`server.apk`、按 iOS 实际版本命名的 `unsigned.ipa` 和 `SHA256SUMS.txt`。IPA 安装前需自行签名；
- **发布演练**：在 Actions → Build APK → Run workflow 勾选 `preview_release`，或执行 `gh workflow run android.yml --ref main -f preview_release=true`。成功后可下载 `release-preview` 核对四个附件，不会创建标签或发布版本；
- 工作流会拉取 AOSP 公开 testkey 并与仓库内 `artifacts/certs/testkey.x509.pem`
  做公钥比对，确保与官方 ROM 平台证书一致后才签名；
- `Build APK` 对签名后的 `client` 和 `server` 分别执行 `zipalign -c -v 4` 只读检查 4 字节对齐，并用 `apksigner verify --verbose --print-certs` 输出签名方案和证书信息。任一检查失败都会中止构建，不上传 APK；
- 手动本地构建：`cd remote/android && gradle assembleClientRelease assembleServerRelease`
  （需 JDK 17 + Android SDK 34；APK 为未签名产物，用 `apksigner` + testkey 签名）。
- 管家页面回归：在 `remote/android` 运行 `gradle :app:testServerDebugUnitTest`。`ManagerTest` 使用 Robolectric 模拟无坚果服务的 Android 7 和 14，检查页面创建、显示和关闭，以及 Wi-Fi 定位提示、同名网络去重与缓存标记。首次运行需下载测试依赖，无法替代投影仪实测。
- 从仓库根目录运行 `python3 remote/tools/check_android_ui.py`，分别检查两个变体的 XML、字符串、图片、颜色、布局引用和 Kotlin 括号，并拦截将主题属性当作图片资源加载、零长度位图解码等错误。完整编译仍需 Android SDK。
- 最低支持 **Android 6.0（API 23）**（官方固件为 Android 7.0/API 24）；无原生库，单 APK 适配 arm64/arm32/x86_64。

## 3.1 源码与共享资源

`remote/android/app/build.gradle` 以 `dist` 区分源码集：

- `remote/android/app/src/client`：手机首页、发现与连接、遥控、画面、状态及工具箱。
- `remote/android/app/src/server`：管理首页、系统设置、实验室、系统服务绑定与远程助手。
- `remote/android/app/src/main`：语言选择、关于、Material 3 弹窗、基础组件、主题与 Holatek 命令码。两端分别声明入口、权限、偏好和应用设置。
- `remote/shared/artwork`：启动图标和遥控功能图标 SVG，运行 `python3 remote/tools/render_app_icon.py` 更新 Android 矢量图和 iOS 资源。桌面图标保留深色底板，首页和关于页使用透明前景（`ic_projector_mark` / `ProjectorLogo`）。
- `remote/shared/i18n/messages.json`：中英文文案。修改后运行 `python3 remote/tools/render_languages.py`，生成两份 APK 各自使用的字符串和 iOS 权限文案；iOS 界面通过 `Models/Language.swift` 直接读取包内 JSON。提交前运行 `python3 remote/tools/render_languages.py --check`。

## 4. 实现要点（与固件逆向结论的对应）

| 功能 | 依据 |
|---|---|
| 本机设置读写 | `android.app.HolatekOSManager` 反射（[settings-api.md](settings-api.md)） |
| 命令码/取值 | [框架字段记录](../artifacts/settings/holatek-commands.txt)、[固件与读数核对](settings-api.md)；双端 ADB 命令由 `remote/tools/render_adb_tools.py` 生成 |
| 遥控协议 | Anymote（UDP 9101 发现 + TCP 9005，protobuf length-delimited，[remote-control.md](remote-control.md)） |
| 远程助手 | HTTP 9399（PIN 鉴权）和 UDP 9188 发现；手机画面与截图走 ADB，独立于助手的 `/screenshot` 接口 |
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
若仍无反应：确认顶栏中间显示目标设备，且投影仪已开机并与手机处于同一局域网。

**Q2：工具箱和高级设置分别需要什么权限？**
基本遥控使用预装服务。工具箱需要在投影仪上授权网络调试，详见[连接说明](remote-preview.md)。高级设置需要在投影仪安装 `server` 并开启「应用设置 → 远程助手服务」，配对时输入该页显示的 PIN。

**Q3：连接流程是什么样的？**
点「连接设备」可从「已保存的投影仪」「自动搜索」「手动连接」选择。无保存记录时自动搜索 9 秒，有记录时点「开始搜索」再扫描。iOS 左滑删除，Android 长按确认删除，删至空列表会重新搜索。连接成功后首页显示型号，列表显示 `IP（型号）`。

双端 `AnymoteClient.probe` 从 `sysconfig.product_model` 读取型号，`RemoteDiscovery.identify` 向目标 IP 单播查询厂商 SN（[协议字段](remote-control.md#2-设备发现udp-9101)）。搜索结果或手动 IP 连接成功后，`AppPrefs.remember` / `RemoteSession.swift` 以相同 SN 更新地址；无有效 SN 时只能按 IP 保存。单播未获应答时，可从搜索结果连接以补充 SN。旧版本仅保存 IP 和名称，首次需在设备地址仍有效时重连才能补齐身份。

Android 实现见 `home/MainActivity.render`、`remote/connect/RemoteConnectActivity` 和 `remote/protocol/AnymoteClient.probe`。iOS 本地网络和广播权限见 [iOS 说明](../remote/ios/App/README.md)。无法自动发现时可手动输入 IP。

**Q4：界面语言？**
应用设置 → 通用 → 语言，可选 跟随系统 / 简体中文 / English。
两端默认跟随系统，手动选择会保存在本机。Android 使用 `AppCompatDelegate` 和 `LocaleHelper`；iOS 使用 `@AppStorage("language")`。投影仪的系统语言另在系统设置中调整。

**Q5：在哪里打开实验室？**
在投影仪上打开「关于坚果投影管家」，连续点击版本／作者区域 8 次。退出后再次进入需要重新连点。手机高级设置不提供实验室入口。

**Q6：界面版本与适配？**
本仓库核对的 M6 1.0.53 为 Android 7.0（API 24）。Android 应用最低 API 23，固件专用功能另有型号和版本限制。iOS App 最低 iOS 26。

## 6. 风险与限制

- 实验室设置为工厂级参数，误操作可能影响设备稳定；应用已做二次确认，仍请谨慎；
- 部分未实测命令（画面比例枚举序、定时关机单位等）以真机读回值为准，文档中已标注；
- 遥控面板的「对焦±」按投影仪能力自适应：连接后根据 sysconfig.device（ro.product.device）
  按设备端 `isSupportFocus()` 同一套判据判定（JmGo M6 / mt5863 等不支持电子调焦），
  已知不支持的机型隐藏按键，未知机型保留按键。参见 `RemotePadActivity.updateFocusButtons` 和 iOS `RemotePadView`。
