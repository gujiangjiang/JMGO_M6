# AGENTS.md — 环境约定与协作注意事项

本项目包含 JMGO M6 官方固件（`update_jmgo.zip`）的分析与定制记录、Android 手机端和投影仪端、iOS 遥控端及共享资源。任何 AI/协作者（含 opencode）在修改本仓库前必须遵守以下约定。

## 0. 最高原则

1. **不改动设备本体**：本仓库只做离线分析/打包/签名，所有产出都是文件；刷机由人类手动执行。
2. **提交纪律（重要）**：每完成一小步就 commit 一次，commit message 用「范围: 描述」格式（如 `docs: 补充分区说明`、`tools: 修复 xx`）。**严禁一次性堆积大量改动再提交**，便于溯源。
3. **大文件不入库**：`update_jmgo.zip`、`system.img`、`system.new.dat`、APK 解包产物（>20MB）一律不入 git。参考 `.gitignore`。需要时用 `tools/` 现场解包生成。
4. **危险区**：不要修改/替换 `updater-script` 中对 `uboot/uenv/tz/rootfs` 等底层分区的刷写行为；这些是变砖高风险区。
5. **签名**：任何重签必须使用 AOSP testkey（官方包即 testkey 签名）。`testkey.pk8` 属公开私钥但**不入库**，由使用者自备（见 `artifacts/certs/README.md`）。`testkey.x509.pem` 已入库。
6. **版本与文档同步**：每次修改后、提交前必须按 §2.3 和 §5 核对受影响的版本、文案与文档。相关更新与功能改动一并提交，不留到发布时补写。

## 1. 运行环境

- 开发机：macOS（Apple Silicon），zsh。
- 工具依赖：`python3`（3.9+，仅标准库）、`openssl`（macOS 自带 LibreSSL 即可）、`git`。
- **无 brew / 无 JRE / 无 7z / 无 wget；外网受限但 pip 可用**（已验证可安装
  `unicorn`、`pycryptodome` 等纯 wheel 包）：优先用仓库内 `tools/` 的纯 Python 实现，
  确需时再 pip 装。
- 增删 ext4 文件使用 Linux 环境的 `debugfs`/挂载；macOS 可读取、打包、签名及使用下列已校验的等长原位补丁工具处理离线镜像副本。
- 本机可用：`llvm-objdump`（反汇编）、`strings`、`bsdtar`（cpio）、`openssl`。

## 2. 目录约定

| 目录 | 内容 | 是否入库 |
|---|---|---|
| `docs/` | Markdown 文档 | 是 |
| `tools/` | 固件分析、解包、打包与校验工具 | 是 |
| `artifacts/` | 小体积原始件（prop/证书/清单/校验值） | 是（单文件 <5MB） |
| `apks/` | 需要溯源/修改的官方 APK 备份 | 是（单文件 <20MB） |
| `remote/tools/` | 遥控应用资源生成、规格校验、ADB 辅助工具与离线测试 | 是 |
| `remote/android/` | 自研 Android 应用（Kotlin，Gradle 8/AGP 8，minSdk 23，双 flavor：client/server，见 `remote/android/app/build.gradle`） | 是（源码；构建产物不入库） |
| `remote/ios/` | iOS 遥控端（Swift Package 纯逻辑层 + SwiftUI App 源码） | 是（源码；`.build` 等产物不入库） |
| `remote/ios-legacy/` | iOS 6 Classic（独立 Objective-C 客户端） | 是（源码；SDK、工具链、IPA 不入库） |
| `remote/shared/` | `spec/` 命令、事务、设置、画面和鼠标规格，`i18n/` 文案，`artwork/` 图标 | 是 |
| `work/`（仓库外） | 解包中间产物、镜像等大文件 | 否 |

## 2.1 App 构建约定（改 `remote/android/` 前必读）

