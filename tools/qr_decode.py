#!/usr/bin/env python3
"""解码二维码图片，输出原始字符串（开发期实测工具）。

依赖（非标准库）：zxing-cpp、pillow。用 uv 免安装运行：

    uv run --no-project --python 3.12 --with zxing-cpp --with pillow \
        python tools/qr_decode.py <图片路径>

实测要点（2026-12-09，阴阳师 PC「桌面模拟器」登录二维码）：
  * 内容为明文 URL：https://service.mkey.163.com/mpay/api/qrcode/scan?uuid=<10位数字>
  * EC 等级 M，中心头像 logo 遮挡不影响解码。
  * **RGBA 透明底必须先合成到白底**，否则透明像素被当作黑色，解码直接失败。
    这是实测中唯一踩到的坑；Flutter 侧处理相册 PNG 时同样适用。

安全：二维码里的 uuid 是一次性登录凭据。本工具默认对 uuid 脱敏后再打印，
加 --raw 才输出完整原串（仅在本地调试时使用，切勿贴进 issue / 日志 / 提交）。
"""
from __future__ import annotations

import argparse
import pathlib
import re
import sys

from PIL import Image
import zxingcpp

UUID_RE = re.compile(r"(uuid=)(\d+)")


def flatten_white(im: Image.Image) -> Image.Image:
    """把带 alpha 的图合成到白底——透明区域否则会被读成黑色。"""
    if im.mode in ("RGBA", "LA", "P"):
        rgba = im.convert("RGBA")
        bg = Image.new("RGBA", rgba.size, (255, 255, 255, 255))
        return Image.alpha_composite(bg, rgba).convert("RGB")
    return im.convert("RGB")


def redact(text: str) -> str:
    """只保留前 2 位数字：uuid 是一次性登录凭据，保留过多位数会大幅缩小爆破空间。"""
    return UUID_RE.sub(lambda m: m.group(1) + m.group(2)[:2] + "X" * max(0, len(m.group(2)) - 2), text)


def decode(path: pathlib.Path) -> tuple[str, object] | None:
    im0 = Image.open(path)
    base = flatten_white(im0)
    gray = base.convert("L")
    QR = zxingcpp.BarcodeFormat.QRCode
    BZ = zxingcpp.Binarizer

    variants: list[tuple[str, Image.Image]] = [("flat", base), ("gray", gray)]
    for s in (2, 3, 4, 6):
        variants.append((f"x{s}-lanczos", gray.resize((gray.width * s, gray.height * s), Image.LANCZOS)))
        variants.append((f"x{s}-nearest", gray.resize((gray.width * s, gray.height * s), Image.NEAREST)))
    for th in (110, 128, 150, 180):
        variants.append((f"bin{th}", gray.point(lambda p, t=th: 255 if p > t else 0)))

    for label, im in variants:
        for bzname in ("LocalAverage", "GlobalHistogram", "FixedThreshold", "BoolCast"):
            bz = getattr(BZ, bzname, None)
            if bz is None:
                continue
            try:
                results = zxingcpp.read_barcodes(
                    im, formats=QR, binarizer=bz,
                    try_rotate=True, try_invert=True, try_downscale=False,
                )
            except Exception:  # noqa: BLE001
                continue
            for r in results:
                if r.valid and r.text:
                    return r.text, (label, bzname, r)
    return None


def main() -> int:
    ap = argparse.ArgumentParser(description="解码二维码图片（默认对 uuid 脱敏）")
    ap.add_argument("image", help="二维码图片路径")
    ap.add_argument("--raw", action="store_true", help="输出完整原串（含真实 uuid，仅本地调试用）")
    ap.add_argument("--out", help="把结果写入文件（同样受 --raw 控制）")
    args = ap.parse_args()

    path = pathlib.Path(args.image)
    if not path.is_file():
        print(f"文件不存在: {path}", file=sys.stderr)
        return 2

    found = decode(path)
    if not found:
        print("解码失败：所有预处理变体均未命中。", file=sys.stderr)
        return 1

    text, (label, bzname, r) = found
    shown = text if args.raw else redact(text)
    print(f"variant  : {label}/{bzname}")
    print(f"format   : {r.format}  ec_level={getattr(r, 'ec_level', None)}")
    print(f"length   : {len(text)}")
    print(f"content  : {shown}")
    if not args.raw and shown != text:
        print("(uuid 已脱敏；加 --raw 输出完整原串)")
    if args.out:
        pathlib.Path(args.out).write_text(shown, encoding="utf-8")
        print(f"written  : {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
