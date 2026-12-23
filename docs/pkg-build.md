# 自制 DLM 救砖包（`upgrade.pkg`）指南

> 本文记录离线样本分析和工具的历史用法。未验证自制包在 M6 1.0.53 上的接受、刷入、启动和回滚。
> 前置知识：[`pkg-format.md`](pkg-format.md)（容器格式与校验链）与
> [`usb-rescue.md`](usb-rescue.md)（刷机流程）。工具：`tools/pkg_dlm.py`、
> `tools/dlm_aes_emu.py`、`tools/pkg_build.py`。

## 0. 可行性结论（2026-10 状态）

| 环节 | 状态 | 说明 |
|---|---|---|
| 容器结构（头/记录/追加块） | 样本跨度吻合 | 16 条记录，部分字段含义仍待确认 |
| 记录与分区 | 部分确认 | `load` 写入路径未确认，见 pkg-format §7.2 |
| AES 算法 | ✅ 标准 AES-128-CBC | Unicorn 执行固件代码实证（含标准向量） |
| 默认密钥 | ✅ 机制明确 | = **该固件版本的编译常量（栈保护金丝雀）×4，iv=0**；随版本随机 |
| 文件头 112B + 摘要 blob 加解密 | ✅ 可复现 | `pkg_build.py` 按设备代码同款算法生成 |
| 文件级 SHA-256（[368:EOF]） | ✅ 可复现 | 重算并加密写入 |
| 32B 每记录字段 | 语义未完全确认 | 更换内容后原字段是否仍然有效未知 |
| 头部 0x4C 标志位组合 | ⚠ 未实测 | 提供 `--flags` 直接写值 |

**兼容性未确认。** [历史样本记录](pkg-format.md)显示离线检查未通过，另有官方包在设备上可用的历史反馈。两者不能确定设备当前运行的升级器版本。近期实机 Android 构建号为 `1.0.53`，不能据此推断 Linux 组件批次或保证救援可用。

## 1. 第一步：拿到目标版本的 `libdtv_common.so` 并验证

以下为历史分析环境记录。普通 ADB 会话不默认具有 root 权限。

`work/rootfs_x/` 是[解包指南](unpack.md)中的临时输出目录，仓库不附带该目录或对应固件库。历史样本的来源为 1.0.53 OTA。

历史离线检查（只涉及部分字段）：

```bash
python3 tools/dlm_aes_emu.py keyscan <该lib> JMGO_M6_upgrade_loader.pkg
# 结果仅适用于所用样本和库，不代表设备端的完整验收结果。
```

## 2. 第二步：改装（推荐路线）

```bash
# 以官方 pkg 为基底，替换一个组件（例：boot），版本号必须比设备当前版本“更新”
python3 tools/pkg_build.py repack \
    --base JMGO_M6_upgrade_loader.pkg \
    --lib  <设备当前版本的 libdtv_common.so> \
    --replace boot=/path/to/my_boot.img \
    --version t-apollo-mp-1600 \
    --out custom.pkg
```

要点：
- `--replace` 可多次；未列出的组件（含 sysm、cfig、adsp 追加块、32B 字段）
  **原样保留**，风险最小。
- `--version` 必须“更大”（校验逻辑按 `_ \n,.` 切分后逐段数字比较，
  只接受更新版本）。默认沿用原值 +9999 的做法不安全，建议显式指定更合理的串。
- `--flags` 对应文件头 0x4C：bit0x10 跳过 ID 校验、bit0x40 跳过型号校验
  （若不确定，保持 0 与官方一致）。
- boot 损坏可能导致 Android 无法启动，不能假设一定能重刷；
  不要第一步就动 uboot/rootfs/tzbp。

自检（必须）：用同一 lib 检查重新生成的记录常量与文件头：

```bash
python3 tools/dlm_aes_emu.py keyscan <该lib> custom.pkg        # rc=0 且两个 OK
python3 tools/pkg_dlm.py list custom.pkg                        # 结构/尺寸与原件一致
```

## 3. 可选：从零装配

```bash
python3 tools/pkg_build.py build --lib <目标版本 lib> \
    --company jmgo --model JmGO_mt5863_64_n --version <ver> \
    --cfig artifacts/pkg/cfig-partition-table.bin \
    --component uenv=... --component misc=... --component boot=... \
    --component rfsA=... --component 3rdp=... --component 3rdw=... \
    --component perm=... --component pqda=... --component aqda=... \
    --component logo=... --component tzbp=... --component adsp=... \
    --out new.pkg
```

注意（与 repack 相比风险更高）：
- 新增记录的 **32B 字段**由工具填 `AES(32×0)` 占位：其真实语义（可能为
  payload 摘要/HMAC）尚未完全确认，存在校验不过的设备端行为差异；
- `adsp` 的追加块里带客户版本串，全新建包时工具用常规占位（“iPAd”+0）——
  是否影响 adsp 升级校验未实测；**建议 adsp 直接用 repack 保留**；
- `load` 携带引导器镜像，实际写入路径未确认。不要修改底层分区内容。

## 4. 真机验证边界

没有自制包成功刷入或可靠回滚的实测记录。升级器可能在启动阶段自动处理 U 盘文件，不要将自制包放在日常使用的启动介质上。分区风险与恢复前提见 [U 盘救砖机制](usb-rescue.md)。

> 强烈建议第一次测试前，先用模拟执行把整条“读取→校验”链跑一遍：
> `dlm_aes_emu.py keyscan` 只能验证头与常量字段；文件级 SHA-256 由
> `pkg_build.py` 重算（规则已确认），如需完全模拟可继续用 Unicorn
> 调用 `x_dlm_integrity_check`（见 pkg-format §5.3 的调用点）。

## 5. 工作原理速查（与 pkg-format 对应）

- 文件头 112B（明文布局）：`company[4] | "#DH@FiRm"[8] | version[56] |
  "#DH@FiRm"[8] | flags[1]+pad[3] | model[32]`；随后 AES-CBC 加密，IV=0。
- 摘要 blob 256B：[0:32]=SHA-256([368:EOF])，[32:256] 用途未明（占位 0）。
- 记录：`name[8] | u32(64+payload) | AES("reserved mtk inc") | AES(32B) |
  "iMtK" | u32 0x38 | 56B | payload`。
- `cfig`：`name[8] | u32(表长) | AES(常量) | AES(32B) | 表文本`（无 iMtK 块）。

## 6. 常见问题

- **keyscan 报 “未找到金丝雀常量模式”**：该版本 DLM 可能改用其它密钥来源
  （客户密钥路径）。先 `strings lib | grep customer` 确认；并在设备上抓
  `dlm_aes` 运行时参数（gdb/预加载）——本仓库暂未覆盖该分支。
- **自制包比官方包小/大很多**：总长 = 368 + Σ(60+64+payload)（cfig 少 64），
  与官方结构一致即可；U 盘 FAT32 单文件 <4GB。
- **关于 sysm**：官方 pkg 的 sysm 比 OTA 镜像短，内容编码或加密方式未确认（见
  pkg-format §7.1），直接在包内替换应用不可行；要定制 system 请走 OTA 路线
  （见 docs/repack.md、docs/flash.md）。
