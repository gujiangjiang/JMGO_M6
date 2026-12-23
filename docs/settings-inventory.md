# 桌面设置项实机清单与移植核对（JmGoOS → 坚果控制台）

> 目的：核对 M6 投影仪官方桌面（`com.jmgo.launcher` / JmGoOS）内置的全部设置项，
> 是否已完整移植到仓库自研 App `app/`（本机模式）。全部结论以**实机核对**为准。
>
> 证据来源：
> - 实机截图：桌面「设置」主页面及逐项子页面（见临时目录 `launcher_check/*.png`）；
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
- 当前 WIFI：RONGCITY-3-3403（实机状态）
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
  系统 `Bluetooth Service not connected`（该 MTK 固件默认未启用蓝牙栈，与 `TV_BT_MODE`=bt/android 双栈有关）。

### 2.3 信号源（`assets/res/setting/signal`）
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

### 2.6 图像（`assets/res/setting/graphic`）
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
- 自启动应用列表（`%d 个程序允许自启动`），逐个开/关。
- 底层：`setComponentEnable(pkg,component,enabled)`（事务码 29）。

### 2.13 主题壁纸 / 屏幕保护 / 意见反馈
- 主题壁纸（`theme_skin`，精选/普通/自定义主题包，本地资源，无法简单经系统 API 移植）
- 屏幕保护（`screensaver`，屏保主题，`ISettings.getDreamInfos/setActiveDream`，事务码见 §4）
- 意见反馈（`information_feedback`，上传到坚果服务器，与账号体系绑定）

### 2.14 版本升级（`assets/res/setting/sysupdate`）
- 系统升级（在线升级：检查更新 → 下载升级包 → 下载完提示继续安装 → 自动重启；实机进入
  `com.jmgo.update/.HolaUpdateActivity`，显示「当前已是最新版本」，含「下载升级 / 本地升级」按钮）
- 本地升级（U 盘根目录放升级文件）
- 还原出厂（`restoreFactory`，事务码 2）
- 底层：`com.jmgo.update`（`UpdateService`/`OtaUpgradeUtils`，在线地址 `http://jmgo.holatek.cn/server`）+
  `ISettings.updateOta(path)`（事务码 8）/ `hasUpdate()`（事务码 7）。

## 3. 与自研 App（`app/`）的逐项对照

已实现（App 已有，且命令/通道一致）：

| 桌面项 | App 位置 | 备注 |
|---|---|---|
| 亮度/对比度 | 一般设置 `luminance`/`contrast` | `get/set(0,100/101)` 同源 |
| 图像模式 | 一般设置 `video_mode` | `set(0,102)` |
| 自动梯形校正 | 一般设置 `trap_auto` | `set(0,105)` |
| 投影方式（吊装/背投） | 一般设置 `proj_mode` | `set(0,108)` ordinal，含吊装/背投 |
| 手动梯形校正 | 高级设置 `trap_hand` | `set(0,106)` |
| 宽高比 | 高级设置 `aspect` | `set(0,103)` |
| 数码变焦 | 高级设置 `digital_zoom` | `set(0,104)` |
| 声音模式/SPDIF/声音输出 | 一般/高级设置 | `set(1,404/408/421)` |
| 信号源/开机默认信号源 | 一般/高级设置 | `set(1,403/424)` |
| 媒体音量/静音 | 一般设置 | AudioManager（标准） |
| 开机自动对焦 | 一般设置 `focus_auto` | `set(0,150)` |
| 定时关机 | 一般设置 `timer_shutdown` | `set(0,129)` |
| DLP/MCU 版本、SN、电池、供电 | 实验室设置 | `getString(0,126/127/147)` 等 |
| 重启/关机 | 实验室设置 `shutdown` + 工具箱 | `set(0,122,0)` |
| 恢复默认设置 | 实验室设置 `restore` | `set(0,124,0)` |

未移植（缺失或仅部分）：

