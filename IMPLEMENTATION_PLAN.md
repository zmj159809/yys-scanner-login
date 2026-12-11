# 阴阳师（YYS / `g37`）手机端多渠道 + 官服扫码登录工具 — 最终实现计划（Flutter + GPLv3）

> 参考基准：`KKeygen/idv-login` @ commit `b3173de16b2f11012eb94a28fc69e0167a617e56`
> 技术栈：**Flutter**（Android + iOS 一套代码） | 开源协议：**GNU GPLv3**
> 分发方式：GitHub 开源源码（iOS 用户可自行 Xcode 编译或使用无 DRM `.ipa` 自签）+ GitHub Releases 发布 Android APK

---

## 0. 进展快照（2026-12-11 更新）

> 协议基准与实测证据见 **`docs/PROTOCOL_g37.md`**；与本文冲突处以该文档为准。

| 项 | 状态 |
| :-- | :-- |
| 参考实现 | 已克隆到仓库外 `../idv-login-ref`（GPLv3，只读参考，不入库） |
| 渠道服协议 | ✅ **已完全掌握并线上验证通过**，无需抓包 |
| `X-Client-Sign` / `log_key` | ✅ 已被网易线上服务接受（`tools/g37_probe.py`） |
| g37 渠道配置 | ✅ 已提取到 `assets/game_channels_g37.json`（8 渠道） |
| **官服 MPay（网易通行证）** | ✅ **已实测打通**：「网易大神预授权 + 明文 MPay 扫码」全链路 5 步已独立验证通过（2026-12-10，见 `docs/PROTOCOL_g37.md` §6） |
| **二维码字符串格式** | ✅ **已实测确认**：明文 URL `.../qrcode/scan?uuid=<10位数字>`，不含 game_id |
| `qrcode/scan` 链路 | ✅ **已实测通过**：返回 `game_alias=g37`、长 ID `aecflsysdmaaaag3-g-g37` |
| **OPPO Android 原生桥** | ✅ **已实现**：`OppoLoginActivity` + `HeytapNativeApi` mock + 二次验证子 WebView；OpenAccount/GameSDK 在 Dart 侧 |
| **移动端方案可行性** | ✅ **已验证成立**，无需 PC 代理 / 改 hosts |
| Flutter / JDK / Android SDK | ✅ **已装到 `D:\Android-dev`**，`flutter doctor` 全绿（见 Phase 0.5） |

### 两处对原计划的修正

**1）官服方案更新（2026-12-10 已打通）。** 原计划设想「模拟 MPay 账密/短信客户端」，核对上游源码发现其依赖闭源 Wasm 与 Windows 本地库，无法移植；但 2026-12-10 经实测发现了更干净的官方替代链路：**注册 MPay `device_id` → 申请 `urs_preauth_token` → URL Scheme (`neteaseglauthlogin://`) 拉起正版网易大神授权 → `urs_token_login` 换官服长期 `token` → 明文 `scan` + `confirm_login`（免 `enc_uuid`、免 `uni_sauth`）**。全程零逆向、零密码接触、已实测真机登入 PC 桌面版，重新纳入主线实现（规格见 `docs/PROTOCOL_g37.md` §6）。

**2）`myapp_qq` 不是第 9 份云端配置。** `cloudRes.json` 中 g37 只有 8 个条目，没有 `myapp_qq`。
`channelmgr.py:551-558` 说明 QQ 与微信持久化同一个 `login_channel=myapp`，仅靠 uuid 前缀
`qq-` 区分，`myapp_qq` 只是一种导入选择。→ 应为「**8 份云端配置 + 9 个客户端适配器**」。

### Phase 1 & 多账号 / 官服进展（2026-12-09 ~ 2026-12-11）

已相继打通 **应用宝 QQ**、**哔哩哔哩** 与 **官方服（网易通行证）** 三条线路，并完成主界面 Material 3 改造与单渠道多账号管理：

