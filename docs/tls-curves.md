# TLS 椭圆曲线限制：仅宣告 P-256 的分析与修复

> 涉及 Android 7.0 (API 24) 系统自带 TLS 栈（BoringSSL + Conscrypt）。
> 结论：**可通过替换 `libjavacrypto.so` 的 4 字节二进制补丁修复**，无需刷机包。

## 1. 现象

- 设备（JmGO M6，Android 7.0，构建 `1.0.53`）访问**服务端证书或 ECDHE 密钥交换使用
  P-384 / P-521 椭圆曲线**的 TLS 站点时握手失败：
  - 客户端：`SSLHandshakeException: Handshake failed` /
    `HANDSHAKE_FAILURE_ON_CLIENT_HELLO`
  - 服务端：`no shared cipher` 或 `SSLV3_ALERT_HANDSHAKE_FAILURE`
- 服务端用 **P-256 证书**或 **RSA 证书**时握手正常。
- 应用层 JCE / AndroidKeyStore **并不受限**：`secp256r1 / secp384r1 / secp521r1` 的
  密钥生成、`SHA256withECDSA`、ECDH 均可用；仅 TLS 握手失败。

## 2. 定位方法

用临时 adb（platform-tools，未写入系统）连接设备，通过 `app_process` 在设备上运行
自写的 Java 测试程序（不安装 APK）：

1. **JCE / AndroidKeyStore 层**测试：对 4 条曲线分别做 keygen / 签名验签 / ECDH。
   结果：P-256 / P-384 / P-521 全部 OK（`secp256k1` 不支持）。
2. **打开 TLS 抓 ClientHello**：在开发机起一个 TCP 监听，让设备发起 TLS 握手并解析
   ClientHello 的扩展：
   - `supported_groups` 里**只有** `(23, secp256r1)`
   - `signature_algorithms` 里却有 `ecdsa_secp384r1_sha384`、`ecdsa_secp521r1_sha512`
3. **对照实验**（开发机 OpenSSL `s_server` 指定证书/曲线，设备做客户端）：

| 服务端证书 | 服务端 ECDHE 组 | 结果 |
|---|---|---|
| P-256 | P-256 | ✅ 成功（TLSv1.2，ECDHE-ECDSA-AES128-GCM-SHA256） |
| P-384 | P-256 | ❌ 失败 |
| P-384 | P-384 | ❌ 失败 |
| P-256 | P-384 | ❌ 失败 |
| P-521 | P-256 | ❌ 失败 |
| RSA 2048 | P-256 | ✅ 成功 |
| RSA 2048 | P-384 | ✅ 成功（降级到 DHE_RSA，无共享 ECDHE 组时回退） |

→ 根因在**客户端宣告的 `supported_groups` 只有 P-256**，与服务端证书或 ECDHE 组
只要是 P-384/P-521 就协商失败。

## 3. 根因（AOSP 源码 + 二进制核对）

### 3.1 Conscrypt 硬编码 P-256

Android 7.0 的 Conscrypt（`external/conscrypt`，tag `android-7.0.0_r1`）
`src/main/native/org_conscrypt_NativeCrypto.cpp` 的 `NativeCrypto_SSL_CTX_new`：

```c
    // If negotiating ECDH, use P-256.
    Unique_EC_KEY ec(EC_KEY_new_by_curve_name(NID_X9_62_prime256v1));
    ...
    SSL_CTX_set_tmp_ecdh(sslCtx.get(), ec.get());
```

### 3.2 该版 BoringSSL 的 `SSL_CTX_set_tmp_ecdh` 会覆盖曲线列表

`external/boringssl`（tag `android-7.0.0_r1`）`src/ssl/s3_lib.c`：

```c
int SSL_CTX_set_tmp_ecdh(SSL_CTX *ctx, const EC_KEY *ec_key) {
  ...
  int nid = EC_GROUP_get_curve_name(EC_KEY_get0_group(ec_key));
  return SSL_CTX_set1_curves(ctx, &nid, 1);   // 把列表整体替换为 1 条曲线
}
```

而 BoringSSL 自带的默认列表（`src/ssl/t1_lib.c`）本来有三条：

