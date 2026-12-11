# g37（阴阳师）官服与渠道服扫码登录协议规格

> 渠道服依据 `KKeygen/idv-login` @ `b3173de16b2f11012eb94a28fc69e0167a617e56` 源码逐行核对整理；
> 官服依据 2026-12-10 安卓官服客户端 + 网易大神授权链路实测抓包与独立重放验证整理。
> 本文档是 Flutter 实现的唯一协议基准；与 `IMPLEMENTATION_PLAN.md` 冲突处以本文为准。
> 渠道服协议层已用 `tools/g37_probe.py selftest` 离线验证通过；官服 5 步全链路已端到端实测通过。

## 0. 结论摘要

| 项 | 状态 |
| :-- | :-- |
| 渠道服（8 条）协议 | **已完全掌握**，源码可直接移植，无需抓包 |
| `X-Client-Sign` 签名算法 | **已验证**（selftest A–E 全通过） |
| g37 `log_key` | **已取得**，8 个渠道共用同一个 |
| 二维码原始字符串格式 | ✅ **已实测确认**：明文 URL + 10 位数字 uuid（见 §5） |
| `qrcode/scan` 链路 | ✅ **已实测通过**，返回 `game_alias=g37` / 长 ID（见 §5.2） |
| `confirm_login` 真机登录 | ✅ **官服已实测登入 PC 桌面版**（见 §6.5）；渠道服需对应渠道真实凭据并经二次确认 |
| 官服 MPay（网易通行证） | ✅ **已找到替代方案并端到端实测打通**：「网易大神预授权 + 明文 MPay 扫码」（见 §6） |

## 1. 端点清单

| 用途 | 方法 | URL |
| :-- | :-- | :-- |
| PC 端生成二维码 | GET | `https://service.mkey.163.com/mpay/api/qrcode/create_login` |
| 渠道服换取 unisdk 登录数据 | POST | `https://mgbsdk.matrix.netease.com/g37/sdk/uni_sauth` |
| 扫码 | GET | `https://service.mkey.163.com/mpay/api/qrcode/scan` |
| 确认登录（官服 / 渠道服共用） | POST | `https://service.mkey.163.com/mpay/api/qrcode/confirm_login` |
| 官服首次注册设备 `device_id` | POST | `https://service.mkey.163.com/mpay/games/aecflsysdmaaaag3-g-g37/devices` |
| 官服申请网易大神预授权码 | POST | `https://service.mkey.163.com/mpay/api/users/login/urs_preauth_token` |
| 官服拉起网易大神确认授权 | URI | `neteaseglauthlogin://applinks?action=authlogin&code=<access_token>&from=g37` |
| 官服用已授权码换官服长期 Token | POST | `https://service.mkey.163.com/mpay/api/users/login/urs_token_login` |
| 官服校验/查询本地 Token 状态（可选） | GET | `https://service.mkey.163.com/mpay/games/aecflsysdmaaaag3-g-g37/devices/{device_id}/users/{user_id}` |

渠道服来源：`channelUtils.py:64`、`channelmgr.py:1316/1420/1431`、`mitm_addon.py:213`；官服来源：2026-12-10 真机/模拟器实测验证（§6）。

## 2. 签名算法（X-Client-Sign）

来源：`channelUtils.py:24-34`。

```
sign_source = METHOD.upper() + path + body
  其中 path = url 去掉 "://" 后，从第一个 "/" 起的全部字符（含 query）
  其中 body = 实际发出的请求体字节（必须已做过 CustomEncoder 处理）

X-Client-Sign = hexdigest( HMAC-SHA256( key = log_key, msg = sign_source ) )
```

示例签名原文：

```
POST/g37/sdk/uni_sauth{"gameid":"g37","login_channel":"huawei",...}
```

**两个必踩的坑：**

1. `CustomEncoder`（`channelUtils.py:11-14`）会把 JSON 里所有 `/` 替换成 `\/`。
   签名必须基于**替换之后**的字符串，否则必然 401。
   `postSignedData(..., need_custom_encode=True)` 是渠道服的常规取值。
2. 签名的 key 是 `log_key`（不是任何 app_secret），g37 全渠道为：
   `67NZ2Sw4p_QHNoSi1XTm7fJSb0-fpQVf`

## 3. uni_sauth 请求

Header：

```
X-Client-Sign: <见 §2>
Content-Type: application/json
User-Agent: Dalvik/2.1.0 (Linux; U; Android 12; M2102K1AC Build/V417IR)
```

Body 字段（`channelUtils.buildSAUTH`，`channelUtils.py:36-60`）：