- **官方服（`netease`）**：通过注册 MPay `device_id` → `urs_preauth_token` → URL Scheme (`neteaseglauthlogin://`) 拉起正版网易大神授权 → `urs_token_login` 换持久 `token` → 明文 `scan` + `confirm_login`（免 `enc_uuid`），全链路实测登入 PC 桌面版。
- **哔哩哔哩（`bilibili_sdk`）**：接入二维码生成与长轮询授权。
- **应用宝 QQ（`myapp_qq`）**：使用 WebView OAuth 扫码授权（与微信共用 `loginChannel = myapp`）。
- **多账号与 UI 升级**：`AccountVault` 支持同渠道多账号保存、切换活跃账号（`setActiveAccount`）与单账号删除；首页改为弹窗式渠道切换器与活跃账号卡；`ScannerPage` 精简为「系统相机拍照 + 相册选图」，移除手动粘贴解析。

**已实现（`lib/` & `android/`）**

| 层 | 文件 | 说明 |
| :-- | :-- | :-- |
| 签名 | `core/crypto/sign.dart` | `calcSign` / `pyJsonEncode` / `customEncode` |
| 配置 | `core/config/channel_config.dart` | 加载 `assets/game_channels_g37.json` |
| 设备 | `core/device/device_profile.dart` | udid 持久固定，`is_emulator/is_root=0` |
| 原生 | `MainActivity.kt` | 提供 `androidId` 与限 Scheme 的 `launchUri` |
| 协议 | `core/protocol/netease_sauth.dart` | `buildSauth` + `uni_sauth` |
| 协议 | `core/protocol/netease_mpay_official.dart` | 官服设备注册 / 预授权 / 换票 / 明文 `scan` + `confirm_login` |
| 协议 | `core/protocol/netease_qr.dart` | 渠道服二维码解析 + `scan`（含 1424）+ `confirm_login` |
| 协议 | `core/protocol/ysdk_qq.dart`、`bilibili_login.dart` | QQ OAuth 双流程 / B 站扫码轮询 |
| 解码 | `core/qr/qr_image_decoder.dart` | 纯 Dart zxing2，透明底合成白底 |
| 存储 | `core/storage/account_vault.dart` | Keystore/Keychain 多账号索引、活跃切换与 `mpayDeviceId` 持久化 |
| 渠道 | `channels/impl/official_netease_adapter.dart`、`myapp_qq_adapter.dart`、`bilibili_adapter.dart` | 官服 / QQ / B 站适配器 |
| UI | `ui/home_page.dart`、`scanner_page.dart`、`confirm_login_sheet.dart`、`official_login_page.dart`、`bilibili_login_page.dart` | Material 3 主题、弹窗切换渠道、多账号管理、相机/相册取码与二次确认 |

**验证状态（2026-12-11）**

- `flutter analyze --no-pub`：**No issues found**
- `flutter test --no-pub`：**104/104 通过**（覆盖签名黄金向量、官服 MPay 全链路、B 站轮询、OPPO 协议与原生桥接、多账号存储、首页交互与扫码页）
- `flutter build apk --release --split-per-abi`（`v0.2.0+2`）：**成功**，已产出 `arm64-v8a` / `armeabi-v7a` / `x86_64` Release APK 与 `SHA256SUMS.txt`
- **官服真机登录**：全链路已实测登入 PC 桌面版；**OPPO 真实账号登录**：✅ 已实测通过；**其余渠道服真机 `confirm_login`**：⏳ 仍待真实渠道凭据在二次确认后实测

**OPPO 网页登录现状（2026-12-11 实测）**

| 环节 | 状态 | 依据 |
| :-- | :-- | :-- |
| 官方登录页加载 | ✅ | `OppoLoginActivity` 注入 mock 后页面完整渲染，`/login/code-phone-entry` 正常 |
| 手机验证码登录 | ✅ | 真实账号实测通过（短信下发、验证码校验、补充注册信息全链路） |
| 密码登录 | ✅ 请求正常发出 | `/api/idauth`、`/api/register/.../check-register` 由页面自己加密请求，mock 不参与 |
| 登录成功回传 | ✅ | 页面最终调用 `accountExternalSdk.setToken({loginResp})`，原生据此回传 Flutter 并完成 OpenAccount/GameSDK 换票 |
| 二次安全验证（滑块/短信校验） | ✅ | 滑块等安全验证已实测通过 |

