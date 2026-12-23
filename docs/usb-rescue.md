# U 盘救砖机制分析（`upgrade.pkg`）

> 历史反馈：官方 `.pkg` 样本曾触发开机升级。当前 M6 1.0.53 未进行救援或断电恢复测试。
> 本文给出该机制的组件级分析（基于对本次固件全部相关固件件的逆向结论）。
> 结论均可复现：见 §7 命令。

## 1. 结论速览

- 这台设备是 MTK（MStar 血统，MT5863/C30 平台）**"双世界"（two-worlds）架构**：
  SoC 上同时存在 **Linux 世界**（`linux_rootfs` + `basic` 中间件）与 **Android 世界**。
  `ro.mtk.twoworlds=1`（build.prop）即为此特性；开机时 Linux 世界先起、常驻，
  Android 作为"前台世界"运行。
- **U 盘整机刷机（救砖）由 Linux 世界里的中间件升级器完成**——即
  `libmtkapp.so` 中的 **NAV_UPDATER** 模块（MTK Navigator 平台的软件升级组件）：
  开机/插 U 盘时在 U 盘根寻找 **`upgrade.pkg`** → 完整性校验 → 按分区表擦写
  eMMC →（可选）切换 bank → 重启。
- 分区名表与包文件名由内核驱动 `basic/dtv_driver.ko`（`DRVCUST_InitQueryUptr`）
  提供的平台查询表给出；bootloader 镜像 `uboot.bin`（p1）内也含同一组
  `mt5863_m1v1_cn` / `upgrade.pkg` 字符串（用于启动阶段的识别）。
- 升级器运行在 Linux 环境。Android 无法启动时仍可能进入升级流程，但依赖引导器、Linux 环境和匹配的包。双 bank 的物理布局及回滚能力未确认。

## 2. 参与组件与职责

| 组件 | 位置 | 职责 |
|---|---|---|
| Boot ROM + `uboot.bin`(p1) | eMMC 引导区 | MSDCBOOT/Preloader 引导；镜像内含 `mt5863_m1v1_cn`、`upgrade.pkg` 字符串 |
| Linux 世界 | p10 `linux_rootfs`(squashfs，内含 `/basic` 中间件目录) | 常驻后台世界；提供升级器、TV 中间件、驱动（dtv 名单中的 `basic` 分区序号 10 → 物理 p11，未直接实证） |
| `basic/dtv_driver.ko` | Linux 世界内核模块 | 平台查询表（板型/包名/分区名）、eMMC 读写擦 API（`MSDCPART_*`、`Loader_*`） |
| `basic/libmtkapp.so` → NAV_UPDATER | Linux 世界用户态 | 找包、校验、擦写、双 bank 切换、重启；自带 UI |
| `basic/libusb_detect.so`(udetect) | Linux 世界 | USB 插拔/挂载检测（挂载点 `/dev/shm/shm_tmp/mnt/usb/...`） |
| `/etc/rc.local` + `/etc/checker.sh` | Linux 世界 | **应用级**升级（tgz 包）入口，`file_upgrading` 内核参数触发 |
| `com.jmgo.update` + `update_jmgo.zip` | Android 世界 | Android 世界自身的 OTA（见 docs/ota-signature.md），与 pkg 救砖是两套体系 |

## 3. 流程（开机救砖）

```
上电
 └─ SoC BootROM → MSDCBOOT/Preloader → u-boot(p1)
      └─ 启动 Linux 世界（linux_rootfs squashfs + basic 中间件）
           └─ NAV_UPDATER(usb 触发) / rc.local
                ├─ udetect 挂载 U 盘
                ├─ 在 U 盘查找 upgrade.pkg
                ├─ nav_updater_integrity_chk / c_dlm_integrity_check（完整性校验）
                ├─ 按 dtv_driver 分区表逐分区 erase/write（c_fm_erase_flash_part + MSDC 写入）
                ├─ _nav_updater_toggle_dual_bank / c_pcl_toggle_dual_bank_by_mask（双 bank 切换）
                └─ nav_updater_start_reboot_upgrade → "reboot system to upgrade firmware"
                     └─ 重启进入新固件（Android 世界）
```

升级器还有自己的屏上 UI（`_nav_updater_view_*`：进度条/确认列表），
即用户看到的"升级中"画面来自 **Linux 世界**，而不是 Android 的 recovery。

## 4. 证据链

### 4.1 `basic/libmtkapp.so`（NAV_UPDATER 模块）

符号（节选自符号表/字符串）：

