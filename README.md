# yys_scanner_login

网易多游戏（《阴阳师》《第五人格》等）官服与多渠道扫码登录工具 (GPLv3)

## 功能特性

- **多游戏切换与防误扫**：通过左侧边栏在**《阴阳师》（`g37`）**与**《第五人格》（`h55`）**之间切换（支持持久化记忆选中游戏）；扫码确认弹窗会先校验二维码所属游戏，防止跨游戏误扫。其中《第五人格》当前已支持哔哩哔哩、华为、荣耀、vivo、OPPO、4399、应用宝 QQ / 微信等渠道服，官方服暂不支持（网易大神及 MPay 官服凭据绑定游戏，无法跨游戏复用）。
- **多渠道支持**：首页通过底部弹窗在**官方服（网易大神预授权）**、**哔哩哔哩**、**华为**、**荣耀**、**vivo**、**OPPO**、**4399**、**应用宝 QQ / 微信**之间切换，无需在手机安装十几 GB 游戏本体。OPPO 使用 Android 原生 WebView 注入 `HeytapNativeApi` mock，支持官方网页的手机验证码 / 账号密码登录；其余渠道均已接入对应协议与状态展示。
- **渠道服凭据共享与单渠道多账号**：各非官方渠道服凭据已实测可跨游戏通用，本地自动共用同一套账号池（切换游戏无需重复登录）；官方服凭据按游戏隔离保存。每个渠道支持保存多个账号，可随时切换活跃账号、自定义备注名称或单独删除。
- **离线扫码确认**：通过系统相机拍照或从相册选择 PC 端二维码截图离线解码，并经二次确认弹窗后完成登录。
- **本地安全存储**：凭据加密保存在 Android Keystore / iOS Keychain，禁用云备份；删除本地记录不影响其他账号或渠道，也不会撤销服务端授权。

## 风险提示与安全守则

1. **账号风控与服务条款风险**：本工具基于协议分析与开源实现开发，非网易《阴阳师》或各渠道官方出品。使用第三方工具进行登录授权可能存在违反游戏或渠道服务条款、触发风控核验甚至限制账号的风险，请在充分了解后果后自行决定是否使用（建议优先使用小号测试）。
2. **严禁在不信任网络下使用**：请勿在公共 Wi-Fi 等不安全网络环境下执行登录或扫码操作。
3. **OPPO 网页登录说明**：OPPO 登录在官方网页完成，手机验证码或账号密码只输入到 OPPO 域名页面；本应用不主动读取或保存密码。OPPO 可能触发二次验证或人脸核验，若页面要求官方客户端专属能力，可能无法在当前 WebView 中完成。
4. **切勿替陌生人扫码或共享凭据**：
   - 官服扫码确认相当于交出当前游戏角色的登录权限；
   - 渠道服凭据或扫码泄露可能使对方获得**该渠道账号下全部游戏角色**的登录或处置权限，且**修改密码后不一定立即失效**。
   - 如确需短期托管，请务必开启游戏二级密码并定期上号检查安全状态。
5. **本地删除不等于服务端失效**：在本应用内删除账号记录仅清除本机存储，**不会**撤销服务端已颁发的令牌。如需紧急止损，请前往对应渠道官方安全中心移除设备、修改密码并取消游戏授权。

## 免责声明

- 本项目以 **GNU GPLv3** 协议开源，仅用于个人学习、技术研究与便利自用，**严禁用于任何商业用途、批量养号、黑产代练或侵犯他人权益的行为**。
- 本软件按「现状（AS IS）」提供，不作任何明示或暗示的担保。因使用或无法使用本软件（包括但不限于接口变更失效、账号封禁、数据丢失、设备或财产损失等）所产生的任何直接或间接后果，均由使用者本人自行承担，作者及贡献者不承担任何责任。
- 使用本工具即视为您已阅读、理解并同意上述全部风险提示与免责条款。

## 致谢与开源协议

- 特别感谢开源项目 [KKeygen/idv-login](https://github.com/KKeygen/idv-login) 在网易渠道服登录协议、UniSDK 签名算法与账号安全保护指引上的细致梳理与研究贡献，本项目的渠道服协议适配参考了该项目的公开源码。
- 本项目遵循 **GNU General Public License v3.0 (GPLv3)** 开源协议，详见仓库 [LICENSE](LICENSE)。

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