> 踩坑记录（已修复）：`OppoNativeConsts.buildSdkConfig` 原先对已返回 JSON 字符串的 `buildEnvInfo(...)` 多套了一层 `jsonEncode`，且 `deviceId` 与 `envParam` 传空，会导致 `/api/idauth`（`RegistCompleteInfoPage`）返回 `5020000`（`系统异常,请稍后重试`）。现已改为单层 JSON 编码，并默认以 `guid` 填充 `deviceId`、通过 `buildEnvParam()` 生成完整设备环境参数。

二次安全验证的两条通道均已实现：
`account.CallMethodExecutor`（原生请求 `authentication/auth` 拿 `verificationUrl`）与
`vip.openAndObserveWebview`（页面直接给 URL）。密码/验证码校验接口的签名算法已用线上接口验证
（同一 payload 从 `Illegal Signature` 变为参数校验错误，说明签名正确）。

> 页面失败时不会再「静默无反应」：原生会把页面 `common.toast` / `vip.makeToast` 的文案显示成
> Toast 与底部状态行，长按标题栏「OPPO 账号登录」可复制最近 200 条桥接事件（敏感字段只记键名）。
> 若真机仍卡在安全验证，请把该诊断内容发回，即可定位到具体是哪个方法返回结构不符。

**三处对原计划技术选型的偏离（均有实测理由）**

1. **`webview_flutter` 取代 `flutter_inappwebview`**：后者 android 实现 1.1.3 仍调用
   `getDefaultProguardFile('proguard-android.txt')`，该 API 在 Flutter 3.50 模板自带的
   **AGP 9.3.1** 中已被移除，构建直接失败；且 6.1.5 已是最新版，无可升级的修复版本。
   官方 `webview_flutter` 的 `onNavigationRequest` 同样能拦 `auth://`。
2. **纯 Dart `zxing2` 取代 `flutter_zxing`**：避免原生 NDK 依赖与闭源 MLKit（GPLv3 冲突），
   构建更简单，且已实测能解出带头像 logo 的二维码。
3. **取码采用「系统相机拍照 + 相册选图」，已移除手动粘贴**：走 `ACTION_IMAGE_CAPTURE` 无需声明相机权限，
   纯 Dart 解码 1920px 以内图像即可稳定识码。

**另一个 Windows 坑**：Flutter/AGP 自动安装 NDK 时用老式分号包名 `ndk;28.2.13676358`，
同样被 `cmd.exe` 拆开而失败（`Package ndk not found`）。已在
`tools/setup_android_dev.ps1` 中预装 `ndk/28.2.13676358` 规避。

### 数据保留策略（真机已验证）

要求：**覆盖安装保留账号数据，只有卸载重装才清理。**

| 场景 | 行为 | 验证方式 |
| :-- | :-- | :-- |
| `adb install -r` / 应用内更新 | **保留**账号与全部应用数据 | 真机写入标记文件 → 覆盖安装 → 标记仍在 |
| 卸载后重装 | 清理（Keystore 密钥随卸载销毁） | Android 标准行为 |
| 进程被杀 / 重启手机 | 保留 | 强制停止后重启，数据与 udid 均不变 |

为兑现该策略做了两处加固：

1. **`flutter_secure_storage` 的 `resetOnError` 必须设为 `false`**。
   它默认 `true`，一旦读取/解密出错（系统升级、Keystore 密钥失效等）就会
   **静默删除全部凭据** —— 这是「账号数据莫名消失」的真实隐患。
   宁可报错让用户重登，也不能悄悄清空。见 `account_vault.dart`。
2. **禁用云备份与换机迁移**：`android:allowBackup="false"` +
   `res/xml/data_extraction_rules.xml` 排除 `cloud-backup` 与 `device-transfer`。
   否则 Android 12+ 可能在卸载重装后自动恢复数据，与「卸载即清理」的预期不符；
   同时也保证凭据**绝不离开本机**。此项不影响覆盖安装的数据保留。

> udid 与此无关：它取自设备固有 `ANDROID_ID`，无论覆盖安装还是卸载重装都恒定
> （真机实测 `bc0a574060250c6b` 多次一致）。

---

## 1. 目标与范围锁定

