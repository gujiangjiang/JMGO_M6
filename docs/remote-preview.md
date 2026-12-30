# 手机遥控、画面同步与设备状态

**iOS 6 [Classic](../remote/ios-legacy/README.md)** 在「工具箱 → 远程截图」提供静态预览，不支持实时视频。`App/JMPreview.m` 在打开或点刷新时通过 `Core/JMCapture.m` 直连授权的 ADB 5555，取一张 PNG，支持双指缩放及系统分享导出；导出的是内存中缩放后的图片，手机长边最多 960 像素、iPad 最多 1440 像素，不自动保存到相册。返回或离开前台清除预览图片。`App/JMStatus.m` 可按需读取设备状态，CPU 取一秒采样差值，缺失项显示不可用。基本遥控不使用 ADB，Classic 工具箱无需管家或 PIN。下文的实时视频、画中画、相册集成和状态展示细节适用于 Android 和 Swift 版。

手机与投影仪接入同一个可信局域网。连接成功后直接进入遥控面板。左上角打开设置，中间的连接状态按钮可切换设备，右上角「更多」包含工具箱、高级设置、设备状态和刷新（重新连接遥控通道）。入口见 Android `MainActivity.render`、`RemotePadActivity.onCreate` 和 iOS `HomeView`、`RemotePadView`。按键、鼠标和文字通过 [Anymote](remote-control.md) 独立发送，关闭画面后仍可遥控。

## 操作

- 选择「方向键」「触控板」或「鼠标」。触控板滑动一次发送一个方向键，轻点确定。鼠标按滑动距离移动指针，轻点发送左键。按住音量键可连续调节。按住方向键可持续移动；主页、菜单和确定键将按住时长传给系统。[按键时序](remote-control.md)适用于普通与全屏遥控。
- 顶部默认显示 `ProjectorCard`，此时不取帧。点右侧「画面同步」后，视频替换整张卡片。Android `ScreenPreview.onMeasure`、iOS `RemotePadView` 按可用宽度预留 16:9，开关同步、暂停或出现连接提示时，下方模式栏位置保持不变。
- 单击画面显示或隐藏控件。点右下角进入全屏，右上角退出。全屏左侧中间的锁可防误触，锁定后仅保留解锁入口；系统手势仍由操作系统管理。右侧中间的相机按钮保存原图。两端全屏均提供方向、导航和音量键。
- 播放时点画中画图标进入后台浮窗，再通过系统浮窗返回。Android `RemotePadActivity.floatPreview` 需要支持画中画的 Android 8.0+ 设备；若被禁用，应用会尝试打开对应权限页。iOS `LivePicture` 使用 `AVPictureInPictureController` 和 `AVSampleBufferDisplayLayer`，`Info.plist` 声明后台媒体播放。两端都由用户主动开启，系统是否允许取决于设备和设置。未开启浮窗时切到后台会停止取帧。注意浮窗可能显示投影仪上的私人内容。
- 输入文字前，用方向键或鼠标让投影仪输入框获得焦点。在手机上点「输入」，编辑好再发送。`input_method` 一次提交整段 UTF-8 文本；入队成功没有输入框回执，实际显示取决于投影仪输入法和前台应用。避免输入敏感内容。
- 双端 `RemoteCapabilities.isFocusSupported` 根据型号及 `sysconfig.device` 隐藏已知不支持的对焦键。未知机型保留按键。未确认其他功能的机型限制。

## 画面同步

点「画面同步」直接启动 ADB 流畅模式。手机使用当前遥控地址，首次使用请在投影仪上确认调试授权。若投影仪提供并记住长期授权，下次可用同一手机应用的身份重新连接。授权等待最长 45 秒，可暂停取消。无弹窗或连接失败时请检查设备的网络调试是否启用、局域网是否隔离，再点「继续」。

`artifacts/build.prop:93–94` 配置 `ro.adb.secure=1` 和 `service.adb.tcp.port=5555`，实际监听和授权界面仍取决于运行中的设备。支持传统 TCP ADB，未实现新版 Android 无线调试配对码。Android Keystore 和 iOS Keychain 分别保存本机生成的密钥。调试授权包含设备控制能力，直连功能包括视频、截图、系统状态、文件传输、日志和应用管理。传统 ADB 与助手 HTTP 均为明文，仅在可信局域网使用，不要暴露到公网。

双端 `ScreenPreview` 默认使用标准档，可点清晰度按钮切换高清。视频启动失败、数据超时或解码错误时停止播放，点「继续」重试。截图只在用户主动操作时执行。

