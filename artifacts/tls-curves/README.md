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

## 适用范围

以上校验值对应 1.0.53 样本。请先在离线副本上核对原文件的架构、大小和 SHA256。`tools/patch_tls_curves.py` 校验指令上下文，不能单凭该检查判定其他系统版本兼容。

历史真机结果与限制见 [TLS 测试记录](../../docs/tls-curves.md)。替换系统库可能导致系统无法启动，授权 ADB 不代表已取得系统分区写权限。完整 OTA 的写入范围见[刷机风险](../../docs/flash.md)。
