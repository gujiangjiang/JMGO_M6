# JMGO M6（坚果 M6）遥控、投影管家与固件分析

仓库包含 Android / iOS 手机遥控器、Android 投影仪管理应用，以及官方固件 `update_jmgo.zip`（Android 7.0 / MTK mt5863，构建号 1.0.53）的分析与离线工具。

> 本项目所有操作均针对**自有设备**的官方固件进行个人研究与备份，请遵守当地法律与厂商条款。

## 使用遥控器和投影管家

从 [Releases](https://github.com/gujiangjiang/JMGO_M6/releases) 选择对应版本，或在 [Actions](https://github.com/gujiangjiang/JMGO_M6/actions) 下载成功构建的产物。参阅 [Android 0.16.0 / iOS 0.4.1 更新日志与升级说明](docs/app-v0.16.0.md)。下表描述 `main` 的功能，旧发布版可能不同。

| 使用场景 | 安装与连接 |
|---|---|
| 手机遥控 | Android 6.0+ 安装 `*-client.apk`；iPhone / iPad 需要 iOS 26+，`*-unsigned.ipa` 需自行签名。与 M6 接入同一可信局域网，搜索设备或输入 IP。基本遥控使用预装 GoogleRemote。 |
| iOS 6 旧设备 | [Classic](remote/ios-legacy/README.md) 支持 ARMv7 iPhone、iPod touch、iPad。通过[独立 Actions](.github/workflows/ios6.yml) 构建 LDID 临时签名 IPA，安装条件见说明。基本遥控无需管家或 ADB；工具箱的设备状态、静态截图及导出、应用管理、文件传输和实时日志需授权 ADB，无需管家或 PIN。 |
| 现代客户端画面同步、设备状态、工具箱 | 在投影仪授权网络 ADB。可截图、传文件（删除/重命名/复制/粘贴）、看日志、管理应用（显示名称与图标，需配对远程助手）、安装 APK、重置安装限制和使用部分投影仪设置。无需安装管家。 |
| 投影仪本机管理、手机高级设置 | 投影仪安装 `*-server.apk`。手机打开管家页面需 server 0.13.0+，开启远程助手并用 6 位 PIN 配对。管家 0.18.0+ 支持从 Android 和 iOS 高级设置定位图像、当前和开机信号源，M6 1.0.53 可在手机选值后在投影仪确认。 |
| 浏览器推送 APK | 在管家 0.17.0+ 首页打开「远程推送」，同一可信局域网的浏览器访问屏幕地址并输入临时验证码，上传后在投影仪确认安装。无需 ADB 或远程助手。 |
| 本机应用与文件 | 管家 0.18.0+ 首页提供应用筛选、管理和共享存储文件操作，系统设置内提供自启动、屏保和主题入口。权限和机型限制见[应用说明](docs/app.md)。 |
| 拆电池后的桌面电源标识 | M6 1.0.53 需先手动部署[开关版桌面补丁](docs/m6-power-label.md)。Android 0.22.0、iOS 0.9.0 起可在手机「工具箱 → 投影仪设置」通过授权 ADB 切换，也可在管家「系统设置 → 电源管理」本机切换。 |

详见 [应用说明](docs/app.md)、[iOS 安装与构建](remote/ios/App/README.md)、[画面同步](docs/remote-preview.md)和[设置项对照](docs/settings-inventory.md)。基本遥控与管家常规功能无需刷机。

## 设备速览

| 项目 | 值 |
|---|---|
| 型号 | JmGO_M6（坚果 M6 投影仪） |
| 平台 | MediaTek MT5863（[系统属性](artifacts/build.prop)列出 arm64-v8a、armeabi-v7a、armeabi） |
| 系统 | Android 7.0 (NRD90M)，`JmGO_mt5863_64_n` |
| 构建 | `1.0.53`，编译于 2019-06-10，**userdebug + test-keys** |
| 固件包 | `update_jmgo.zip`（[样本 SHA-256 与 MD5](artifacts/sha256sums.txt)） |
| 签名 | AOSP 公开测试密钥（testkey，serial `936eacbe07f201df`）→ **可自行重签** |
| ADB | `ro.adb.secure=1`，TCP 5555；实机授权后普通 shell 为 `uid=2000` |
| 分区校验 | [fstab](artifacts/fstab.mt5863) 中 `/system` 无 `verify`，`/linux_rootfs` 和 `/3rd` 有 `verify`；OTA 另有整包签名校验 |

## 仓库结构

```
.
├── README.md               # 本文件
├── AGENTS.md               # AI/协作者环境约定与注意事项
├── .github/workflows/      # Android、iOS 构建与联合发布
├── docs/
│   ├── device.md           # 设备信息、分区表、挂载与固件组成
│   ├── unpack.md           # 固件解包（OTA → 系统镜像 → 文件）
│   ├── repack.md           # 修改后重打包（镜像 → OTA → 签名）
│   ├── ota-signature.md    # OTA 格式与 SignApk 整包签名逆向
│   ├── flash.md            # 官方/本地刷机流程与安全注意事项
│   ├── apps.md             # 系统/预装应用清单
│   ├── m6-power-label.md   # 拆电池后的供电读数与桌面显示补丁
│   ├── install-limit.md    # 第三方应用安装数量限制的分析与修复
│   ├── tls-curves.md       # TLS 仅支持 P-256 曲线的分析与补丁修复
│   ├── usb-rescue.md       # U 盘救砖（upgrade.pkg）机制分析与可救范围
│   ├── pkg-format.md       # upgrade.pkg 包格式（MTK DLM 容器，含真样本验证）
│   ├── pkg-build.md        # 自制/改装救砖包（密钥机制、装配、上机验证）
│   ├── settings-api.md     # 设置项 API 逆向（自开发设置 App 指南）
│   ├── settings-inventory.md # 官方页面与双端实现对照
│   ├── remote-control.md   # 局域网遥控协议逆向（坚果控 App ↔ Anymote）
│   ├── remote-preview.md   # 画面同步、遥控操作与设备状态
│   ├── ios.md              # iOS 架构、共享规格和验证边界
│   └── app.md              # 坚果遥控与坚果投影管家使用与实现说明
├── remote/                 # 坚果遥控与投影管家
│   ├── README.md           # 工程入口与本地检查命令
│   ├── android/            # Gradle 工程，app/src/ 下按用途分组
│   │   └── app/src/        # client 手机端、server 投影仪端、main 公共代码
│   ├── ios/                # Swift Package 与 XcodeGen 工程配置
│   │   ├── App/            # SwiftUI 应用、安装与构建说明
│   │   ├── Sources/        # JmgoRemoteCore：遥控协议、ADB、助手客户端等
│   │   └── Tests/          # Swift 核心库测试
│   ├── ios-legacy/         # iOS 6 Classic（Objective-C）
│   ├── shared/             # spec 规格、i18n 文案、artwork 图标
│   └── tools/              # 应用资源生成、规格检查、ADB 辅助工具与测试
├── tools/                  # 固件分析、解包、打包与校验工具
├── artifacts/              # 小体积原始件：prop、fstab、证书、清单、校验值
└── apks/                   # JMGO 官方 APK 备份（用于解包/修改溯源）
```

## 固件离线分析快速开始

在仓库根目录执行，准备与[校验记录](artifacts/sha256sums.txt)一致的 `update_jmgo.zip`，使用空的 `work/extracted` 目录。镜像与解包产物请勿提交。

```bash
# 1) 解包官方包 → 得到 system.img（raw ext4）
mkdir -p work/extracted
unzip update_jmgo.zip system.transfer.list system.new.dat -d work/extracted
python3 tools/sdat2img.py work/extracted/system.transfer.list work/extracted/system.new.dat work/system.img

# 2) 浏览/提取镜像内文件（免挂载，macOS 可用）
python3 tools/ext4.py work/system.img ls /app
python3 tools/ext4.py work/system.img get /build.prop work/build.prop

# 3) 离线核对官方包签名、证书与条目摘要
python3 tools/verify_ota.py update_jmgo.zip artifacts/certs/testkey.x509.pem
```

## 关键结论（TL;DR）

- `system.new.dat` 是按 `system.transfer.list` v4 的 `new` 区间拼接的数据。按目标块号还原并处理 `zero/erase` 后得到 raw ext4 镜像，详见[解包指南](docs/unpack.md)。
- 官方 OTA 采用 SignApk 整包签名，证书与[公开的 AOSP testkey](artifacts/certs/README.md)一致。离线验签通过无法证明包来自厂商或保证设备接受。
- **完整 OTA 会写入底层分区**：[原始脚本](artifacts/updater-script) 在 system 后还写 boot、uboot、uenv、tz、AQ、pq、rootfs 和 adsp。即使只改 system 内容，断电或包不匹配仍可能导致设备无法启动。不要改动底层刷写逻辑。
- 桌面 `com.jmgo.launcher`（JmGoOS）为 Cocos2d-x + LuaJIT 应用，设置项内置其中，由 `/etc/jmgodefault.dat` 指定为默认 launcher（无标准 HOME intent）。
- 预装应用位于 `/system/preinstall`（乐播投屏、WPS、优酷 CIBN），首次开机由 `com.jmgo.update` 静默安装。
- 自定义应用安装约 10 个后提示"应用过多"：限制在自研 `PackageInstaller`（Holatek）的 `canInstallApp()`（SharedPreferences `apps/list`，阈值 10，adb 绕过）。
  已给出免刷机绕过与 4 字节 odex 补丁，见 [安装数量限制分析与修复](docs/install-limit.md)。
- 系统 TLS（Conscrypt/BoringSSL）ClientHello 只宣告 P-256 曲线，访问使用 P-384/P-521
  证书或 ECDHE 组的服务端时可能握手失败；根因与 4 字节 `libjavacrypto.so` 补丁见
  [TLS 椭圆曲线限制分析与修复](docs/tls-curves.md)（已实测恢复 P-384/P-521，32/64 位均验证）。
- U 盘 `.pkg` 救砖：设备为 MTK"双世界"架构，Linux 世界（`linux_rootfs`+`basic` 中间件）中的
  NAV_UPDATER 可在 Android 无法启动时尝试处理 `upgrade.pkg`，前提是引导器与 Linux 升级环境仍可运行，且包与设备兼容。无法保证恢复成功或保留数据。
  见 [U 盘救砖机制分析](docs/usb-rescue.md)；包格式（368B 头 + 60B 记录头 + `iMtK`
  追加块、AES-128-CBC 校验链、逐字段+模拟执行验证）见
  [upgrade.pkg 包格式](docs/pkg-format.md)，自制/改装救砖包见
  [自制 DLM 救砖包指南](docs/pkg-build.md)（含设备版本密钥提取与装配工具）。
- **M6 1.0.53 设置**：[系统服务](docs/settings-api.md)以模式编号控制光机亮度和风扇。两者的 `0` 都是自动，`1/2/3` 是低/中/高。已核对固件和真机读数，未在真机逐档写入验证。M6 不支持电子调焦。
- **局域网遥控协议**（坚果控 App ↔ 预装 GoogleRemote/Anymote）：
  UDP 9101 发现 + TCP 9005 protobuf（length-delimited）按键注入，无鉴权；
  设备端取 SN 用 `HolatekOSManager.getString(0, 147)`，与设置 API 命令表相互印证。
  见 [局域网遥控协议逆向](docs/remote-control.md)（含最小 Python 客户端）。
- [构建与发布](docs/app.md)：Android 两个 APK 由 CI 使用 AOSP testkey 签名。推送 `app-v*` 标签时，工作流在两端构建和附件校验成功后联合发布 APK、未签名 IPA 和校验清单。

## 文档索引

- [坚果遥控与投影管家开发入口](remote/README.md)
- [设备与分区](docs/device.md)
- [解包指南](docs/unpack.md)
- [重打包指南](docs/repack.md)
- [OTA 格式与签名](docs/ota-signature.md)
- [刷机指南](docs/flash.md)
- [内置应用清单](docs/apps.md)
- [拆除电池后桌面显示「电源」](docs/m6-power-label.md)（M6 1.0.53，可切换版与固定版，离线生成与还原，未上机）
- [安装数量限制分析与修复](docs/install-limit.md)（含补丁工具与刷机步骤）
- [TLS 椭圆曲线限制分析与修复](docs/tls-curves.md)（P-384/P-521 补丁，含工具与产物）
- [U 盘救砖机制分析（upgrade.pkg）](docs/usb-rescue.md)
- [upgrade.pkg 包格式（MTK DLM 容器，含真样本验证）](docs/pkg-format.md)
- [自制 DLM 救砖包指南](docs/pkg-build.md)（历史工具记录与验证边界）
- [设置项 API 逆向（自开发设置 App 指南）](docs/settings-api.md)
- [官方设置与管家、工具箱功能对照](docs/settings-inventory.md)
- [iOS 架构与共享规格](docs/ios.md) · [iOS 安装与构建](remote/ios/App/README.md)
- [iOS 6 Classic](remote/ios-legacy/README.md)
- [局域网遥控协议逆向（Anymote 发现/控制/最小客户端）](docs/remote-control.md)
- [手机遥控：鼠标、文字、ADB 直连画面同步和设备状态](docs/remote-preview.md)
- [坚果遥控与坚果投影管家](docs/app.md)（本机设置 + 遥控 + 工具箱，CI 构建）

- 附录：[APK 备份与提取](apks/README.md) · [OTA 证书](artifacts/certs/README.md) · [TLS 产物校验](artifacts/tls-curves/README.md) · [协作约定](AGENTS.md)

## 免责声明

刷机有风险，修改固件前请确认已备份原厂固件并理解恢复手段。本仓库内容仅供学习研究，不对任何设备损坏负责。
