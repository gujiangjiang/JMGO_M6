# M6 官方设置、投影管家与手机遥控功能对照

> §1–2 汇总官方资源和实机观察；§3 按 Android、iOS 源码核对实现，§4–5 记录固件接口。
>
> 证据来源：
> - 实机截图：桌面「设置」主页面及逐项子页面（历史临时文件，未入库）；
> - launcher 资源：`assets/res/language/zh-rCN.json`（键值）、`assets/res/main/setting_mainpage/*.png`（主页面图标）、
>   `assets/res/Json/setting_attribute_config.json`（按机型的可见项开关，`JmGO_M6` / `cvt_mt5863_cn_64_n`）；
> - launcher dex：`Lorg/cocos2dx/cpp/HolatekOSManagerHelper;`（Holatek 封装）、
>   `Lcom/jmgo/systemapi/ISettings$Stub$Proxy;`（系统杂项 AIDL 客户端）、
>   `Lorg/cocos2dx/cpp/OneKeyCleanHelper;`（一键清理）；
> - 系统框架：`/system/framework/arm64/boot-framework.oat` 内嵌 dex（`HolatekOSConfig`、`HolatekOSManager`、
>   `IHolatekOSService`）与 `/system/framework/oat/arm64/services.odex` 内嵌 dex（`HolatekOSService` 服务实现）；
> - `apks/SystemApi.apk` 反编译（`ISettings` AIDL 接口与事务码）。

## 1. 桌面「设置」入口与整体布局

入口：主界面右上角齿轮（`input tap 660 60`）→ 全屏设置页。864×480 分辨率，网格 6 列，分三组：

| 组 | 图标 | 说明 |
|---|---|---|
| **常用设置** | Wi-Fi / 蓝牙 / 信号源 / 坚果同屏 | `setting_mainpage` 中的 `wifi/bluetooth/signal/miracast` |
| **系统设置** | 电源 / 图像 / 声音 / 风扇 / 语言和输入法 / 关于本机 | `power/image/audio/fan/languageInput/aboutJmGo` |
| **通用设置** | 一键优化 / 开机启动 / 主题壁纸 / 屏幕保护 / 意见反馈 / 版本升级 | `oneKeyOptimize/auto_boot/theme/screenSaver/msg/versionUpdate` |

按机型的显示开关（`setting_attribute_config.json`，值为 `JmGO_M6` / `cvt_mt5863_cn_64_n` 均命中的项）：

- 显示：`setjson_funenter`（风扇入口，含 M6）、`setjson_shutlight`（仅关闭光源，含 M6）、
  `setjson_bluetoothenter`（蓝牙入口，含 M6）、`setjson_trapezoidenter`、`setjson_autotrapezoid`、
  `setjson_showdefaultsingal`、`setjson_kuangao`、`setjson_onlyhdmi`、`setjson_hdmitwo`、
  `setjson_snnumber`、`fengshan_three_and_auto`（三档+自动风扇，含 M6）。
- 隐藏：`setjson_noshowmac`（含 M6 → 关于设备里不显示 MAC）、`setjson_lightten/lightcmp/lightthree`（M6 不在列，
  实机图像页未显示亮度滑条；[服务使用亮度模式](settings-api.md)）、`setjson_opticalzoom`、`setjson_correctenter`、`setjson_openfocusauto`（M6 不在列）等。

## 2. 各设置子页逐项清单（实机截图核对）

### 2.1 Wi-Fi（`assets/res/setting/wifi`）
- 开启无线（开关）
- 显示当前连接的 Wi-Fi
- 选取附近 WIFI（扫描列表，含信号强度）
- 添加网络（输入 SSID）
- 有线网络连接时提示「请先断开有线网络再连接到 Wi-Fi」
- 底层：`WifiSettingHelper`（标准 `WifiManager`：扫描/连接/保存配置），非特殊通道。

### 2.2 蓝牙（`assets/res/setting/bluetooth`）
- 开启设备蓝牙（开关）
- 设备名称
- 可用设备 / 已配对设备、配对请求对话框
- 底层：launcher 内嵌 `com.jmgo.setting.bluetooth.*`（`LocalBluetoothManager`/`BluetoothEventManager` 等，
  即标准 `BluetoothAdapter` + `createBond` 流程）。
- 实机注意：本设备 `settings get secure bluetooth_on` = `null`、`global bluetooth_on` = `0`，
  系统 `Bluetooth Service not connected`（仅反映采样时状态，原因未确认）。