1. **核心目标**：在手机上登录阴阳师 **官方服** 及 **全部已有渠道服**，直接扫描 PC 端 / 其他端游戏登录二维码完成确认，无需在手机安装游戏本体，也无需在 PC 端修改 `hosts` 或挂代理。
2. **覆盖账号体系（1 条官服 + 7 份渠道服云端配置 / 8 个渠道适配器）**：
   - **官方服（1 条，`netease`）**：基于「网易大神预授权 + 明文 MPay 扫码」实现（详见 `docs/PROTOCOL_g37.md` §6），只需手机安装轻量级网易大神完成一次授权即可彻底脱离游戏大包体。
   - **已有 `g37` 配置的渠道服（7 份云端配置）**：
     - Tier 1：B站（`bilibili_sdk`）、vivo（`nearme_vivo`）、华为（`huawei`）、荣耀（`honor_sdk`）
     - Tier 2：4399（`4399com`）、应用宝微信（`myapp`）、应用宝 QQ（`myapp_qq`，**复用 `myapp` 的 g37 配置**）
     - Tier 3：OPPO（`oppo`）
     - 小米（`xiaomi_app`）渠道已于 2026-12 停服，本仓库不再提供入口与配置
     - 全部 7 个渠道共用同一 `log_key = 67NZ2Sw4p_QHNoSi1XTm7fJSb0-fpQVf`（已提取到 `assets/game_channels_g37.json`）
     - 上游启动时强制校验的适配器集合（`channelmgr.py:532`）：`huawei`、`nearme_vivo`、`myapp`、`oppo`、`bilibili_sdk` —— 可作为 Flutter 侧 P0 优先级依据
   - *(长尾扩展预留：九游 UC、360、百度、联想、果盘可通过热更新 JSON 补充 `g37` 参数后接入。)*

---

## 2. Flutter 技术选型（全开源 GPLv3 兼容）

| 模块 | 选型 | 说明 |
| :--- | :--- | :--- |
| **UI 与状态管理** | Flutter + `flutter_riverpod` | 跨 Android / iOS 一套代码；Material 3 界面 |
| **网络与加密** | `dio` + `pointycastle` / `crypto` + `protobuf` | 纯 Dart 实现 HMAC-SHA256、AES-ECB/CBC、RSA、DES-CBC、MD5 及 OPPO Protobuf3，**零闭源 `.aar`/`.so`** |
| **WebView 容器** | `flutter_inappwebview` | 封装 Android `WebView` 与 iOS `WKWebView`；支持自定义 UA、`shouldOverrideUrlLoading` 拦截 `honorid://` / `auth://` / `http://auth//`、JS 注入与 Cookie 管理 |
| **扫码与相册识码** | `flutter_zxing`（或 CameraX/AVFoundation + ZXing） | 全开源方案，避免闭源 MLKit 与 GPLv3 冲突；支持相机实时扫码 + 相册图片选图识码 |
| **凭据安全存储** | `flutter_secure_storage` + 本地加密库 | 底层自动接入 Android Keystore 与 iOS Keychain；持久化固定设备指纹 |

---

## 3. 工程目录结构规划

