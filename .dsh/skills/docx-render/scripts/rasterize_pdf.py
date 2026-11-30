#!/usr/bin/env python3
"""Rasterize a PDF to PNG without Pillow/numpy: pypdfium2 + a tiny stdlib PNG encoder.

usage: rasterize_pdf.py <libdir> <pdf> <outdir> <dpi> [width_cap]
"""
import os
import struct
import sys
import zlib

libdir, pdf_path, out_dir, dpi = sys.argv[1], sys.argv[2], sys.argv[3], float(sys.argv[4])
sys.path.insert(0, libdir)

import pypdfium2 as pdfium  # noqa: E402


def write_png(path, width, height, rgb):
    stride = width * 3
    raw = bytearray()
    for y in range(height):
        raw.append(0)  # filter: none
        raw += rgb[y * stride:(y + 1) * stride]

    def chunk(tag, data):
        body = tag + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n")
        f.write(chunk(b"IHDR", ihdr))
        f.write(chunk(b"IDAT", zlib.compress(bytes(raw), 6)))
        f.write(chunk(b"IEND", b""))


def to_rgb(buf, mode, width, height):
    """Map pdfium's channel order to packed RGB using slice assorts (C-speed)."""
    n = width * height
    if mode in ("RGB", "RGBA", "RGBX"):
        if len(buf) == n * 3:
            return buf
        out = bytearray(n * 3)
        step = len(mode)
        out[0::3], out[1::3], out[2::3] = buf[0::step], buf[1::step], buf[2::step]
        return out
    if mode in ("BGR", "BGRA", "BGRX"):
        if len(buf) == n * 3:
            out = bytearray(buf)
            out[0::3], out[1::3], out[2::3] = buf[2::3], buf[1::3], buf[0::3]
            return out
        out = bytearray(n * 3)
        out[0::3] = buf[2::4]
        out[1::3] = buf[1::4]
        out[2::3] = buf[0::4]
        return out
    if mode in ("L", "G"):
        out = bytearray(n * 3)
        out[0::3] = out[1::3] = out[2::3] = bytes(buf)
        return out
    raise SystemExit("unsupported pdfium bitmap mode: %r" % (mode,))


os.makedirs(out_dir, exist_ok=True)
doc = pdfium.PdfDocument(pdf_path)
scale = dpi / 72.0
paths = []
for i in range(len(doc)):
    page = doc[i]
    bitmap = page.render(scale=scale)
    w, h, mode = bitmap.width, bitmap.height, bitmap.mode
    rgb = to_rgb(bitmap.buffer, mode, w, h)
    name = "page-%03d.png" % (i + 1)
    dst = os.path.join(out_dir, name)
    write_png(dst, w, h, rgb)
    paths.append((name, w, h))
    page.close()

print("PAGES_RASTER=%d" % len(paths))
for name, w, h in paths:
    print("PNG=%s %dx%d" % (name, w, h))
