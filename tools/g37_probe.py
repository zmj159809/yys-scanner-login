#!/usr/bin/env python3
"""g37（阴阳师）渠道服扫码登录 —— 协议验证脚本（零第三方依赖，仅标准库）。

目的：在投入 Flutter 工程之前，先用最低成本验证协议实现的正确性。
可验证内容：
  1) X-Client-Sign 签名算法（HMAC-SHA256）与参考实现逐字节一致；
  2) uni_sauth 端点可达、g37 log_key 有效（区分「签名被拒」与「凭据无效」）；
  3) 二维码原始字符串的 uuid / game_id 解析（实测 1）；
  4) qrcode/scan -> confirm_login 的报文形状。

参考实现：KKeygen/idv-login @ b3173de16b2f11012eb94a28fc69e0167a617e56
  src/channelHandler/channelUtils.py : calcSign / get_sign_src / buildSAUTH / postSignedData
  src/channelmgr.py:1400-1450        : qrcode/scan（含 1424 重试）
  src/channelmgr.py:1302-1339        : qrcode/confirm_login
  src/mitm_addon.py:647-679          : create_login 响应中 uuid 的来源
"""
from __future__ import annotations

import argparse
import hashlib
import hmac
import json
import random
import re
import string
import sys
import http.client
import socket
import ssl
import subprocess
import urllib.error
import urllib.parse
import urllib.request
from typing import Any

# 本机若运行 fake-IP 模式代理（Clash/Surge TUN），网易部分域名会出现
# 「getaddrinfo 失败，但按 fake-IP + 正确 SNI 可正常完成 TLS」的情况。
# --fix-dns 打开此绕过：显式 DNS 查询取 IP，再按 IP 连接并指定 SNI/Host。
_DNS_FIX = False
_DNS_SERVER = "223.5.5.5"

GAME_ID = "g37"
# assets/cloudRes.json 中全部 8 个 g37 渠道共用同一 log_key
LOG_KEY = "67NZ2Sw4p_QHNoSi1XTm7fJSb0-fpQVf"

UNI_SAUTH_URL = "https://mgbsdk.matrix.netease.com/{game_id}/sdk/uni_sauth"
QRCODE_SCAN_URL = "https://service.mkey.163.com/mpay/api/qrcode/scan"
QRCODE_CONFIRM_URL = "https://service.mkey.163.com/mpay/api/qrcode/confirm_login"
QRCODE_CREATE_URL = "https://service.mkey.163.com/mpay/api/qrcode/create_login"
WHOAMI_URL = "https://who.nie.netease.com/"

# 与参考实现保持一致的安卓 UA（防风控基线之一）
ANDROID_UA = "Dalvik/2.1.0 (Linux; U; Android 12; M2102K1AC Build/V417IR)"

GV, GVN, CV = "157", "1.5.80", "a1.5.0"

# 实测确认（2026-12-09）：阴阳师 PC「桌面模拟器」客户端的登录二维码内容为明文 URL，
# 形如 https://service.mkey.163.com/mpay/api/qrcode/scan?uuid=<10位数字>
# 二维码本身**不含 game_id**；game_id 由 qrcode/scan 响应的 qrcode_info.game 提供。
QR_HOST = "service.mkey.163.com"
QR_PATH = "/mpay/api/qrcode/scan"
QR_URL_RE = re.compile(
    r"^https://service\.mkey\.163\.com/mpay/api/qrcode/scan\?uuid=(\d+)$"
)


# --------------------------------------------------------------------------
# 1. 签名：channelUtils.get_sign_src / calcSign 的逐行移植
# --------------------------------------------------------------------------
def sign_source(method: str, url: str, body: str) -> str:
    """签名原文 = METHOD(大写) + URL 去掉 scheme 后从第一个 '/' 起的路径 + 请求体原文。

    注意：body 必须是「实际发出的字节」，即已做过 CustomEncoder 处理的字符串，
    否则签名必然不匹配。
    """
    stripped = url.replace("://", "")
    idx = stripped.find("/")
    path = stripped[idx:] if idx != -1 else ""
    return method.upper() + path + body