| 字段 | 值 / 说明 |
| :-- | :-- |
| `gameid` | `g37`（短 ID，`getShortGameId` 取 `-` 后最后一段） |
| `login_channel` / `app_channel` / `source_app_channel` | 渠道名，见 §7 |
| `platform` / `source_platform` | 固定 `ad` |
| `sdkuid` | 渠道侧用户 ID（如微信 openid、华为 uid） |
| `sessionid` | 渠道侧 token / access token |
| `udid` | 设备指纹，**首次生成后永久固定** |
| `sdk_version` | 按渠道而定（如微信 `2.2.2`） |
| `is_unisdk_guest` | `0` |
| `ip` | 出口 IP，取自 `https://who.nie.netease.com/` |
| `aim_info` | `{"tz":"+0800","tzid":"Asia/Shanghai","aim":"<ip>","country":"CN"}` |
| `client_login_sn` | 16 位随机 hexdigits |
| `step` / `step2` | 10 位 / 9 位随机数字 |
| `hostid` | `0` |
| `sdklog` | 设备信息 JSON 字符串，见下 |
| `extra_data` | 渠道自定义（华为需 `sdk_info` 含 `transtition_version:1`/`openId`/`accessToken`） |

`sdklog` 内容（防风控基线，`sync_4399_cloud.py:131-137`）：

```json
{"device_model":"M2102K1AC","os_name":"android","os_ver":"12","udid":"<udid>",
 "app_ver":"157","imei":"","country_code":"CN","is_emulator":0,"is_root":0,"oaid":""}
```

> `is_emulator` / `is_root` 必须为 `0`，且 `udid` 不得每次随机。

响应含 `unisdk_login_json`（base64），解码后得到 `username` 等字段，供 §4 使用。

## 4. scan → confirm_login

### 4.1 qrcode/scan（GET，`channelmgr.py:1408-1436`）

Query 参数：

```
uuid          = <二维码里的 scanner uuid>
login_channel = app_channel = pay_channel = <渠道名>
game_id       = g37
gv=157  gvn=1.5.80  cv=a1.5.0
```

**1424 重试**：若响应 `code == 1424`，用 `resp["game"]["id"]`（发烧平台长 ID）替换 `game_id` 后重发一次。

### 4.2 confirm_login（POST，`channelmgr.py:1313-1318`）

`Content-Type: application/x-www-form-urlencoded`，body 为：

```
"&".join(f"{k}={v}")  over  dict(channel_data, uuid=scanner_uuid, game_id=game_id)
```

`channel_data` 来自各渠道 `get_uniSdk_data()`（示例 `wechatChannelHandler.py:346-360`）：
`user_id`、`token`、`login_channel`、`udid`、`app_channel`、`sdk_version`、
`jf_game_id`、`pay_channel`、`extra_data`、`extra_unisdk_data`、`gv`、`gvn`、`cv`。

其中 `extra_unisdk_data` 是一段 JSON，内含（`wechatChannelHandler.py:279-307`）：

```
SAUTH_STR  = base64( "k=v&k=v&..." )      # json_data 追加 username 后拼接
SAUTH_JSON = base64( json.dumps(json_data) )
extra_data = <渠道自定义>
realname   = {"realname_type":0,"age":22}
```

> **URL 编码风险**：参考实现对 confirm_login 采用**裸拼接、不编码**。
> 当 `SAUTH_STR` / `sessionid` 含 `+` 或 `=` 时会被服务端解析成空格或截断。
> 这正是计划 §4「OPPO `SAUTH_STR` 必须 URL 编码」坑位的根源。
> Flutter 侧应默认 `Uri.encodeQueryComponent`，并对 OPPO 单独回归验证。

## 5. ✅ 二维码格式：已实测确认（原最高优先级阻塞项，已解除）

**2026-12-09 用真实阴阳师 PC 端二维码实测完成。移动端方案成立。**

### 5.1 二维码内容 = 明文 URL

解码真实二维码（182×182 PNG，中心带头像 logo，EC 等级 **M**）得到：

```
https://service.mkey.163.com/mpay/api/qrcode/scan?uuid=<10位纯数字>
```

- **明文，未加密、未 base64**，可直接用正则提取。
- `uuid` 为 **10 位纯数字**（实测样本 `16XXXXXXXX`，已脱敏；一次性、很快失效）。
- **二维码本身不含 `game_id`** —— 这不是缺陷，见 §5.2。
- 二维码指向的正是 `qrcode/scan` 端点本身，即「扫码」动作的语义就是调这个 GET。

Dart 侧解析正则（已固化到 `tools/g37_probe.py` 的 `QR_URL_RE`）：

```
^https://service\.mkey\.163\.com/mpay/api/qrcode/scan\?uuid=(\d+)$
```

> 中心 logo 遮挡不影响解码：EC 等级 M 的纠错足以覆盖。实测用 `zxing-cpp`
> 把 RGBA 透明底合成到白底后**一次命中**，无需放大或二值化。
> Flutter 侧 `flutter_zxing` 同源，预期同样可直接解码；
> 但仍建议保留「相册选图 + 放大/灰度」兜底路径。

### 5.2 game_id 由 scan 响应提供（缺口已补齐）

用该 uuid 调 `GET qrcode/scan?uuid=...&login_channel=huawei&app_channel=huawei&pay_channel=huawei&game_id=g37&gv=157&gvn=1.5.80&cv=a1.5.0`
返回 **HTTP 200**：