```c
static const uint16_t eccurves_default[] = {
    SSL_CURVE_SECP256R1,
    SSL_CURVE_SECP384R1,
#if defined(BORINGSSL_ANDROID_SYSTEM)
    SSL_CURVE_SECP521R1,
#endif
};
```

`tls1_get_curvelist()` 仅在 `ssl->tlsext_ellipticcurvelist == NULL` 时使用默认表；
Conscrypt 的调用把它设成了单元素 `[P-256]`，于是 ClientHello 只剩 `secp256r1`。

### 3.3 设备二进制核对

- `libssl.so` 默认曲线表在 `.rodata` 偏移 `0x311a8`：`17 00 18 00 19 00`
  （即 23=secp256r1, 24=secp384r1, 25=secp521r1）。
- `libjavacrypto.so` 中 `NativeCrypto_SSL_CTX_new` 对应函数（`SSLv23_method` →
  `SSL_CTX_new` → … `EC_KEY_new_by_curve_name(0x19f)` → `SSL_CTX_set_tmp_ecdh`）：

```
arm64 libjavacrypto.so:
  18310: 97ffd3a2   bl  0xd198 <SSL_CTX_set_tmp_ecdh@plt>   # 调用点
  18314: aa1503e1   mov x1, x21                            # 下一条：EC_KEY_free(ec)

arm libjavacrypto.so (Thumb-2):
  d5c2: f7f9 ef5c  blx 0x747c <SSL_CTX_set_tmp_ecdh@plt>
  d5c6: 4630       mov r0, r6                              # 下一条：EC_KEY_free(ec)
```

- `lib/javacrypto` 只有这一处 `SSL_CTX_set_tmp_ecdh` 调用（64/32 位各一处）。
- 设备 `ro.zygote=zygote64_32`，真实应用进程可走 32 位或 64 位两条路径，**两处都要修**。

## 4. 修复方案（已实测有效）

把 `SSL_CTX_set_tmp_ecdh()` 调用改成 **NOP**，让 `tlsext_ellipticcurvelist` 保持 NULL，
BoringSSL 回退到默认三曲线列表。`EC_KEY` 的分配/释放保持不变，其它逻辑零改动。

| 架构 | 文件偏移 | 原指令 | 补丁后 | 说明 |
|---|---|---|---|---|
| arm64 | `0x15310` | `a2 d3 ff 97` | `1f 20 03 d5` | `bl` → `nop` |
| arm (Thumb-2) | `0xc5c2` | `f9 f7 5c ef` | `00 bf 00 bf` | `blx` → `nop; nop` |

工具：`tools/patch_tls_curves.py`（带前后指令上下文校验，非 1.0.53 拒绝）：

```bash
# 方式 A：写 system.img（macOS 可做，适合集成进 OTA 重打包）
python3 tools/patch_tls_curves.py --in-img work/system.img

# 方式 B：对单独提取的库文件打补丁（自动识别 ELF 64/32 位）
python3 tools/patch_tls_curves.py lib64/libjavacrypto.so libjavacrypto64.patched.so
python3 tools/patch_tls_curves.py lib/libjavacrypto.so  libjavacrypto32.patched.so
```

补丁版产物与 SHA256 见 [`artifacts/tls-curves/README.md`](../artifacts/tls-curves/README.md)。

### 4.1 刷机包路线：打入 system.img 后重签 OTA

与 [`docs/install-limit.md`](install-limit.md) 相同的重打包/重签/校验流程：
`patch_tls_curves.py --in-img` → `img2sdat_v4.py` → `repack_ota.py` → `verify_ota.py`
→ U 盘本地升级（见 [`docs/flash.md`](flash.md)）。

### 4.2 已刷好系统的设备：直接覆盖文件（本次验证用的方式）