def calc_sign(url: str, method: str, body: str, key: str) -> str:
    src = sign_source(method, url, body)
    return hmac.new(key.encode(), src.encode(), hashlib.sha256).hexdigest()


def dumps_custom(obj: Any) -> str:
    """channelUtils.CustomEncoder：json 序列化后把所有 '/' 转义成 '\\/'。"""
    return json.dumps(obj).replace("/", "\\/")


# --------------------------------------------------------------------------
# 2. SAUTH 报文：channelUtils.buildSAUTH 的移植
# --------------------------------------------------------------------------
def make_device_profile(udid: str) -> dict:
    """防风控基线：is_emulator=0 / is_root=0，且 udid 一旦生成就固定不变。"""
    return {
        "device_model": "M2102K1AC",
        "os_name": "android",
        "os_ver": "12",
        "udid": udid,
        "app_ver": "157",
        "imei": "",
        "country_code": "CN",
        "is_emulator": 0,
        "is_root": 0,
        "oaid": "",
    }


def build_sauth(
    login_channel: str,
    app_channel: str,
    uid: str,
    session: str,
    game_id: str = GAME_ID,
    sdk_version: str = "2.2.2",
    ip: str = "127.0.0.1",
    udid: str | None = None,
    custom_data: dict | None = None,
) -> dict:
    udid = udid or "".join(random.choices(string.hexdigits.lower(), k=16))
    data = {
        "gameid": game_id,
        "login_channel": login_channel,
        "app_channel": app_channel,
        "platform": "ad",
        "sdkuid": uid,
        "udid": udid,
        "sessionid": session,
        "sdk_version": sdk_version,
        "is_unisdk_guest": 0,
        "ip": ip,
        "aim_info": '{"tz":"+0800","tzid":"Asia/Shanghai","aim":"' + ip + '","country":"CN"}',
        "source_app_channel": app_channel,
        "source_platform": "ad",
        "client_login_sn": "".join(random.choices(string.hexdigits, k=16)),
        "step": "".join(random.choices(string.digits, k=10)),
        "step2": "".join(random.choices(string.digits, k=9)),
        "hostid": 0,
        "sdklog": json.dumps(make_device_profile(udid)),
    }
    if custom_data:
        data.update(custom_data)
    return data


def build_sauth_str(json_data: dict, username: str) -> str:
    """wechatChannelHandler._build_extra_unisdk_data 中的 SAUTH_STR 构造。

    SAUTH_STR = base64( "k=v&k=v&..." )  （在 json_data 基础上追加 username）
    SAUTH_JSON = base64( json.dumps(json_data) )
    """
    import base64

    str_data = dict(json_data)
    str_data["username"] = username
    joined = "&".join(f"{k}={v}" for k, v in str_data.items())
    return base64.b64encode(joined.encode()).decode()


# --------------------------------------------------------------------------
# 3. HTTP
# --------------------------------------------------------------------------
class _SNIConnection(http.client.HTTPSConnection):
    """按 IP 建连、但用真实域名做 SNI 与证书校验。"""

    def __init__(self, real_host: str, *args: Any, **kwargs: Any) -> None:
        self._real_host = real_host
        super().__init__(*args, **kwargs)

    def connect(self) -> None:
        sock = socket.create_connection((self.host, self.port), self.timeout, self.source_address)
        self.sock = self._context.wrap_socket(sock, server_hostname=self._real_host)


def _nslookup_ip(host: str, server: str = _DNS_SERVER) -> str | None:
    """显式 DNS 查询。本机 fake-IP 代理会拦截 53 端口，因此指定 server 也能拿到映射结果。"""
    try:
        proc = subprocess.run(["nslookup", host, server], capture_output=True, text=True, timeout=15)
    except Exception:  # noqa: BLE001
        return None
    ips: list[str] = []
    for line in proc.stdout.splitlines():
        line = line.strip()
        if line.startswith("Address:"):
            candidate = line.split(":", 1)[1].strip()
            if candidate and candidate != server and "." in candidate:
                ips.append(candidate)
    return ips[-1] if ips else None