```json
{
  "qrcode_info": {
    "action": 1,
    "uuid": "16XXXXXXXX",
    "game": {
      "game_alias": "g37",
      "name": "阴阳师",
      "qrcode_channel_name": "桌面模拟器",
      "id": "aecflsysdmaaaag3-g-g37",
      "web_token_persist": 1,
      "web_token_persist_3party": 0
    }
  }
}
```

关键结论：

| 事实 | 对实现的意义 |
| :-- | :-- |
| `game_alias = g37`、`name = 阴阳师` | **确认这张码就是阴阳师**，渠道参数选对了 |
| `id = aecflsysdmaaaag3-g-g37` | 发烧平台**长 ID**；`getShortGameId()` 取 `-` 后最后一段即 `g37` |
| `qrcode_channel_name = 桌面模拟器` | PC 端是网易**桌面模拟器**客户端，正是参考项目支持的场景 |
| `action = 1` | 已扫码、待确认状态 |
| 传 `game_id=g37` 直接 200，**未触发 1424** | 短 ID 可用；1424 重试仍是必要兜底（见 §4.1） |
| `web_token_persist = 1` | 与上游 mitm 改写 PC 配置的行为一致 |

因此 **`uuid` 来自二维码、`game_id` 来自 scan 响应**，两者合起来才够 `confirm_login` 用。
这也解释了为什么参考实现能从 mitm 里同时拿到两者——它拦的是 `create_login`，
而我们从图像只拿到 `uuid`，剩下的由 scan 补齐。**信息量等价，路径不同但可行。**

### 5.3 与参考实现的路径差异（务必理解）

参考实现 idv-login **从不解析二维码图像**：它作为 mitmproxy 代理拦截 PC 客户端的
`create_login`，从响应体取 `uuid`、从请求 query 取 `game_id`（`mitm_addon.py:647-679`）。

本项目走的是**真正的扫码路径**：图像 → 明文 URL → `uuid` → `scan` → `game_id`。
**已验证这条路完全走通，且不需要在 PC 上装代理或改 hosts** —— 这正是立项的核心目标。

### 5.4 安全边界

- `scan` 只把二维码标记为「已扫码」，**不会登录任何账号**。
- **`confirm_login` 才会真正登录**，必须携带真实渠道凭据，且应经用户二次确认
  （对应计划里的 `confirm_login_sheet.dart` 防误扫弹窗）。
- 本次实测**只调用了 `scan`，没有调用 `confirm_login`**。
- `uuid` 属一次性登录凭据，**不得写入日志、不得提交进仓库**；
  本文档与测试用例一律使用脱敏/合成值。

## 6. ✅ 官服 MPay（网易通行证）：网易大神预授权 + 明文扫码协议

### 6.1 路线演进与排除项（为何走本方案）

1. **为何不移植上游 `idv-login` 官服代码**：上游 `src/mpay_wasm.py` 依赖仓库外单独构建的受限 Wasm 模块（`abi==6`），`src/mpay_db_sync.py` 则是桥接 Windows 原生 MPay 客户端的本地库 `*-g-<gameid>-64-mpay.db`，无法直接移植到移动端。
2. **为何不能用网易大神直接扫 PC 端二维码**：实测网易大神扫描阴阳师 PC 端二维码时，发往 `qrcode/scan` 的参数固定携带大神自身的 `game_id=aecfvm3qy4aaaama-g-ds02`，服务端直接返回 `HTTP 400 / code=1424`（`当前客户端暂不允许扫描该二维码，请使用游戏APP扫码登录`）。
3. **为何不做官服账密/短信直登**：实测安卓官服客户端邮箱登录接口 `POST /mpay/games/{game_id}/devices/{device_id}/users?un=<b64>` 会将登录载荷整体加密进 16 字节块对齐的 `params` 字段（352 位 hex / 176 字节），且异地/新设备易触发网易易盾滑块风控，不适合在 GPLv3 开源工具中逆向硬写。
4. **最终打通的干净路线（2026-12-10 端到端实测通过）**：
   利用《阴阳师》官服客户端内置的「网易大神授权登录」能力——**全链路 5 个步骤均为 100% 明文 HTTPS + 标准 URL Scheme，无 SSL Pinning、无自定义签名头、无需 `params` 加密、无需收集密码或处理滑块**。用户手机只需安装几百 MB 的正版「网易大神」完成一次授权，之后即可彻底脱离十几 GB 的官服游戏客户端，在本 App 内管理官服账号并扫 PC 端二维码登录。

### 6.2 `device_id` 与 `udid` 的区别（务必区分）

| 字段 | 来源 | 格式 | 作用 |
| :-- | :-- | :-- | :-- |
| `udid` | 客户端本地生成（复用 `DeviceProfile.udid`，优先 `ANDROID_ID`） | 16 位小写 hex | 客户端自报设备指纹、防风控基线、`transid` / `mcount_transaction_id` 前缀 |
| `device_id` | **网易 MPay 服务端签发**（§6.4 Step 1） | 18 位，`<16位字母数字>-d` | MPay 服务端设备主键；**与官服 `token` 强绑定**，首次注册后永久持久化固定 |