- **无本地 Android SDK 环境**：依赖 GitHub Actions 构建（`.github/workflows/android.yml`）。
  推送到 `main` 且改动 `remote/android/**`、`remote/shared/**`、`remote/tools/**` 或该工作流时自动构建并签名（AOSP testkey，CI 会校验其与
  `artifacts/certs/testkey.x509.pem` 公钥一致）；推送 `app-v*` tag 时联合构建 Android 和 iOS，校验成功后发布 Release。
- **无法登录 GitHub 时**：CI 失败会把日志推到 `ci-err` 分支（`git fetch origin ci-err` 查看），
  用于排查编译错误。
- 修改 app 代码前请在本地做「XML 可解析 + @string/@drawable 引用存在 + Kotlin 括号平衡」自检；
  提交信息前缀用 `app:` / `fix:` / `ci:`；版本规则见 §2.3。
- 严禁向 App 添加广告/统计/云依赖；图标一律使用 `res/drawable` 下自绘矢量图（不得使用 emoji）。

## 2.2 iOS 构建约定（改 `remote/ios/` / `remote/shared/` 前必读）

- `python3 remote/tools/check_ios_ui.py` 校验 Swift 语法、静态文案键和图标。iOS CI 默认 `macos-26-intel`，可用 `IOS_RUNNER` 仓库变量切换，见 `docs/ios.md`。

- **本机仅有 Command Line Tools（无 iOS SDK）**：`remote/ios/Sources/JmgoRemoteCore` 纯逻辑层
  可用 `swift build --package-path remote/ios` 本地编译；XCTest 和 SwiftUI App 需完整 Xcode。`.github/workflows/ios.yml` 执行构建、测试、共享资源检查，并通过 XcodeGen 和 `remote/ios/project.yml` 构建未签名 IPA。
- **跨端规格在 `remote/shared/spec/*.json`**：改命令码/事务码/设置项时**先改 JSON，再同步 Android `HolatekCmd`/`SettingApi`/`SettingsPages`**。`remote/tools/verify_shared_spec.py` 核对 JSON 中声明的命令、事务常量及部分画面和鼠标规格；`settings.json` 与 `SettingsPages` 仍需人工对照。ADB 命令和文案分别用 `remote/tools/render_adb_tools.py`、`remote/tools/render_languages.py` 生成，提交前分别加 `--check` 校验。
- 改动 `remote/ios/**`、`remote/shared/**` 或 `remote/tools/**` 且推送到 `main` 会自动触发 iOS workflow；也可
  `gh workflow run "iOS Core" --ref main` 手动触发。
- iOS 对应 Android `client`。两端工具箱直连授权 ADB；高级设置经助手打开投影仪端页面，M6 1.0.53 可发送候选值，由管家确认。`verify_shared_spec.py` 另核对 `settings.json` 的 `shortcuts`、`m6DisplayChoices` 与两端入口；其他设置仍需人工核对。Android `server` 的本机服务和页面只在投影仪运行。

### iOS 6 Classic

`remote/ios-legacy/` 保持 Objective-C、iOS 6.0、ARMv7。独立的 `.github/workflows/ios6.yml` 在 macOS 跑核心测试、Ubuntu 交叉编译和验证 IPA。工具链及 SDK 固定校验值，打包说明见 `remote/ios-legacy/README.md`。不加入 Swift 的 XcodeGen 或现有 `app-v*` 联合发布。

## 2.3 版本同步（每次提交前必查）

管家本机页面独有的文案放在 `remote/android/app/src/server/messages.json`，由 `remote/tools/render_languages.py` 合并生成 server 资源；跨端文案仍放在共享语言包。

每次交付会改变应用产物的修改（含功能、修复、界面、文案和资源），必须更新受影响平台的**版本号和构建号**。同一任务拆成多个小提交时，每个平台在首次涉及其产物时更新一次；若中途已发布，后续改动另起版本。仅改文档、测试或不影响应用产物的工具及 CI 时无需升版。

