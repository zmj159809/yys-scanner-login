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
| 二维码原始字符串格式 | **未知，最高优先级阻塞项**（见 §5） |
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

## 5. ⚠️ 最高优先级阻塞项：二维码格式未知

参考实现**从不解析二维码图像**。它跑在 PC 上作为 mitmproxy 代理，直接拦截
游戏客户端自己的 `create_login` 请求，从**响应体**里取 `uuid`、从**请求 query** 里取
`game_id`（`mitm_addon.py:647-679`）：

```python
qr_data = {"uuid": data["uuid"], "game_id": query.get("game_id")}
```

而本项目是**手机扫 PC 屏幕上的二维码**，拿到的只有二维码图像编码的那串字符。
这串字符是否明文含 `uuid` 与 `game_id`、是否为 URL、是否经过加密或 base64，
**在参考项目里找不到任何线索，必须实测**。

因此计划中的「Phase 0 实测 1」不是可选项，而是整个移动端方案成立与否的前提：

- 若二维码明文可解析出 `uuid` → 方案成立，直接进 Phase 1；
- 若二维码内容加密/不含 `uuid` → 需要另找入口（例如手机端自行调 `create_login`
  换取 uuid，再让 PC 端展示），架构要重排。

**需要人工提供：一张真实的阴阳师 PC 端登录二维码截图，或其解码后的原始字符串。**
拿到后执行：

```
python tools/g37_probe.py qr --qr "<原始字符串>"
```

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
| 签名 / 报文离线自检 | `g37_probe.py selftest` | ✅ 全部通过（A–G） |
| log_key 与端点联网验证 | `g37_probe.py --fix-dns probe` | ✅ **已通过**（见 §8.1） |
| 二维码格式实测 | `g37_probe.py qr --qr "<串>"` | ⛔ **待人工提供真实二维码**（§5，关键路径） |
| scan / confirm 链路 | `g37_probe.py scan --uuid <uuid>` | ⛔ 依赖上一步 |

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