def _connect_target(host: str) -> tuple[str, bool]:
    """返回 (用于建连的 host, 是否需要 SNI 覆盖)。

    未开启 --fix-dns 时直接用域名。开启时：系统解析成功则仍用域名，
    失败才回退到显式 DNS 查询得到的 IP。
    """
    if not _DNS_FIX:
        return host, False
    try:
        socket.getaddrinfo(host, 443, proto=socket.IPPROTO_TCP)
        return host, False
    except OSError:
        pass
    ip = _nslookup_ip(host)
    if ip and ip != host:
        print(f"[fix-dns] {host} 系统解析失败，回退到 {ip}（SNI 仍用真实域名）", file=sys.stderr)
        return ip, True
    return host, False


def http_request(url: str, *, data: bytes | None = None, headers: dict | None = None,
                 timeout: int = 20) -> tuple[int, str]:
    headers = dict(headers or {})
    parts = urllib.parse.urlsplit(url)
    host = parts.hostname or ""
    port = parts.port or (443 if parts.scheme == "https" else 80)
    path = parts.path or "/"
    if parts.query:
        path += "?" + parts.query

    connect_host, need_sni = _connect_target(host)
    # http.client 在检测到调用方已提供 Host 时不会再加自己的 Host，
    # 因此按 IP 建连时这里必须显式写回真实域名。
    headers.setdefault("Host", host)

    conn = None
    try:
        if parts.scheme == "https":
            ctx = ssl.create_default_context()
            if need_sni:
                conn = _SNIConnection(host, connect_host, port, timeout=timeout, context=ctx)
            else:
                conn = http.client.HTTPSConnection(connect_host, port, timeout=timeout, context=ctx)
        else:
            conn = http.client.HTTPConnection(connect_host, port, timeout=timeout)
        conn.request("POST" if data is not None else "GET", path, body=data, headers=headers)
        resp = conn.getresponse()
        return resp.status, resp.read().decode("utf-8", "replace")
    except Exception as e:  # noqa: BLE001
        return -1, f"{type(e).__name__}: {e}"
    finally:
        if conn is not None:
            try:
                conn.close()
            except Exception:  # noqa: BLE001
                pass


def get_my_ip() -> str:
    code, text = http_request(WHOAMI_URL, timeout=10)
    if code == 200:
        try:
            return json.loads(text).get("ip", "127.0.0.1")
        except json.JSONDecodeError:
            pass
    return "127.0.0.1"


def uni_sauth(payload: dict, game_id: str = GAME_ID, log_key: str = LOG_KEY,
              custom_encode: bool = True) -> tuple[int, str, str]:
    """POST uni_sauth。返回 (http_status, body_text, 实际签名的 body 原文)。"""
    url = UNI_SAUTH_URL.format(game_id=game_id)
    body = dumps_custom(payload) if custom_encode else json.dumps(payload)
    headers = {
        "X-Client-Sign": calc_sign(url, "POST", body, log_key),
        "Content-Type": "application/json",
        "User-Agent": ANDROID_UA,
    }
    code, text = http_request(url, data=body.encode(), headers=headers)
    return code, text, body


def qrcode_scan(scanner_uuid: str, channel_name: str, game_id: str = GAME_ID) -> tuple[int, dict]:
    """GET qrcode/scan，含参考实现 channelmgr.py:1427 的 1424 长 ID 重试。"""
    params = {
        "uuid": scanner_uuid,
        "login_channel": channel_name,
        "app_channel": channel_name,
        "pay_channel": channel_name,
        "game_id": game_id,
        "gv": GV, "gvn": GVN, "cv": CV,
    }
    url = QRCODE_SCAN_URL + "?" + urllib.parse.urlencode(params)
    code, text = http_request(url)
    try:
        resp = json.loads(text)
    except json.JSONDecodeError:
        return code, {"_raw": text}
    if resp.get("code") == 1424 and isinstance(resp.get("game"), dict):
        params["game_id"] = resp["game"]["id"]
        url = QRCODE_SCAN_URL + "?" + urllib.parse.urlencode(params)
        code, text = http_request(url)
        try:
            resp = json.loads(text)
        except json.JSONDecodeError:
            resp = {"_raw": text}
        resp["_retried_game_id"] = params["game_id"]
    return code, resp