```
nav_updater_trigger                 # 触发升级：trigger usb|internet|broadcase|uli|oad
nav_updater_download_firmware_and_trigger_update
nav_updater_start_reboot_upgrade    # -> "<NAV_UPDATER> reboot system to upgrade firmware"
nav_updater_integrity_chk
c_dlm_integrity_check               # "check %s integrity success/failed!"
c_fm_erase_flash_part               # 通过文件管理/驱动层擦除指定分区
_nav_updater_toggle_dual_bank
c_pcl_toggle_dual_bank_by_mask      # MTK 双 bank 切换
a_cfg_set_svl_tsl_dual_bank / a_cfg_get_svl_tsl_dual_bank   # SVL/TSL 版本表
a_util_dual_bank_{svl,tsl,nwl,lol,satl}_fs_store
a_mtktvapi_oad_start_flash          # OAD（空中升级）入口
nav_updater_oad_set_fw_path         # /3rd_rw/upgrade
nav_updater_usb_init / _nav_updater_usb_get_fw / _nav_updater_usb_rmv_dev_nfy_handler
```

关键字符串/路径：

```
upgrade.pkg                                     # 包名
/upgrade/upgrade.pkg                            # 默认固件路径
/3rd_rw/upgrade/upgrade.pkg                     # 中间件侧默认存放位置
http://192.168.1.1/upgrade.pkg                  # LAN 下载源（dl_svr）
trigger usb|internet|broadcase|uli|oad          # 触发来源枚举（usb=U 盘）
sign kern root sysm chrm                        # 代码内标签表（OAD 侧线索；实测 USB pkg 的记录名为 uenv/load/recv/…，见 §4.5）
<NAV_UPDATER> Updater is running!! / recording!! / nav updater active!
pause menu
```

### 4.2 `basic/dtv_driver.ko`（平台表 + 刷写 API）

- 非剥离（`not stripped`）aarch64 模块；`DRVCUST_InitQueryUptr` 注册查询表，
  对 `.rela.text` 取样可看到以下字符串**全部**被该函数引用：

```
mt5863_m1v1_cn        (项目代号)
upgrade.pkg / upgrade / .pkg
uboot uboot_env misc recovery boot system userdata cache dmverity
linux_rootfs basic perm 3rd_ro 3rd_rw reserved channelA channelB
pq aq logo bootlogo tzbp adsp part_23 part_24 part_26..part_31
```

  见 `artifacts/rescue/partition-table.txt`（完整表）。
- 刷写 API：`MSDCPART_Read/Write/Write64/Erase/ShowPartition`、`Loader_*Msdc*`、
  `STORG_SyncMsdcRead`、`MSDC_EEPROM_*`。用户态升级器通过 ioctl 调这些接口完成分区写。

### 4.3 bootloader（p1 `uboot.bin`）

- 版本/平台：`2011.12`（u-boot）、`MTK/DTV/ROMCODE/MSDCBOOT/V01.00`、
  `EMMC boot`、`Hotboot preloader error !`、`Return back to preloader`（与 MCU T8032 握手）。
- 同一组标识字符串：`5863DTMBC_VDRTuner_P_atdeu`、`mt5863_m1v1_cn`、
  `upgrade.pkg`、`upgrade` —— 启动阶段即可识别救砖包名。
- u-boot 内**没有**常规 USB 命令字符串（`usb/fat/mass` 均无），结合双世界架构，
  实际找包/刷写动作发生在 Linux 世界（§4.1），bootloader 侧仅保留标识/兜底路径。

### 4.4 应用级升级（非整机）

- `/etc/init.d/rcS` → `/etc/rc.d/rc.local`：**仅当内核命令行含 `file_upgrading`** 时，
  挂载 `perm`/`3rd` 分区并执行 `/etc/checker.sh`。
- `/etc/checker.sh`：在本地 `/fw_upgrade/` 或 U 盘挂载点查找 `download.xml` +
  `*.tgz`（应用包），按 XML 解包到目标目录、更新 `version.xml`，随后
  `insmod /basic/dtv_driver.ko; reboot -f`。这是"应用/资源包"级别的 U 盘升级。

### 4.5 真实样本对照（`JMGO_M6_upgrade_loader.pkg`，2024-08，709MB）

已获得官方救砖包样本并完成逐字段解析（详见 [`pkg-format.md`](pkg-format.md)）。
包内 16 条记录 → 物理分区（**cfig 序号 + 1 = mmcblk0pN**，映射见 pkg-format §2.1）：

- `load` → **uboot(p1)**（= OTA `uboot.bin` 逐字节一致）；`uenv`→p2、`misc`→p3、
  `recv`→p4（recovery）、`boot`→p5、`sysm`→p6（system）、`rfsA`→p10（linux_rootfs）、
  `perm`→p12、`3rdp`→p13（3rd_ro）、`3rdw`→p14（3rd_rw）、`pqda`→p18、`aqda`→p19、
  `logo`→p21、`tzbp`→p22（tz）、`adsp`→p23；另有 `cfig`（分区表文本，不作写入）。