> `device_id` 与 `token` 必须配对存储/使用：若更换 `device_id` 去提交旧 `token`，服务端验票或确认登录将失败。建议按「本机固定注册一份 `mpayDeviceId` 持久化保存，同时每条官服账号记录冗余保存其签发时对应的 `device_id`」处理，避免重装或迁移后错配。

### 6.3 公共请求头与公共表单参数

官服 5 个 MPay HTTP 接口均**无自定义签名头**，统一使用：

```text
Accept-Charset: UTF-8
Content-Type: application/x-www-form-urlencoded
Accept-Language: zh-cn
User-Agent: com.netease.onmyoji.wyzymnqsd_cps/260814 NeteaseMobileGame/a5.18.0 (<device_model>;<sv>)
```

公共参数（GET 放 query，POST 放 `application/x-www-form-urlencoded` body）：

| 参数 | 实测可用值 | 说明 |
| :-- | :-- | :-- |
| `game_id` | `aecflsysdmaaaag3-g-g37` | 阴阳师 MPay 长 ID |
| `jf_game_id` | `g37` | 短 ID |
| `gv` | `260814` | 游戏客户端构建号 |
| `gvn` | `2.8.80` | 游戏客户端版本号 |
| `cv` | `a5.18.0` | 安卓 MPay SDK 版本号 |
| `sv` | `35` | Android API Level（与 UA 一致，如 `35` 或 `31`） |
| `app_type` | `games` | 固定 |
| `app_mode` | `2` | 固定 |
| `pkg_channel` | `netease` | 官服包渠道 |
| `app_channel` | `netease.wyzymnqsd_cps_dev` | 实测可用官服渠道标识 |
| `scp` | `a` | 固定 |
| `mcount_app_key` | `EEkEEXLymcNjM42yLY3Bn6AO15aGy4yq` | 官服客户端公共统计 AppKey |
| `transid` | `<udid>_<session_ts_ms>_<9位随机数字>` | 单次会话事务 ID |
| `mcount_transaction_id` | `<udid>_<req_ts_ms>_<9位随机数字>` | 单次请求事务 ID |
| `_cloud_extra_base64` | `e30=` | `{}` 的 Base64 |
| `sc` | `1` | 固定 |

### 6.4 五步完整协议规格

#### Step 1：首次注册 MPay 设备（`POST /mpay/games/aecflsysdmaaaag3-g-g37/devices`）

仅在本地尚无持久化 `mpayDeviceId` 时调用一次。

额外表单字段（**必须含 `system_name=android` 与 `device_type=1`**；实测缺少该字段组合会返回 `400 / code=1003 用户请求参数错误`）：

| 字段 | 示例 / 取值 |
| :-- | :-- |
| `system_name` | `android` |
| `system_version` | `12`（与 `DeviceProfile.osVer` 对齐） |
| `device_name` | `Xiaomi M2102K1AC` |
| `device_model` | `M2102K1AC`（与 `DeviceProfile.deviceModel` 对齐） |
| `resolution` | `1080*2400` |
| `unique_id` | `<udid>`（16 位固定 hex） |
| `device_type` | `1` |

实测响应（**HTTP 201 Created**，已脱敏）：

```json
{
  "device": {
    "id": "<16位字母数字>-d",
    "key": "<32位hex>",
    "urs_device_id": "<96位hex>"
  }
}
```

保存 `device.id` 作为本机永久 `mpayDeviceId`（`device.urs_device_id` 也可一并保存备用）。

#### Step 2：申请网易大神预授权码（`POST /mpay/api/users/login/urs_preauth_token`）

每次用户点击「添加/重新授权官服账号」时调用。

额外表单字段：

| 字段 | 取值 |
| :-- | :-- |
| `device_id` | Step 1 持久化保存的 `mpayDeviceId` |
| `urs_udid` | 40 位小写 hex（可由 `sha1(udid)` 确定性派生，或固定持久值） |
| `package_name` | `com.netease.onmyoji.wyzymnqsd_cps` |
| `device_name` | `Xiaomi M2102K1AC` |
| `system_version` | `12` |
| `resolution` | `1080*2400` |
| `device_model` | `M2102K1AC` |
| `unique_id` | `<udid>` |

实测响应（**HTTP 200 OK**，已脱敏）：

```json
{
  "access_token": "<32位小写hex>"
}
```

> `access_token` 是一次性短期预授权码，仅用于下一步交给网易大神确认，**不得落盘入日志**。

#### Step 3：URL Scheme 拉起正版「网易大神」App 确认授权

通过 Android `Intent.ACTION_VIEW`（加 `FLAG_ACTIVITY_NEW_TASK`）打开：

```text
neteaseglauthlogin://applinks?action=authlogin&code=<Step2的access_token>&from=g37
```

