# TLS 曲线修复产物（libjavacrypto.so 补丁版）

来源：JmGO M6 设备 `/system/lib64/libjavacrypto.so`、`/system/lib/libjavacrypto.so`
（构建 `1.0.53`，Android 7.0 / NRD90M）。修改方式见 [`docs/tls-curves.md`](../../docs/tls-curves.md)。

每个文件仅改 4 字节：把 `SSL_CTX_set_tmp_ecdh()` 调用改为 NOP。

| 文件 | 架构 | 偏移 | 原始字节 → 补丁字节 |
|---|---|---|---|
| `lib64_libjavacrypto.so.patched` | arm64 | `0x15310` | `a2 d3 ff 97` (bl) → `1f 20 03 d5` (nop) |
| `lib_libjavacrypto.so.patched` | arm (Thumb-2) | `0xc5c2` | `f9 f7 5c ef` (blx) → `00 bf 00 bf` (nop; nop) |

## SHA256

| 文件 | SHA256 |
|---|---|
| 原始 `lib64/libjavacrypto.so`（172216 B） | `812c4dd485c92a23509ebee1f70c37857ab5afeede8e5e7c87eee60dfd6a7727` |
| 补丁 `lib64_libjavacrypto.so.patched` | `729c493c008be5d057738253b893ed420c2d4c692c41a5d485e33c1c32bcc373` |
| 原始 `lib/libjavacrypto.so`（111228 B） | `fc136049e89354ad15b44ba00ade31bc27abe8ef0353e8ddf747ffa99adff5c1` |
| 补丁 `lib_libjavacrypto.so.patched` | `cd95dd426baea48dff4d1418dc17483e8511c7017580c894df503fb92ae4e7f2` |

## 应用方式

优先用工具现场生成/写入，保证上下文校验（非 1.0.53 会拒绝）：

```bash
# 写入 system.img（原位，macOS 可做）
python3 tools/patch_tls_curves.py --in-img work/system.img

# 或对单独提取的库文件打补丁
python3 tools/patch_tls_curves.py libjavacrypto.so libjavacrypto.patched.so
```

已刷好系统的设备可直接用本目录产物覆盖（需 root，操作前先备份原文件）：

```bash
adb root
adb push lib64_libjavacrypto.so.patched /data/local/tmp/libjavacrypto.so.64new
adb push lib_libjavacrypto.so.patched   /data/local/tmp/libjavacrypto.so.32new
adb shell 'mount -o remount,rw /system && \
  cp /system/lib64/libjavacrypto.so /data/local/tmp/lib64_libjavacrypto.so.orig && \
  cp /system/lib/libjavacrypto.so    /data/local/tmp/lib_libjavacrypto.so.orig && \
  cp /data/local/tmp/libjavacrypto.so.64new /system/lib64/libjavacrypto.so && \
  cp /data/local/tmp/libjavacrypto.so.32new /system/lib/libjavacrypto.so && \
  chmod 644 /system/lib64/libjavacrypto.so /system/lib/libjavacrypto.so && \
  sync && mount -o remount,ro /system'
adb reboot
```

回滚：把备份的两个 `*.orig` 拷回原路径并 `adb reboot`（或重刷官方包）。

> 提示：本目录的 `.patched` 是构建 `1.0.53` 的二进制，与 `tools/patch_tls_curves.py`
> 生成结果逐字节一致（`cmp` 已校验）；其它构建请以工具上下文校验为准。