| 桌面项 | App 现状 | 说明 |
|---|---|---|
| **Wi-Fi 管理**（开关/扫描/连接/添加网络） | ❌ 缺失 | 需新页面（标准 `WifiManager`） |
| **蓝牙**（开关/扫描/配对/设备名） | ❌ 缺失 | 需新页面（`BluetoothAdapter`） |
| **检测更新 / 下载 ROM / 本地升级** | ❌ 缺失 | 复用官方 `com.jmgo.update` 页面 + `ISettings.hasUpdate/updateOta` |
| **一键清理**（内存/缓存/安装包） | ❌ 缺失 | `ISettings.cleanAllTask/clearAllAppCache/queryToatalCache/countNeedClearAppBili` |
| **风扇控制**（自动/1/2/3 档） | ❌ 缺失 | `set(0,112)`，常量 `FAN_SPEED` 已定义但无 UI |
| **语言设置 / 输入法** | ⚠️ 仅 App 自身界面语言 | `ISettings.setLanguageCommen/setInputMethod` 未接入 |
| **仅关闭光源** | ⚠️ 有「立即关机」无「关光源」 | `set(0,120/121,0)` |
| **还原出厂** | ⚠️ 有恢复默认(DLP) 无整机还原 | `ISettings.restoreFactory` 未接入 |
| **关于设备**（型号/SN/内存/存储） | ⚠️ 分散在实验室 | 需汇总页 |
| 主题壁纸 / 屏幕保护 / 意见反馈 | ❌ 不做 | 与账号/本地主题绑定，无法经系统 API 移植 |
| 开机启动自启列表 | ❌ 不做（可做 `setComponentEnable`） | 见 §5 讨论 |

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
> 服务 `onBind` 无包名校验（反编译确认），普通 App 可绑定。
> 服务端运行在 `sharedUserId=android.uid.system` 进程，清缓存/清理任务/还原出厂等由服务端以系统权限执行，
> 第三方 App 调用者本身无需系统权限 —— 这是移植的可行路径。

## 5. Holatek 命令补充确认（实机/框架反编译）

- `get(1,427)` = `TV_CMD_ANDROID_BT_MODE`：返回值 2 = "bt"（走 BT 专用栈），否则 "android"。
  实机 `Bluetooth Service not connected`，与双栈配置吻合。
- `DLP_CMD_FAN_SPEED`=112，M6 为「三档+自动」：0=自动档，1=1 档，2=2 档，3=3 档（实机页面可见四档）。
- 低功耗模式 `DLP_LOW_POWER_MODE`=132（0 正常 / 1 低功耗），launcher 通过 Handler 延迟写入。
- 3D：`TV_CMD_3D_DISPLAY_MODE_DB`=400、`3DTO2D`=401；`noneed3d` 含 M6 之外的机型，M6 无 3D 入口。

## 6. 结论

1. 桌面设置中**可直接移植到自研 App 且未实现**的主要是用户点名的五项：
   **WiFi、蓝牙、检测更新（在线/本地升级、下载 ROM）、一键清理、风扇控制**；
   以及语言/输入法、仅关闭光源、还原出厂、关于设备汇总。
2. 主题壁纸 / 屏幕保护 / 意见反馈 / 坚果同屏 / 开机启动自启列表与官方账号、本地主题资源绑定，
   不作为设置项移植；其中开机启动自启列表可用 `setComponentEnable` 实现（待评估）。
3. 移植方案（v0.3.0）：
   - 新增「系统设置」分组（本机模式主界面），内置：无线网络 / 蓝牙 / 系统升级 / 一键清理 / 风扇管理 / 语言和输入法 / 电源管理 / 关于设备；
   - WiFi 走标准 `WifiManager`；蓝牙走 `BluetoothAdapter`；
   - 升级走官方 `com.jmgo.update` 的 `HolaUpdateActivity`/`HolaLocalUpdateActivity`（完整在线/本地升级流程）；
   - 一键清理走 `ISettings`（33/34/35/42/22）；还原出厂走 `ISettings.restoreFactory`(2)；
   - 风扇走 `set(0,112)`；仅关闭光源走 `set(0,120/121,0)`。
