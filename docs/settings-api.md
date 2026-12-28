# 设置项 API 逆向（自开发设置 App 指南）

> 目标：用一个自己开发的 App 替代/补充 JMGO M6 的设置界面。
> 记录已定位的设置接口。框架常量、桌面资源、服务分派、真机读数与写入效果分别核对。

## 1. 有三条 API 通道

| 通道 | 访问方式 | 覆盖范围 | 第三方 App 可用性 |
|---|---|---|---|
| **A. `android.app.HolatekOSManager`**（框架系统服务） | `context.getSystemService("holatekos_mananger")` | **框架中的硬件相关接口**：亮度/对比度/RGB/图像模式/画面比例/数码变焦/投影方式/梯形校正/风扇/对焦/光机电源/温度/定时关机/3D/声音/输入源/工厂模式/SN/MAC/MCU 等 | 服务未剥离；launcher（普通 app 进程）即这样取用 → **预期可用**（权限校验未发现，需真机验证） |
| **B. `com.jmgo.systemapi.SettingService`**（AIDL 绑定） | `bindService(action="com.jmgo.systemapi.SettingService", pkg="com.jmgo.systemapi")` → `ISettings` | 系统级杂项：语言/时区/时间/输入法/音量/以太网/静态IP/热点/ADB开关/静默安装/清缓存/恢复出厂/重启关机/默认桌面等 | launcher 使用此绑定方式，第三方调用权限待测 |
| **C. 标准 Android API** | 常规 SDK | WiFi/蓝牙/音量/显示/应用管理 | 受系统权限和服务状态限制 |

外加两条**广播**（内核/框架自定义）：`android.intent.action.auto_adjust`（一键自动校正/对焦）、`android.intent.action.HOLATEK_DLP_POWER_ON`、`android.intent.action.HOLATEK_ONE_KEY_THREED`。

## 2. 通道 A：`HolatekOSManager` API（核心）

取用方式（任何 App）：

```java
Object m = context.getSystemService("holatekos_mananger");   // android.app.HolatekOSManager
```

通用方法（框架 `IHolatekOSService`，`services.odex` 内 `com.android.server.holatek.HolatekOSService` 实现）：

```java
int   get(int service, int command);                        // 读整型值
int   set(int service, int command, int value);             // 返回约定因命令而异，需回读
int[] getArray(int service, int command);                   // 读数组（如 RGB）
int   setArray(int service, int command, int[] value);      // 写数组
String getString(int service, int command);                 // 读字符串（SN/MAC/版本）
int   setString(int service, int command, String v);
int   getParametersMin(int command);   int getParametersMax(int command);  // 取值范围
int   getState();   int reset();   int setEnable(boolean);
```

`service` 取值（`HolatekOSConfig.Service`）：**0 = DLP**（光机/MCU，必用）、1 = TV（MTK 中间件）、2 = UPDATE。

### 2.1 命令表（静态分析，真机读取见 §7）