| 模式 | 投影仪输出 | 手机处理 |
|---|---|---|
| 流畅 · 标准 | H.264，960×540，目标 2 Mbps | 实时解码 |
| 流畅 · 高清 | H.264，1280×720，目标 4 Mbps | 实时解码 |

表中是默认 16:9 参数。iOS `DirectADB.displaySize()` 从 `dumpsys window displays` 读取 `cur=宽x高`，`ProjectorDisplay.videoSize` 按比例将长短边限制在对应档位并取偶数。解析不到尺寸时沿用默认参数。正常播放且能读取尺寸时，`ScreenPreview` 每 3 秒复查一次，变化后重新开流，可能短暂停顿。全屏等比显示完整画面，手机与视频比例不同时会留空。

`artifacts/file-listing.txt:362` 可确认 M6 固件包含 `/bin/screenrecord`，下方实测确认标准档可输出原始 H.264 码流，高清档尚待真机验证。双端按 `remote/shared/spec/preview.json` 请求 `screenrecord` 将码流写入标准输出，不在投影仪保存视频文件。每段最长 120 秒，正常结束后在同一 ADB 连接重新开流，衔接处可能短暂停顿。Android 切换全屏会重建视频输出。关闭或暂停结束视频流，投影仪端编码器退出时机由固件决定。

### M6 直播视频定格对照（2026-12-26）

同一台 `JmGO_M6` 播放电视直播。Mac 使用 Swift ADB 传输代码和临时身份测试，投影画面由现场观察，包数及字节数仅表示收到数据，不能推算投影帧率。全程未修改投影仪设置。

| 条件 | 结果 |
|---|---|
| 共享连接，标准档 `960x540`、2 Mbps | 接收 166 包、544222 字节，投影视频定格，声音继续；结束后恢复。`ps` 中 `screenrecord` 数量 0 → 1 → 0。 |
| `acb84b7` 的 `DirectADB.swift` 独立连接，仅视频 | 约 12 秒收到 293 包、965766 字节，投影视频仍定格。 |
| 按 `wm size` 改为 `864x480` | 2 Mbps 时目测约两秒一帧；384 kbps 复测仍定格。 |
| 标准档输出经 `cat` 转发 | 213 包、681872 字节，仍定格。 |
| 投影仪本地 `screenrecord --output-format=h264 --size 960x540 --bit-rate 2000000 --time-limit 12 - \| wc -c` | 仅返回计数 747414，视频不经网络传输。提前确认观察时段后复测，投影约 1 帧/秒。 |

`dumpsys SurfaceFlinger` 在录屏时显示 `Built-in Screen` 与 `ScreenRecorder`，同一 1920×1080 视频缓冲区在前者标为 `HWC`、后者标为 `GLES`。以上现象在独立连接和无视频网络传输时也能复现。尚不能确定是硬件合成、编码负载还是播放器实现导致。未采用降码率、管道转发或轮询截屏。遇到定格可先关闭同步，基本遥控仍可用；后续可在同一频道对比播放器软解和硬解。

截屏单独测得共享连接返回 387595 字节（2.93 秒），旧版独立连接返回 276116 字节（2.49 秒）。另一次尝试同时建立第二条 ADB 连接时第二路未收到视频，并观察到重连事件；不足以认定工具箱单独截屏会触发相同故障。尚未验证手机相册保存。

### 连接与截图

Android `DirectAdb.Wire` 与 iOS `ADBWire` 按本地流 ID 分发数据，截图、视频、日志和工具箱操作各用一个逻辑流，取消只影响该流。`AdbLink` / `ADBLink` 前台每 15 秒检查空闲连接，必要时发送只读 `echo OK` 探测。后台不主动关闭套接字，回前台主动探测。`test_background_reuse_and_retry_limit` 模拟同一连接回前台、探测断线、三次自动重试失败、手动重试和退出。真机需核对系统挂起后的恢复、视频连续性和提示显示。

Android `remote/adb/LiveDecoder.kt` 将 Annex B 分包组帧，使用 MediaCodec 输出到 TextureView，在解码器支持时启用低延迟选项。iOS `JmgoRemoteCore/ADB/LiveVideo.swift` 使用 VideoToolbox 实时解码，待显示队列只保留最新一帧。视频模式不加固定帧间等待。两档均无音频，受保护内容可能黑屏。

播放中优先将同一 IP 最近 3 秒内的预览帧编码为 PNG，尺寸随预览变化，可能略早于点击时刻。Android 7+ 打开工具箱时在后台用 `PixelCopy` 复制视频帧（`ScreenPreview.prepareToolbox`、`PreviewFrames.take`），列表不等待复制。Android 6 工具箱或复制尚未完成时，点击截图直接走 ADB。iOS 从仍保留的播放器取帧（`LivePicture.freshFrame`）。暂停、过期或没有可用帧时通过 ADB 获取投影仪当前画面。保存位置取决于系统和照片权限。

