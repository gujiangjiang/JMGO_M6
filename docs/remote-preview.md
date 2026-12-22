# 手机遥控、画面同步与设备状态（0.7.0）

手机与投影仪接入同一个可信局域网。连接后可从首页进入「遥控面板」「画面同步」「设备状态」。画面同步会打开带预览的遥控面板，普通遥控默认不取帧。按键、鼠标和文字通过 [Anymote](remote-control.md) 独立发送，关闭画面后仍可遥控。

## 操作

- 选择「方向键」「触控板」或「鼠标」。触控板滑动一次发送一个方向键，轻点确定。鼠标按滑动距离移动指针，轻点发送左键。用下方操作区控制，点预览图进入或退出全屏。按住音量键可连续调节。
- 输入文字前，用方向键或鼠标让投影仪输入框获得焦点。在手机上点「输入」，编辑好再发送。`input_method` 一次提交整段 UTF-8 文本；入队成功没有输入框回执，实际显示取决于投影仪输入法和前台应用。避免输入敏感内容。
- 双端 `RemoteCapabilities.isFocusSupported` 根据型号及 `sysconfig.device` 隐藏已知不支持的对焦键。未知机型保留按键。未确认其他功能的机型限制。

## 画面来源（二选一）

**ADB 直连（首选）**：在手机选择「画面同步 → ADB 直连」，确认目标投影仪后开始。手机使用当前遥控地址，首次使用请在投影仪上确认调试授权。若投影仪提供并记住长期授权，下次可用同一手机应用的身份重新连接。授权等待最长 45 秒，可暂停取消。无弹窗或连接失败时请检查设备的网络调试是否启用、局域网是否隔离，再点「继续」。

`artifacts/build.prop:93–94` 配置 `ro.adb.secure=1` 和 `service.adb.tcp.port=5555`，实际监听和授权界面仍取决于运行中的设备。支持传统 TCP ADB，未实现新版 Android 无线调试配对码。Android Keystore 和 iOS Keychain 分别保存本机生成的密钥。调试授权包含设备控制能力，应用直连功能仅请求截图和系统状态。传统 ADB 与助手 HTTP 均为明文，仅在可信局域网使用，不要暴露到公网。

**远程助手**：在投影仪的本机模式开启远程助手，手机选「远程助手」，输入投影仪应用设置中显示的 PIN。需要投影仪应用具备系统截屏权限。两种方式均无需电脑。旧版 0.6.0 的 `tools/adb_preview.py` 仍保留，0.7.0 手机界面已移除电脑中转入口。

**清晰度**：默认标准预览，手机按约 800 像素上限缩小显示（Android 使用采样倍率，实际宽度可能更小），可选原图预览。ADB 直连每次用 `exec:screencap -p` 获取完整 PNG，标准模式仍传输原图。助手标准模式请求 `/screenshot?preview=1`，由 `AgentService.screenshot` 输出最大宽 800 的 JPEG；原图请求 `/screenshot`。

手机每帧完成后等待 200 ms 再取下一帧。实际刷新时间还包含截屏、传输和解码耗时。连续截图没有音频，受保护内容可能黑屏。暂停后保留最后一帧；点「截图」会重新获取**此刻**的原尺寸 PNG，通过系统文件选择器保存。切到后台停止轮询。读取失败后检查来源、权限或 PIN，再点「继续」。

实现见 Android `remote/adb/DirectAdb.kt`、iOS `JmgoRemoteCore/ADB/DirectADB.swift`、双端 `ScreenPreview` 和 `shared/spec/preview.json`。macOS 离线测试：`python3 -B -m unittest tools.test_direct_adb` 使用临时内存密钥和回环服务验证 Swift 签名、分包、多次取帧、状态取样和校验失败处理。未覆盖真机密钥持久化、权限弹窗、编码性能和画面延迟。

## 设备状态

状态页点「ADB 直连」后确认调试授权，无需助手。双端 `AdbStats` / `ADBStats` 以 `getprop` 读取型号、Android、固件和系统序列号，以 `/proc/stat` 差值、`/proc/meminfo` 的 `MemTotal` 与 `MemAvailable`、`df -k /data` 读取资源占用。系统序列号可能与厂商序列号不同。专有硬件字段需切换到助手，缺失时显示 `—`。

也可以使用投影仪端 0.6.0 或以上版本远程助手和 PIN。状态页每次取样后等待 2 秒再刷新；助手 `/status` 返回 403 可在本页更正 PIN，404 回退到 `/info` 并提示升级。IP 显示当前遥控地址。

`agent/ProjectorStats.kt` 对 `/proc/stat` 前八项计数做差，空闲时间包含 iowait，首次取样等待下一帧；系统限制读取时显示不可用。内存来自 `ActivityManager.MemoryInfo`，存储来自 `StatFs` 的数据分区，容量与标称闪存大小可能不同。型号、Android、固件取自 `Build`，序列号、DLP、MCU 取自 `HolatekApi`。`DLP_CMD_DMD_TYPE` 仅作可选类型读取，尚未确认独立 DMD 版本接口，缺失值显示 `—`。

## 鼠标协议证据

仓库 `apks/GoogleRemote.apk` 的 `classes.dex` 中，`Messages$MouseEvent.writeTo`（code_item `0x179db4`）对 X、Y 调用 `writeInt32`，负数按有符号扩展编码。`Key$Code.<clinit>`（`0xe6628`）给 `BTN_MOUSE` 赋值 `0x110`；`CommandDispatcher$4`（`0xb0168`）映射到分支 16，`CommandDispatcher.onKeyEvent`（`0xf2cec`）调用 `dispatchMouseEvent`。双端编码见 `Anymote.mouseMessage`，测试向量见 `shared/spec/mouse.json`。实际指针速度、输入法兼容性及截屏延迟仍需真机验证。
