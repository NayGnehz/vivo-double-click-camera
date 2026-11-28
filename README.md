# Vivo 双击相机 3.0

双击电源键打开系统安全相机。已在 vivo X300 / OriginOS 6 验证，安装包最低要求 Android 12。其他机型和系统版本有待验证。

## 安装和设置

1. 下载并安装 `VivoCamera-Controller-3.0.apk`。[GitHub Release v3.0](https://github.com/NayGnehz/vivo-double-click-camera/releases/tag/v3.0)
2. 在系统设置或 vivo 钱包开启“双击电源键打开钱包”。
3. 在解锁状态双击实体电源键。在系统选择框中选“Vivo 双击相机”，再点“始终”。之后双击即可直接打开相机。

3.0 没有桌面图标或独立界面。安装后可在「设置 → 应用」搜索「Vivo 双击相机」。日常使用无需 NFC 设置、USB 调试、无线调试、联网、配对或无障碍权限，应用也没有常驻服务。

如果双击时直接打开钱包，先在「设置 → 应用 → vivo 钱包」的「默认打开」里清除默认选择，再双击选择相机。若从 2.x 升级且旧监听仍在运行，重启手机可以结束旧监听。

## 切回 vivo 钱包

1. 打开「设置 → 应用」，搜索「Vivo 双击相机」并进入应用信息。
2. 在「默认打开」里清除默认选择。
3. 再双击电源键，选择「vivo 钱包」和「始终」。

如果系统没有提供清除默认选择的选项，可以卸载「Vivo 双击相机」，保留系统的“双击电源键打开钱包”设置。

## 真机验证

在 vivo X300 / OriginOS 6 上，最终 APK 已覆盖安装并确认没有桌面入口，原默认选择保留，实体双击仍打开安全相机。此前同一快捷方案已通过锁屏双击及重启后首次解锁再双击的测试。开机后首次解锁前的状态有待验证。

## 源码和历史版本

3.0 的 Android 清单、快捷活动和主题位于仓库的 `controller/`，应用图标复用 `experiments/standalone-controller/res/` 下的资源。1.0 独立监听核心和 2.x 旧控制器的说明仍随历史版本提供。[历史发布](https://github.com/NayGnehz/vivo-double-click-camera/releases)

## 参考与致谢

- ColorGoogle 启发了 3.0 的设计思路，沿用系统原有的双击钱包手势来打开相机。[ColorGoogle](https://github.com/joeyandu/ColorGoogle)
- Double Power Key 提供了 vivo 钱包快捷 Intent 和清单声明的参考。本项目自行实现了接收系统快捷请求并打开安全相机的 Activity。[Double Power Key](https://github.com/dima2220/VivoWalletToMirPay)