工具箱截屏出现重连时，需区分图片错误和连接断开。`DirectAdb.Wire` / `ADBWire` 原先对所有包限制 4096 字节，超限会结束共享连接。现允许已授权的 `WRTE` 最多 256 KiB，发送仍按 4096 字节分块。截屏流等待期间暂缓新心跳，避免先触发 5 秒探测超时；每包等待上限 60 秒。`screencap -p` 分离标准错误，检查 PNG 文件头、IEND 尾部和 16 MiB 上限。`test_capture_keeps_transport` 模拟截断、64 KiB 包和随后读取状态；尚无真机包长或超时记录可确定本次重连原因。

- Android `remote/ScreenshotAlbum.kt`：保存到 `Pictures/坚果遥控器/`。Android 10 及以上使用 MediaStore；旧版需允许写入存储，保存后通知系统扫描。
- iOS `Models/ScreenshotAlbum.swift`：允许完全访问照片后，应用可查找或创建专用相册。有限访问或仅允许添加时，截图保存到照片图库。若拒绝写入，可在系统设置中更改照片权限后重试。

**真机验收**：在相同滚动位置记录开关画面前后模式栏的纵坐标；分别测试标准、高清，保持播放超过两分钟检查续流。全屏锁定后触碰画面、截图区域和返回键，确认没有误触，再解锁截图并核对 PNG 尺寸。开启画中画后切换应用，操作投影仪确认浮窗持续更新；返回、关闭浮窗并切换设备，确认旧画面不再出现。另测拒绝画中画权限后能继续使用面板。离线解码的帧数不能代表 M6 的帧率和延迟。

macOS 离线测试：`python3 -B -m unittest remote.tools.test_direct_adb` 使用临时内存密钥和本地 `socketpair` 验证 Swift 签名、分包、多次取帧、状态取样和校验失败处理。两档视频请求分别将同一份 6 帧测试码流按 1 字节和 23 字节分块，验证收流结束前已有画面、最终解码帧数、无效输出拒绝。`test_multiplex_and_reconnect` 模拟视频与状态并发、取消单流、断线和重连，检查事件顺序及中断命令未被重放。未覆盖 TCP 建连、手机密钥持久化、权限弹窗、Android 解码器或真实投影仪。

## 设备状态

状态页自动发起 ADB 直连，首次需确认调试授权，无需助手。双端 `AdbStats` / `ADBStats` 以 `getprop` 读取型号、Android、固件和系统序列号，以 `/proc/stat` 差值、`/proc/meminfo` 的 `MemTotal` 与 `MemAvailable`、`df -k /data` 读取资源占用。系统序列号可能与厂商序列号不同。当前 ADB 命令不提供 DLP、MCU 和 DMD 信息，状态页不再列出这些空字段。

`StatusActivity.refresh` 与 `StatusView.task` 每次成功取样后等待 2 秒。之前的异常分支会用空对象覆盖上次数据，导致页面退回一排 `—`。现在只合并有效样本；读失败时保留上次数据并标出上次更新时间，首次立即重连，连续失败间隔 5 秒。授权或密钥失败需手动重连。真机可在显示读数后临时断开手机 Wi-Fi，核对旧读数和时间提示，再恢复网络观察刷新。

iOS `ADBStats.sample` 每轮一起更新 `cpuState` 与 `cpuPercent`，避免首轮的 `sampling` 在已有百分比后残留。`StatusView` 首次读取异常立即重试，连续两次失败才显示刷新失败，右上角可手动刷新。`remote/tools/test_direct_adb.py` 模拟上一条命令的 `CLSE` 迟到，验证 `ADBWire.exchange` 仍可读取新一轮数据；真机出现周期性失败的原因仍需结合设备响应确认。

## 鼠标协议证据

仓库 `apks/GoogleRemote.apk` 的 `classes.dex` 中，`Messages$MouseEvent.writeTo`（code_item `0x179db4`）对 X、Y 调用 `writeInt32`，负数按有符号扩展编码。`Key$Code.<clinit>`（`0xe6628`）给 `BTN_MOUSE` 赋值 `0x110`；`CommandDispatcher$4`（`0xb0168`）映射到分支 16，`CommandDispatcher.onKeyEvent`（`0xf2cec`）调用 `dispatchMouseEvent`。双端编码见 `Anymote.mouseMessage`，测试向量见 `remote/shared/spec/mouse.json`。实际指针速度、输入法兼容性及截屏延迟仍需真机验证。