### 2.3 信号源（`assets/res/setting/signal`）
- 管家 0.18.0 `SettingsPages.shortcut` 的 `signal` 汇总当前和开机源；`image` 汇总亮度、比例、变焦、梯形、投影和画质。两端手机可经管家 PIN 定位对应行。M6 1.0.53 可提交 `m6DisplayChoices` 内的候选值，由管家提示确认。旧 `general` 和 `advanced` 保留。
- 当前信号源：本地 / HDMI1 / HDMI2（AV 依据 `setjson_av`，M6 不在列表 → 不显示）
- 开机默认项（`setjson_showdefaultsingal` 含 M6）
- 底层：`setInputSource(1,403)`、`setInputSourceDefaultSystemStartup(1,424)`（`HolatekOSManagerHelper`）。

### 2.4 坚果同屏（`setting_mainpage/miracast`）
- 实机点击后拉起 `com.hpplay.happyplay.aw`（乐播投屏）`WelcomeActivity` —— 桌面仅作入口，非设置项。

### 2.5 电源（`assets/res/setting/power`）
- 关机（`OnlyClosePower` 之外有 `restart_machine` = 重启）
- 定时关机（`TimeOff`/`count_down`；`HolatekOSManagerHelper.setShutdownTime` → `set(0,129,min)`）
- 仅关闭光源（`OnlyClosePower`，`setjson_shutlight` 含 M6；底层 `setDlpPowerState(false)` → `set(0,121,0)` + `set(0,120,0)`）
- 省电模式（`power_saving_mode`，仅部分机型）

**电池图标**：M6 1.0.53 的官方桌面 `JmGoOS.apk` 在 `JGTopInfoView::updateWifiAndBattery` 内刷新电量。另有 `ImageBrowser.apk`（实机 MD5 `8b34e00f15b032cd03c4e0b9928da1de`）提供独立的悬浮状态栏。`dumpsys window windows` 显示 `com.jmgo.imagebrowser` 拥有 `SYSTEM_ALERT_WINDOW`，`dumpsys activity broadcasts` 显示它监听 `android.intent.action.HOLATEK_SYSTEM_POWER_BATTERY_STATUS`。

`ImageBrowser.apk` 的 `classes.dex` 中，`StatusBarView$2.onReceive`（`0x8b848`）读取 `Battery_state` 和 `AC_DC_state`。`WMBroadcastReceiver.onReceive`（`0x8e1b8`）处理 `com.jmgo.statusbar.view` 和 `com.jmgo.statusbar.actionView`，`isShow` 控制整栏，可能连同时间、网络图标一起隐藏。未发广播测试，也未找到只替换电池图标的设置。供电读数见[设置 API §7](settings-api.md)。

**自研开关**：仅[开关版桌面补丁](m6-power-label.md)读取 `/sdcard/.jmgo-power/`。手机工具箱通过 `label` 操作，管家电源管理使用 `PowerLabel.checkOrSet`，均在确认型号、构建、桌面路径、库大小和代码块后才允许修改。原厂桌面只读查询返回 `label=2`（缺少开关版）。已进行离线开关测试，未在真机写入或验证渲染。

### 2.6 图像（`assets/res/setting/graphic`，含跨机型资源，M6 可见性见 §1）
- 亮度 / 对比度（`lightteness_contrast_ratio`、`contrast_ratio`）
- 宽高比（`aspect_ratio`：16:10/16:9/4:3）
- 数字变焦（`digital_zoom`，遥控器方向键缩放）
- 梯形矫正（自动/手动/自定义；`setjson_trapezoidenter`、`setjson_autotrapezoid` 含 M6；`custom_trapezium` 仅部分机型）
- 吊装模式 / 背投模式（`setHang` → `set(0,108,ordinal)`）
- 自动对焦设置（`correct_focus_set`，仅部分机型；`setjson_openfocusauto` 不含 M6）

### 2.7 声音（`assets/res/setting/sound`）
- 声音输出（`sound_out`）、声音模式（`sound_mode`）—— 仅部分机型
- 背景音乐（`background_music`）

### 2.8 风扇（`assets/res/setting/fan`，`fengshan_three_and_auto` 含 M6）
实机页面：**自动档 / 1 档 / 2 档 / 3 档**。
- 底层：`getFanSpeed/setFanSpeed` → `get/set(0,112)`（`DLP_CMD_FAN_SPEED`）。

### 2.9 语言和输入法（`assets/res/setting/language`）
- 语言设置（中文简体 / 英文，`setLanguageCommen(lang,country)`，事务码 1）
- 修改默认输入法（`setInputMethod(pkg)`，事务码 9）

### 2.10 关于本机（`assets/res/setting/about`）
- 关于设备：型号（`about_model`）、MAC 地址（M6 因 `setjson_noshowmac` 隐藏）、
  内存信息（可用/总共）、存储空间（可用/总共）、DLP 信息、SN（`setjson_snnumber` 含 M6）、版本号。

### 2.11 一键优化（`assets/res/setting/one_touch_optimize`）
- 体检得分（`onekey_optimize_desc_score`），三阶段清理：
  1. 清理系统内存（`onekey_optimize_cleanlist_1_key`）
  2. 清理应用缓存垃圾（`cleanlist_2_key`）
  3. 清理无用安装包（`cleanlist_3_key`）
