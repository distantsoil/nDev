#!/usr/bin/env python3
# Copyright 2026 distantsoil
# SPDX-License-Identifier: AGPL-3.0-only
"""Generate the nDev README banner and GitHub social preview with Pillow."""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont, ImageOps

ROOT = Path(__file__).resolve().parents[1]
BG = '#0E1417'
TEXT = '#E8EDF3'
MUTED = '#A0B8BE'
TEAL = '#2F6B75'
CYAN = '#85DEED'
REPO = 'github.com/distantsoil/ndev'


def font(name, size):
    try:
        return ImageFont.truetype(str(Path('C:/Windows/Fonts') / f'{name}.ttf'), size)
    except OSError:
        return ImageFont.truetype('DejaVuSans-Bold.ttf' if name == 'segoeuib' else 'DejaVuSans.ttf', size)


def fitted_font(name, size, text, width):
    face = font(name, size)
    length = face.getlength(text)
    if length > width:
        return face.font_variant(size=int(size * width / length))
    return face


def wordmark(draw, x, y, size, width):
    title = fitted_font('segoeuib', size, 'nDev', width)
    draw.text((x, y), 'n', font=title, fill=TEXT, anchor='lm')
    draw.text((x + title.getlength('n'), y), 'Dev', font=title, fill=CYAN, anchor='lm')


def backdrop(width, height):
    shade = Image.radial_gradient('L').crop((100, 58, 256, 198))
    image = ImageOps.colorize(shade, '#1E3A46', BG).resize((width, height))
    draw = ImageDraw.Draw(image, 'RGBA')
    slant = height * 5 // 7
    for x in range(0, width + slant, 16):
        draw.line((x, 0, x - slant, height), fill=(160, 184, 190, 9), width=2)
    draw.rectangle((0, 0, 9, height - 1), fill=CYAN)

    return image


def readme_banner(icon):
    image = backdrop(1600, 560)
    draw = ImageDraw.Draw(image, 'RGBA')
    mark = icon.resize((400, 400), Image.Resampling.LANCZOS)
    image.paste('#080D10', (81, 83, 481, 483), mark)
    draw.rounded_rectangle((72, 66, 475, 469), radius=77, fill='#416072')
    image.paste(mark, (74, 68), mark)

    left, right = 568, 1526
    wordmark(draw, left - 6, 153, 148, right - left)
    draw.rounded_rectangle((left, 250, left + 92, 256), radius=3, fill=CYAN)
    tagline = 'Developer tools for Gen5W with NEMESIS.'
    draw.text((left, 330), tagline, anchor='ls', fill=TEXT,
              font=fitted_font('segoeuib', 51, tagline, right - left))
    draw.text((left, 393), 'Boot toggles, USB logs, diagnostics, and device tools.',
              font=font('segoeui', 32), fill=MUTED, anchor='ls')
    draw.line((left, 440, right, 440), fill='#304650')
    draw.text((left, 489), REPO, font=font('consola', 24), fill=MUTED, anchor='ls')
    draw.text((right, 489), 'Boot · Logs · Diagnostics · Power', font=font('segoeui', 23),
              fill=CYAN, anchor='rs')
    return image


def motif(image):
    # Faint list/check motif echoing the app icon.
    layer = Image.new('RGBA', image.size)
    draw = ImageDraw.Draw(layer)
    bars = ((864, 176, 366, 54), (864, 293, 366, 54), (864, 410, 366, 54))
    for x, y, width, height in bars:
        draw.rounded_rectangle((x, y, x + width, y + height), radius=height // 2,
                               fill=(141, 154, 159, 26))
    for y in (158, 392):
        draw.rounded_rectangle((1150, y, 1218, y + 68), radius=18, outline=(97, 113, 119, 90), width=10)
    draw.rounded_rectangle((1142, 282, 1218, 358), radius=20, fill=(22, 53, 59, 90),
                           outline=(133, 222, 237, 190), width=10)
    draw.line(((1158, 318), (1176, 336), (1210, 292)), fill=(133, 222, 237, 190),
              width=11, joint='curve')
    image.paste(layer, (0, 0), layer)


def social_preview(icon):
    image = backdrop(1280, 640)
    motif(image)
    draw = ImageDraw.Draw(image)
    mark = icon.resize((112, 112), Image.Resampling.LANCZOS)
    image.paste('#080D10', (71, 130, 183, 242), mark)
    draw.rounded_rectangle((68, 124, 182, 238), radius=22, fill='#416072')
    image.paste(mark, (69, 125), mark)
    wordmark(draw, 205, 172, 98, 548)
    draw.rounded_rectangle((70, 284, 139, 289), radius=3, fill=CYAN)
    tagline = 'Developer tools for Gen5W with NEMESIS.'
    subtitle = 'Boot toggles, USB logs, diagnostics, and device tools.'
    draw.text((68, 361), tagline, anchor='ls', fill=TEXT,
              font=fitted_font('segoeuib', 38, tagline, 655))
    draw.text((68, 414), subtitle, anchor='ls', fill=MUTED,
              font=fitted_font('segoeui', 27, subtitle, 655))
    draw.line((68, 477, 706, 477), fill='#38505A')
    draw.text((68, 524), REPO, anchor='ls', fill=MUTED, font=font('consola', 21))
    return image


def main():
    with Image.open(ROOT / 'files/icon.png') as source:
        icon = source.convert('RGBA')
    social_preview(icon).save(ROOT / 'social-preview.png', optimize=True)
    output = ROOT / 'assets/social/ndev-readme-banner.png'
    output.parent.mkdir(parents=True, exist_ok=True)
    readme_banner(icon).save(output, optimize=True)


if __name__ == '__main__':
    main()
