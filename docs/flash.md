# 刷机指南（官方方式 / 本地升级 / 风险与回退）

## 1. 官方刷机方式（U 盘本地升级）

官方步骤（坚果 M6）：

1. 下载 `update_jmgo.zip` 到 **U 盘根目录**；
2. U 盘接入设备；
3. 打开设备 → `设置 - 关于 - 系统升级`；
4. 系统升级界面点击 **“本地升级”** → **“立即安装”** → 等待升级成功；
5. 过程机器会关机并自动重启，**切勿断电**。

底层流程（逆向结论见 `docs/device.md` §6）：
U 盘 zip → `com.jmgo.update` 复制到 `/cache/ota_update.zip` → 写 `/cache/recovery/command --update_package=...` → 重启进 AOSP recovery → 验签 → `updater-script` 逐分区刷写 → 自动重启。

## 2. 刷入自制（重签）包

官方包的签名证书与[仓库证书](../artifacts/certs/README.md)一致。自制包先做[离线回归](repack.md)，本仓库未验证重签整包在当前设备上的完整安装和回滚。验签、机型与时间戳检查、各分区写入是不同阶段。

**即使 system 未改动，也不要把刷入重签包当成无风险预检。** [官方脚本](../artifacts/updater-script)会写入 system、boot、uboot、uenv、tz、AQ、pq、rootfs 和 adsp。刷写前备份个人数据，确认型号、固件来源、供电及恢复条件。

## 3. 兜底恢复手段

两条路径的启动前提不同：
- **Android 侧**：系统里的「本地升级」（U 盘 `update_jmgo.zip` → recovery OTA）；
- **Linux 世界侧**：U 盘 `upgrade.pkg` 救砖（独立于 Android，见 `usb-rescue.md`）。

| 场景 | 恢复方式 |
|---|---|
| Android 可启动且官方升级页可用 | 核对原厂包与版本限制后才考虑本地升级。不能用较旧的包直接覆盖较新的构建。 |
| 仅 recovery 可启动 | Android 的本地升级入口不可用。先查看实际菜单和日志；清除数据会丢失用户文件，不能修复损坏的系统分区。 |
| Android 和 recovery 均不可用 | 只有引导器、Linux 环境和升级器仍能运行且有兼容包时，才可能通过 [U 盘恢复](usb-rescue.md)。 |
| recovery 损坏 | OTA 脚本没有直接写 p4；`ro.expect.recovery_id` 不能保证系统能自动修复。 |

不要改动底层刷写逻辑。

## 4. 掉电/中断处理

先确认升级是否仍在进行，避免反复断电。中断后记录最后的提示、是否能进入 Android 或 recovery，再按上表判断。未确认 M6 专用的 recovery 按键组合。若引导或 Linux 分区受损，应停止尝试并联系维修。

## 5. ADB 只读排查

仅在 Android 可用、设备已授权且目标唯一时执行。`userdebug` 不代表当前 shell 是 root；日志可能需要额外读取权限，分享前请脱敏。

```bash
adb devices
adb shell id
adb shell getprop ro.product.device
adb shell getprop ro.build.date.utc
adb pull /cache/recovery/last_log .
adb logcat -d -b all > all.log
```

## 6. 危险操作清单（勿做）

- 禁止：用 `dd` 写 p1/p2/p22/p10 等底层分区；
- 禁止：修改 `updater-script` 增删固件分区写入；
- 禁止：在非官方 recovery 中乱格式化 `misc`（会丢 OTA 状态）；
- 禁止：签名/打包未自检就上机（务必 `verify_ota.py`）。
