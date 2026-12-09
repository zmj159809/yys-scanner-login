#!/usr/bin/env python3
"""诊断网易 g37 相关域名的解析与连通性。

背景：本机存在 fake-IP 模式的本地代理（DNS 返回 198.18.0.0/15 段），
导致部分网易域名在 Python getaddrinfo 下解析失败。本脚本用于定位
是「DNS 解析失败」还是「TCP/TLS 不可达」，以便决定 Flutter 侧是否需要
为这些域名配置直连（bypass proxy）。
"""
import json
import socket
import ssl
import sys
import urllib.request

HOSTS = [
    ("uni_sauth", "mgbsdk.matrix.netease.com", 443),
    ("scan/confirm", "service.mkey.163.com", 443),
    ("whoami", "who.nie.netease.com", 443),
]

FAKE_RANGE = ("198.18.", "198.19.")


def check(label, host, port):
    out = {"label": label, "host": host}
    try:
        infos = socket.getaddrinfo(host, port, proto=socket.IPPROTO_TCP)
        ips = sorted({i[4][0] for i in infos})
        out["dns"] = ips
        out["fake_ip"] = any(ip.startswith(FAKE_RANGE) for ip in ips)
    except Exception as e:
        out["dns"] = f"FAIL {type(e).__name__}: {e}"
        out["tcp"] = "skipped"
        return out
    try:
        with socket.create_connection((host, port), timeout=8) as s:
            out["tcp"] = "OK"
    except Exception as e:
        out["tcp"] = f"FAIL {type(e).__name__}: {e}"
        return out
    try:
        ctx = ssl.create_default_context()
        with socket.create_connection((host, port), timeout=8) as raw:
            with ctx.wrap_socket(raw, server_hostname=host) as ss:
                out["tls"] = "OK"
                out["tls_version"] = ss.version()
                cert = ss.getpeercert()
                out["cert_cn"] = dict(x[0] for x in cert.get("subject", ())).get("commonName")
    except Exception as e:
        out["tls"] = f"FAIL {type(e).__name__}: {e}"
    return out


def main():
    results = [check(*h) for h in HOSTS]
    print(json.dumps(results, ensure_ascii=False, indent=2))
    print("\n--- 判读 ---")
    for r in results:
        dns = r.get("dns")
        state = "DNS-FAIL" if isinstance(dns, str) else ("FAKE-IP" if r.get("fake_ip") else "REAL-IP")
        print(f"{r['label']:<14} {r['host']:<32} {state:<9} tcp={r.get('tcp')} tls={r.get('tls')}")
    bad = [r for r in results if isinstance(r.get("dns"), str) or str(r.get("tcp", "")).startswith("FAIL")]
    if bad:
        print("\n!! 存在不可达域名。若为 fake-IP/DNS 问题，需让代理对这些域名直连，")
        print("   或在 Flutter 侧用 dio 的 proxy 配置显式绕过。")
        return 1
    print("\n>> 三个域名均可达，可直接进行 uni_sauth 探测。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