| 设置项 | service | command | 说明 / 取值 |
|---|---|---|---|
| **亮度** | 0 | **100** | M6 1.0.53：0 自动、1 低、2 中、3 高、4 用户模式（仅识别）。见下文固件核对。 |
| 对比度 | 0 | 101 | `DLP_CMD_CONTRAST` |
| 图像模式 | 0 | 102 | `DLP_CMD_VIDEO_MODE`（或经由 140 的 `video_model`） |
| 画面比例 | 0 | 103 | `SettingsPages.kt` 按 16:10、16:9、4:3 对应 0、1、2。M6 1.0.53 实机确认 1 对应 16:9；另两档未切换验证。 |
| 数码变焦 | 0 | 104 | M6 1.0.53 框架 min/max 为 50/100，真机只读 100，与图像页一致（Big 变焦=142） |
| **自动梯形校正** | 0 | 105 | `DLP_CMD_TRAPEZOID_AUTO`：0/1 |
| **手动梯形校正** | 0 | 106 | M6 1.0.53 框架 min/max 为 -35/35，真机只读 `fffffffd` 即 -3。104/106 取值依据 §7 的两个 sparse-switch（dex 偏移 0x21e468/0x21e374），未试写。 |
| 位置/K 角 | 0 | 待确认 | 未确认 107 的含义；108 已用于投影方式。 |
| **投影方式** | 0 | **108** | `DLP_CMD_PROJECTION_MODEL`；值= 枚举 ordinal：**0=正投(FRONT), 1=吊装正投(FRONT_CEILING), 2=背投(REAR), 3=吊装背投(REAR_CEILING)**；`setHang(true)` 即切到 1/3 |
| 亮度 RGB 三色 | 0 | **109**（数组） | `int[3]` = {R,G,B}；`getArray/setArray(0,109,...)`；单色上限用 `getParametersMax(109/110/111)`（红/绿/蓝） |
| 绿/蓝参数 | 0 | 110/111 | 见上 |
| **风扇** | 0 | **112** | M6 1.0.53：0 自动、1 低、2 中、3 高；命令 167 可读取服务计算的 PWM 占空比。 |
| 供电状态 | 0 | 115 | M6 1.0.53：服务状态码，1 充电、2 满电、3 放电等，详见 §7。单独判断外接电源请读 `ac/online`。 |
| 电池电量 | 0 | 116 | 服务记录的百分比。拆电池后实测仍返回 0，不能据此判断电池是否安装。 |
| **光机电源** | 0 | 120/121 | 两个写口都置 1 = 开光机（`setDlpPowerState(true)`）；有 `action.HOLATEK_DLP_POWER_ON` 广播可用 |
| **关机** | 0 | 122 | 写 0 触发系统关机（`shutdownSystem()`） |
| 恢复默认 | 0 | 124 | 写 0（`cleanDefault()`） |
| DLP 版本 | 0 | 126 | `getString` |
| MCU 版本 | 0 | 127 | `getString` |
| **定时关机** | 0 | 129 | `DLP_CMD_TIMER_SHUTDOWN`（分钟？） |
| 低功耗模式 | 0 | 132 | `DLP_LOW_POWER_MODE`：0=正常,1=低（HolatekOSConfig 枚举）；本机通过 handler 延迟写 |
| 视频模式(video_model) | 0 | 140 | `get/set(0,140,v)`；JNI 用 "VIDEO_MODEL" 键；取值 `DLP_VAL_VIDEO_MODE`：亮/游戏/电影/PC/用户 |
| 数码变焦(Big/光学) | 0 | 142 | `DISPLAY_ZOOM_IN` |
| **SN 序列号** | 0 | 147 | `getString` |
| **开机自动对焦** | 0 | 150 | `open_focus_auto`：1=开,0=关 |
| 校准(陀螺仪?) | 0 | 160 | `set Calibration`（写 1） |
| **工厂模式** | 0 | 162 | `DLP_CMD_FACTORY_MODE`；读=当前，写=进入 |
| 3D 模式 | 1 | 400 | `TV_CMD_3D_DISPLAY_MODE_DB`；3D 转 2D=401 |
| **信号源(输入源)** | 1 | 403 | `TV_CMD_INPUTSOURCE`；取值 `TV_VAL_INPUTSOURCE`：`INPUTSOURCE_*`（ATV/DTV/HDMI1/HDMI2/AV/…），配合 `getString`/枚举 |
| 声音模式 | 1 | 404 | `TV_CMD_SOUND_MODE`（标准/电影/音乐/新闻/用户…） |
| SPDIF 输出 | 1 | 408 | `TV_CMD_SPDIF_OUT`：PCM/RAW/SPDIF/HDMI |
| 声音输出通道 | 1 | 421 | `TV_CMD_SOUND_OUTPUT_MODE` |
| 静音(开关位) | 1 | 422/423 | 写 14=静音开？(`setSoundMute`) |
| **开机默认信号源** | 1 | 424 | `TV_CMD_INPUTSOURCE_DEFAULT_SYSTEM_STARTUP`（即"自启"信号源），值同 403 |
| **蓝牙工作模式** | 1 | 427 | `TV_CMD_ANDROID_BT_MODE`；返回值 2 = "bt"（走 BT 遥控/栈），否则 "android"（系统蓝牙） |

