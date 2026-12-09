# g37（阴阳师）渠道服扫码登录协议规格

> 依据 `KKeygen/idv-login` @ `b3173de16b2f11012eb94a28fc69e0167a617e56` 源码逐行核对整理。
> 本文档是 Flutter 移植的唯一协议基准；与 `IMPLEMENTATION_PLAN.md` 冲突处以本文为准。
> 协议层已用 `tools/g37_probe.py selftest` 离线验证通过。

## 0. 结论摘要

| 项 | 状态 |
| :-- | :-- |
| 渠道服（8 条）协议 | **已完全掌握**，源码可直接移植，无需抓包 |
| `X-Client-Sign` 签名算法 | **已验证**（selftest A–E 全通过） |
| g37 `log_key` | **已取得**，8 个渠道共用同一个 |
| 二维码原始字符串格式 | ✅ **已实测确认**：明文 URL + 10 位数字 uuid（见 §5） |
| `qrcode/scan` 链路 | ✅ **已实测通过**，返回 `game_alias=g37` / 长 ID（见 §5.2） |
| `confirm_login` 真机登录 | ⏳ 需真实渠道凭据，留到 Phase 1（会真正登录，须二次确认） |
| 官服 MPay | **不可移植**，已决定移出 v1（见 §6） |

## 1. 端点清单

| 用途 | 方法 | URL |
| :-- | :-- | :-- |
| PC 端生成二维码 | GET | `https://service.mkey.163.com/mpay/api/qrcode/create_login` |
| 换取 unisdk 登录数据 | POST | `https://mgbsdk.matrix.netease.com/g37/sdk/uni_sauth` |
| 扫码 | GET | `https://service.mkey.163.com/mpay/api/qrcode/scan` |
| 确认登录 | POST | `https://service.mkey.163.com/mpay/api/qrcode/confirm_login` |

来源：`channelUtils.py:64`、`channelmgr.py:1316/1420/1431`、`mitm_addon.py:213`。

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

## 6. 官服 MPay：不可移植，已移出 v1

计划 §1 设想「模拟 MPay 手机客户端：短信登录 + 滑块 + 设备绑定 + 扫码确认」。
核对源码后确认此路不通：

- `src/mpay_wasm.py` 自述为 *"Open-source host for the **restricted, separately built**
  MPay Wasm module"*。账号原语（`put/delete/rename/list_accounts`、`native_head`）
  位于一个**仓库中不存在、需独立构建**的 Wasm 产物，靠 `abi == 6` 与 `sha256`
  清单校验后加载。
- `src/mpay_db_sync.py` 的实际做法是读写 **Windows 原生 MPay 客户端的本地库**
  `*-g-<gameid>-64-mpay.db`，并以磁盘序列号 / `MachineGuid` 做设备绑定。

即：官服路径是「桥接 PC 原生客户端的本地凭据库」，而非纯协议重放。
**手机上不存在这个 DB 可桥接，加密原语也不在源码里**，无法移植。

**决定：v1 只做 8 条渠道服，官服不支持。** 待有明确方案后再单独立项。

## 7. g37 渠道配置（8 条）

完整参数见 `assets/game_channels_g37.json`（自 `cloudRes.json` v6.3.4-stable 提取）。
全部渠道共用 `log_key = 67NZ2Sw4p_QHNoSi1XTm7fJSb0-fpQVf`。

| app_channel | 名称 | package_name | 关键参数 |
| :-- | :-- | :-- | :-- |
| `huawei` | 华为账号 | com.netease.onmyoji | cp_id, product_id, client_id, client_secret, app_id, api_key |
| `honor_sdk` | 荣耀账号 | com.netease.onmyoji.honor | app_id=104451104, cp_id, sdk_ver=2.0.14.301 |
| `bilibili_sdk` | 哔哩哔哩 | com.netease.onmyoji.bili | bili_game_id=166, app_key, sdk_ver=5.9.6 |
| `nearme_vivo` | vivo账号 | com.netease.onmyoji | com.netease.onmyoji.vivo |
| `xiaomi_app` | 小米账号 | com.netease.onmyoji | mi_2882303761517467169 |
| `4399com` | 4399账号 | com.netease.onmyoji.m4399 | app_key=114816, sdk_ver=3.12.2 |
| `myapp` | 应用宝（微信） | com.tencent.tmgp.yys.zqb | wx_appid=wx29b9e58996008b84, channel=1105545164 |
| `oppo` | OPPO | com.netease.onmyoji.nearme.gamecenter | 包名同左 |

### 关于 `myapp_qq`（修正计划中的一处误解）

计划把「应用宝 QQ」列为独立的第 9 条 g37 渠道，但 `cloudRes.json` 中**没有**
`myapp_qq` 的 g37 条目。`channelmgr.py:551-558` 说明：

> QQ 与微信持久化同一个 `login_channel`，靠 uuid 前缀区分；`myapp_qq` 只是一种导入选择。

即应用宝 QQ **复用 `myapp` 的 g37 配置**，差异只在获取 token 的 OAuth 方式
（QQ 授权 vs 微信授权），提交给 uni_sauth 时 `login_channel` 仍是 `myapp`。
所以是「8 份云端配置 + 9 个客户端适配器」，不是 9 份配置。

### 上游强制要求的适配器集合

`channelmgr.py:532` 启动时校验：
`xiaomi_app`、`huawei`、`nearme_vivo`、`myapp`、`oppo`、`bilibili_sdk`。
可据此确定 Flutter 侧的 P0 渠道优先级。

## 8. 验证进度

| 步骤 | 命令 | 状态 |
| :-- | :-- | :-- |
| 签名 / 报文离线自检 | `g37_probe.py selftest` | ✅ 全部通过（A–G、I–I3，共 11 项） |
| log_key 与端点联网验证 | `g37_probe.py --fix-dns probe` | ✅ **已通过**（见 §8.1） |
| 二维码格式实测 | `g37_probe.py qr --qr "<串>"` | ✅ **已确认**（见 §5.1） |
| `qrcode/scan` 链路 | `g37_probe.py --fix-dns scan --uuid <uuid>` | ✅ **已通过**（见 §5.2） |
| `confirm_login` 真机登录 | 需真实渠道凭据 | ⏳ Phase 1，会真正登录，须用户二次确认 |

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
