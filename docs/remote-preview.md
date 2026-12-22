# 手机遥控、画面同步与设备状态（0.6.0）

手机与投影仪接入同一个可信局域网。连接后可从首页进入「遥控面板」「画面同步」「设备状态」。画面同步会打开带预览的遥控面板，普通遥控默认不取帧。投影仪须支持 [Anymote](remote-control.md)；中转只负责画面。

## 操作

- 选择「方向键」「触控板」或「鼠标」。触控板滑动一次发送一个方向键，轻点确定。鼠标按滑动距离移动指针，轻点发送左键。用下方操作区控制，点预览图进入或退出全屏。按住音量键可连续调节。
- 输入文字前，用方向键或鼠标让投影仪输入框获得焦点。在手机上点「输入」，编辑好再发送。`input_method` 一次提交整段 UTF-8 文本；入队成功没有输入框回执，实际显示取决于投影仪输入法和前台应用。避免输入敏感内容。
- 双端 `RemoteCapabilities.isFocusSupported` 根据型号及 `sysconfig.device` 隐藏已知不支持的对焦键。未知机型保留按键。未确认其他功能的机型限制。

## 画面来源（二选一）

**远程助手**：在投影仪的本机模式开启远程助手，手机选「远程助手」，输入投影仪应用设置中显示的 PIN。需要投影仪应用具备系统截屏权限。若能读取状态却无法截屏，可选下面的中转方式。

**ADB 中转**：电脑已安装 Android Platform Tools，且已获得目标投影仪授权。用 `adb devices` 确认目标状态为 `device`，将下面的示例地址和设备标识替换为实际值：

```sh
python3 tools/adb_preview.py --bind 192.168.1.10 --phone 192.168.1.21 --serial YOUR_SERIAL
```

`--bind` 是电脑地址，`--phone` 是手机地址。手机选「ADB 中转」，填电脑 IPv4（不带端口）和终端显示的 16 位临时码。确认画面来自当前遥控的投影仪。中转固定使用 TCP 9400，限制来源 IP，校验 `X-Pin`，仅允许两个截图路径；退出时在电脑按 Ctrl+C，重启后临时码更新。两种来源都使用明文 HTTP，勿在公共网络使用或将端口映射到公网。

手机收到一帧后，助手模式等待 200 ms，中转模式等待 450 ms 再取下一帧。实际刷新时间还包含截屏、传输和解码耗时。连续截图没有音频，受保护内容可能黑屏。暂停后保留最后一帧；点「截图」会重新获取**此刻**的原尺寸 PNG，通过系统文件选择器保存。切到后台停止轮询。读取失败后检查来源、权限、PIN 或手机 IP，再点「继续」。

实现位置：`AgentService.screenshot` 通过 `SurfaceControl.screenshot` 输出最大宽 800 的 JPEG 预览或原图 PNG；`tools/adb_preview.py:capture` 两条路径都调用固定的 `adb -s SERIAL exec-out screencap -p`。双端 `ScreenPreview` 分别请求 `/screenshot?preview=1` 和 `/screenshot`。离线测试：`python3 -B -m unittest tools.test_adb_preview`，模拟取帧、来源限制、临时码、路径及失败响应。

## 设备状态

使用投影仪端 0.6.0 远程助手和 PIN，独立于 ADB 中转。状态页完成一次 `/status` 请求后等待 2 秒再刷新；403 可在本页更正 PIN，404 回退到 `/info` 并提示升级。IP 显示当前遥控地址。

`agent/ProjectorStats.kt` 对 `/proc/stat` 前八项计数做差，空闲时间包含 iowait，首次取样等待下一帧；系统限制读取时显示不可用。内存来自 `ActivityManager.MemoryInfo`，存储来自 `StatFs` 的数据分区，容量与标称闪存大小可能不同。型号、Android、固件取自 `Build`，序列号、DLP、MCU 取自 `HolatekApi`。`DLP_CMD_DMD_TYPE` 仅作可选类型读取，尚未确认独立 DMD 版本接口，缺失值显示 `—`。

## 鼠标协议证据

仓库 `apks/GoogleRemote.apk` 的 `classes.dex` 中，`Messages$MouseEvent.writeTo`（code_item `0x179db4`）对 X、Y 调用 `writeInt32`，负数按有符号扩展编码。`Key$Code.<clinit>`（`0xe6628`）给 `BTN_MOUSE` 赋值 `0x110`；`CommandDispatcher$4`（`0xb0168`）映射到分支 16，`CommandDispatcher.onKeyEvent`（`0xf2cec`）调用 `dispatchMouseEvent`。双端编码见 `Anymote.mouseMessage`，测试向量见 `shared/spec/mouse.json`。实际指针速度、输入法兼容性及截屏延迟仍需真机验证。
