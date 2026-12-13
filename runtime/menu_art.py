"""Build the trailer lettering and two halftone backdrops at the game's pixel scale."""

import math

from PIL import Image, ImageColor, ImageDraw, ImageFilter

INK = "#080d25"
# Each contour is on the trailer's 18-unit grid. After the outline come the counters.
FACE = {
    " ": (5, ""),
    "A": (16, "0,18 0,5 5,0 16,0 16,18 11,18 11,12 5,12 5,18|5,8 5,6 7,4 11,4 11,8"),
    "B": (16, "0,0 13,0 16,3 16,7 14,9 16,11 16,15 13,18 0,18|5,4 10,4 11,5 11,6 10,7 5,7|5,11 10,11 11,12 11,13 10,14 5,14"),
    "C": (15, "0,4 4,0 15,0 15,5 6,5 5,6 5,12 6,13 15,13 15,18 4,18 0,14"),
    "D": (16, "0,0 12,0 16,4 16,14 12,18 0,18|5,4 9,4 11,6 11,12 9,14 5,14"),
    "E": (14, "0,0 14,0 14,4 5,4 5,7 13,7 13,11 5,11 5,14 14,14 14,18 0,18"),
    "G": (16, "0,4 4,0 16,0 16,4 6,4 5,5 5,13 6,14 11,14 11,11 8,11 8,7 16,7 16,18 4,18 0,14"),
    "H": (16, "0,0 5,0 5,7 11,7 11,0 16,0 16,18 11,18 11,11 5,11 5,18 0,18"),
    "I": (5, "0,0 5,0 5,18 0,18"),
    "K": (17, "0,0 5,0 5,7 7,7 11,0 17,0 11,9 17,18 11,18 7,11 5,11 5,18 0,18"),
    "L": (13, "0,0 5,0 5,13 13,13 13,18 0,18"),
    "M": (20, "0,0 6,0 10,7 14,0 20,0 20,18 15,18 15,8 10,16 5,8 5,18 0,18"),
    "N": (16, "0,0 5,0 11,10 11,0 16,0 16,18 11,18 5,8 5,18 0,18"),
    "O": (16, "0,4 4,0 13,0 16,3 16,14 12,18 3,18 0,15|5,6 7,4 11,4 11,12 9,14 5,14"),
    "R": (17, "0,0 13,0 16,3 16,9 13,12 17,18 11,18 7,12 5,12 5,18 0,18|5,4 10,4 11,5 11,7 10,8 5,8"),
    "S": (16, "0,4 4,0 16,0 16,4 6,4 5,5 5,7 13,7 16,10 16,14 12,18 0,18 0,14 10,14 11,13 11,11 3,11 0,8"),
    "T": (15, "0,0 15,0 15,5 10,5 10,18 5,18 5,5 0,5"),
    "U": (16, "0,0 5,0 5,13 6,14 10,14 11,13 11,0 16,0 16,14 12,18 4,18 0,14"),
    "V": (18, "0,0 6,0 9,12 12,0 18,0 12,18 6,18"),
    "W": (22, "0,0 5,0 6,12 9,5 13,5 16,12 17,0 22,0 20,18 14,18 11,12 8,18 2,18"),
    "Z": (16, "0,0 16,0 16,5 7,14 16,14 16,18 0,18 0,13 9,4 0,4"),
}

FIRE = ("#fff9ac", "#ffdd31", "#ffb125", "#ff821c", "#ff421d", "#fa273f")
ICE = ("#ffffff", "#fffef5", "#f4f8ff", "#c4edff", "#8accff", "#48acf9")


def gradient(steps, colors):
    rgb = [ImageColor.getrgb(c) for c in colors]
    table = []
    for i in range(256):
        t = i / 255
        j = next(j for j in range(1, len(steps)) if t <= steps[j])
        ratio = (t - steps[j - 1]) / (steps[j] - steps[j - 1])
        table.append(tuple(round(a + ratio * (b - a)) for a, b in zip(rgb[j - 1], rgb[j])))
    return table