- 底层：`OneKeyCleanHelper` + `ISettings` 的 `cleanAllTask`(42)/`clearAllAppCache`(33)/
  `countNeedClearAppBili`(35)/`queryToatalCache`(34)（事务码见 §4）。

### 2.12 开机启动（`setting_mainpage/auto_boot`）
- 管家 0.18.0 `AppsActivity` 通过 `queryBroadcastReceivers(BOOT_COMPLETED, GET_DISABLED_COMPONENTS)` 列出第三方组件，使用 `setComponentEnabledSetting` 切换。需系统授权，未真机写入。`SystemSettingsActivity` 用 `ACTION_DREAM_SETTINGS` 打开系统屏保；`dumpsys package com.jmgo.launcher` 确认 `android.settings.SETTINGS`，未确认主题子页独立 Intent。
- 自启动应用列表（`%d 个程序允许自启动`），逐个开/关。
- 底层：`setComponentEnable(pkg,component,enabled)`（事务码 29）。

### 2.13 主题壁纸 / 屏幕保护 / 意见反馈
- M6 1.0.53 `cmd package resolve-activity --brief -a android.settings.DREAM_SETTINGS` 返回 `No activity found`。管家 `SystemSettingsActivity.screenSaver/chooseDream` 在具备授权时提供本机开关与 Dream 服务选择，未在真机写入。`android.settings.SETTINGS -p com.jmgo.launcher` 解析到 `org.cocos2dx.lua.AppActivity`。
- 主题壁纸（`theme_skin`，精选/普通/自定义主题包，本地资源，无法简单经系统 API 移植）
- 屏幕保护（`screensaver`，屏保主题，`ISettings.getDreamInfos/setActiveDream`，§4 未列出这两个事务码）
- 意见反馈（`information_feedback`，上传到坚果服务器，与账号体系绑定）

### 2.14 版本升级（`assets/res/setting/sysupdate`）
- 系统升级（在线升级：检查更新 → 下载升级包 → 下载完提示继续安装 → 自动重启；实机进入
  `com.jmgo.update/.HolaUpdateActivity`，显示「当前已是最新版本」，含「下载升级 / 本地升级」按钮）
- 本地升级（U 盘根目录放升级文件）
- 还原出厂（`restoreFactory`，事务码 2）
- 底层：`com.jmgo.update`（`UpdateService`/`OtaUpgradeUtils`，在线地址 `http://jmgo.holatek.cn/server`）+
  `ISettings.updateOta(path)`（事务码 8）/ `hasUpdate()`（事务码 7）。

## 3. 当前应用覆盖范围

### 手机工具箱（Android 和 iOS）

通过网络 ADB 授权，独立于管家和 PIN。依据 [命令生成器](../remote/tools/render_adb_tools.py) 的 `guard`、`hardware`、`dreams`、`pages`、`bootList` 和两端 `AdbTool.kt`、`ADBTools.swift`。硬件、系统屏保和开机接收器操作核对型号 `JmGO_M6` 与构建号 `1.0.53`。

| 项目 | 实现和限制 |
|---|---|
| 光机亮度、风扇 | `0/100`、`0/112` 均提供自动、低、中、高。亮度 4 仅识别。详见[固件核对](settings-api.md)。 |
| 声音、开机信号源 | 声音模式、SPDIF、声音输出、开机默认信号源。即时切源由管家「画面与声音」提供。 |
| 开机启动 | 列出第三方应用的 `BOOT_COMPLETED` 接收器，按组件启停；不能涵盖应用的所有启动途径。 |
| Android 系统屏保 | 开关及休眠、底座触发条件。实际显示还需要有效的 Dream 服务。 |
| 官方页面 | Wi-Fi、配件配对、输入法、语言、升级、投屏打开相应应用页面。壁纸和坚果屏保主题仅打开桌面设置入口，再用遥控器选择。 |
| 应用管理 | 安装 APK、[重置安装限制](install-limit.md)均走授权 ADB。重置会清除安装器全部数据。 |

### 投影管家（Android server）

手机「高级设置」要求助手开启并通过 PIN 鉴权。`AgentService.kt` 的 `/info` 提供 `settingsPages`，`POST /settings/open?page=...` 接受以下六个页面名。页面显示在投影仪上，手机用遥控面板继续操作。