```text
yys_scanner_login/
├── LICENSE                          # GNU GPLv3（⏳ 待补）
├── IMPLEMENTATION_PLAN.md           # ✅ 本文档
├── .gitignore                       # ✅ 已建（排除参考实现 / 凭据 / 构建产物）
├── docs/
│   └── PROTOCOL_g37.md              # ✅ 已产出：g37 协议规格 + 实测证据（**移植基准**）
├── tools/
│   ├── g37_probe.py                 # ✅ 已产出：selftest / probe / qr / scan 四个子命令
│   ├── netcheck.py                  # ✅ 已产出：网易域名 DNS/TCP/TLS 诊断
│   └── netcheck2.py                 # ✅ 已产出：fake-IP 代理绕过可行性判定
├── pubspec.yaml
├── android/
│   └── app/src/main/res/xml/
│       └── network_security_config.xml  # 仅对 4399 明文 HTTP 域名放行
├── ios/
│   └── Runner/Info.plist                # NSExceptionDomains 最小化明文放行 + 相机/相册权限
├── assets/
│   └── game_channels_g37.json           # ✅ 已产出：从 idv-login cloudRes.json 提取的 g37 渠道参数与 log_key
└── lib/
    ├── main.dart
    ├── core/
    │   ├── config/                      # g37 渠道静态/热更新配置加载器
    │   ├── crypto/                      # HMAC-SHA256, AES-ECB, DES-CBC, RSA, Protobuf 辅助
    │   ├── device/                      # 持久化 DeviceProfile (udid/imei/model) 生成与存储
    │   ├── protocol/
    │   │   ├── netease_sauth.dart       # buildSAUTH + X-Client-Sign + /g37/sdk/uni_sauth
    │   │   ├── netease_qr.dart          # 二维码解析 + qrcode/scan(含1424重试) + confirm_login
    │   │   └── netease_mpay_official.dart # ✅ 官服 MPay 协议：/devices + urs_preauth_token + urs_token_login + 官服 confirm_login
    │   └── storage/
    │       └── account_vault.dart       # Keystore/Keychain 加密账号池 & 去重策略
    ├── channels/
    │   ├── channel_adapter.dart         # 统一接口: authenticate / refresh / subAccounts / buildSauth
    │   ├── webview_bridge/
    │   │   ├── unified_webview_page.dart # 统一 WebView 页面（Cookie 隔离 / Scheme 拦截 / DOM 读取）
    │   │   └── oppo_jsbridge.dart       # OPPO HeytapNativeApi 注入 + 二次风控弹窗子 WebView
    │   └── impl/
    │       ├── official_netease_adapter.dart # ✅ 官服适配器（网易大神 URL Scheme 预授权 + 明文扫码确认）
    │       ├── bilibili_adapter.dart
    │       ├── vivo_adapter.dart
    │       ├── huawei_adapter.dart
    │       ├── honor_adapter.dart
    │       ├── m4399_adapter.dart
    │       ├── wechat_myapp_adapter.dart
    │       ├── qq_myapp_adapter.dart
    │       └── oppo_adapter.dart
    └── ui/
        ├── home_accounts_page.dart      # 已登录账号列表、Token 状态、切换子账号
        ├── scanner_page.dart            # 相机扫码 + 相册导入二维码
        ├── confirm_login_sheet.dart     # 扫码后二次确认弹窗（防误扫）
        └── settings_security_page.dart  # 生物识别锁、渠道解绑/安全指引
```

---

## 4. 核心架构与关键技术处理

```mermaid
flowchart LR
    Scan["扫码 / 相册识码\n提取 uuid & game_id"] --> Pick["选择已登录账号\n(官服 / 渠道服)"]
    Pick --> Check{"Token 是否过期?"}
    Check -- 是 --> Refresh["静默刷新 / WebView 重登"]
    Check -- 否 --> Branch{"账号类型"}
    Refresh --> Branch
    Branch -- "渠道服" --> Sauth["POST /g37/sdk/uni_sauth\n(HMAC-SHA256 X-Client-Sign)"]
    Sauth --> QrScan["GET /mpay/api/qrcode/scan\n(1424 自动重试长 ID)"]
    Branch -- "官方服 (MPay)" --> QrScan
    QrScan --> Confirm["POST /mpay/api/qrcode/confirm_login\n(g37 SAUTH_STR 严格 URL 编码)"]
```

### 重点坑位规避清单
1. **单机自扫码体验**：桌面端依赖二维码登录的渠道（华为、荣耀、B站、QQ），在手机端默认走 **WebView 密码/短信登录**；微信/QQ 若遇到仅支持扫码的场景，提供“保存二维码到相册”与外部跳转指引。
2. **Android Cookie 隔离**：Android 的 `CookieManager` 为全局单例，打开任意渠道登录 WebView 前先清理（或按账号还原）Cookie；iOS 使用 `WKWebsiteDataStore.nonPersistent()`。
3. **明文 HTTP 例外**：全部接口走 HTTPS；仅 4399 的登录/回调域名（`m.4399api.com`、`ptlogin.4399.com`）保留最小化明文放行。其余请求严格校验 HTTPS 证书。
4. **`g37` 专属兼容逻辑**：
   - **华为**：`extra_data.sdk_info` 必须包含 `transtition_version: 1`、`openId`、`accessToken`；`SAUTH_STR` 做 URL 编码；支持多子账号切换。
   - **OPPO**：`SAUTH_STR` 中 `sessionid` 必须 URL 编码（防 `+` 号变空格），而 `SAUTH_JSON` 保持原样；Android 侧已改为原生 `OppoLoginActivity`，通过 document-start 注入 `HeytapNativeApi` mock，并用子 WebView 处理风控二次验证。
   - **4399**：回调页 `/openapi/oauth-callback.html` 需在 `onPageFinished` 通过 JS 读取 `document.body.innerText`，并在刷新时保留初次获取的 `refresh_token`。