def lettering(word, height, colors, stretch=1):
    """Rasterize the slanted face, bevel, keyline and extruded base separately."""
    scale = height / 18
    width = scale * stretch
    mask = Image.new("L", (256, height + 32))
    draw = ImageDraw.Draw(mask)
    x = 16
    for char in word:
        advance, contours = FACE[char]
        if contours:
            for i, contour in enumerate(contours.split("|")):
                points = []
                for pair in contour.split():
                    a, b = map(float, pair.split(","))
                    points.append((round(x + width * a + scale * (18 - b) * .24), round(b * scale) + 10))
                draw.polygon(points, 0 if i else 255)
        x += (advance + (2.1 if height < 21 else 1.65)) * width

    edge = mask.filter(ImageFilter.MaxFilter(5 if height > 23 else 3))
    rim = edge.filter(ImageFilter.MaxFilter(3))
    image = Image.new("RGBA", mask.size)
    depth = max(2, round(height * .14))
    for layer, color, start in ((rim, INK, depth + 1), (edge, "#b42235" if colors == FIRE else "#21429e", depth)):
        for k in range(start, -1, -1):
            image.paste(color, (-(k // 2), k, mask.width - k // 2, mask.height + k), layer)
    image.paste(INK, (0, 0, *mask.size), edge)
    shades = gradient((0, .21, .495, .5, .86, 1), colors)
    fill = Image.new("RGB", mask.size)
    pixels = mask.load()
    for y in range(10, 11 + height):
        for x in range(1, mask.width):
            if pixels[x, y]:
                color = shades[round(255 * (y - 10) / height)]
                if not pixels[x, y - 1] or not pixels[x - 1, y]:
                    color = "#fffce0" if colors == FIRE else "#ffffff"
                elif not pixels[x, y + 1]:
                    color = "#bd1b34" if colors == FIRE else "#507bea"
                fill.putpixel((x, y), ImageColor.getrgb(color) if isinstance(color, str) else color)
    image.paste(fill, (0, 0), mask)
    return image.crop(image.getbbox())


def backdrop(colors):
    shades = gradient((0, .39, .78, 1), colors)
    image = Image.new("RGB", (240, 160))
    pix = image.load()
    for y in range(160):
        for x in range(240):
            light = max(0, 1 - math.hypot((x - 120) * .66, y - 77) / 114)
            if math.hypot(x % 4 - 2, y % 4 - 2) <= (1 - light) * 2:
                light += .078
            pix[x, y] = shades[round(255 * min(1, light))]
    return image


def launcher_icon():
    """A small, high-contrast KR badge using the title's two letter treatments."""
    art = Image.new("RGBA", (128, 128))
    draw = ImageDraw.Draw(art)
    draw.ellipse((5, 6, 125, 126), INK)
    draw.ellipse((5, 2, 125, 122), "#ffb224")
    draw.ellipse((7, 4, 123, 120), INK)
    draw.pieslice((11, 8, 119, 116), 180, 360, "#c21837")
    draw.pieslice((11, 8, 119, 116), 0, 180, "#3880d9")
    draw.pieslice((12, 9, 116, 108), 180, 360, "#ff4332")
    draw.pieslice((12, 9, 116, 108), 0, 180, "#e1f8ff")
    draw.arc((16, 13, 112, 105), 214, 255, "#ffb656", 4)
    draw.arc((16, 13, 112, 105), 214, 235, "#fff5bb", 4)
    draw.polygon([(11, 56), (119, 48), (119, 70), (12, 78)], INK)
    draw.ellipse((40, 37, 88, 86), INK)
    draw.polygon([(0, 46), (39, 42), (38, 47)], "#ffdd31")
    draw.polygon([(4, 52), (29, 49), (28, 52)], "#ff7620")
    draw.polygon([(87, 79), (116, 76), (88, 84)], "#3985e5")
    art.alpha_composite(lettering("K", 44, ICE), (6, 39))
    art.alpha_composite(lettering("R", 44, FIRE), (56, 36))
    return art.resize((512, 512), Image.Resampling.NEAREST)


def build_menu_art(profile, mod):
    # The original Pokémon wordmark occupies the first 59 rows above the version badge.
    with Image.open(profile / "firered/data/generated/gba/intro/title_logo.png") as source:
        logo = source.convert("RGBA").crop((3, 3, 169, 59)).resize((104, 35), Image.Resampling.LANCZOS)
    sheet = Image.new("RGBA", (480, 416))
    sheet.paste(backdrop(("#060d28", "#132766", "#1f60bf", "#36dcef")), (0, 0))
    sheet.paste(backdrop(("#410e32", "#941939", "#ed2731", "#ffb32a")), (240, 0))

    # Two columns of 240 x 64 word tiles, then four columns of 120 x 32.
    def tile(index, image, small=False):
        width, height, top = (120, 32, 352) if small else (240, 64, 160)
        x, y = (index * width) % 480, top + (index * width // 480) * height
        assert image.width <= width and image.height <= height and y + height <= sheet.height
        sheet.paste(image, (x + (width - image.width) // 2, y + (height - image.height) // 2))

    tile(0, logo)
    tile(1, lettering("KANTO", 29, ICE, 1.10))
    tile(2, lettering("RUSH", 36, FIRE, 1.15))
    tile(3, lettering("RANDOMIZER", 17, FIRE, 1.02))
    tile(4, lettering("CONTINUE", 18, ICE))
    for i, args in enumerate((
        ("KANTO", 18, ICE, 1.13), ("RUSH", 22, FIRE, 1.17),
        ("COMBAT", 13, ICE, .88), ("LAB", 19, FIRE, 1.15),
        ("VS", 12, FIRE), ("NEW GAME", 13, ICE),
    )):
        tile(i, lettering(*args), small=True)
    (mod / "assets").mkdir(exist_ok=True)
    sheet.save(mod / "assets/menu.png")
    icon = launcher_icon()
    icon.save(mod / "assets/launcher.png")
    icon.save(mod / "assets/launcher.ico", sizes=[(n, n) for n in (16, 24, 32, 48, 64, 128, 256)])
