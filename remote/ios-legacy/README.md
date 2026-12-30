# 坚果遥控 Classic · iOS 6

独立的 Objective-C / UIKit 客户端，目标为 iOS 6.0、armv7，应用版本和构建号见 [Info.plist](Info.plist)。不依赖 Swift 工程。

当前版本为 `0.2.0 (3)`，构建与验收边界见 [0.2.0 验证记录](VALIDATION-0.2.0.md)。历史构建结果见 [0.1.1 验证记录](VALIDATION-0.1.1.md)和[首版验证记录](VALIDATION.md)。

## 下载与使用

打开 [GitHub Actions → JMGO Classic · iOS 6](https://github.com/gujiangjiang/JMGO_M6/actions/workflows/ios6.yml)，选择测试和构建均成功的运行，在 Artifacts 下载 `JMGOClassic_<版本>_iOS6_armv7`，解开外层 ZIP。在该目录执行 `shasum -a 256 -c ./*.ipa.sha256`。IPA 采用 LDID ad-hoc 签名，需自行确认设备的签名与安装条件，不能当作已获 Apple 授权的分发包。

[工作流](../../.github/workflows/ios6.yml) 支持手动触发、相关 PR 以及 `main`、`ios6-classic` 分支上的相关推送。macOS 运行核心测试，Ubuntu 24.04 使用固定的 Clang 19 交叉工具链。只上传 IPA 和校验文件，保留 14 天；不参与 Android 与现代 iOS 联合发布。

`App/JMMetal.m` 用 Core Graphics 绘制金属按键、方向盘与连接状态灯。方向盘四个方向及中央 OK 均使用固定键槽与可位移键帽：按下时整体下沉、移除高光并增强槽口阴影，松开弹回，滑出所在扇区即结束按键。`0.1.1 (2)` 加强了这一效果；没有改变按键码或长按时序。

右下角「音效」默认关闭，点亮后播放短促的机械点击声。`Build/resources.py` 在构建时生成自绘图标、手机及 iPad 启动图、金属纹理和点击声，其中 `Default-568h@2x.png` 用于 iPhone 5 等四英寸屏幕。

点顶部「设备」或状态窗连接。绿灯表示可操作，断线自动重试三次；进入后台断开，回到前台重连。可切换方向键、触控板和相对鼠标；轻点触控板确定，轻点鼠标区发送左键。选中投影仪输入框后可发送最多 4096 字节的 UTF-8 文字。方向、音量支持连发，主页、菜单和确认支持长按。电源键二次确认，不能保证唤醒已关机设备。`JMPad.m` 负责交互和前后台状态，`JMLayout.h` 按可用尺寸排版，手机竖屏、iPad 支持横竖屏。

`App/JMPicker.m` 提供 9 秒广播搜索、手动输入 IP 和最近连接列表。`Core/JMDevices.m` 按有效序列号或 IP 去重，最多记录 20 台。左滑可删除历史记录，删除当前设备也会停止重连。此操作不会撤销投影仪上的 ADB 授权。

搜索期间顶部显示绿色雷达扫描：`App/JMRadar.m` 使用原生矢量路径和 Core Animation 绘制同心圆、扫描线及渐隐拖尾，每 2.4 秒旋转一圈，不依赖 SVG/WebView、图片序列或逐帧计时器。搜索结束、退出选设备页面或进入后台时停止并移除扫描动画；点刷新可重新搜索。雷达仅表示搜索进行中，不表示设备距离或真实方位。

`Core/JMRemote.m` 在同一可信局域网使用 UDP 9101 发现设备，使用应答来源 IPv4 和固定的 TCP 9005 连接 M6。收到 `sysconfig` 才允许发送按键。基本遥控无需 ADB、管家或 PIN。该协议为明文，请避免输入敏感内容。

`Core/JMAnymote.m` 按[协议说明](../../docs/remote-control.md)编码按键、文字、鼠标和心跳。`JMDecoder` 每连接一份，限制单条应答为 64 KiB。macOS 上从仓库根运行 `bash remote/ios-legacy/Tests/run.sh`，测试会读取共享的鼠标向量。

追加 `--loopback` 运行 `Tests/LoopbackTests.m`。模拟投影仪只监听 `127.0.0.1` 临时端口，核对就绪前丢弃按键、接收 `sysconfig` 后的确认键按下与抬起、对端关闭后的状态。

点遥控面板的「工具箱」打开设备状态、远程截图、应用管理、文件管理和实时日志（`App/JMTools.m`）。先选定投影仪即可进入，不要求基本遥控通道先连接成功；这些工具都需要投影仪授权 ADB 5555，不需要投影管家或 PIN，不支持现代客户端的高级设置与实时视频。

在「工具箱 → 远程截图」获取单张截图。首次使用请用投影仪遥控器确认调试授权。双指缩放，点「刷新」重新截图，点「导出」打开系统分享（iPad 为弹出面板）；导出的是内存中缩放后的图片，手机长边最多 960 像素、iPad 最多 1440 像素。返回或离开前台会取消请求并清除预览图片。`App/JMPreview.m` 不自动保存到相册，不录制视频。`Core/JMCapture.m` 单次连接传统 ADB 5555，仅请求 `exec:screencap -p 2>/dev/null`，接收上限 8 MiB。`Tests/CaptureTests.m` 用内存对端模拟授权、短读、分包、截断和错误应答。

`App/JMKeychain.m` 用 iOS 6 的 `SecKeyGeneratePair` 创建独立身份，私钥留在本机钥匙串；`Core/JMPublicKey.m` 实现 Android 公钥格式。请只在自己的投影仪上确认调试授权，授权范围包括设备控制。应用签名和钥匙串权限会影响授权，需要真机验证。

`Core/JMADB.m` 提供共用的 ADB 授权、单流读写、校验和及命令退出码核对；截图复用同一传输层。`Core/JMSync.m` 使用 ADB SYNC v1 列目录、分块下载和上传，单文件限制 32 MiB，避免老设备整文件内存缓冲。文件入口仅面向 `/sdcard`，不显示符号链接，不是对恶意投影仪的安全沙箱；ADB 本身无加密，只在可信局域网使用。

工具页面使用 `App/JMToolPage.m` 的金属背景、凹槽状态条、矢量图标和实体操作键；任务在后台线程执行，退出页面或应用失活即取消。`Core/JMToolModel.m` 的状态命令读取型号、系统、固件、序列号、运行时间、内存与 `/data` 空间，CPU 使用率取两次间隔一秒的 `/proc/stat` 差值；缺失项显示不可用，不填造数值。`App/JMStatus.m` 支持手动刷新，不在后台持续轮询。

`App/JMApps.m` 按用户/系统/已停用分类，支持包名搜索、详情和启动；用户应用可强停、清除数据、停用/启用及卸载，修改前二次确认。系统应用与投影管家只读，执行修改前再次核对设备端第三方应用清单。命令依据现代客户端 `ADBCommands.swift` 的 `pm list packages`、`pm clear`、`pm disable-user` 等接口，不依赖管家 PIN。应用名称及图标不从管家读取，列表如实显示包名和本地自绘图标。

`App/JMFiles.m` 在 `/sdcard` 浏览文件夹，支持文件名筛选、新建目录、文件重命名、确认删除和上传下载；不提供目录递归删除。上传先写唯一的 `.jmgo-*.part`，再用 `mv -n` 移到目标，拒绝覆盖；取消、断线或重名失败时可能留下临时文件，可在投影文件中确认删除。本地文件来自下载、iTunes 文件共享或其他应用的「打开方式」；后者在 `Documents/Inbox` 查看，不会自动上传或安装。APK 需另行确认安装，可能替换已有应用；从本地安装时先上传临时 APK，命令结束后尝试清理，断线仍可能残留。安装结果取决于固件、签名及设备安装限制。

`App/JMLogs.m` 使用绿色等宽终端，读取 `main` 日志，支持 D/I/W/E 最低等级、已接收内容的关键词筛选、暂停、清屏与确认导出。`Core/JMLogBuffer.m` 最多保留最近 128 KiB，裁剪尽量保留整行并避开 UTF-8 字符中间；界面每 0.5 秒刷新，最多显示 300 行及 32768 个 UTF-16 单元。切换等级会清空缓存；退出或失活停止，返回后点「开始」重连，不在后台持续采集。导出的是最近缓存而非全部历史，可能含敏感信息，不会自动上传。`Tests/ToolModelTests.m` 覆盖分包汉字、容量限制和单块超大中文日志的边界裁剪。

## 编译

参考 [iClassicTV 的构建流程](https://github.com/gujiangjiang/iClassicTV/blob/main/.github/workflows/build-ios6.yml)，`Build/compile.sh` 用 Clang 编译 Objective-C 并单独调用 ld64、strip 和 LDID。`WORK` 指向空的临时构建目录，`BIN` 指向工具链 bin 目录，`LDID` 可单独指定。`SDK_ARCHIVE` 为 [Theos 9.3 设备 SDK](https://github.com/theos/sdks/releases/download/master-146e41f/iPhoneOS9.3.sdk.tar.xz)。SDK、工具链和构建输出均不入库。

`Build/sdk.py` 校验固定 SHA-256，仅修正临时副本的链接存根。该版归档的 `usr/include/string.h:71–74` 声明了四个内存操作函数，存根缺失相应公开导出，本机链接报 `_memcmp`、`_memset` 未定义。脚本补上 libSystem 导出并处理混合架构和 liblaunch 重导出。未更改设备上的库。

构建环境就绪后，在本目录执行：

```bash
bash Build/compile.sh
python3 -B Build/package.py "$WORK/JMGOClassic" --out "$WORK/out"
python3 -B Build/package.py "$WORK"/out/*.ipa
```

`Build/package.py` 回读 IPA，核对资源、执行权限、ARMv7、最低系统版本、SDK、LDID CodeDirectory 标识及逐页摘要，另输出 `.ipa.sha256`。LDID 临时签名没有 Apple 签发的开发证书与描述文件。普通未越狱设备需要与设备和系统兼容的有效签名、描述文件及安装环境。

## 真机验收（待验证）

1. 在 320×480、320×568 手机和 iPad 横竖屏检查启动图、状态栏、文字和按键边界，检查按下、滑出和松开的反馈与音效开关。
2. 搜索及手动连接 M6，确认设备切换、重开恢复和断网重连；按住方向超过 6 秒，再滑出、切后台，确认连发结束。
3. 分别验证触控板换向、鼠标向左上移动、点击、中文输入及电源键取消。检查 M6 的主页、菜单、确认长按和音量连发。
4. 首次打开静态预览时分别测试拒绝、同意授权、超时和返回取消；验证刷新、缩放、旋转、后台清除，确认截图失败不影响基本遥控。低内存机型需检查系统是否回收应用。
5. 从工具箱逐页检查金属背景、凹槽状态条、图标和按钮，核对小屏及 iPad 布局；按需刷新设备状态，缺少字段应显示「不可用」。截图导出和文本／文件分享需检查 iPad 弹出面板与取消行为。
6. 应用管理分别筛选用户、系统和已停用应用，检查搜索、详情、启动；仅对自有测试应用确认强停、清数据、启停和卸载，取消时不执行，系统与管家不应提供这些修改入口。
7. 经 iTunes 文件共享和「打开方式」导入可信文件，检查本地及 Inbox；在 `/sdcard` 测试目录浏览、上传下载、重名拒绝、中文及引号文件名、32 MiB 上限、断线取消、重命名与删除确认。仅对可丢弃的可信 APK 验证安装确认、返回结果及临时文件清理。
8. 日志验证中文、等级与关键词筛选、底部跟随、暂停、清屏及敏感信息导出提示；持续采集时内存不应随总历史增长。退出、切后台和停止均应结束采集，返回后可手动重连。