### 2.2 其余命令名（值需在真机探测）

已整理的 `HolatekOSConfig.Command` 字段与命令编号见
[`artifacts/settings/holatek-commands.txt`](../artifacts/settings/holatek-commands.txt)。
其中与用户设置直接相关的还有：

- **对焦**：`DLP_CMD_FOUCS_POSITIVE` / `DLP_CMD_FOUCS_REVERSE`（正/反向对焦步进）、`DLP_CMD_MOTOR_CONTROL`、`DLP_CMD_MOTOR_EDGE_DETECT`、`DLP_CMD_AUTO_FOCUS_STATUS`、`DLP_CMD_SENSOR_TRIGER_FOCUS`、`DLP_CMD_ACCELEROMETER_CALIBRATION`
- **梯形/校正**：`DLP_CMD_TRAPEZOID_MANUAL_CORRECTION`、`DLP_CMD_KEYSTONE`
- **温度/保护**：`DLP_CMD_TEMPERATURE`、`DLP_CMD_DEVICES_TEMPERATURES`、`DLP_CMD_PROXIMITY_SENSOR`（护眼）
- **图像高级**：`DLP_CMD_COLOR_R/G/B`、`DLP_CMD_COLOR_TEMPERATURE`、`DLP_CMD_GAMMA`、`DLP_CMD_DYNAMIC_BLACK`、`DLP_CMD_LOOK_SELECT`、`DLP_CMD_MAX_RGB_LED_CURRENT`、`DLP_CMD_DMD_TYPE`、`DLP_CMD_BLACK`、`DLP_CMD_FROZEN`
- **光学/机械**：`DLP_CMD_OPTICAL_ZOOM`、`DEV_CMD_INDEX_AUTOMOTOR_ALINE`（自动门/滑盖电机对齐）、`DLP_VAL_AUTO_MOTOR_DOOR_STATUS`、`DLP_VAL_HALL_GPIO_MOTOR_DOOR_STATUS`
- **维护**：`DLP_CMD_RESET_DLP`、`DLP_CMD_INIT_DLP`、`DLP_CMD_UPDATE_MCU`、`DLP_CMD_RESET_WIFI_GPIO`、`DLP_CMD_SYS_MAC_NUMBER`、`DLP_CMD_DEVICES_MCUVERSION`、`DLP_CMD_READ_BATTARY_*`、`DLP_CMD_DUTY_CYCLES_SELECT`、`DLP_CMD_DLP_AUDIO_OUPT_MODE`、`DLP_CMD_LED_CONTROL`
- **TV 侧其它**：`TV_CMD_BRIGHTNESS/CONTRAST/HUE/SATURARION/SHARPNESS/BASS/TREBLE/SOUND_BALANCE`（对 TV 输入的画质/音效，与 0/100 的 DLP 亮度不同）、`TV_CMD_COLOR_TEMP`、`TV_CMD_PICTURE_MODE`、`TV_CMD_ARC_TYPE`、`TV_CMD_DLC`、`TV_CMD_POWER_TIMER`、`TV_CMD_LRVIEWSWITCH`（左右视角）、`TV_CMD_RESTORE_TO_DEFAULT`、`TV_CMD_3D_*`、`TV_CMD_INPUT_SOURCE_STATUS`、`TV_CMD_SELF_3D_ADAPTIVE_DETECT`
- **UPDATE 服务(2)**：`UPDATE_CMD_GET/SET_FACTORY_FLAG`、`GET/SET_RECOVERY_FLAG`、`GET_LASTWORKTIME`

> `getParametersMin/Max` 只提供框架常量，不能据此断定命令有效性、单位或可写范围。示例见 §7 的 100 和 112。

## 3. 投影管家的调用方式