- 样本没有 `usrd(p7)/cach(p8)/ddb(p25)` 记录。无法据此保证数据保留或修复这些分区。
- `boot`/`rfsA`/`uenv`/`adsp`/`pq`/`aq` 与 OTA 内镜像逐字节一致；`sysm`（600MB ext4）
  为系统镜像的截断存储版（内容无 Android 明文串，疑似文件级加密，未证实），
  与 OTA 的 1.31GB 明文 system.img 内容不同（见 pkg-format.md §7.1）。
- [样本核对](pkg-format.md)中，使用 1.0.53 OTA 对应库的离线检查未通过。历史设备可用反馈没有附带当时的完整版本证据。当前设备 Android 构建号实测为 `1.0.53`，该样本在当前设备上的兼容性未验证。

### 4.6 救砖的基本条件与可救范围（结论：**软件救砖**，非硬件级）

整个链路是"BootROM（SoC 固化，硬件级）→ 引导器 uboot(p1) → Linux 世界
（linux_rootfs/p10）→ NAV_UPDATER 升级器"。**U 盘 pkg 救砖完全依赖这条链路能跑到
升级器**；pkg 本身不是 ROM 级恢复机制。各损坏场景下的可救性：

| 损坏对象 | 能否用 U 盘 pkg 救 | 说明 |
|---|---|---|
| boot(p5) / system(p6) | 有条件 | 样本包含对应记录，实际恢复需要完整升级链路。 |
| userdata(p7) / cache(p8) | 未确认 | 没有直接对应的记录，不能假设会重建。 |
| recovery(p4) | 有条件 | 样本含 `recv` 记录。 |
| misc、uenv、logo、perm、3rd、pq、aq、tz、adsp | 未逐项验证 | 样本包含相关记录；损坏若影响引导，可能无法进入升级器。 |
| **uboot(p1) / preloader** | ❌ | 引导器不运行就没人能读 U 盘执行刷写；u-boot 内无独立 USB/FAT 刷写栈（§4.3），pkg 虽携带 uboot 镜像（`load`）但**没有"运行中的刷写器"来写它** → 只能 SoC 级线刷（T8032/USB 工具，本仓库未覆盖） |
| **linux_rootfs(p10)（及 Linux 世界中其它必需分区）** | ⚠️ 大概率 ❌ | 救砖器本体就运行在 Linux 世界；p10 损坏 → 链路断在升级器之前。pkg 能重写 `rfsA`，但前提是升级器还能启动。双 bank 兜底未经证实 |

## 5. 恢复风险

- 样本携带与 uboot 一致的 `load`，但 `cfig` 未列序号 0。[分区映射分析](pkg-format.md)尚未确定升级器如何处理它，不能保证 p1 不会被写入。
- 双 bank 相关函数名不能证明存在可用的备用分区或断电回滚机制。升级中断可能同时破坏后续救援所需的环境。
- 操作前应另行备份用户数据。若启动链损坏，停止反复尝试，交由专业维修人员判断。

## 6. 尚未证实（后续工作，2026-10 更新）

- ~~`upgrade.pkg` 的容器二进制格式~~：已完成（`pkg-format.md`，含真样本+模拟执行验证）。
- 32B 每记录字段的精确语义（“codefile HMAC” 的比对源）。
- `load` 记录的写入路径/目标（序号 0/物理 p1 的 uboot；表内不列，见 pkg-format §7.2）。
- sysm 名字字节 0x01 的精确语义（pkg-format §7.3）。
- “开机即自动刷”是**自动触发**还是**屏上确认**（升级器含确认 UI 代码
  `_nav_updater_lb_confirm_proc_fct`，且字符串有 `pause menu`）。
- 双 bank 的物理布局（分区表未见 `*_a/*_b`，bank 概念可能只作用于 SVL/TSL 版本表与
  引导指针，未展开验证）。
- 样本 `sysm` 截断镜像在 flash 端的补齐行为（擦除后写 600MB，尾部是否保留）。

## 7. 复现命令

```bash
# 1) 解包 Linux 世界（纯 Python，含 LZO；见 tools/squashfs_lzo.py 头注释的变体说明）
mkdir -p work/rootfs_x
python3 tools/squashfs_lzo.py extract work/extracted/rootfs.bin work/rootfs_x

# 2) 关键证据
grep -rl "upgrade.pkg" work/rootfs_x            # -> basic/dtv_driver.ko, basic/libmtkapp.so
strings -a work/rootfs_x/basic/libmtkapp.so | grep -A2 -B2 "NAV_UPDATER"
strings -a work/rootfs_x/basic/dtv_driver.ko | grep -A40 "mt5863_m1v1_cn"
cat work/rootfs_x/etc/checker.sh                # 应用级升级脚本
grep -n "file_upgrading" work/rootfs_x/etc/rc.d/rc.local

# 3) bootloader 侧标识
strings -n 3 -a work/extracted/uboot.bin | grep -iE "upgrade|mt5863"
```
