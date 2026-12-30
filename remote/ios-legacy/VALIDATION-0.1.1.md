# Classic 0.1.1 (2) 验证记录

## 修改与证据

- `6976d13`：`App/JMMetal.m` 的 `JMDial.drawRect:` 将方向扇区与中央 OK 分成固定键槽、位移键帽，增加槽口接触阴影；箭头随键帽位移。按下/释放仍由原有触摸跟踪触发，协议和长按时序未改。
- `161d50f`：`App/JMRadar.m` 用矢量路径构造雷达网格、渐隐扇面和扫描线，Core Animation 每 2.4 秒旋转一圈。`JMPicker.m` 仅在搜索期间展示它，搜索完成、页面退出或进入后台时停止；动画类也在脱离窗口或应用失活时移除动画。不使用 SVG 渲染库、WebView、图片序列或逐帧计时器，不绘制虚构设备位置。
- 仅 Classic 产物变化，版本从 `0.1.0 (1)` 升为 `0.1.1 (2)`。Android 与现代 iOS 版本不变。

## 已验证

- 本地 iPhoneOS 9.3 SDK、`armv7-apple-ios6.0`，对全部 Objective-C 源码执行 ARC、blocks、`-Wall -Wextra -Werror -Wunguarded-availability` 语法检查通过。
- 本地核心测试及 `--loopback` 回环测试通过。
- [Actions 52663174594](https://github.com/gujiangjiang/JMGO_M6/actions/runs/52663174594)，源码 `161d50f0a68e9ef72c10ca3296714522eb368604`：macOS 测试、Ubuntu ARMv7 编译链接签名、打包验包与上传附件全部成功。
- 已下载在线附件，并在本地沙盒重新执行 `Build/package.py` 验包和 `shasum -a 256 -c`，均通过。
- 本地归档：`dist/actions-52663174594/JMGOClassic_0.1.1_iOS6_armv7.ipa`，同目录附校验文件，均不入 Git。
- 在线 IPA SHA-256：`fbf92b041af2dc0838532f275ca4f89ddb1164aa167d6c7e630740bd3d86d4f2`。

## 待真机验收

没有 iOS 6 运行截图或真机视觉验收结果；编译和测试不能证明实际观感与帧率。请在老设备上核对：

1. 按住四个方向和 OK，检查键帽及图案下沉、暗槽露出、松开弹回；滑出和切后台应结束按键。
2. 搜索期间检查雷达转动、拖尾和文字；搜索自然结束、手动连接、取消、切后台后应停止，刷新后可重新扫描。
3. 在手机小屏及 iPad 横竖屏上检查雷达不变形、文字不越界、手动连接仍可操作。

IPA 仍仅有 LDID ad-hoc 签名，没有 Apple 分发证书或描述文件，安装条件与首版相同。