---

## 5. 账号安全守则、风控基线与开源合规（必读）

> [!CAUTION]
> **必须严格遵守 `idv-login` 账号安全保护指引！**
> 原项目文档地址：[KKeygen/idv-login — 免扫码工具账号安全保护指引](https://github.com/KKeygen/idv-login/blob/main/docs/%E5%85%8D%E6%89%AB%E7%A0%81%E5%B7%A5%E5%85%B7%E8%B4%A6%E5%8F%B7%E5%AE%89%E5%85%A8%E4%BF%9D%E6%8A%A4%E6%8C%87%E5%BC%95.md)
>
> 本项目在 **产品设计（`settings_security_page.dart` 与首次启动弹窗）** 及 **用户使用规范** 上必须强制落实以下守则：
> 1. **严禁在不信任的网络环境（如公共 Wi-Fi）下使用本工具。**
> 2. **绝对不要轻易给主播、代肝、共号等陌生人扫码登录**：
>    - 官服账号扫码相当于交出**该游戏角色的登录权限**；
>    - 渠道服账号扫码/凭据泄露可能意味着对方获得**该渠道账号下所有游戏角色**的登录或处置权限，且**这些权限不一定会在你修改密码后立刻失效**！
>    - 如确有必要短期托管，务必开启游戏**二级密码**，并**至多每 3 天上号检查一次**二级密码是否被申请撤销。
> 3. **App 内置应急止损 / 踢设备方案**：必须在应用内 `settings_security_page.dart` 中完整收录并引导用户操作各渠道的“服务端踢下线 / 取消授权”急救流程（**仅在本地删除 App 账号记录无法使服务端凭据失效**）：
>    - **OPPO**：OPPO 游戏中心移除其他设备 → 修改密码 → 退出账号并在真机游戏内退出切换账号 → 必要时自助冻结。
>    - **华为**：华为应用市场开启双重验证 → 移除其他登录设备 → 改密 → **隐私中心取消对应游戏授权**。
>    - **360**：登录 `https://i.360.cn/index/wap` 执行**退出登录**，使服务端 `Q`/`T` Cookie 立即失效。

### 防风控与开源合规补充
- **GPLv3 开源合规**：遵循 `KKeygen/idv-login` 的 GNU GPLv3 协议，源码全量开源，不链接闭源 `.aar`/`.so` SDK（不通过 App Store 分发，仅通过 GitHub 开源源码与无 DRM 安装包发布）。
- **防风控基线**：首次安装生成并永久固定一套真实的 Android `DeviceProfile`（`is_emulator: 0`, `is_root: 0`）；按需刷新 Token（禁止后台静默轮询）；100% 本地零中转存储（Android Keystore / iOS Keychain）。

---

## 6. 分阶段实施路线

### Phase 0：协议实测与抓包补齐（原估 2–3 天 → **协议部分已完成**）

- ✅ **实测 2（官服核心）已完成（2026-12-10）**：发现并端到端实测通过「注册 MPay `device_id` → `urs_preauth_token` → `neteaseglauthlogin://` 拉起网易大神授权 → `urs_token_login` → 免 `enc_uuid` 明文 `confirm_login`」全链路，PC 桌面版真实登入验证通过（见 `docs/PROTOCOL_g37.md` §6）。
- ✅ **实测 3 的签名/端点部分已完成（2026-12-09）**：`tools/g37_probe.py` 已用假凭据打通
  `uni_sauth` 并被线上服务接受，证明 `calcSign`、`log_key`、`CustomEncoder`、报文形状全部正确
  （证据见 `docs/PROTOCOL_g37.md` §8.1）。**渠道服协议不需要抓包，直接读参考源码移植即可。**
  顺带实测出 `sdk_version` 受服务端白名单校验（huawei 需 `6.8.0.300`，`2.2.2` 会被拒），
  以及华为必须携带 `extra_data`。
- ✅ **实测 1 已完成（2026-12-09，用真实 PC 端二维码）**：二维码内容为**明文 URL**
  `https://service.mkey.163.com/mpay/api/qrcode/scan?uuid=<10位纯数字>`，未加密、未 base64。
  解析正则已固化到 `tools/g37_probe.py` 的 `QR_URL_RE`。
  **二维码不含 `game_id`**，但 `qrcode/scan` 响应会返回 `game_alias=g37` 与长 ID
  `aecflsysdmaaaag3-g-g37`，缺口已补齐。中心头像 logo 不影响解码（EC 等级 M）。
- ✅ **`scan` 链路已实测通过**：HTTP 200，`qrcode_channel_name=桌面模拟器`，`action=1`。
  **移动端方案确认成立，且不需要在 PC 上装代理或改 hosts** —— 立项核心目标达成。
  详见 `docs/PROTOCOL_g37.md` §5。
- ⏳ **仅剩 `confirm_login` 真机登录未验证**：需任一渠道的真实凭据，且**会真正登录账号**，
  必须经用户二次确认后在 Phase 1 初期用真机完成。本次实测只调了 `scan`，未调 `confirm_login`。
- 🔒 **凭据卫生**：`uuid` 是一次性登录凭据，不得入日志、不得提交进仓库；
  文档与测试一律用脱敏/合成值。

### Phase 0.5：环境与仓库（新增，约半天）
- ✅ **工具链已安装完成（2026-12-09），全部位于 `D:\Android-dev`，C 盘零缓存**。
  安装脚本：`tools/setup_android_dev.ps1`（分 `download` / `env` / `sdk` / `doctor` 四阶段，可重复执行）。

  | 组件 | 版本 | 位置 |
  | :-- | :-- | :-- |
  | Flutter | 3.50.2 stable（Dart 3.14.2） | `D:\Android-dev\flutter` |
  | JDK | Temurin 17.0.21.1+2 | `D:\Android-dev\jdk` |
  | Android SDK | platform android-36 / build-tools 36.1.0 | `D:\Android-dev\android-sdk` |
  | adb | 37.0.3 | `D:\Android-dev\android-sdk\platform-tools` |

  `flutter doctor` **No issues found**，Android licenses 全部已接受。
  国内镜像已生效：`FLUTTER_STORAGE_BASE_URL=storage.flutter-io.cn`、`PUB_HOSTED_URL=pub.flutter-io.cn`。

  **缓存重定向（这是「不放 C 盘」的关键，缺一个就会漏）：**
  `PUB_CACHE`→`pub-cache`、`GRADLE_USER_HOME`→`gradle`、`ANDROID_USER_HOME`→`android-home`
  （后者管 adb 密钥与 AVD，默认在 `C:\Users\<user>\.android`，最容易被忽略）。
  已核实 C 盘无 `.gradle` / `.pub-cache` / `Pub\Cache` 等新建目录。

  **两个 Windows 专属坑（已在脚本中规避）：**
  1. **包名必须用斜杠**：新版 `sdkmanager` 只是转发到 Android CLI 的废弃 shim，包名语法是
     `platforms/android-36`，不是老式 `platforms;android-36`。而 `;` 在 Windows 上还会被
     `cmd.exe`（`.bat` 的宿主）当分隔符拆开，导致 `Package platforms not found` 且**退出码仍为 0**。
     脚本改为直接调原生 `android.exe`，并**校验 adb/android.jar/aapt2 真实产物**而非只看退出码。
  2. **沙箱账号 ≠ 真实用户**：受限环境以 `codexsandboxoffline` 身份运行，其 `HKCU` 与真实用户
     `zmj` 不同。写用户级环境变量必须在提权（真实用户）上下文执行，否则变量落不到真实用户，
     新终端里 `flutter` 仍然不可用。核实时也要在真实用户上下文读注册表。
- 二维码解码已验证可用 `zxing-cpp`（与 Flutter 侧 `flutter_zxing` 同源）。
  注意 **RGBA 透明底需先合成到白底**，否则透明区域会被当作黑色导致解码失败——
  这是实测中唯一踩到的坑，Dart 侧处理相册 PNG 时同样要注意。
- 仓库已有 `.jj` + `.git`（colocated，**尚无任何提交**）。注意沙箱把 `.git` 挂成只读，
  提交操作需要额外授权。首个提交建议包含：`LICENSE`(GPLv3)、`.gitignore`、
  `IMPLEMENTATION_PLAN.md`、`docs/PROTOCOL_g37.md`、`assets/game_channels_g37.json`、`tools/`。
- 参考实现放在仓库外（`../idv-login-ref`），`.gitignore` 已排除 `reference/` 与 `idv-login-ref/`，
  **切勿把上游源码或其 `cloudRes.json` 整份提交进本仓库**（GPLv3 下需保留出处与协议声明，
  我们只提取 g37 参数并在 `assets/game_channels_g37.json` 的 `_meta` 中标注来源）。

### Phase 1：Flutter 工程骨架 + 扫码引擎 + Tier 1 渠道（2–3 周）
- 初始化 Flutter 项目（GPLv3）、`DeviceProfile` 持久化、`AccountVault`（Keystore/Keychain）、`UnifiedWebViewPage`、相机+相册扫码页。
- 完成 **Core Protocol Layer**（`uni_sauth`、`qrcode/scan`、`confirm_login`）——**可直接照 `docs/PROTOCOL_g37.md` 移植，无需再摸索**。
  移植时务必带上三个已实测确认的细节：① 签名基于 `CustomEncoder` 处理**之后**的 body；
  ② `sdk_version` 按渠道取自配置且受服务端白名单校验；③ `confirm_login` 的 `SAUTH_STR` 需 URL 编码（上游是裸拼接，是已知坑）。
- **网络层必须处理 fake-IP 代理场景**：`mgbsdk.matrix.netease.com` / `service.mkey.163.com`
  在开着 Clash/Surge 的机器上会 `getaddrinfo` 失败（见 `docs/PROTOCOL_g37.md` §9）。
  建议 dio 自定义 resolver + 内置网易域名直连清单，并在设置页提示代理风险。
- 落地 **官方服（网易大神预授权）** 及 **B站、vivo、华为、荣耀**。

### Phase 2：Tier 2 & Tier 3 渠道全量补全（2–3 周）
- 接入 **4399、应用宝（微信 / QQ）**。
- ✅ 接入 **OPPO**（Android 原生 `HeytapNativeApi` JSBridge + 二次验证子 WebView + 最小 Protobuf 解析 + 多角色选择器）。

### Phase 3：加固、测试与开源发布（1–2 周）
- 补齐生物识别应用锁、Token 过期状态提示、应用内账号安全/解绑指引。
- 编写协议层单元测试（`buildSAUTH`、HMAC-SHA256、AES/DES/RSA 加解密、QR URL 解析、OPPO `SAUTH_STR` 编码边界）。
- 配置 GitHub Actions 自动构建 Android APK（及无签名/开源归档供 iOS 自编译），发布首个公开版本。

### 2026-12-11 渠道补全进展

- 已实现并完成真实账号验收：OPPO（`v0.2.0` 已端到端实测通过）。
- 已实现（待真实账号端到端验收）：应用宝微信、荣耀、华为、vivo、4399 的协议层与登录 UI。
- 小米渠道已于 2026-12 停服，入口与配置已下线（协议代码保留，不再接线）。
- 已同步上游 `b3173de` 中已有的账号二维码 / ServiceToken / Cookie 会话新版流程。
- ✅ OPPO 已接入并实测通过：新增 Android 原生 `OppoLoginActivity`，负责 `HeytapNativeApi`
  mock、`CallMethodExecutor` 二次验证子 WebView 与 `loginResp` 回传；
  Dart 侧负责 OpenAccount `authorize` / `token/refresh` 与 GameSDK `sign2`。
  国区 OPPO 页面不提供一键授权，首版使用官方网页的手机验证码 / 账号密码登录。
- 新增 `MyappSession.extra` 作为渠道私有凭据容器，统一写入 Keystore/Keychain。