投影仪端通过反射访问系统服务。可直接参照 [HolatekApi.kt](../remote/android/app/src/server/java/com/gujiangjiang/jmgocontrol/holatek/HolatekApi.kt) 的 `create`、`get`、`set`、`min` 和 `max`。服务不可用或调用失败时需处理空值，不能按模式 0 解读。手机端可用操作见[设置对照](settings-inventory.md)。

## 4. 通道 B：`com.jmgo.systemapi.SettingService`（系统杂项）

绑定（与 launcher 相同）：

```java
Intent i = new Intent("com.jmgo.systemapi.SettingService").setPackage("com.jmgo.systemapi");
bindService(i, conn, BIND_AUTO_CREATE);   // ISettings (AIDL, 描述符 "com.jmgo.systemapi.ISettings")
```

`ISettings` 方法（`TRANSACTION_*`，来自 dex）：网络/以太网 `setEthEnable / setEthEnabled / setMstarEthEnable / setStaticIp / setWifiApEnable(d) / setDataEnable / getDataEnable / getMacAddress`；
语言/时间/输入法 `setLanguage(Commen) / setTimeZone / onDateSet / onTimeSet`；
音量 `adjustVolume / setVolumeTo / setSoundMute`（`setKeySoundState`）；
系统 `enableAdb / restoreFactory / shutdonw / reStart / updateOta / clearAllAppCache / clearPkgData / cleanAllTask / formatSdcard / mount/unmountVolume / installApk / uninstallPkg / setLauncher(getLauncher 默认桌面) / setComponentEnable / setDefaultDataSubId` 等。
常用事务码见[设置清单 §4](settings-inventory.md)及 [txcodes.json](../remote/shared/spec/txcodes.json)。

## 5. 通道 C：标准 Android（WiFi / 蓝牙等）

| 设置 | API | 需要的权限 |
|---|---|---|
| **WiFi 开关/连接/扫描** | `WifiSettingsActivity` / `WifiManager` | 声明 `ACCESS_WIFI_STATE`、`CHANGE_WIFI_STATE`，扫描申请精确位置，API 28+ 检查定位开关。API 29+ 开关和连接交给系统。 |
| 热点/AP | `WifiManager.setWifiApEnabled`（隐藏，需 `WRITE_SETTINGS`+系统 UID） | 或走通道 B `setWifiApEnable` |
| 静态 IP | `WifiConfiguration.ipAssignment` 或通道 B `setStaticIp` | 普通（连接配置） |
| **蓝牙开关/扫描/配对** | `BluetoothSettingsActivity` / `BluetoothAdapter`、`BluetoothDevice.createBond()` | API 24 下需 `BLUETOOTH`、`BLUETOOTH_ADMIN`，发现设备时申请定位权限。API 31+ 委托系统蓝牙页面。 |
| 蓝牙"工作模式" | 通道 A `get(1, 427)`（bt / android 两套栈） | — |
| 系统音量 | `AudioManager`（普通）或通道 B `setVolumeTo` | 普通 |
| 屏幕亮度（Android 层面）| `Settings.System.SCREEN_BRIGHTNESS` | `WRITE_SETTINGS`（API23+需用户授权）——但投影**灯泡亮度用通道 A 的 0/100** |
| 输入源切换 | 通道 A `set(1,403,v)` | — |
| 应用自启管理 | 手机工具箱仅切换第三方开机接收器；命令 `1/424` 控制开机信号源 | M6 1.0.53 授权 ADB shell 具备组件管理权限，未真机切换 |
| 恢复出厂 | 通道 B `restoreFactory`（或 `MASTER_CLEAR` 广播，需系统权限）| signature\|priv |
| 关机/重启 | 通道 A `set(0,122,0)`（关机）、`reStart`（通道 B）| — / priv |

## 6. 验证清单（真机）

1. `adb shell dumpsys | grep -i holatek` 或
   `adb shell service list | grep holatek` → 应看到 **holatekOSService/holatekos_mananger**。