实测要点：
- **无需任何私有 Intent Extras**，纯 URL Scheme 即可直接唤起 `com.netease.gl/.ui.activity.welcome.WelcomeInitActivity` → `AuthLoginConfirmActivity`。
- **已实测不校验调用方包名/签名**：从独立外部进程（非阴阳师包名）发起该 URI，网易大神正常弹出「确认授权」页面，点击确认后服务端即完成该 `code` 的绑定。
- **未安装阴阳师时的回流处理**：用户在网易大神点「确认授权」后，网易大神会先调内部接口 `checkAccessToken` 确认授权，随后尝试通过 `netease_mpay://route/...` 跳回游戏。如果手机未装《阴阳师》，该回跳无目标可承接，用户手动切回本 App 即可：
  - Flutter 侧监听 `AppLifecycleState.resumed` 自动触发 Step 4 换票；
  - 同时在等待页保留「我已在网易大神确认，完成登录」按钮作为手动兜底，以及「检测到未安装网易大神」时的友好提示。

#### Step 4：换取官服长期 Token（`POST /mpay/api/users/login/urs_token_login`）

用户在网易大神点击确认授权后调用。

额外表单字段：

| 字段 | 取值 |
| :-- | :-- |
| `opt_fields` | `nickname,avatar,realname_status,mobile_bind_status,exit_popup_info,mask_related_mobile,related_login_status,detect_is_new_user` |
| `device_id` | 与 Step 2 一致的 `mpayDeviceId` |
| `access_token` | Step 2 拿到的 32 位 `access_token` |
| `package_name` | `com.netease.onmyoji.wyzymnqsd_cps` |
| `device_name` | `Xiaomi M2102K1AC` |
| `system_version` | `12` |
| `resolution` | `1080*2400` |
| `device_model` | `M2102K1AC` |
| `unique_id` | `<udid>` |

实测响应（**HTTP 200 OK**，已脱敏）：

```json
{
  "user": {
    "id": "<16位user_id>",
    "token": "1-<base64(json)>",
    "ext_access_token": "<约38~43位令牌，如 yd_4... 或 hex>",
    "login_channel": "netease",
    "login_type": 7,
    "display_username": "<账号显示名>",
    "client_username": "<脱敏显示名>",
    "realname_status": 1,
    "realname_verify_status": 2,
    "need_aas": false
  }
}
```

解析与持久化规则：
1. **核心持久化凭据**（存入系统安全存储 `AccountVault`）：
   - `userId` = `user.id`
   - `token` = `user.token`（持久有效，格式为 `1-<base64(json)>`；Base64 解码后的 JSON 含 `si`/`s`/`g_i`/`t`/`prs`/`sa`/`mps`）
   - `extAccessToken` = `user.ext_access_token`（若某些场景缺失，可从 `token` 去掉 `1-` 前缀后 Base64 解码取 JSON 的 `s` 字段兜底）
   - `deviceId` = 本次换票使用的 `mpayDeviceId`
   - `displayUsername` = `user.client_username` 或 `user.display_username`（UI 展示用）
2. **未授权或超时重试**：若用户未在网易大神点确认就切回本 App，服务端会返回非 200 错误，UI 应提示「尚未完成网易大神授权，请重新点击确认或重新发起授权」，不要崩溃。
3. **实名状态提示**：若 `realname_status == 0` 或 `need_aas == true`，可在 UI 温和提示该官服账号尚未实名（登录游戏时可能受防沉迷拦截）。

#### Step 5：扫码与确认登录 PC 端（`qrcode/scan` → `qrcode/confirm_login`）

**5a. 扫码（`GET /mpay/api/qrcode/scan`）**

携带二维码解析出的 `uuid` + §6.3 公共参数（`game_id=aecflsysdmaaaag3-g-g37`、`cv=a5.18.0` 等）。
成功返回 `HTTP 200`，`qrcode_info.game.game_alias == "g37"`、`qrcode_info.action == 1`。

**5b. 确认登录（`POST /mpay/api/qrcode/confirm_login`，必须经用户二次确认后调用）**

表单字段（使用标准 `application/x-www-form-urlencoded` 编码）：

| 字段 | 取值 |
| :-- | :-- |
| `uuid` | 二维码 10 位数字 |
| `scene` | `""`（空字符串） |
| `device_id` | 该官服账号绑定的 `deviceId` |
| `login_channel` | `netease` |
| `pay_channel` | `netease` |
| `token` | 该官服账号的 `user.token` |
| `udid` | 本机固定 `DeviceProfile.udid` |
| `jf_game_id` | `g37` |
| `extra_unisdk_data` | `{"EXT_ACCESS_TOKEN":"<extAccessToken>"}`（紧凑 JSON 字符串） |
| `is_remember` | `0` |
| 其余字段 | §6.3 全部公共参数（`game_id=aecflsysdmaaaag3-g-g37` 等） |

关键实测结论：
- **不需要 `enc_uuid`**：官服客户端原生请求会附带 32 位 hex `enc_uuid`，但已实测**不传 `enc_uuid` 时服务端直接返回 `HTTP 200 {}` 且 PC 桌面版成功登入**。
- **不需要调用 `uni_sauth`**：与渠道服不同，官服扫码确认只需把 `EXT_ACCESS_TOKEN` 放进 `extra_unisdk_data` 即可，无需构造 `SAUTH_STR` / `SAUTH_JSON`。

#### 可选：校验官服 Token 有效性

需要主动检查某个已保存官服账号是否仍有效时，可调用：