| 影响范围 | 必须同步的位置与规则 |
|---|---|
| Android `client` 或 `server` | 在 `remote/android/app/build.gradle` 同时更新 `versionName` 和 `versionCode`（递增 1）。两个 APK 共用这一组版本。 |
| iOS App 或核心库 | 在 `remote/ios/App/JMGOControl/Info.plist` 同时更新 `CFBundleShortVersionString` 和 `CFBundleVersion`（递增 1）。 |
| iOS 6 Classic | 在 `remote/ios-legacy/Info.plist` 独立更新应用版本和构建号（递增 1）。macOS 上运行 `bash remote/ios-legacy/Tests/run.sh`。 |
| `remote/shared/` 或生成器 | 检查生成文件和实际打包资源。两端产物均受影响时，两端分别升版并执行 §2.1、§2.2 的检查。 |

- 两个平台独立编号。未指定版本时，修复和小调整递增补丁号，新增功能递增次版本号并将补丁号归零；不兼容变更先确认版本方案。
- 以 Gradle 和 Info.plist 为准，检查关于页、助手 `/info.appVersion` 和 CI 附件名的取值来源，避免额外硬编码。发布前核对 `app-v<Android versionName>` 标签、两个 APK、按 iOS 版本命名的 IPA 和 `SHA256SUMS.txt`。
- 用 `git grep -nF '<旧版本号>'` 核对引用，区分当前版本、最低兼容版本和历史记录。最低管家版本变化时，同步 `remote/shared/i18n/messages.json` 中英文提示，运行 `python3 remote/tools/render_languages.py` 并校验生成结果，同时核对 `README.md`、`docs/app.md`、`docs/ios.md` 和 `remote/ios/App/README.md`。不得批量改写历史版本或固件构建号。

## 3. 工具链要点（改工具前先读）

- `tools/sdat2img.py`：MTK/AOSP **transfer.list v4** → raw 镜像。v4 语义：`<cmd> N,s1,e1,s2,e2,...`，区间 `(start,end)` 左闭右开，`N=剩余数值个数`；new 数据按区间顺序从 .dat 顺序读取；zero/erase 写零。**不要按旧版 (start,len) 语义改**。
- `tools/img2sdat_v4.py`：raw → v4 文件。修改后必须通过「重建镜像 `cmp` 逐字节一致」自测。
- `tools/signzip.py`：SignApk `-w`（whole-file）克隆。摘要范围 = `file[0 : len-comment_size-2]`（注意**末尾 2 字节注释长度字段不参与签名**）；PKCS7 结构与官方包逐字节对齐已校验。改动后必须用 `verify_ota.py` 对官方包和自签包双向回归。
- `tools/verify_ota.py`：离线检查整包签名、MANIFEST 与 SF 摘要、证书匹配；逐项核对输出。设备端信任配置及刷写行为需另行确认。
- `tools/ext4.py`：只读 ext4（支持 extents）。支持 `ls/cat/get/find/du` 子命令。
- `tools/ext4_patch.py`：ext4 镜像内**原位改字节**（4 字节级补丁无需 Linux）。
- `tools/patch_m6_power_label.py`：已拆电池的 M6 1.0.53 官方桌面显示「电源」。`--switchable` 生成可切换版，省略则生成固定版。输入独立库或 `--image` 指定的 raw 镜像，始终输出新副本，`--restore` 还原。`tools/check_m6_power_label.py` 使用 Unicorn 对照显示分支，见 [docs/m6-power-label.md](docs/m6-power-label.md)。
- `tools/patch_pkginstaller_odex.py`：解除安装数量限制的 odex 补丁（含上下文校验，仅 1.0.53 适用）。
- `tools/patch_tls_curves.py`：修复 TLS 仅宣告 P-256 曲线（4 字节把 `libjavacrypto.so` 中
  `SSL_CTX_set_tmp_ecdh` 调用改为 nop；arm64 0x15310 / arm 0xc5c2；含上下文校验，
  `--in-img` 可原位写 system.img）。仅 1.0.53 适用，详见 docs/tls-curves.md。
