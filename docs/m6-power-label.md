# M6 拆除电池后，桌面显示「电源」

**适用范围**：已确认拆除电池、使用适配器的 `JmGO_M6`，固件 `1.0.53`，官方桌面 `3.0.0.038`。补丁只处理官方桌面顶部的红色电池框和 `0%`，在这台机器实测的状态组合下显示「电源」。未安装到投影仪，尚无真机显示结果。

## 现象与接口

2026-12-29 真机只读检查：`/sys/class/power_supply/ac/online` 为 `1`，`dumpsys battery` 报 `AC powered: true`、`present: true`、`level: 0`。已拆电池，系统仍同时报告接电、电池存在和电量为零。授权 ADB 可分别复核：

```sh
adb shell cat /sys/class/power_supply/ac/online
adb shell dumpsys battery
adb shell service call holatekos_mananger 1 i32 0 i32 115
adb shell service call holatekos_mananger 1 i32 0 i32 116
```

后两项多次读取的 Parcel 第二个字分别是 `00000002`、`00000000`。115 的 `2` 在服务中名为 `BATTERY_FULL`，不能用它单独判断接电。`DlpProvider.set` 没有 115/116 分支，详见[设置 API §7](settings-api.md)。检查系统设置、属性及下列绘制逻辑，未找到单独切换桌面电池显示的开关。不要用模拟电量或更改硬件状态来控制此图标。

**先区分显示位置**：采样时前台是播放器，未切回桌面。播放中或其他应用里的图标还可能来自应用自身或 `ImageBrowser` 的[悬浮状态栏](settings-inventory.md)。后者有整栏显隐广播，`StatusBarView$2.onReceive` 的 M6 路径（DEX `0x8be56` 起）使用 `prgs_background`（`0x7f020071`），另行设置百分比。此补丁不修改该栏、Android SystemUI 或电池安全告警。

## 桌面绘制证据

`dumpsys package com.jmgo.launcher` 返回 `versionCode=300038`、`legacyNativeLibraryDir=/system/app/JmGoOS/lib`、`primaryCpuAbi=armeabi`。系统独立库 `/system/app/JmGoOS/lib/arm/libcocos2dlua.so` 和 `JmGoOS.apk` 内 `lib/armeabi/libcocos2dlua.so` 均为 18423544 字节，MD5 均为 `9a339ee70fa44b9f9766246304974834`；另通过 `adb exec-out` 核对了偏移 `0x83a000` 的 4096 字节，一致。下列 DEX 偏移以 `classes.dex` 起点为准，Thumb 地址与此库文件偏移相同。

1. `AboutSetting.isP2Devices`（DEX `0x1fda44`）包含 `JmGO_M6`。`JGTopInfoView::updateWifiAndBattery`（`0x83b7fe–0x83b80e`）在此分支调用 `JGBatteryProgressBar::updateUI`。原版和开关版的 `JGTopInfoView::init`（`0x83c410–0x83c42e`）均通过 `Node::schedule` 注册该回调（GOT `0x1179a94` 指向 `0x83b6d1`），间隔参数 `0x40000000` 即 2 秒，初始化时还直接调用一次。桌面在前台运行时可等下一次刷新，实际延迟未实测。
2. `updateUI`（`0x83a2ec`）调用 `getBatteryLevel`、`getAcDcState`；`HolatekOSManagerHelper` 对应 Java 方法（DEX `0x204010`、`0x203f40`）读取 `get(0,116)` 和 `get(0,115)`。更改 Android 电池服务的测试值不能直接替换这两个读数。
3. `0x83a33a–0x83a366` 生成百分比；`0x83a37a` 判断状态是否为 1，决定是否显示充电标志；`0x83a40a` 比较电量和 9，≤9 时加载 `assets/res/topInfo/battery/battery_low_frame.png` 和 `battery_low_solid.png`，两张图的不透明像素为红色 `#e60012`。供电状态为 2 时，0% 仍走红框分支。
4. `setUI`（`0x839f7c`）把电池框和文字分别添加到控件，进度条和充电标志添加到电池框。补丁在 `0x83a336` 转入 `0x83a38a`，保留 `115 == 2 && 116 == 0` 限制，满足显示条件时隐藏电池框并用原文字控件显示「电源」，其他情况恢复电池框及百分比。两条换肤路径合并到 `0x83a3bc`，保留充电与普通填充图的选择。

## 开关版与固定版

- **开关版 `--switchable`**：在 2/0 时，`0x83a398` 调用库已有的 `access@plt`（`0x517cc8`），检查 `/sdcard/.jmgo-power/` 是否存在。路径以 `/` 结尾，同名普通文件不会开启。目录存在且可访问时显示「电源」，无标记或访问失败时沿用原显示。`0x83a3fc` 合并两种电池框的加载逻辑，`0x83a484` 判断是否继续绘制低电量填充；`0x83a490` 和 `0x83a4a8` 分别保存路径与文字。
- **固定版**：省略 `--switchable` 仍生成旧版，2/0 时直接显示「电源」，不读取开关。已有固定版时请从原版备份重新生成，或先 `--restore` 再生成。两种版本不能叠加。