| page | 管家页面 | 代码提供的功能 |
|---|---|---|
| `general` | 画面与声音 | 亮度、对比度、图像模式、自动梯形、投影方式、声音、音量、信号源、定时关机等。M6 隐藏开机自动对焦；无 Holatek 服务只显示媒体声音。 |
| `advanced` | 高级设置 | 数码变焦、手动梯形、画面比例、开机信号源（M6 1.0.53 仅 0/4/5，与 `render_adb_tools.py` 的 `source` 一致）、SPDIF、声音输出、低功耗、蓝牙模式读取 |
| `bluetooth` | 蓝牙 | 开关、扫描、配对，依赖系统蓝牙服务 |
| `power` | 电源管理 | 桌面电源标识（仅 M6 1.0.53 开关版补丁）、关闭光源（120/121）、重启和关机（事务 20/12） |
| `clean` | 一键清理 | 显示可用空间，确认后请求清理任务和缓存 42/33；无坚果服务时提供系统存储入口 |
| `device` | 设备详情 | 型号、版本、序列号、内存与存储等 |

管家本机另有无线网络、风扇、系统升级（检查更新、打开官方升级首页、还原出厂）、语言和输入法。实验室中的 DLP 恢复默认（124）与系统还原出厂（事务 2）作用不同。依据 `settings/spec/SettingsPages.kt` 与 `settings/system/` 下各 Activity。未见自研意见反馈页面。

## 4. `ISettings`（com.jmgo.systemapi.SettingService）事务码速查

来源：`apks/SystemApi.apk` → `classes.dex` 内 `ISettings$Stub$Proxy`，逐方法反汇编 `transact()` 的 `const/16`。

| 事务码 | 方法 | 签名 |
|---|---|---|
| 1 | `setLanguage` | `(String lang, String country)` |
| 2 | `restoreFactory` | `()` |
| 3 | `getMacAddress` | `() -> String` |
| 6 | `clearAppMemory` | `() -> String` |
| 7 | `hasUpdate` | `() -> String` |
| 8 | `updateOta` | `(String path) -> int` |
| 9 | `setInputMethod` | `(String pkg)` |
| 12 | `shutdonw` | `()` |
| 20 | `reStart` | `()` |
| 21 | `setTimeZone` | `(String id)` |
| 22 | `killBackgroundProcesses` | `(String pkg, int level)` |
| 23 | `enableAdb` | `() -> boolean` |
| 24 | `formatSdcard` | `() -> boolean` |
| 25 | `setEthEnable` | `(boolean) -> boolean` |
| 29 | `setComponentEnable` | `(String pkg, String component, boolean)` |
| 33 | `clearAllAppCache` | `()` |
| 34 | `queryToatalCache` | `() -> String` |
| 35 | `countNeedClearAppBili` | `() -> float` |
| 37 | `setWifiApEnabled` | `() -> boolean` |
| 38 | `setStaticIp` | `(boolean, String ip)` |
| 42 | `cleanAllTask` | `()` |
| 46 | `setLauncher` | `(String pkg)` |
| 47 | `getLauncher` | `() -> String` |
| 52 | `setDataEnable` | `(int, boolean)` |
| 55 | `setWifiApEnable` | `(boolean) -> boolean` |
| … | `setLanguageCommen` / `setTimeZone` / `onDateSet` / `onTimeSet` / `setKeySoundState` | 均存在 |

> 绑定方式：`Intent("com.jmgo.systemapi.SettingService").setPackage("com.jmgo.systemapi")`；
> 反编译记录中 `onBind` 未见包名校验，服务声明 `android.uid.system`。不同调用者能否绑定、各事务能否执行仍需分别验证。

## 5. Holatek 命令补充确认（实机/框架反编译）

- `get(1,427)` = `TV_CMD_ANDROID_BT_MODE`：返回值 2 = "bt"（走 BT 专用栈），否则 "android"。
  实机 `Bluetooth Service not connected`，与双栈配置吻合。
- `DLP_CMD_FAN_SPEED`=112，M6 为「三档+自动」：0=自动档，1=1 档，2=2 档，3=3 档（实机页面可见四档）。
- 低功耗模式 `DLP_LOW_POWER_MODE`=132（0 正常 / 1 低功耗），launcher 通过 Handler 延迟写入。
- 3D：`TV_CMD_3D_DISPLAY_MODE_DB`=400、`3DTO2D`=401；`noneed3d` 含 M6 之外的机型，M6 无 3D 入口。

## 6. 真机验证范围（M6 1.0.53）

- 已读取亮度和风扇模式，均为自动；命令 167 返回 65，表示服务计算的 PWM 占空比。未切档或测量转速。
- 按 `bootList` 的筛选条件发现 3 个第三方开机接收器。系统屏保配置指向未安装的时钟组件，查询到的服务仅有 `com.android.dreams.basic/.Colors`。这些是本次设备快照。
- 官方 `HolaUpdateActivity` 可从外部打开，本地升级子页不能直接启动。蓝牙服务采样时未连接。未验证完整升级、蓝牙配对或清理效果。
- 上述核对未执行 APK 安装、清数据或开机组件切换。安装器补丁的历史测试另见[安装限制记录](install-limit.md)。