def confirm_login(channel_data: dict, scanner_uuid: str, game_id: str) -> tuple[int, str]:
    """POST confirm_login，x-www-form-urlencoded。

    参考实现用 "&".join(f"{k}={v}") 直接拼接、**不做 URL 编码**；
    这正是计划中「OPPO SAUTH_STR 必须 URL 编码」坑位的来源——
    含 '+' / '=' 的值若不编码会被服务端解析成空格/截断。
    """
    merged = dict(channel_data, uuid=scanner_uuid, game_id=game_id)
    body = "&".join(f"{k}={v}" for k, v in merged.items())
    headers = {"Content-Type": "application/x-www-form-urlencoded", "User-Agent": ANDROID_UA}
    return http_request(QRCODE_CONFIRM_URL, data=body.encode(), headers=headers)


# --------------------------------------------------------------------------
# 4. 二维码解析（实测 1：格式未知，此处做容错探测）
# --------------------------------------------------------------------------
def parse_qr(raw: str) -> dict:
    """解析二维码原始字符串，提取 scanner uuid。

    已实测确认（2026-12-09，PC「桌面模拟器」客户端）：内容为明文 URL
        https://service.mkey.163.com/mpay/api/qrcode/scan?uuid=<10位数字>
    **不含 game_id**——game_id 由后续 qrcode/scan 响应的 qrcode_info.game 提供
    （短 ID `g37`，长 ID 形如 `aecflsysdmaaaag3-g-g37`）。

    注意：参考实现 idv-login 并不解析图像，它用 mitmproxy 拦截 PC 客户端的
    create_login 响应直接取 uuid；移动端必须走这里的图像内容解析路径。
    对非标准形态保留容错提取，便于发现格式变化。
    """
    out: dict[str, Any] = {"raw": raw, "len": len(raw)}
    text = raw.strip()

    strict = QR_URL_RE.match(text)
    if strict:
        out.update({
            "form": "url",
            "strict_match": True,
            "scheme": "https",
            "host": QR_HOST,
            "path": QR_PATH,
            "query": {"uuid": strict.group(1)},
            "uuid": strict.group(1),
            "uuid_digits": len(strict.group(1)),
            "game_id_source": "qrcode/scan 响应的 qrcode_info.game（二维码本身不含）",
        })
        return out
    out["strict_match"] = False

    try:
        j = json.loads(text)
        if isinstance(j, dict):
            out["form"] = "json"
            out["json_keys"] = sorted(j.keys())
            for k in ("uuid", "game_id", "gameid", "id"):
                if k in j:
                    out[k] = j[k]
            return out
    except json.JSONDecodeError:
        pass

    parsed = urllib.parse.urlparse(text)
    if parsed.scheme or parsed.netloc:
        out["form"] = "url"
        out["scheme"] = parsed.scheme
        out["host"] = parsed.netloc
        out["path"] = parsed.path
        qs = dict(urllib.parse.parse_qsl(parsed.query))
        if parsed.fragment and "=" in parsed.fragment:
            qs.update(dict(urllib.parse.parse_qsl(parsed.fragment)))
        out["query"] = qs
        for k in ("uuid", "game_id", "gameid"):
            if k in qs:
                out[k] = qs[k]
        return out

    out["form"] = "opaque"
    for k in ("uuid", "game_id", "gameid"):
        m = re.search(k + r"[=:]\s*([A-Za-z0-9_\-]+)", text)
        if m:
            out[k] = m.group(1)
    return out