```text
GET https://service.mkey.163.com/mpay/games/aecflsysdmaaaag3-g-g37/devices/{device_id}/users/{user_id}
  ?token=<token>&opt_fields=realname_status&verify_status=0&login_for=2&<公共参数>
```

返回 `200` 且含 `user` 对象即有效；返回 `401`/凭据失效错误码时提示用户重新走 Step 2–4 授权刷新。

### 6.5 官服实测验证清单（2026-12-10）

| 步骤 | 测试方式 | 实测结果 |
| :-- | :-- | :-- |
| Step 1 注册新 `device_id` | 合成测试 `udid` + 纯 Python `POST /devices` | ✅ **HTTP 201**，签发全新 `device.id` / `key` / `urs_device_id` |
| Step 2 申请预授权码 | 用新注册 `device_id` 纯 Python `POST /urs_preauth_token` | ✅ **HTTP 200**，返回 32 位 `access_token` |
| Step 3 外部拉起网易大神 | 脱离阴阳师，`adb shell am start` 触发 `neteaseglauthlogin://` | ✅ 正常弹出网易大神授权确认页，不校验调用方包名 |
| Step 4 换取官服长期 Token | 授权后纯 Python `POST /urs_token_login` | ✅ **HTTP 200**，返回 `user.id`、`token`（`1-eyJz...`）、`ext_access_token` |
| Step 5 独立扫码确认 PC 端 | 脱离模拟器，纯 Python `scan` + `confirm_login`（不传 `enc_uuid`） | ✅ **HTTP 200 `{}`**，PC 桌面版小号真实登录成功 |

> 安全卫生确认：所有实测抓包文件、临时重放脚本与真实凭据均已于测试完成后彻底销毁，本文档仅保留脱敏后的协议结构与公开客户端常量。

## 7. g37 渠道配置（7 条）

完整参数见 `assets/game_channels_g37.json`（自 `cloudRes.json` v6.3.4-stable 提取）。
全部渠道共用 `log_key = 67NZ2Sw4p_QHNoSi1XTm7fJSb0-fpQVf`。

| app_channel | 名称 | package_name | 关键参数 |
| :-- | :-- | :-- | :-- |
| `huawei` | 华为账号 | com.netease.onmyoji | cp_id, product_id, client_id, client_secret, app_id, api_key |
| `honor_sdk` | 荣耀账号 | com.netease.onmyoji.honor | app_id=104451104, cp_id, sdk_ver=2.0.14.301 |
| `bilibili_sdk` | 哔哩哔哩 | com.netease.onmyoji.bili | bili_game_id=166, app_key, sdk_ver=5.9.6 |
| `nearme_vivo` | vivo账号 | com.netease.onmyoji | com.netease.onmyoji.vivo |
| `4399com` | 4399账号 | com.netease.onmyoji.m4399 | app_key=114816, sdk_ver=3.12.2 |
| `myapp` | 应用宝（微信） | com.tencent.tmgp.yys.zqb | wx_appid=wx29b9e58996008b84, channel=1105545164 |
| `oppo` | OPPO | com.netease.onmyoji.nearme.gamecenter | 包名同左 |

> 小米渠道（`xiaomi_app`）已于 2026-12 停服：入口、配置与适配器接线已从本仓库移除。

### 关于 `myapp_qq`（修正计划中的一处误解）

计划把「应用宝 QQ」列为独立的第 9 条 g37 渠道，但 `cloudRes.json` 中**没有**
`myapp_qq` 的 g37 条目。`channelmgr.py:551-558` 说明：

> QQ 与微信持久化同一个 `login_channel`，靠 uuid 前缀区分；`myapp_qq` 只是一种导入选择。

即应用宝 QQ **复用 `myapp` 的 g37 配置**，差异只在获取 token 的 OAuth 方式
（QQ 授权 vs 微信授权），提交给 uni_sauth 时 `login_channel` 仍是 `myapp`。
所以是「8 份云端配置 + 9 个客户端适配器」，不是 9 份配置。

### 上游强制要求的适配器集合

`channelmgr.py:532` 启动时校验：
`huawei`、`nearme_vivo`、`myapp`、`oppo`、`bilibili_sdk`。
可据此确定 Flutter 侧的 P0 渠道优先级。

## 8. 验证进度

| 步骤 | 命令 | 状态 |
| :-- | :-- | :-- |
| 签名 / 报文离线自检 | `g37_probe.py selftest` | ✅ 全部通过（A–G、I–I3，共 11 项） |
| log_key 与端点联网验证 | `g37_probe.py --fix-dns probe` | ✅ **已通过**（见 §8.1） |
| 二维码格式实测 | `g37_probe.py qr --qr "<串>"` | ✅ **已确认**（见 §5.1） |
| `qrcode/scan` 链路 | `g37_probe.py --fix-dns scan --uuid <uuid>` | ✅ **已通过**（见 §5.2） |
| 官服全链路实测（设备注册 / 预授权 / 换票 / PC 登入） | `POST /devices` → `urs_preauth_token` → `neteaseglauthlogin://` → `urs_token_login` → `confirm_login` | ✅ **已全部通过**（2026-12-10，见 §6.5） |
| 渠道服 `confirm_login` 真机登录 | 需真实渠道凭据 | ⏳ 会真正登录，须用户二次确认 |