2. 读取 `get(0,100)` 和 `get(0,112)` 的模式编号，按下文核对。
3. `getParametersMin/Max` 是框架常量，不能直接用来生成这两项的滑条。
4. 若反射调用抛 `SecurityException`，记录调用身份和所需权限，停止写入。
5. 广播 `android.intent.action.auto_adjust` 的实际效果取决于硬件支持。

## 7. 证据与环境（便于复核）

- API 签名与枚举类：`/system/framework/arm64/boot-framework.oat`（内嵌 dex，magic `dex\n037` @0x28a8；含 `android.app.HolatekOSManager`、`HolatekOSConfig$*`、`android.os.IHolatekOSService`）。
- 服务实现：`/system/framework/oat/arm64/services.odex`（`com.android.server.holatek.HolatekOSService` 等）。
- 服务端存储：`EEPROM_*` 地址（亮度/风扇/梯形/投影方式/SN/开机信号源…）经 I²C 写入 DLP 板；MCU 命令 `API_FAN_SPEED_TO_MCU` 等；串口 `/dev/ttyMT1`。

### M6 1.0.53：风扇与光机亮度的固件核对

实机 `md5sum` 与本地分析件一致。下列 DEX 地址为嵌入 DEX 起点相对的 `code_item` 偏移，SO 地址为 Thumb 虚拟地址。

| 文件 | MD5 |
|---|---|
| `/system/framework/arm64/boot-framework.oat` | `848e1d5c761d3b937593f5b0d5f9fa6f` |
| `/system/framework/oat/arm64/services.odex` | `481f575739167fe77fe1fa78188d53d9` |
| `/system/app/JmGoOS/JmGoOS.apk` | `8458c8ec6ec7f078930bd265abac2473` |

1. **框架**：`HolatekOSManager.getParametersMin/Max`（`0x21e468/0x21e374`）的 `sparse-switch` 对 112 返回 143/479，对 100 返回 1/4，与 `HolatekOSConfig.DLP_VALUE_FAN_SPEED_*`、`DLP_VALUE_BRIGHTNESS_*` 一致。这两个方法直接返回常量，没有查询设备。未发现 143、479 到 M6 档位的换算依据，单位和来源仍未知。
2. **官方桌面**：`assets/res/Json/setting_attribute_config.json` 的 `fengshan_three_and_auto` 包含 `JmGO_M6`。`lib/armeabi/libcocos2dlua.so` 中 `JGFun::setListViewItem`（`0x7d66a0–0x7d6796`）构造 0、1、2、3，`onClickItem`（`0x7d6aec–0x7d6af6`）原样传递；`classes.dex` 的 `HolatekOSManagerHelper.setFanSpeed`（`0x2052b0`）调用 `set(0,112,level)`。M6 未列入 `setjson_lightten/lightcmp/lightthree/lighttwo/lightauto`，实机图像页未见光机亮度滑条。
3. **实际服务**：`services.odex` 中 `com.android.server.holatek.dlp.DlpProvider.get/set`（`0x27f9a8/0x2802b0`）分派 112 到风扇档位、100 到亮度模式、167 到 PWM。`setFanSpeedLevel`（`0x27eefc`）仅分派 0–3，手动 1/2/3 调用 `setPwm`（`0x27f2b4`）的参数为 65/75/90。`setAutoFanSpeed`（`0x27ecac`）按 `getTemperature()` 返回值 ≤53、>53 且 ≤62、>62 选择这三档。`getFanPwmDuty`（`0x27d9c4`）正常模式按档位和温度推算，不能用来证明实际转速。112 的 `set` 分支返回 0，官方 Java 包装却以 1 为成功，客户端需回读档位。
4. **亮度**：`getLuminaceValue`（原拼写，`0x27db5c`）读取 `dlpBrightness`，默认 0。`setLuminaceValue`（`0x2809cc`）分派 0–4，0 调 `setAutoLuminaceMode`（`0x27ecf4`），读取供电状态和电量。服务常量 `LUMINANCE_MODE_AUTO/LOW/MIDDLE/HIGH/USER` 分别为 0/1/2/3/4。内部还有 5、6，但外部 setter 无对应分支。客户端仅提供 0–3，避免覆盖用户模式或使用未经验证的参数。

