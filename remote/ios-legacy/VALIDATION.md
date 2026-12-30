# Classic 0.1.0 (1) 验证记录

## 本地构建

- 源码提交：`a452922`（首次开发任务，同任务保持 `0.1.0 (1)`；Android 与现代 iOS 产物不变）。
- 构建平台：macOS Apple Silicon，Command Line Tools；不是 Ubuntu Actions 执行结果。
- SDK：Theos iPhoneOS 9.3，归档与摘要见 `Build/sdk.py`。
- 签名工具：Procursus LDID `v2.1.5-procursus8` macOS arm64，SHA-256 为 `99b8c3052c188184e259b9c512f8ceb7c40ca89e44c99bb96b38c4bd635ff4df`。
- 本地安装包：`dist/0.1.0-1/JMGOClassic_0.1.0_iOS6_armv7.ipa`，不入 Git。
- 本地安装包 SHA-256：`8d30efe9c0d996ca68763702297449b60a89a13799831760657c18eac6969a52`。该摘要仅对应这次本地构建，不代表未来 Actions 附件。

## 已完成检查

| 检查 | 结果及证据 |
|---|---|
| 核心及布局单测 | `bash remote/ios-legacy/Tests/run.sh` 输出 `Classic core tests passed`；覆盖按键、文字、鼠标、帧解码、发现、历史记录与四种屏幕尺寸。 |
| 模拟 ADB | 同一测试入口执行 `Tests/CaptureTests.m`，覆盖授权流程、短读、截断及错误回包；不连接真实投影仪。 |
| 回环 TCP | 测试入口追加 `--loopback`，输出 `Loopback: sysconfig, key down/up and disconnection passed`，监听本机临时端口，运行结束关闭。 |
| ARMv7 编译链接 | `Build/compile.sh` 完成全部 `App/*.m`、`Core/*.m` 编译、链接、strip 与 LDID ad-hoc 签名。 |
| 静态分析 | 相同 SDK、`armv7-apple-ios6.0`、ARC 和 blocks 参数下，Clang `--analyze -Xanalyzer -analyzer-output=text App/*.m Core/*.m` 未报告问题。 |
| IPA 回读 | `Build/package.py` 输出 `Verified ARMv7 · iOS 6.0 · SDK 9.3 · ad-hoc · resources`；检查资源、权限、加载命令和签名逐页摘要。归档后再次核验。 |
| SHA-256 | `shasum -a 256 -c ./*.ipa.sha256` 输出 `OK`。 |
| Actions 静态检查 | `actionlint 1.7.12 .github/workflows/ios6.yml` 通过。 |
| 现有跨端检查 | `check_ios_ui.py`、`verify_shared_spec.py`、`render_languages.py --check`、`render_adb_tools.py --check` 通过。 |

## 尚未验证

- GitHub 推送预检未获得凭据，GitHub CLI 查询用户返回 HTTP 401；未推送代码、未触发或观察在线 Actions 成功运行。
- Ubuntu 固定工具链的实际编译、链接和签名结果需待 Actions 执行确认；本地成功不能代替在线验证。
- 没有 iOS 6 真机或 iOS 模拟器执行结果。拟物界面外观、旋转、低内存、音效、钥匙串权限、M6 真实发现与遥控、ADB 授权截图均需按 README 验收。
- IPA 只有 LDID ad-hoc 签名，没有 Apple 分发证书或描述文件；不能保证在普通未越狱设备上安装运行。

## 归档核验

从仓库根执行：

```bash
python3 -B remote/ios-legacy/Build/package.py remote/ios-legacy/dist/0.1.0-1/JMGOClassic_0.1.0_iOS6_armv7.ipa
cd remote/ios-legacy/dist/0.1.0-1
shasum -a 256 -c ./*.ipa.sha256
```

源码和文档入 Git，IPA 与校验文件仅保留在本地 `dist/`。在线构建通过后，从对应 Actions 运行下载附件，并使用该附件自带的摘要核验。