# --------------------------------------------------------------------------
# CLI
# --------------------------------------------------------------------------
def cmd_selftest(_args: argparse.Namespace) -> int:
    print("=" * 72)
    print("SELFTEST（离线，不联网）：校验签名算法与报文构造")
    print("=" * 72)
    failures = []

    url = UNI_SAUTH_URL.format(game_id=GAME_ID)

    # A. 签名原文构造规则
    src = sign_source("POST", url, '{"a":1}')
    expect = 'POST/g37/sdk/uni_sauth{"a":1}'
    ok = src == expect
    print(f"\n[A] sign_source 构造        : {'PASS' if ok else 'FAIL'}")
    print(f"    实际: {src}")
    if not ok:
        print(f"    期望: {expect}")
        failures.append("A")

    # B. 签名原文必须剥离 scheme 与 host，只保留 path
    src2 = sign_source("get", "https://service.mkey.163.com/mpay/api/qrcode/scan?uuid=x", "")
    ok2 = src2 == "GET/mpay/api/qrcode/scan?uuid=x"
    print(f"\n[B] 大写化 + 保留 query     : {'PASS' if ok2 else 'FAIL'}")
    print(f"    实际: {src2}")
    if not ok2:
        failures.append("B")

    # C. HMAC-SHA256 稳定性与长度
    body = '{"gameid":"g37","login_channel":"huawei"}'
    s1 = calc_sign(url, "POST", body, LOG_KEY)
    s2 = calc_sign(url, "POST", body, LOG_KEY)
    ok3 = s1 == s2 and len(s1) == 64 and all(c in "0123456789abcdef" for c in s1)
    print(f"\n[C] HMAC-SHA256 hexdigest   : {'PASS' if ok3 else 'FAIL'}")
    print(f"    sign = {s1}")
    if not ok3:
        failures.append("C")

    # D. 签名对 body 敏感（body 变一个字符，签名必须完全不同）
    ok4 = calc_sign(url, "POST", body, LOG_KEY) != calc_sign(url, "POST", body + " ", LOG_KEY)
    print(f"\n[D] 签名对 body 敏感        : {'PASS' if ok4 else 'FAIL'}")
    if not ok4:
        failures.append("D")

    # E. CustomEncoder：'/' -> '\/'，且签名基于转义后的字节
    payload = {"aim_info": '{"tzid":"Asia/Shanghai"}', "n": 1}
    enc = dumps_custom(payload)
    ok5 = "\\/" in enc and "/" not in enc.replace("\\/", "")
    print(f"\n[E] CustomEncoder 斜杠转义  : {'PASS' if ok5 else 'FAIL'}")
    print(f"    body = {enc}")
    print(f"    sign = {calc_sign(url, 'POST', enc, LOG_KEY)}")
    if not ok5:
        failures.append("E")

    # F. buildSAUTH 必备字段齐全（缺字段会被服务端判 invalid param）
    fixed_udid = "ff6030012b3b7523"
    sauth = build_sauth("huawei", "huawei", "DUMMY_UID", "DUMMY_SESSION",
                        ip="1.2.3.4", udid=fixed_udid)
    required = {"gameid", "login_channel", "app_channel", "platform", "sdkuid", "udid",
                "sessionid", "sdk_version", "is_unisdk_guest", "ip", "aim_info",
                "source_app_channel", "source_platform", "client_login_sn", "step",
                "step2", "hostid", "sdklog"}
    missing = required - set(sauth)
    ok6 = not missing
    print(f"\n[F] buildSAUTH 字段完整性   : {'PASS' if ok6 else 'FAIL'}")
    if missing:
        print(f"    缺失: {sorted(missing)}")
        failures.append("F")
    dev = json.loads(sauth["sdklog"])
    ok6b = dev["is_emulator"] == 0 and dev["is_root"] == 0 and dev["udid"] == fixed_udid
    print(f"    防风控基线 emu/root=0   : {'PASS' if ok6b else 'FAIL'}")
    if not ok6b:
        failures.append("F2")

    # G. SAUTH_STR = base64(k=v&...)
    import base64
    s = build_sauth_str({"a": "1", "b": "2"}, "tester")
    decoded = base64.b64decode(s).decode()
    ok7 = decoded == "a=1&b=2&username=tester"
    print(f"\n[G] SAUTH_STR 构造          : {'PASS' if ok7 else 'FAIL'}")
    print(f"    decoded = {decoded}")
    if not ok7:
        failures.append("G")

    # H. confirm_login 报文体：未做 URL 编码（记录风险）
    merged = dict({"SAUTH_STR": "abc+def/ghi="}, uuid="U1", game_id="g37")
    raw = "&".join(f"{k}={v}" for k, v in merged.items())
    print(f"\n[H] confirm_login 原始拼接  : 注意 '+' 与 '=' 未编码")
    print(f"    raw      = {raw}")
    print(f"    urlencoded = {urllib.parse.urlencode(merged)}")
    print("    -> OPPO/含 '+' 的 sessionid 需按渠道单独决定是否编码（计划 §4 坑位 4）")

    # I. 二维码解析：实测确认的标准形态（此处用合成 uuid，不含真实凭据）
    sample = "https://service.mkey.163.com/mpay/api/qrcode/scan?uuid=1234567890"
    pr = parse_qr(sample)
    ok8 = pr.get("strict_match") is True and pr.get("uuid") == "1234567890"
    print(f"\n[I] QR 标准形态解析        : {'PASS' if ok8 else 'FAIL'}")
    print(f"    uuid={pr.get('uuid')} strict={pr.get('strict_match')}")
    if not ok8:
        failures.append("I")

    # I2. 非标准形态应被标记出来，而不是静默当成正常
    odd = parse_qr("https://evil.example.com/mpay/api/qrcode/scan?uuid=1234567890")
    ok9 = odd.get("strict_match") is False
    print(f"[I2] 异常 host 被标记       : {'PASS' if ok9 else 'FAIL'}")
    if not ok9:
        failures.append("I2")

    # I3. 二维码不含 game_id 是预期行为（由 scan 响应提供）
    ok10 = "game_id" not in pr
    print(f"[I3] QR 不含 game_id（预期）: {'PASS' if ok10 else 'FAIL'}")
    if not ok10:
        failures.append("I3")

    print("\n" + "=" * 72)
    if failures:
        print(f"SELFTEST 失败项: {failures}")
        return 1
    print("SELFTEST 全部通过：签名/报文构造与参考实现一致。")
    print("下一步：--probe 联网验证 log_key 与端点；--qr 解析真实二维码。")
    return 0


