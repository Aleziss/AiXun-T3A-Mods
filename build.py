#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Apply the VA2CST mods to the official AiXun T3A 1.37 firmware.

    python build.py JC_M_T3A_1.37.bin
    python build.py JC_M_T3A_1.37.bin --logo my_logo.png
    python build.py JC_M_T3A_1.37.bin --logo-text "VA2CST"
"""
import argparse
import base64
import hashlib
import os
import sys

from patch_data import CODE_BLOCKS, FONT_BLOCKS, MOD_LIST

STOCK_SHA256 = "d142323cfc693c0639238f4951d940c87c369bb9046ffc9280c2e8dc8c531d2c"
HEADER = 0x100                 # size of the update file header
BASE = 0x08010000              # load address of the main firmware
LOGO_ADDRESS = 0x08032B70      # boot logo pixels, RGB565
LOGO_SIZE = (200, 63)
LOGO_BACKGROUND = 0x0085       # boot screen background, RGB565
MODS_VERSION = "1.2"           # shown in the Info screen, change it with every release
LINE = 22                      # characters per line in the Info screen


def crc16_modbus(data):
    crc = 0xFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0xA001 if crc & 1 else crc >> 1
    return crc


def write(image, address, data):
    offset = address - BASE + HEADER
    if not HEADER <= offset <= len(image) - len(data):
        raise ValueError(f"block at {address:#x} is outside the image")
    image[offset:offset + len(data)] = data


def make_logo(path, text):
    """Return a 200 x 63 picture on the boot screen background colour."""
    try:
        from PIL import Image, ImageDraw, ImageFont
    except ImportError:
        sys.exit("The logo options need Pillow: python -m pip install pillow")

    c = LOGO_BACKGROUND
    background = ((c >> 11) * 255 // 31, (c >> 5 & 63) * 255 // 63, (c & 31) * 255 // 31)
    if path:
        try:
            art = Image.open(path).convert("RGBA")
        except OSError as e:
            sys.exit(f"Cannot open the logo: {e}")
    else:
        try:
            font = ImageFont.load_default(size=160)
        except TypeError:
            sys.exit("--logo-text needs Pillow 10.1 or newer: python -m pip install --upgrade pillow")
        left, top, right, bottom = font.getbbox(text)
        if right <= left or bottom <= top:
            sys.exit("--logo-text is empty")
        art = Image.new("RGBA", (right - left, bottom - top))
        ImageDraw.Draw(art).text((-left, -top), text, font=font, fill="white")

    box = art.getchannel("A").getbbox()    # trim the transparent border
    if not box:
        sys.exit("The logo is completely transparent")
    art = art.crop(box)
    scale = min(LOGO_SIZE[0] / art.width, LOGO_SIZE[1] / art.height)
    size = (max(1, round(art.width * scale)), max(1, round(art.height * scale)))
    # "RGBa" = premultiplied alpha, avoids dark or light fringes
    art = art.convert("RGBa").resize(size, Image.LANCZOS).convert("RGBA")
    logo = Image.new("RGBA", LOGO_SIZE, background + (255,))
    logo.alpha_composite(art, ((LOGO_SIZE[0] - size[0]) // 2, (LOGO_SIZE[1] - size[1]) // 2))
    return logo.convert("RGB"), background


def logo_pixels(logo, background):
    out = bytearray()
    raw = logo.tobytes()
    for i in range(0, len(raw), 3):
        r, g, b = raw[i:i + 3]
        if (r, g, b) == background:
            value = LOGO_BACKGROUND
        else:
            value = round(r * 31 / 255) << 11 | round(g * 63 / 255) << 5 | round(b * 31 / 255)
        out += value.to_bytes(2, "little")
    return bytes(out)


def info_text(mods):
    """The "Hardware:" label plus up to two lines listing the mods and their version."""
    lines, current = [], f"Mods v{MODS_VERSION}:"
    for mod in mods:
        if len(current) + 1 + len(mod) > LINE:
            lines.append(current)
            current = "     "
        current += " " + mod
    lines = (lines + [current, ""])[:2]
    text = "Hardware:".ljust(LINE) + lines[0].ljust(LINE) + lines[1]
    return text.rstrip().encode("ascii").ljust(3 * LINE + 1, b"\0")[:68]


def main():
    ap = argparse.ArgumentParser(description="Apply the VA2CST mods to the official AiXun T3A 1.37 firmware.")
    ap.add_argument("firmware", help="official JC_M_T3A_1.37.bin")
    ap.add_argument("-o", "--output", default="JC_M_T3A_1.37_mods.bin", help="file to create (default: %(default)s)")
    group = ap.add_mutually_exclusive_group()
    group.add_argument("--logo", metavar="IMAGE", help="picture for the boot screen (PNG with transparency works best)")
    group.add_argument("--logo-text", metavar="TEXT", help="text for the boot screen, for example a callsign")
    ap.add_argument("--stock-font", action="store_true", help="keep the original AiXun font")
    args = ap.parse_args()

    try:
        with open(args.firmware, "rb") as f:
            stock = f.read()
    except OSError as e:
        sys.exit(f"Cannot open the firmware: {e}")
    if hashlib.sha256(stock).hexdigest() != STOCK_SHA256:
        sys.exit("This is not the official T3A 1.37 firmware. Nothing was created.\n"
                 "The mods do not work with any other version, nor with the T3AS or T3B.")
    if os.path.exists(args.output) and os.path.samefile(args.firmware, args.output):
        sys.exit("The output file must not replace the official firmware.")

    image = bytearray(stock)
    mods = ["Beep", "Wake", "Temp"]
    blocks = [(a, base64.b64decode(d)) for a, d in CODE_BLOCKS]
    if not args.stock_font:
        blocks += [(a, base64.b64decode(d)) for a, d in FONT_BLOCKS]
        mods.append("Font")
    for address, data in blocks:
        write(image, address, data)

    if args.logo or args.logo_text is not None:
        logo, background = make_logo(args.logo, args.logo_text)
        write(image, LOGO_ADDRESS, logo_pixels(logo, background))
        mods.append("Logo")
        preview = os.path.splitext(args.output)[0] + "_logo_preview.png"
        logo.resize((LOGO_SIZE[0] * 4, LOGO_SIZE[1] * 4), 0).save(preview)
        print(f"Logo preview: {preview}")

    write(image, MOD_LIST, info_text(mods))
    image[0x64:0x66] = crc16_modbus(image[HEADER:]).to_bytes(2, "big")

    with open(args.output, "wb") as f:
        f.write(image)
    print(f"Created:      {args.output}")
    print(f"Mods v{MODS_VERSION}:    {', '.join(mods)}")
    print("Flash the official 1.37 first, see README.md.")


if __name__ == "__main__":
    main()
