# 坚果遥控与投影管家

使用与安装见[应用说明](../docs/app.md)和 [iOS 安装指南](ios/App/README.md)。本目录集中维护 Android 手机端、投影仪端、iPhone / iPad 客户端以及跨端资源。

## 从哪里开始

| 任务 | 入口 |
|---|---|
| Android 开发 | 用 Android Studio 打开 [android/](android/)，在 [app/src/](android/app/src/) 的 `client` 修改手机端、`server` 修改管家、`main` 修改两者共用的 Kotlin 代码和资源。 |
| iOS 开发 | 在 `ios/` 运行 `xcodegen generate`，打开 `JMGOControl.xcodeproj`。SwiftUI 界面在 [App/](ios/App/)，核心库和测试分别在 [Sources/](ios/Sources/) 和 [Tests/](ios/Tests/)。 |
| iOS 6 开发 | [ios-legacy/](ios-legacy/) 为单独的 Objective-C 工程；测试说明见该目录 README。 |
| 两个平台共同修改 | 在 [shared/](shared/) 维护 `spec/` 协议与设置规格、`i18n/` 文案和 `artwork/` 图标源文件。平台实现留在各自工程。 |
| 生成与检查 | [tools/](tools/) 中的脚本以本目录定位两个工程。生成文件头中的 `tools/` 路径相对 `remote/`。 |

## 本地检查

以下命令从**仓库根目录**运行。修改文案或 ADB 命令后，先去掉对应的 `--check` 执行生成，再检查两端差异。

```bash
python3 remote/tools/render_languages.py --check
python3 remote/tools/render_adb_tools.py --check
python3 remote/tools/verify_shared_spec.py
python3 remote/tools/check_android_ui.py
```

macOS 安装 Swift 工具链后，可编译核心库并运行离线测试：

```bash
swift build --package-path remote/ios
python3 -B -m unittest remote.tools.test_direct_adb remote.tools.test_adb_preview remote.tools.test_power_label
```

版本与文档同步规则见 [AGENTS.md](../AGENTS.md)。完整构建和发布由仓库的 [Android](../.github/workflows/android.yml) 与 [iOS](../.github/workflows/ios.yml) 工作流执行。