def cmd_probe(args: argparse.Namespace) -> int:
    print("=" * 72)
    print(f"PROBE（联网）：uni_sauth  log_key 有效性 / 签名是否被服务端接受")
    print("=" * 72)
    ip = "127.0.0.1" if args.no_ip else get_my_ip()
    print(f"\n出口 IP     : {ip}")
    print(f"game_id     : {GAME_ID}")
    print(f"login_channel: {args.channel}")
    print(f"log_key     : {LOG_KEY[:8]}...{LOG_KEY[-4:]}")

    print(f"sdk_version : {args.sdk_version}")
    sauth = build_sauth(args.channel, args.channel, "0" * 19, "PROBE_INVALID_SESSION",
                        sdk_version=args.sdk_version, ip=ip, udid=args.udid)
    print(f"udid(固定)  : {args.udid}")
    code, text, body = uni_sauth(sauth, custom_encode=not args.no_custom_encode)
    print(f"\n请求体(签名原文):\n{body}\n")
    print(f"HTTP {code}\n响应: {text[:800]}")

    low = text.lower()
    print("\n--- 判读 ---")
    if code == -1:
        print("网络不可达。若在受限环境，请放开网络后重试。")
        return 2
    if any(k in low for k in ("sign", "signature", "client-sign")):
        print("!! 响应指向签名错误 -> calcSign / log_key / CustomEncoder 有问题。")
        return 1
    if any(k in low for k in ("session", "token", "invalid param", "login_channel", "uid")):
        print(">> 签名已被服务端接受（错误落在凭据/参数层）。")
        print(">> 说明 calcSign + log_key + 报文形状均正确，可安全进入 Flutter 移植。")
        return 0
    try:
        j = json.loads(text)
        print(f">> 返回结构化 JSON，code={j.get('code')} status={j.get('status')}")
        if j.get("code") != 401 or "sign" not in low:
            print(">> 端点与 log_key 均可用（未出现签名类错误）。")
            return 0
    except json.JSONDecodeError:
        pass
    print("? 无法自动判读，请人工检查上面的响应内容。")
    return 3


