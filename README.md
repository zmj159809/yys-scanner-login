# yys_scanner_login

阴阳师官服与多渠道扫码登录工具 (GPLv3)

## 功能特性

- **多渠道支持**：首页通过底部弹窗在**官方服（网易大神预授权）**、**应用宝 QQ** 与**哔哩哔哩**之间切换，无需在手机安装十几 GB 游戏本体。
- **单渠道多账号**：每个渠道支持保存多个账号，可随时点击切换当前活跃账号（跨重启持久化），或单独删除指定账号。
- **离线扫码确认**：通过系统相机拍照或从相册选择 PC 端二维码截图离线解码，并经二次确认弹窗后完成登录。
- **本地安全存储**：凭据按渠道与账号加密保存在 Android Keystore / iOS Keychain，禁用云备份；删除本地记录不影响其他账号或渠道，也不会撤销服务端授权。

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