- `tools/squashfs_lzo.py`：纯 Python SquashFS 解包（MTK C30 变体：压缩 id 3=LZO、dirent 无 type 数组、
  inode diff 非累积、fragment 间接表为裸 u64 数组）。解 `rootfs.bin` 用。
- `tools/pkg_dlm.py`：救砖包（DLM 容器）解析/解包/校验清单（`list/extract/sha256`）。
  记录定位靠常量字段 `9bf7ed4f…e8a9`；布局见 docs/pkg-format.md。
- `tools/dlm_aes_emu.py`：用 Unicorn 直接执行固件 `libdtv_common.so` 的 DLM AES
  （`keyscan` 输出该版本默认密钥=栈保护常量×4 并验证 pkg 匹配；`aes` 做加解密）。
  **依赖 unicorn（pip3 install unicorn）与 llvm-objdump**；本机已验证可装。
- `tools/pkg_build.py`：救砖包装配/改装（`repack` 以官方包为基底换组件；
  `build` 从零装配）。**必须用目标设备固件版本的 libdtv_common.so（--lib）**；
  32B 记录字段语义未完全确认，详见 docs/pkg-build.md 风险说明。

## 4. 修改 APK 的注意点

- `JmGoOS.apk`、`QyPlayerActivity.apk`、`jgmusicplayer.apk` 和三方预装 APK 未入库，清单与提取说明见 `apks/README.md`。
- `AndroidManifest.xml` 是 AXML 二进制：用 `tools/axml.py` 解析；修改会破坏 APK 签名（系统应用走 platform 签名校验的场景需注意，本机 testkeys 可重签为 platform 签名）。
- APK 重签遵守 §0。系统能否接受更新或授予签名级权限取决于原签名及系统策略，不能由 OTA 证书推断所有 APK 的签名。

## 5. 文档写作要求

- 中文为主，命令/路径/字段名保持原文。
- 涉及结论必须注明**证据来源**（文件偏移、代码位置、实测命令输出）。
- 新增分析（如 `docs/install-limit.md`）需给出：现象 → 定位方法 → 证据 → 修复方案 → 风险。
- **每次修改都要对照实际差异检查以下入口**，有变化就同步更新，删除失效说明。没有影响的文档无需改动。

| 改动 | 需核对的文档 |
|---|---|
| 目录、功能概览、安装、构建或发布 | `README.md` 的目录树、快速开始、文档索引，以及 `AGENTS.md` 的协作约定 |
| Android / iOS 功能、界面、权限、连接依赖 | `docs/app.md`、`docs/ios.md`、`remote/ios/App/README.md`，分别说明基本遥控、授权 ADB 和管家 PIN 的适用范围 |
| 遥控协议、画面、截图、设备状态 | `docs/remote-control.md`、`docs/remote-preview.md` |
| 设置项、命令、参数、机型限制 | `docs/settings-api.md`、`docs/settings-inventory.md`、`artifacts/settings/holatek-commands.txt`；区分源码实现、固件分析、真机读取和真机写入 |
| 固件、工具参数、样本或产物 | `docs/` 对应专题、`apks/README.md` 和 `artifacts/` 相关说明；核对命令、路径、校验值及风险 |

- 提交前检查修改涉及的链接、路径和命令示例，运行 `git diff --check`（已暂存时另跑 `git diff --cached --check`）。交付时说明版本变化、同步的文档、验证结果和未验证项；未升版时说明原因。

## 6. Git/发布

- 远端：`https://github.com/gujiangjiang/JMGO_M6`（默认分支 `main`）。
- 提交前 `git status` 确认无大文件混入；本仓库禁止 `git add -A` 于仓库根之外的路径。
- 推送前确认大文件已按 `.gitignore` 排除。