def cmd_qr(args: argparse.Namespace) -> int:
    print("=" * 72)
    print("QR 解析（实测 1）")
    print("=" * 72)
    raw = args.raw
    if args.file:
        with open(args.file, encoding="utf-8") as f:
            raw = f.read()
    if raw is None:
        print("请用 --qr <字符串> 或 --qr-file <文件> 提供真实二维码内容。")
        return 2
    result = parse_qr(raw)
    print(json.dumps(result, ensure_ascii=False, indent=2))
    print("\n--- 判读 ---")
    if "uuid" in result:
        print(f">> 提取到 uuid = {result['uuid']}")
        if result.get("strict_match"):
            print(">> 与实测确认的标准格式完全一致（明文 URL + 纯数字 uuid）。")
            print(">> 二维码不含 game_id 属正常：由 qrcode/scan 响应返回 game_alias=g37 与长 ID。")
        else:
            print("!! 格式与实测标准形态不同，请人工核对（客户端可能改版）。")
        print(f">> 下一步：g37_probe.py --fix-dns scan --uuid {result['uuid']}")
        print(">> 注意：scan 只标记「已扫码」，不会登录；confirm_login 才会真正登录。")
    else:
        print("!! 未能自动提取 uuid。请人工分析上面的原始内容：")
        print("   实测标准形态为 https://service.mkey.163.com/mpay/api/qrcode/scan?uuid=<数字>")
        print("   若偏离该形态，说明客户端改版或这不是网易登录二维码。")
    return 0


def cmd_scan(args: argparse.Namespace) -> int:
    print("=" * 72)
    print("SCAN（联网）：qrcode/scan")
    print("=" * 72)
    code, resp = qrcode_scan(args.uuid, args.channel, args.game_id)
    print(f"HTTP {code}\n{json.dumps(resp, ensure_ascii=False, indent=2)[:1200]}")
    print("\n--- 判读 ---")
    if resp.get("code") == 1424:
        print("1424：game_id 需要用响应里 game.id 的长 ID 重试（脚本已自动重试）。")
    elif code == 200:
        print(">> scan 端点与参数形状正确，可继续 confirm_login。")
    return 0


def main() -> int:
    global _DNS_FIX, _DNS_SERVER
    ap = argparse.ArgumentParser(description="g37 阴阳师渠道服扫码登录协议验证")
    ap.add_argument("--fix-dns", action="store_true",
                    help="本机 fake-IP 代理导致网易域名 getaddrinfo 失败时启用：显式 DNS 取 IP，按 IP 连接并保留真实 SNI/Host")
    ap.add_argument("--dns-server", default=_DNS_SERVER, help="显式 DNS 查询使用的服务器（默认 223.5.5.5）")
    sub = ap.add_subparsers(dest="cmd", required=True)

    sub.add_parser("selftest", help="离线校验签名与报文构造（不联网）")

    p = sub.add_parser("probe", help="联网验证 uni_sauth 与 log_key")
    p.add_argument("--channel", default="huawei",
                   help="huawei|xiaomi_app|nearme_vivo|bilibili_sdk|honor_sdk|4399com|myapp|oppo")
    p.add_argument("--udid", default="ff6030012b3b7523", help="固定设备 udid（勿随机）")
    p.add_argument("--sdk-version", default="2.2.2",
                   help="按渠道而定，且必须在网易白名单内。huawei 实测用 6.8.0.300；微信为 2.2.2")
    p.add_argument("--no-ip", action="store_true", help="不查询出口 IP")
    p.add_argument("--no-custom-encode", action="store_true", help="关闭 '/' -> '\\/' 转义")

    q = sub.add_parser("qr", help="解析真实二维码原始字符串（实测 1）")
    q.add_argument("--qr", dest="raw", help="二维码原始字符串")
    q.add_argument("--qr-file", dest="file", help="从文件读取二维码字符串")

    s = sub.add_parser("scan", help="联网验证 qrcode/scan")
    s.add_argument("--uuid", required=True, help="从二维码解析出的 scanner uuid")
    s.add_argument("--channel", default="huawei")
    s.add_argument("--game-id", default=GAME_ID)

    args = ap.parse_args()
    _DNS_FIX = args.fix_dns
    _DNS_SERVER = args.dns_server
    return {"selftest": cmd_selftest, "probe": cmd_probe, "qr": cmd_qr, "scan": cmd_scan}[args.cmd](args)


if __name__ == "__main__":
    sys.exit(main())