开关版需一次性手动部署并让桌面加载新库。开关默认关闭，使用共享存储里的空目录保存选择，重启后目录仍在就继续开启。每次 `updateUI` 重读，切换后请回到官方桌面等待电量刷新。清理工具或有存储权限的应用也能改变开关，勿在此目录存放文件。此处没有实际切换供电来源。

**日常切换**：Android 0.22.0 / iOS 0.9.0 起，手机「工具箱 → 投影仪设置」通过已授权 ADB 切换「桌面电源标识」，管家「系统设置 → 电源管理」在本机切换同一项。两个入口相互独立，均无需助手 PIN。操作与权限见[应用说明](app.md)。开关版是系统原生库，不能作为 APK 安装。普通授权 ADB 在此固件上是 `shell` 用户，无法直接部署到只读的 `/system`；没有可恢复的系统维护方式时请保留原版。

实机只读核对：`dumpsys package com.jmgo.launcher` 返回 `READ_EXTERNAL_STORAGE` 和 `WRITE_EXTERNAL_STORAGE` 均为 `granted=true`。`pm path com.jmgo.launcher` 返回 `package:/system/app/JmGoOS/JmGoOS.apk`。`/sdcard` 对授权 ADB shell 可读写，检查时标记目录不存在。以下命令只读检查补丁所在的 4 KiB 代码块：

```sh
adb shell 'dd if=/system/app/JmGoOS/lib/arm/libcocos2dlua.so bs=4096 skip=2106 count=1 2>/dev/null | /system/bin/busybox sha256sum'
```

原版真机返回 `29da6fd540cb88b64d682eab56ae13ec65e5e284659f88967bbe945db9453852`，开关版离线计算为 `7d54f0d838a1f7ae5e962e1261d460e1b91b914fba7f8d54ae81e4d7b53bd3da`。代码块校验供识别版本用，完整库另按下表核对。

## 生成或还原离线副本

使用 [patch_m6_power_label.py](../tools/patch_m6_power_label.py)，仅需 Python 3.9+ 标准库。在支持硬链接的本地文件系统上运行，目标路径必须不存在。原始文件始终保留。两种输入任选其一：

```sh
# 方式一：只读获取独立库，生成新库并验证可还原
mkdir -p work
adb pull /system/app/JmGoOS/lib/arm/libcocos2dlua.so work/original.so
python3 tools/patch_m6_power_label.py --switchable work/original.so work/switchable.so
python3 tools/patch_m6_power_label.py --restore work/switchable.so work/restored.so
cmp work/original.so work/restored.so

# 方式二：已解包的 raw ext4 system.img（4 KiB 块），预留完整副本的磁盘空间
python3 tools/patch_m6_power_label.py --image --switchable work/system.img work/system-power.img
```

方式二从[解包指南](unpack.md)的镜像中定位独立库，输出新的镜像，只改库内一个数据块。还原镜像副本时同时传入 `--image --restore`。工具核对整个库的 SHA-256、原始指令和输出回读结果。原 APK、其签名和 APK 内的库均保持原样。

| 独立库 | SHA-256 |
|---|---|
| 原版或还原后 | `2b6b5e8a954975003a070c0780673030f10dc12604cf8192f1955586cc5771dc` |
| 开关版 | `1a8d5b932d420081cf72fb1ab323385703e96242357c08fdf8645369d2d5fe98` |
| 固定版 | `d0e562d03df2951fbb69cf1f968f92631212bb9d3927919acc9d136bc8a054a0` |

## 验证和风险

- [check_m6_power_label.py](../tools/check_m6_power_label.py) 在隔离环境用 Unicorn 2.1.4 运行 `python3 tools/check_m6_power_label.py work/original.so`。实际执行原版与补丁版 `updateUI` 的 Thumb 分支，模拟 JNI、`access`、字符串和绘图库调用。状态 0–5 × 电量 0–100，固定版 606 组、开关版连续开启和关闭 1212 组对照通过。库还原后 `cmp` 一致。用含两个不连续 extent 的模拟镜像验证了写入和还原，只有一个块内 167 字节（开关版）或 70 字节（固定版）发生变化。未测试完整官方镜像的重打包、启动或实际渲染。
- `python3 -B -m unittest remote.tools.test_power_label remote.tools.test_direct_adb` 离线验证生成的空目录命令、拒绝不兼容版本、保留同名文件与非空目录，以及手机 ADB 写入前后的检查。授权 ADB 在原版真机只读返回 `label=2`（未识别开关版）。安装后需人工核对：先看关闭时的电池，打开后回桌面检查文字与位置，再从另一端关闭并确认复原。未对设备执行这些写入。
- 这是为已拆电池的机器选用的显示规则。读数相同的其他情况也会显示「电源」。装回电池应恢复原库。若读数变化，桌面会继续按原逻辑显示电池。补丁不向 MCU 写入，不改变供电、自动亮度、低电量或温度保护策略。
- 生成的文件不会自动生效。若运行时加载了其他路径的库，修改独立库可能无效。库不匹配可能导致桌面及内置设置无法打开；保留匹配的原版和恢复途径。不要仅为图标刷写含底层分区的整包，参阅[刷机风险](flash.md)。