`probe` 的判读逻辑：用**假 `sessionid`** 发一次 uni_sauth。
若返回签名类错误，说明 `calcSign` 或 `log_key` 有问题；
若返回**凭据 / 参数类**错误，则证明签名已被服务端接受、协议层可放心移植。
这样无需任何真实账号即可验证签名正确性。

### 8.1 实测结果（2026-12-09，出口 IP 14.153.19.91）

用假凭据 `sessionid=PROBE_INVALID_SESSION`、`sdkuid=0000000000000000000` 实测：

| channel | sdk_version | HTTP | 响应 | 含义 |
| :-- | :-- | :-- | :-- | :-- |
| huawei | `2.2.2` | 200 | `{"code":401,"subcode":13,"status":"sdk_version whitelist not exists"}` | 签名已过，卡在版本白名单 |
| huawei | `6.8.0.300` | 200 | `{"code":400,"subcode":1,"status":"invalid param: extra_data"}` | **签名+版本均通过**，进入参数校验层 |
| bilibili_sdk | `5.9.6` | 200 | `{"code":401,"subcode":0,"status":"auth fail","debug_message":"<b64>"}` | **签名通过**，凭据被拒（预期） |

`debug_message` base64 解码：

```json
{"requestId":"332893063b9a4c8db86dc693bd6ae713","timestamp":1796792248,
 "code":-500,"message":"server error"}
```

**结论：`calcSign`、`log_key`、`CustomEncoder`（`/` → `\/`）、请求头与报文形状全部正确，
已被网易线上服务接受。** 协议层风险已消除，Flutter 侧属于纯移植工作。

三次响应全部落在「版本白名单 / 参数 / 凭据」层，**没有出现任何签名类错误**——
这正是签名实现正确的判据（签名错误会在更早的环节被拒）。

### 8.2 各渠道 sdk_version 必须逐个实测

`sdk_version` 受网易服务端白名单校验，**不是任意值**。已确认：

| channel | 可用 sdk_version | 来源 |
| :-- | :-- | :-- |
| `huawei` | `6.8.0.300` | `channelUtils.py:91` 样例，已实测通过白名单 |
| `bilibili_sdk` | `5.9.6` | `cloudRes.json` 的 `sdk_ver`，已实测通过 |
| `myapp`（微信/QQ） | `2.2.2` | `wechatChannelHandler.py:332` |
| 其余渠道 | 待实测 | 优先取 `cloudRes.json` 中的 `sdk_ver` 字段 |

> Flutter 侧应把 `sdk_version` 放进 `assets/game_channels_g37.json` 按渠道配置，
> 而不是硬编码。取值错误会得到 `subcode:13 sdk_version whitelist not exists`。

### 8.3 huawei 必须携带 extra_data

`invalid param: extra_data` 证实了计划 §4 坑位 4 的描述：华为渠道的
`extra_data.sdk_info` 必须包含 `transtition_version: 1`、`openId`、`accessToken`，
缺失时服务端直接拒参。移植 `huawei_adapter.dart` 时这是硬性要求。

## 9. ⚠️ 部署风险：本机 fake-IP 代理会打断网易域名解析

实测发现（`tools/netcheck.py` / `tools/netcheck2.py`）：本机运行 fake-IP 模式的
本地代理（DNS 返回 `198.18.0.0/15`，即 RFC 2544 基准测试段）时——

| 域名 | 系统 `getaddrinfo` | 按 fake-IP + 正确 SNI 直连 |
| :-- | :-- | :-- |
| `who.nie.netease.com` | ✅ `198.18.0.197` | ✅ TLS OK，证书 `*.nie.netease.com` |
| `mgbsdk.matrix.netease.com` | ❌ `Errno 11001` | ✅ TLS OK，证书 `*.matrix.netease.com` |
| `service.mkey.163.com` | ❌ `Errno 11001` | ✅ TLS OK，证书 `service.mkey.163.com` |

即**只是解析环节故障，TCP/TLS 链路完全正常**。`g37_probe.py --fix-dns` 已实现绕过：
显式 DNS 查询取 IP → 按 IP 建连 → SNI 与 `Host` 仍用真实域名
（`_SNIConnection`，证书校验照常生效）。

这对产品有两条直接影响：

1. ** Flutter 侧必须能处理同样的场景。** `dio` 需要自定义 resolver，或显式设置代理/直连策略，
   否则用户开着 Clash/Surge 时会在 `uni_sauth` 这一步莫名其妙失败。
2. **上游早就把 `.matrix.netease.com` 列进 `cloudRes.json` 的 `no_proxy_domains`**，
   与本结论一致：网易 SDK 域名应当**直连**，不走代理。
   建议 App 内置等价域名清单，并在设置页给出「检测到代理，可能导致登录失败」的提示。

彻底解决方式：在代理规则里为 `+.matrix.netease.com`、`+.mkey.163.com`、
`+.netease.com`、`+.163.com` 加 `DIRECT`，或临时关闭 TUN / 系统代理。

