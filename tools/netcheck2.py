#!/usr/bin/env python3
"""判定 matrix/mkey 域名是「仅 DNS 失败」还是「完全不可达」。

思路：nslookup 经代理 DNS 能拿到 fake-IP（198.18.0.x），但 Python getaddrinfo 失败。
若直接用该 fake-IP 建 TCP + 带 SNI 的 TLS 握手能成功，说明只是解析环节的问题，
可以用「显式 DNS 查询 + 按 IP 连接并指定 SNI」在代码层绕过。
"""
import socket
import ssl
import subprocess
import sys

TARGETS = [
    ("mgbsdk.matrix.netease.com", "198.18.0.199"),
    ("service.mkey.163.com", "198.18.0.200"),
]


def nslookup_ip(host, server="223.5.5.5"):
    try:
        out = subprocess.run(["nslookup", host, server], capture_output=True, text=True, timeout=15).stdout
    except Exception as e:
        return None, f"nslookup 失败: {e}"
    ips = []
    for line in out.splitlines():
        line = line.strip()
        if line.startswith("Address:") and ":" in line:
            candidate = line.split(":", 1)[1].strip()
            if candidate and candidate != server and "." in candidate:
                ips.append(candidate)
    return (ips[-1] if ips else None), out


def af_inet_only(host):
    try:
        return sorted({i[4][0] for i in socket.getaddrinfo(host, 443, family=socket.AF_INET)})
    except Exception as e:
        return f"FAIL {type(e).__name__}: {e}"


def tls_to_ip(host, ip):
    try:
        ctx = ssl.create_default_context()
        with socket.create_connection((ip, 443), timeout=8) as raw:
            with ctx.wrap_socket(raw, server_hostname=host) as ss:
                cert = ss.getpeercert()
                cn = dict(x[0] for x in cert.get("subject", ())).get("commonName")
                san = [v for k, v in cert.get("subjectAltName", ()) if k == "DNS"]
                return f"OK {ss.version()} cn={cn} san={san[:4]}"
    except Exception as e:
        return f"FAIL {type(e).__name__}: {e}"


print("=== 1) getaddrinfo 仅 IPv4 重试 ===")
for host, _ in TARGETS:
    print(f"  {host:<32} -> {af_inet_only(host)}")

print("\n=== 2) 经代理 DNS 取 fake-IP ===")
resolved = {}
for host, fallback in TARGETS:
    ip, raw = nslookup_ip(host)
    ip = ip or fallback
    resolved[host] = ip
    print(f"  {host:<32} -> {ip}")

print("\n=== 3) 用 fake-IP 直连 + SNI TLS 握手 ===")
ok = 0
for host, _ in TARGETS:
    r = tls_to_ip(host, resolved[host])
    print(f"  {host:<32} -> {r}")
    if r.startswith("OK"):
        ok += 1

print("\n--- 判读 ---")
if ok == len(TARGETS):
    print(">> 仅 DNS 解析环节有问题，TCP/TLS 可通。")
    print(">> 可在代码层绕过：显式 DNS 查询拿 IP，再按 IP 连接并指定 SNI/Host。")
    print(">> Flutter 侧对应做法：dio 自定义 resolver，或本机代理加 DIRECT 规则。")
    sys.exit(0)
elif ok:
    print(">> 部分可通，说明代理规则对不同域名处理不一致，需逐域名配置。")
    sys.exit(2)
else:
    print(">> 完全不可达：本機代理阻断了这两个域名。")
    print(">> 必须在代理里为 *.matrix.netease.com / *.mkey.163.com 加 DIRECT 规则，")
    print(">> 或临时关闭 TUN/系统代理后重试。注意 cloudRes.json 的 no_proxy_domains")
    print(">>   已把 .matrix.netease.com 列为不走代理域名，与此结论一致。")
    sys.exit(1)