只读复核：`adb shell service call holatekos_mananger 1 i32 0 i32 <cmd>`，112、100、167 的 Parcel 第二个字分别是 `00000000`、`00000000`、`00000041`（十进制 65）。没有在真机切档。手动低档会影响散热，亮度写入会改变持久化模式；回读只验证服务记录的档位。
- 行为与 command 值：[从镜像提取](unpack.md)的 `JmGoOS.apk` 内 `lib/armeabi/libcocos2dlua.so` 的 `HolatekOSManagerHelper::*` + classes.dex 的 `org.cocos2dx.cpp.HolatekOSManagerHelper`（本文表格即逐一反汇编所得）。
- 完整命令枚举：`artifacts/settings/holatek-commands.txt`。

### M6 1.0.53：拆除电池后接电源

2026-12-29 对一台已拆电池的 M6 做授权 ADB 只读检查。`services.odex` 和 `JmGoOS.apk` 的 MD5 与上表相同。

| `adb shell` 之后的命令 | 观察值 |
|---|---|
| `cat /sys/class/power_supply/ac/online` | `1`（外接电源在线） |
| `cat /sys/class/power_supply/battery/present`，同目录分别读取 `capacity`、`status` | `1`、`0`、`Charging` |
| `dumpsys battery` | `AC powered: true`、`present: true`、`level: 0`、`status: 2`（Android 的充电状态） |
| `service call holatekos_mananger 1 i32 0 i32 115` | Parcel 第二个字 `00000002` |
| `service call holatekos_mananger 1 i32 0 i32 116` | Parcel 第二个字 `00000000` |

`services.odex` 内嵌 DEX（起点 `0x1b7c`）中，`DlpProvider.get` 的 `0x27fa5e` 和 `0x27fa64` 分别读取 `mAcDcState` 和 `mBatteryCapacity`。`set`（`0x2802b0`）的命令表没有 115、116。`DlpProvider` 的 `static_values`（DEX `0x62c26b`）定义 `BATTERY_CHARGING=1`、`BATTERY_FULL=2`、`BATTERY_DISCHARGING=3`、`BATTERY_ERROR=4`、`BATTERY_UNKNOW_ERROR=5`。这是厂商的枚举，和 Android 的 `status` 含义不同。只实测了厂商状态 2，且此时电量仍为 0；**不能将 115 按 0/1 开关解释，也不能用 2 证明电池已充满或已拆除**。桌面处理见[拆电池后的电源显示](m6-power-label.md)。

`readBatteryData`（`0x27e970`）更新状态与容量并调用 `checkAutoLuminaceMode`。不要为改变图标伪造 MCU 数据或修改亮度策略。桌面和悬浮栏的区别见[设置清单 §2.5](settings-inventory.md)。

**可选桌面开关**：`shared/spec/settings.json` 的 `m6PowerLabel` 由 `remote/tools/render_adb_tools.py` 生成手机端 `label` 查询、写入和管家 `PowerLabelSpec`。在 M6 1.0.53 上核对桌面库指定代码块、大小及 APK 路径；0/1 表示开关关/开，2 表示未识别开关版，3 表示存储或路径不可用。后两个值禁止写入。这组值与厂商 115/116 无关。授权 ADB 执行生成的只读查询，原版真机返回 `label=2` 和 `END`；未在真机写入。开关版只创建或移除[约定的空目录](m6-power-label.md)。

## 8. 注意事项

- `getSystemService("holatekos_mananger")` 名字**有一个拼写错误**（mananger），照抄即可。
- `set` 返回约定随命令而异。M6 的风扇档位分支返回 0，需按具体命令核对并回读。
- **谨慎项**：`DLP_CMD_UPDATE_MCU`、`RESET_DLP`、`INIT_DLP`、`UPDATE_CMD_*`、`GPIO_CMD_POWER`、`DUTY_CYCLES_SELECT`（LED 占空比）等属工厂/维护命令，误用可能损坏光机或 MCU，勿在成品 App 暴露。
