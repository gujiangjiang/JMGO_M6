# Classic 0.2.1 方向盘绘图检查

这里是 `remote/ios-legacy/Tests/DialArtTests.m` 在 macOS 位图上下文中直接调用应用所用的 `Core/JMDialArt.m` 生成的图，不是 iOS 模拟器／真机截图，也不证明触摸事件或帧率已通过。

| 未按下 | 上键按下 | OK 按下 |
|---|---|---|
| ![未按下](dial-idle.png) | ![上键按下](dial-up.png) | ![OK 按下](dial-ok.png) |

其他状态：[右](dial-right.png) · [下](dial-down.png) · [左](dial-left.png)。每张 400×400 像素，对应 200 点、2x，深灰背景仅用来对比金属键帽与背景，不包含完整遥控面板。

在仓库根通过沙盒执行，`JM_VISUAL_DIR` 指定本轮产物目录即可重新生成六张 PNG：

```sh
~/.config/opencode/sandbox/run.sh build /bin/sh -ec '
  export JM_VISUAL_DIR="$SANDBOX_ARTIFACTS/dial-0.2.1"
  bash remote/ios-legacy/Tests/run.sh
'
```

测试会校验四向和 OK 在 150／200／400 点、1x／2x 下的像素变化及完全不透明、顶面与背景区分、释放复原和命中区域。UIKit 触摸被模态打断的问题由 `JMPad.available` 移除自动设备弹窗修复，并由 `Tests/check_ui.py` 做输入调用路径的静态防回归；真机仍需检查未连接时长按、滑出及松开反馈。
