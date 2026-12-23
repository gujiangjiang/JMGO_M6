# 重打包指南（修改 system → 重新生成 OTA → 签名）

> 从仓库根目录执行。增删 ext4 文件需要 Linux；macOS 可处理已有工具支持的等长修改、打包、签名与校验。
> `repack_ota.py` 只替换 system 数据和清单，保留原刷写脚本。**完整 OTA 仍写入 uboot、uenv、tz、rootfs 等底层分区**，详见[风险说明](flash.md)。

## 1. 修改 system 镜像（Linux）

先按[解包指南](unpack.md)生成 `work/system.img`。保留原图，在副本上操作：

```bash
cp work/system.img work/system_mod.img
debugfs -R 'stats' work/system_mod.img
```

增删文件可使用 `debugfs -w` 或 Linux loop 挂载，操作后核对属主、权限、SELinux 标签和剩余空间。镜像保持 320000 × 4096 字节，ext4 文件系统占 315000 块。卸载后用 `e2fsck -fn work/system_mod.img` 只读检查。

## 2. 生成 v4 OTA 文件

```bash
mkdir -p work/out
python3 tools/img2sdat_v4.py work/system_mod.img work/out/system
python3 tools/sdat2img.py work/out/system.transfer.list work/out/system.new.dat work/out/rebuilt.img
cmp work/system_mod.img work/out/rebuilt.img
```

## 3. 重打包 + 签名（一条命令）

```bash
python3 tools/repack_ota.py update_jmgo.zip work/system_mod.img work/update_jmgo_mod.zip \
        testkey.pk8 artifacts/certs/testkey.x509.pem
```

内部流程（`tools/repack_ota.py`）：
1. 用 `img2sdat_v4` 生成新的 `system.transfer.list`/`system.new.dat`；
2. 以官方包为底，**替换**这两个条目，其余（boot.img、固件、updater-script、metadata）原样保留；
3. 调 `signzip.py` 做 SignApk whole-file 签名（含 MANIFEST.MF/CERT.SF 重建）。

## 4. 校验

```bash
python3 tools/verify_ota.py work/update_jmgo_mod.zip artifacts/certs/testkey.x509.pem
```

## 5. 刷机前置自查（强烈建议）

1. 可先用未修改的镜像做离线往返对比。确认 §2 的 `cmp` 成功。
2. §4 应显示 `whole-file signature: OK`、证书匹配 `True`、`SHA1-Digest-Manifest: OK` 和 `entry digests: OK`。逐项核对输出，发现 `FAIL` 即停止。
3. 对照[原脚本](../artifacts/updater-script)确认设备和时间戳。离线结果不能证明 recovery 信任该包或刷后能启动。

## 6. `testkey.pk8` 获取

见 `artifacts/certs/README.md`（AOSP 公开文件，不入库）。

## 7. 常见坑

| 现象 | 原因 | 处理 |
|---|---|---|
| updater 报 `E3003` | 设备构建时间晚于脚本常量 1560158187 | 停止，核对兼容版本；单改 metadata 不影响脚本断言 |
| updater 报 `E3004` | `ro.product.device` 与 `JmGO_mt5863_64_n` 不符 | 停止，核对机型与固件 |
| 验签失败拒刷 | 未用 testkey 签 / 打包后又被修改 | 用 `verify_ota.py` 自检；签名必须最后做 |
| 黑屏或卡 LOGO | 可能为启动文件损坏、分区写入中断等 | 先判断可用的启动路径，见[风险与恢复](flash.md) |
| zip 里出现 `META-INF/CERT.RSA` 不一致 | 先签名后又改了 zip 内容 | 重新签名 |
