# Classic 0.2.0 (3) 验证记录

## 修改与证据

- `6dcb9cb`：`Core/JMADB.m` 抽出共用 ADB 授权和单流传输，命令检查退出码；`Core/JMSync.m` 增加 SYNC v1 目录、下载与上传，截图复用传输层。
- `a7b3c4f`、`6c42cea`：`App/JMToolPage.m` 提供金属背景、凹槽状态条、自绘图标、实体操作键、确认弹窗和任务取消；`App/JMStatus.m` 配合 `Core/JMToolModel.m` 按需读取设备状态，CPU 使用率取一秒差值。
- `fd427d1`：`App/JMApps.m` 增加应用分类、搜索、详情、启动及用户应用管理；系统与管家不提供强停、清数据、启停和卸载入口。`App/JMFiles.m` 增加 `/sdcard` 浏览、32 MiB 内分块传输、不覆盖的重命名与上传、删除确认和 APK 安装确认；`Info.plist` 与 `App/main.m` 支持文件共享和 Inbox 导入。
- `40487ad`：`App/JMLogs.m` 提供绿色终端、等级与关键词筛选、暂停和导出；`Core/JMLogBuffer.m` 限制最近 128 KiB，并处理分包及超大单块日志的 UTF-8 边界。
- `6f3c383`：`App/JMTools.m` 接通五个工具入口，`JMPad.tools` 不依赖 Anymote 就绪状态；`App/JMPreview.m` 增加系统分享，iPad 使用弹出面板。截图仍是静态抓取，导出长边上限为手机 960、iPad 1440 像素。
- 仅 Classic 产物变化，版本从 `0.1.1 (2)` 升至 `0.2.0 (3)`，同一任务只升版一次。Android 与现代 iOS 产物及版本不变；它们的说明文档同步了 Classic 的功能边界。

## 本地已验证

源码：`6f3c383ceec0d6af9a3e3da29711358c4f966efe`。环境为 macOS Apple Silicon、Command Line Tools，不是 iOS 模拟器或真机执行。

| 检查 | 结果及证据 |
|---|---|
| 核心与布局单测 | `bash remote/ios-legacy/Tests/run.sh` 输出 `Classic core tests passed`。 |
| 模拟 ADB / SYNC | 同一入口执行 `Tests/ADBTests.m`、`CaptureTests.m`，覆盖授权、分包短读、命令退出码、下载截断、已存在的上传目标和结果长度限制，不连接投影仪。 |
| 状态及日志解析 | `Tests/ToolModelTests.m` 覆盖 CPU 差值、缺失项、应用保护、汉字分包、128 KiB 上限和超大中文块裁剪。 |
| 回环 TCP | 追加 `--loopback`，输出 `Loopback: sysconfig, key down/up and disconnection passed`；模拟对端仅监听 `127.0.0.1` 临时端口，结束即关闭。 |
| iOS 6 全量编译 | 全部 `App/*.m`、`Core/*.m` 使用 iPhoneOS 9.3 SDK、`armv7-apple-ios6.0`、ARC、blocks、`-Wall -Wextra -Werror -Wunguarded-availability` 编译；`Build/compile.sh` 完成链接、strip 和 LDID ad-hoc 签名。 |
| 静态分析 | 同一目标和 SDK 的 Clang `--analyze -Xanalyzer -analyzer-output=text App/*.m Core/*.m` 未报告问题。 |
| IPA 回读与摘要 | `Build/package.py` 输出 `Verified ARMv7 · iOS 6.0 · SDK 9.3 · ad-hoc · resources`；归档后再次验包并执行 `shasum -a 256 -c ./*.ipa.sha256`，均通过。 |
| 文档与清单 | 六份受影响说明中的本地 Markdown 链接检查通过；`plutil -lint remote/ios-legacy/Info.plist`、`git diff --check` 和各提交的暂存差异检查通过。 |

