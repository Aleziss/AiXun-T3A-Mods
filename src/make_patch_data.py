#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Developer tool: regenerate patch_data.py.

Only needed after a change to t3a_patch.S or to the fonts. Requires
arm-none-eabi binutils, Pillow and the DejaVu fonts:

    python make_patch_data.py /usr/share/fonts/truetype/dejavu
"""
import base64
import os
import re
import subprocess
import sys
import tempfile

from PIL import Image, ImageDraw, ImageFont

BASE = 0x08010000          # load address of the main firmware
CODE_START = 0x08039B00    # new code, in unused flash
HERE = os.path.dirname(os.path.abspath(__file__))

# (table address, width, height, font file, size, baseline)
TEXT_FONTS = (
    (0x08020348, 8, 16, "DejaVuSansMono.ttf", 13, 13),
    (0x08020938, 10, 20, "DejaVuSansMono-Bold.ttf", 16, 17),
    (0x08021810, 12, 24, "DejaVuSansMono.ttf", 20, 19),
)
# (table address, cell size, index of the degree C glyph, font, size, baseline, x, ring radius, ring width)
DEGREE_GLYPHS = (
    (0x08026831, 16, 0, "DejaVuSansMono.ttf", 13, 13, 7, 2, 1),
    (0x08026B11, 20, 54, "DejaVuSansMono-Bold.ttf", 18, 17, 8, 2.5, 1),
    (0x08029E71, 30, 5, "DejaVuSans-Bold.ttf", 25, 24, 11, 4, 2),
)
TIME_LABEL = (0x08029E71, 30, 3)   # "Time" is drawn over glyphs 3 and 4


def pack(image, x0, width, height):
    stride = (width + 7) // 8
    out = bytearray()
    for y in range(height):
        row = 0
        for x in range(width):
            row = row << 1 | bool(image.getpixel((x0 + x, y)))
        out += (row << (stride * 8 - width)).to_bytes(stride, "big")
    return bytes(out)


def canvas(width, height):
    image = Image.new("1", (width, height))
    draw = ImageDraw.Draw(image)
    draw.fontmode = "1"            # no antialiasing: the station is 1 bit
    return image, draw


def text_font(path, w, h, size, baseline):
    font = ImageFont.truetype(path, size)
    advance = font.getlength("0")
    out = bytearray()
    for code in range(32, 127):
        image, draw = canvas(w, h)
        draw.text(((w - advance) / 2, baseline), chr(code), font=font, fill=1, anchor="ls")
        out += pack(image, 0, w, h)
    return bytes(out)


def degree(path, n, size, baseline, x, radius, width):
    font = ImageFont.truetype(path, size)
    out = bytearray()
    for letter in "CF":
        image, draw = canvas(n, n)
        left = draw.textbbox((0, baseline), letter, font=font, anchor="ls")[0]
        draw.text((x - left, baseline), letter, font=font, fill=1, anchor="ls")
        top = draw.textbbox((0, baseline), "C", font=font, anchor="ls")[1]
        y0 = max(0, top - (1 if n > 16 else 0))
        d = int(2 * radius - 1) if n == 16 else int(2 * radius)
        draw.ellipse((1, y0, 1 + d, y0 + d), outline=1, width=width)
        out += pack(image, 0, n, n)
    return bytes(out)


def assemble():
    source = os.path.join(HERE, "t3a_patch.S")
    with tempfile.TemporaryDirectory() as tmp:
        obj, elf, raw = (os.path.join(tmp, n) for n in ("p.o", "p.elf", "p.bin"))
        subprocess.run(["arm-none-eabi-as", "-o", obj, source], check=True)
        subprocess.run(["arm-none-eabi-ld", f"-Ttext={BASE:#x}", f"--defsym=_start={BASE:#x}", "-o", elf, obj], check=True)
        subprocess.run(["arm-none-eabi-objcopy", "-O", "binary", elf, raw], check=True)
        nm = subprocess.run(["arm-none-eabi-nm", elf], check=True, capture_output=True, text=True).stdout
        code = open(raw, "rb").read()
    mod_list = int(re.search(r"^(\w+) \w mod_list$", nm, re.M)[1], 16)
    hooks = []
    text = open(source).read()
    for m in re.finditer(r"\.org (0x080[0-9a-f]{5}) - 0x08010000[^\n]*\n((?:    (?!\.org)[a-z.][^\n]*\n)+)", text):
        size = sum(2 if line.split()[0] in ("nop", "movs", "b.n") else 4 for line in m[2].splitlines())
        address = int(m[1], 16)
        if address < CODE_START:
            hooks.append((address, code[address - BASE:address - BASE + size]))
    # A hook that is not recognised must stop the build, not disappear
    wanted = [int(a, 16) for a in re.findall(r"^    \.org (0x080[0-9a-f]{5})", text, re.M)]
    missing = set(a for a in wanted if a < CODE_START) - set(a for a, _ in hooks)
    if missing:
        sys.exit(f"Hooks not found: {', '.join(map(hex, sorted(missing)))}")
    return hooks, code[CODE_START - BASE:], mod_list


def main():
    fonts = sys.argv[1]
    hooks, code, mod_list = assemble()
    font_blocks = [(a, text_font(os.path.join(fonts, f), w, h, s, b)) for a, w, h, f, s, b in TEXT_FONTS]
    for a, n, i, f, s, b, x, r, t in DEGREE_GLYPHS:
        font_blocks.append((a + i * n * ((n + 7) // 8), degree(os.path.join(fonts, f), n, s, b, x, r, t)))
    a, n, i = TIME_LABEL
    image, draw = canvas(2 * n, n)
    font = ImageFont.truetype(os.path.join(fonts, "DejaVuSans.ttf"), 25)
    draw.text((2 * n - font.getlength("Time") - 1, 26), "Time", font=font, fill=1, anchor="ls")
    font_blocks.append((a + i * 120, pack(image, 0, n, n) + pack(image, n, n, n)))

    def dump(name, blocks):
        lines = [f"{name} = ("]
        for address, data in blocks:
            b64 = base64.b64encode(data).decode()
            lines.append(f"    ({address:#010x},")
            lines += [f'     "{b64[k:k + 88]}"' for k in range(0, len(b64), 88)]
            lines[-1] += "),"
        return "\n".join(lines + [")"])

    with open(os.path.join(HERE, "..", "patch_data.py"), "w", newline="\n") as out:
        out.write("# SPDX-License-Identifier: GPL-2.0-or-later\n"
                  "# Generated by src/make_patch_data.py - do not edit.\n"
                  "# Contains no AiXun code: only the mods, and glyphs drawn from the DejaVu fonts.\n\n"
                  f"MOD_LIST = {mod_list:#010x}\n\n"
                  + dump("CODE_BLOCKS", hooks + [(CODE_START, code)]) + "\n\n" + dump("FONT_BLOCKS", font_blocks) + "\n")
    print(f"{len(hooks)} hooks, {len(code)} bytes of code, {sum(len(d) for _, d in font_blocks)} bytes of glyphs")


if __name__ == "__main__":
    main()
