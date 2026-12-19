"""Run with Python, Pillow and ModernGL. Optional argument is the output folder."""
from pathlib import Path
import re
import struct
import sys

import moderngl
from PIL import Image, ImageDraw

module = Path(__file__).resolve().parents[1] / "data/modules/Custom Module"
out = Path(sys.argv[1]) if len(sys.argv) > 1 else Path.cwd()
out.mkdir(parents=True, exist_ok=True)
screen = Image.new("RGB", (210, 101))
rows = [69, 58, 47, 36, 25, 14, 0]


def draw_lines(font, lines):
    atlas = Image.open(module / (font + "_0.dds")).convert("RGBA")
    chars = {}
    for line in (module / (font + ".fnt")).read_text().splitlines():
        if line.startswith("char "):
            code, x, y, w, h, dx, dy, advance = map(int, re.findall(r"=(-?\d+)", line)[:8])
            chars[chr(code)] = atlas.crop((x, y, x + w, y + h)), dx, dy, advance
    for row, text in lines.items():
        x = 1
        for char in text:
            glyph, dx, dy, advance = chars[char]
            screen.paste(glyph, (x + dx, 101 - rows[row] - 25 + dy), glyph)
            x += advance


draw_lines("KLN90", {
    0: "DIS  34.5NM|DATE/TIME",
    1: "           |  02 DEC 26",
    2: "OBS IN    *|15:40:36PDT",
    3: "   OUT 315*|ALT -----FT",
    4: "RMI    130*|BARO:30.20@",
    5: "           |  APPROVE?",
    6: "     |ENR-LEG    |",
})
draw_lines("KLN90_2", {4: " " * 17 + "30", 6: " " * 18 + "CRSR"})
ImageDraw.Draw(screen).line((0, 73, 207, 73), fill=(0, 217, 12))

ctx = moderngl.create_standalone_context(require=330)
program = ctx.program(vertex_shader=(module / "kln_pixels.vert").read_text(),
                      fragment_shader=(module / "kln_pixels.frag").read_text())
quad = ctx.simple_vertex_array(program, ctx.buffer(struct.pack("8f", 0, 0, 1, 0, 0, 1, 1, 1)), "pos")
source = ctx.texture(screen.size, 3)
targets = [ctx.framebuffer(ctx.texture(size, 4)) for size in [(420, 101), (420, 202)]]
program["raster"] = 0


def render(drive):
    source.write(screen.point(lambda p: round(p * drive)).tobytes())
    program["drive"] = drive
    for axis, target in enumerate(targets):
        target.use()
        (source if axis == 0 else targets[0].color_attachments[0]).use(0)
        program["vertical"] = axis
        quad.render(moderngl.TRIANGLE_STRIP)
    return Image.frombytes("RGB", target.size, target.read(components=3))


peak = -1
for brightness in (0, 0.1, 0.5, 1):
    texture = render(brightness)
    if not brightness:
        assert not texture.getbbox()
    # Preview the normalized texture with the dimmer applied after filtering.
    image = texture.point(lambda code: round(code * brightness))
    green = image.getextrema()[1][1]
    assert green > peak
    assert brightness or not image.getbbox()
    peak = green
    print(brightness, image.getextrema())
    image.save(out / f"kln-{brightness}.png")
assert peak >= 245
# Sample the empty tube so glyph edges cannot mask a banded gradient.
screen.paste((0, 0, 0), (0, 0, *screen.size))
face = render(1).getchannel("G")
assert face.tobytes() == render(1).getchannel("G").tobytes()
# Minimum rheostat must retain every background level until device sampling.
assert render(0.1).getchannel("G").tobytes() == face.tobytes()
row = list(face.crop((80, 101, 340, 102)).getdata())
assert sum(a == b for a, b in zip(row, row[1:])) < len(row) // 2
assert 22 < sum(row) / len(row) < 24
# The center varies by less than one code from curvature. At 2x cockpit
# zoom, the previous diagonal dither spanned nine codes in this patch.
patch = face.crop((170, 81, 250, 121))
lo, hi = patch.getextrema()
assert 1 < hi - lo <= 5
assert ctx.error == "GL_NO_ERROR"
print(ctx.info["GL_RENDERER"])