SDK 摘要见 `Build/sdk.py`；本地 LDID 为 `v2.1.5-procursus8` macOS arm64，SHA-256 为 `99b8c3052c188184e259b9c512f8ceb7c40ca89e44c99bb96b38c4bd635ff4df`。源码复制到沙盒临时目录构建，显式使用 `BIN=/Library/Developer/CommandLineTools/usr/bin`，避免 `/usr/bin/ld`、`strip` 的 xcrun 入口尝试在沙盒外写缓存；未放宽权限或改系统配置。

- 本地 IPA：`dist/0.2.0-3/JMGOClassic_0.2.0_iOS6_armv7.ipa`，同目录有 `.ipa.sha256`，均不入 Git。
- 本地 IPA SHA-256：`7416aa87b07c1726c4e93f09071fdca7f52607c72dab374dbba2e88f8b3c1b33`。仅对应本次 macOS 构建，不代表在线附件。

## 在线 Actions（全部通过）

已将源码 `6f3c383ceec0d6af9a3e3da29711358c4f966efe` 推送到远端 `main`，触发 [Actions 52666090673](https://github.com/gujiangjiang/JMGO_M6/actions/runs/52666090673)。

- 在线 ARMv7 编译、链接、签名、打包和附件上传已经产出 `JMGOClassic_0.2.0_iOS6_armv7`，附件 ID 为 `18205332655`；GitHub 附件元数据的 `workflow_run.head_sha` 与上述源码一致。
- 已下载在线附件至本地 `dist/actions-52666090673/`，同目录仅含 IPA 和对应的 `.ipa.sha256`，均不入 Git。再次运行 `Build/package.py` 及 `shasum -a 256 -c ./*.ipa.sha256`，分别输出验包通过和 `OK`。
- 在线 IPA SHA-256：`781c30dd7379e12c427b0068c41faeda6bbbcab5ff015a9e6bb865d146ff26c4`。它与本地构建摘要不同，必须使用各自目录的校验文件。
- 工作流整体结论为 `success`：Ubuntu `build`（job `162985918998`）在 21 秒内完成编译、链接、签名、打包、验包、上传与清理；macOS `test`（job `162985919371`）等待 runner 后在 19 秒内完成核心、布局、模拟 ADB 和 `--loopback` 回环测试。两项 job 均为 `success`，不是仅构建成功或跳过测试。

本次临时 SDK、源码副本及构建中间件已在归档逐字节比对后通过沙盒管理入口清理。没有启动浏览器、开发服务或设备连接；仅保留可重建的受管理依赖缓存和 `dist/` 交付物。

## 真机验收仍待完成

没有 iOS 6 真机、iOS 模拟器运行截图或 M6 设备写入结果，不能仅凭上述检查宣称实际观感、帧率或全部功能已经可用。本轮仅在本机执行离线和回环测试，没有连接或修改投影仪。

1. 在 320×480、320×568 及 iPad 横竖屏检查五个工具页的拟物外观、文字、按钮、搜索键盘和弹窗边界。
2. 首次授权分别测试拒绝、同意、超时、停止、返回和切后台；截图、文本及文件导出需确认 iPad 弹出面板和取消行为。
3. 核对设备状态与投影仪真实信息，缺失字段应显示不可用；CPU 为一秒采样，旧内核缺少 `MemAvailable` 时内存标注估算。
4. 仅对可丢弃的自有测试应用验证启动、强停、清数据、启停和卸载；取消不执行，系统与管家不提供这些修改入口。APK 安装需核对可信来源和设备返回，不保证绕过固件安装限制。
5. 在 `/sdcard` 验证中文及引号名称、目录浏览、不覆盖、32 MiB 边界、断线、取消、下载内容及临时文件清理。文件管理不提供递归删除，也不是防恶意投影仪的安全沙箱。
6. 验证长时间日志、等级切换、中文、关键词、暂停、滚动、导出提示及低内存；退出或失活后采集应停止，返回需手动开始。日志导出只含最近缓存，可能包含敏感信息。

IPA 仍只有 LDID ad-hoc 签名，没有 Apple 分发证书和描述文件；能否安装运行取决于设备的签名及安装环境。ADB 为明文，仅在可信局域网授权使用，不需要管家或 PIN。