```bash
adb root
adb push artifacts/tls-curves/lib64_libjavacrypto.so.patched /data/local/tmp/libjavacrypto.so.64new
adb push artifacts/tls-curves/lib_libjavacrypto.so.patched   /data/local/tmp/libjavacrypto.so.32new
adb shell 'mount -o remount,rw /system && \
  cp /system/lib64/libjavacrypto.so /data/local/tmp/lib64_libjavacrypto.so.orig && \
  cp /system/lib/libjavacrypto.so    /data/local/tmp/lib_libjavacrypto.so.orig && \
  cp /data/local/tmp/libjavacrypto.so.64new /system/lib64/libjavacrypto.so && \
  cp /data/local/tmp/libjavacrypto.so.32new /system/lib/libjavacrypto.so && \
  chmod 644 /system/lib64/libjavacrypto.so /system/lib/libjavacrypto.so && \
  sync && mount -o remount,ro /system'
adb reboot
```

> 系统分区无 dm-verity/AVB（见 [`docs/device.md`](device.md)），可直接改；重启让 zygote
> 重新加载新库。若不重启，已有进程仍映射旧 inode，需重启生效。

## 5. 验证（设备实测）

修复前后对比（设备作客户端连开发机临时 TLS 服务；修复后测试**未设置任何
`LD_LIBRARY_PATH`**，即系统默认路径）：

| 测试 | 修复前 | 修复后（64 位 / 32 位） |
|---|---|---|
| ClientHello `supported_groups` | 仅 `secp256r1` | `secp256r1, secp384r1, secp521r1` |
| P-384 证书 + P-384 组 | ❌ 握手失败 | ✅ TLSv1.2 成功（peer cert EC 384-bit） |
| P-521 证书 + P-521 组 | ❌ 握手失败 | ✅ 成功（EC 521-bit） |
| P-256 证书 + P-256 组 | ✅ | ✅ 无回归 |
| RSA 2048 证书 + P-384 组 | ✅ | ✅ 无回归 |
| 32 位 app_process 全部用例 | — | ✅ 全部成功 |

- 重启后 `md5sum /system/lib64/libjavacrypto.so`、`/system/lib/libjavacrypto.so`
  与补丁产物一致；真实应用进程 `/proc/<pid>/maps` 显示已加载新库。
- 复测抓包得到修复后的 ClientHello（`hello_dump.py` 解析输出）：

```
supported_groups: [(23, 'secp256r1'), (24, 'secp384r1'), (25, 'secp521r1')]
```

## 6. 风险与注意

- **仅针对构建 1.0.53**：工具带上下文校验，其他构建会拒绝；`libjavacrypto.so`
  哈希可对照 [`artifacts/tls-curves/README.md`](../artifacts/tls-curves/README.md)。
- **重启后保留备份**：`/data/local/tmp/*.orig` 为原始文件，回滚时拷回即可；
  也可直接重刷官方包恢复。
- 这是持久修改 `/system`，恢复出厂设置不还原；系统 OTA 会覆盖掉。
- 补丁后 ECDHE 优先按服务端偏好协商（BoringSSL 默认列表顺序 P-256→P-384→P-521），
  安全强度不降级；不再仅限于 P-256。
- 不改 APK 签名、不改 dex/odex 校验和、不改 SELinux 上下文。
- `secp256k1` 等非 NIST 曲线仍不支持（BoringSSL 默认表与本机 `libcrypto` 均无），
  属预期行为。
- 顺带记录：修复前 TLSv1.3 不可用（Android 7.0 时代 BoringSSL 无 TLS 1.3，实测
  协商结果为 TLSv1.2），与本次曲线问题无关；服务端需允许 TLSv1.2。

## 7. 复现实验脚本（概览）

本次分析用到的临时程序（未入库，可按需重建）：

- `CurveTest.java`：设备端 `app_process` 跑 JCE + AndroidKeyStore 各曲线测试
  （`AndroidKeyStore` 需先反射注册 `AndroidKeyStoreProvider` 与
  `AndroidKeyStoreBCWorkaroundProvider`，并以普通应用 uid 运行否则返回 Permission denied）。
- `TlsClient.java`：设备端发起 TLS 并打印协商协议/套件/证书曲线。
- `hello_dump.py`：开发机侧解析 ClientHello 的 `supported_groups` /
  `signature_algorithms`。
- 测试证书：`openssl ecparam -name {prime256v1|secp384r1|secp521r1} -genkey` 自签，
  配合 `openssl s_server -groups P-256|P-384|P-521`。