## 10. 2026-12-11 上游同步与实现状态

上游核对方式：`git ls-remote https://github.com/KKeygen/idv-login`。
截至 2026-12-11，`main` 仍为 `b3173de16b2f11012eb94a28fc69e0167a617e56`，
没有晚于本地参考克隆的新提交。本次“同步”指把该提交里已有的新版渠道流程
落到 Flutter 侧，而不是追一个更新的 commit。

该提交相对早先计划的增量：

| 渠道 | 上游现有流程 | 本仓库状态 |
| :-- | :-- | :-- |
| 应用宝微信 | `ysdk.qq.com/auth/wx_scan_code_login` → 微信长轮询 → `wx_verify_code` | 🟡 纯 Dart 扫码，待真实账号验收 |
| 荣耀 | 账号二维码 `DimensionalCode/*` → `serviceToken` → `silent_token` → 游戏中心 `aggregate/login` | 🟡 纯 Dart 扫码，待真实账号验收 |
| 华为 | `id1.cloud.huawei.com` 账号二维码 → `loginByQrCode` → `silent_token` → `gbClientApi` 游戏签名 | 🟡 纯 Dart 扫码，待真实账号验收 |
| vivo | WebView 登录拿 `joint.vivo.com.cn` Cookie → `h5/union/get` → `h5/union/use` | 🟡 WebView + Dart 换票，待真实账号验收 |
| 4399 | `oauth.html` 登录页 → callback JSON → `refresh_token` 恢复 | 🟡 WebView + Dart 换票，待真实账号验收 |
| OPPO | `HeytapNativeApi` mock → `vip.onFinish`/`CallMethodExecutor` → OpenAccount `authorize` → GameSDK `sign2` + Protobuf | 🟢 已完成真实账号端到端验收（v0.2.0） |

### 10.1 凭据数据形状

`MyappSession` 新增 `extra` 字段，与 `atk` 同级敏感，随账号记录写入
Keystore/Keychain。各渠道用它保存恢复所需数据：

| 渠道 | `openid` / `atk` | `extra` 关键字段 |
| :-- | :-- | :-- |
| 微信 | openid / atk | `rtk` 已在顶层 |
| 荣耀 | unionToken.openId / unionToken.token | `serviceToken`、`siteId`、`accountUserId`、`deviceId` |
| 华为 | playerId / gameAuthSign | `serviceToken`、`accessToken`、`openId`、`playerLevel`、`timestamp`、`accountId` |
| vivo | subOpenId / openToken | `cookieHeader`、`parentOpenId` |
| 4399 | uid / 业务 state | `accessToken`、`refreshToken`、`callbackExpiresIn` |

### 10.2 OPPO Android 落地方案

OPPO 网页登录依赖 `HeytapNativeApi` 注入、`vip.openAndObserveWebview`
子 WebView、`account.CallMethodExecutor` 二次验证，以及后续 OpenAccount
`authorize` / `token/refresh` 和 GameSDK Protobuf。`webview_flutter` 4.x
没有 document-start 注入与子窗口回调，因此 Android 侧使用独立原生
`OppoLoginActivity`：

- WebView 使用 OPPO WebView UA，通过 `WebViewCompat.addDocumentStartJavaScript`
  在页面脚本前注入 `HeytapNativeApi` mock；旧 WebView 回退到 onPageStarted 注入。
- mock 通过 `OppoNativeBridge.postMessage` 把 `vip.onFinish`、
  `account.CallMethodExecutor`、`vip.openAndObserveWebview` 等事件送回原生层。
- 二次验证子页可能走旧版 RainbowBridge（`rainbow://JSCommonMethod:<id>/getClientContext`）。原生同时注入 `window.android.callCommonMethod`，并在 `onJsPrompt` 兜底解析 URL，随后通过 `RainbowBridge.onComplete` 返回 `getClientContext` / `getToken` / `getHeaderJson` 等结果，避免弹出系统 prompt。
- 二次验证使用原生子 WebView；验证完成后通过 `HeytapJsApi.callback` 回传主页面。
- 原生只负责拿到 `loginResp`；Dart 侧完成 OpenAccount 与 GameSDK，
  因此协议签名、Protobuf 解析和多角色选择都可单元测试。
- 国区 OPPO 外部 SDK 页面的一键授权（`OP_AUTH` / `GG`）被官方 JS 限定在
  非中国大陆场景，首版只提供官方网页的手机验证码 / 账号密码登录。
- `SAUTH_STR.sessionid` 是 base64 风格 ticket，可能含 `+` / `/` / `=`，
  必须单独做 URL 编码；`SAUTH_JSON` 保持原样。
- `sdkConfig.envInfo` 必须为单层 JSON 字符串，且包含非空 `deviceId`（可取 `guid`）与
  `envParam`（由 `OppoNativeConsts.buildEnvParam()` 生成），否则注册/风控接口
  `/api/idauth` 会返回 `5020000`（`系统异常,请稍后重试`）。
- 所有 token 只写入 Keystore，不进入日志；Activity 结束前清理 WebView Cookie。
