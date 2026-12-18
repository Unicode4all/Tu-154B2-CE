"""Offline check of the actual reticle shader and aircraft glass textures."""
from pathlib import Path

import moderngl as gl
import numpy as np
from PIL import Image

root = Path(__file__).resolve().parents[1]
textures = root.parents[6] / "objects" / "textures_rus"
ctx = gl.create_standalone_context()
print(ctx.info["GL_RENDERER"])
program = ctx.program(
    vertex_shader=(root / "groza_radar.vert").read_text(),
    fragment_shader=(root / "groza_reticle.frag").read_text(),
)
quad = ctx.buffer(np.array([0, 0, 1024, 0, 0, 752, 1024, 752], "f4"))
vao = ctx.simple_vertex_array(program, quad, "a_pos")
target = ctx.simple_framebuffer((2048, 2048), components=4)
target.use()
images = []
for slot, name in enumerate(("Scale", "NML")):
    image = Image.open(textures / f"GrozaGlass_{name}.png").convert("RGBA")
    image = image.transpose(Image.Transpose.FLIP_TOP_BOTTOM)
    images.append(ctx.texture(image.size, 4, image.tobytes()))
    images[-1].use(slot)
lamp = ctx.texture((1, 1), 1, bytes([180]))
lamp.use(2)
photo = Image.open(textures / "GrozaGlass_Cabin.png").transpose(Image.Transpose.FLIP_TOP_BOTTOM)
cabin = ctx.texture(photo.size, 3, photo.tobytes())
cabin.use(3)
program["u_cabin"].value = 3
for slot, name in enumerate(("u_scale", "u_relief", "u_light")):
    program[name].value = slot


def render(rgb=(1, 1, 1), drive=0, visor_removed=1, eye=-0.48, angle=0, extension=0):
    program["u_optics"].value = (eye, 0.32, 0.72, *rgb, np.sin(angle), np.cos(angle), extension, visor_removed)
    program["u_drive"].value = drive
    target.clear()
    vao.render(gl.TRIANGLE_STRIP)
    return np.frombuffer(target.read(components=4), np.uint8).reshape(2048, 2048, 4)


dark = (0, 0, 0)
assert not render(dark).any()
day = render()
hood = render(visor_removed=0)
other = render(eye=0.48)
assert np.array_equal(day, render())
assert np.array_equal(day[:, :, 0], day[:, :, 3])
assert 0 < hood.sum() < day.sum()
assert day.max() > 40 and np.count_nonzero(day[:, :, 0]) > 1000
assert np.count_nonzero((day[:, :, 0] > 15) & (other[:, :, 0] < 8)) > 100
warm = render((1, 0.5, 0))
assert warm[:, :, 0].sum() > warm[:, :, 1].sum() > 0 and not warm[:, :, 2].any()
tube = render(dark, 1)
assert tube[:, :, 1].sum() > tube[:, :, 0].sum() > 0
# Look for compact glints on clear glass. Dust scatters equally from either
# seat, while a scratch generally changes intensity or extends past the spot.
green = tube[:, :, 1]
clear = np.frombuffer(images[0].read(), np.uint8).reshape(tube.shape)[:, :, 3] == 0
spots = clear & (green > 30) & (day[:, :, 0] == other[:, :, 0])
for axis in (0, 1):
    for offset in (-2, 2):
        spots &= np.roll(green, offset, axis) < 5
assert np.count_nonzero(spots) > 500
r, g, b, _ = tube[spots].mean(axis=0)
assert 0.5 * g < r < 0.68 * g and b < 0.2 * g
assert np.max(np.abs(render(dark, 0.5).astype(float) * 2 - tube)) <= 1
assert np.max(np.abs(render(drive=1).astype(float) - np.minimum(255, tube.astype(float) + day))) <= 1
# The OBJ normal map should roughen the same clear-glass pixels as the
# procedural glints. Ignore the narrow fade at the stretched UV borders.
normal = np.asarray(Image.open(textures / "GrozaGlass_NML.png"))[::-1]
material = np.asarray(Image.open(textures / "GrozaGlass_MAP.png"))[::-1]
assert normal.shape == material.shape == tube[:, :, :3].shape
assert np.all(material[clear, 0] == 20)
assert material[:, :, 0].min() == 15 and material[:, :, 0].max() == 20
clean = clear & (material[:, :, 1] == 239)
# The reflected field should fan out symmetrically around the optical centre.
for y, x in ((706, 1024), (706, 128), (706, 1920), (128, 1024), (1280, 1024)):
    patch = np.s_[y-48:y+48, x-48:x+48]
    mean = normal[patch][clean[patch], :2].mean(axis=0)
    expected = np.array([128, 141]) + 3 * np.array([x - 1024, y - 706]) / 1021
    assert np.allclose(mean, expected, atol=0.15), (mean, expected)
scale = np.frombuffer(images[0].read(), np.uint8).reshape(tube.shape)[:, :, 3]
dy, dx = np.gradient(scale.astype("f4") / 255)
edges = np.hypot(dx, dy) > 0.1
tilt = normal[edges, :2].astype("f4") - [128, 141]
assert np.median(np.linalg.norm(tilt, axis=1)) > 28
assert np.mean(tilt[:, 0] * dx[edges] + tilt[:, 1] * dy[edges] < 0) > 0.95
tracks = clear & (green > 20) & (day[:, :, 0] != other[:, :, 0])
for mask in (spots, tracks):
    region = np.s_[10:1400, 10:-10]
    samples = normal[region][mask[region]]
    assert len(samples) > 500
    assert np.mean(material[region][:, :, 1][mask[region]] < 230) > 0.95
    y, x = np.where(mask[region])
    background = np.array([128, 141]) + 3 * np.column_stack((x + 10 - 1024, y + 10 - 706)) / 1021
    assert np.mean(np.linalg.norm(samples[:, :2] - background, axis=1) > 1.5) > 0.85

# Daylight alone should reflect with the tube off. Check the visible
# pane, excluding the unused atlas and stretched margins.
program["u_daylight"].value = 1
def reflection(eye, removed, **pose):
    return render(dark, eye=eye, visor_removed=removed, **pose)[50:1370, 60:-60, :3]

front = reflection(0, 1)
shielded = reflection(0, 0)
assert front.mean() > 4 * shielded.mean() > 0
assert front.std() > 5 and front.max() < 150
# A 5 cm lean shifts the reflected cabin about 150 pixels. Compare the
# aligned image with the stationary one, so brightness changes alone fail.
reference = front[::4, 320:1600:4, 0].astype(float)
for sign in (-1, 1):
    lean = reflection(sign * 0.05, 1)
    shift = sign * 150
    aligned = lean[::4, 320+shift:1600+shift:4, 0]
    stationary = lean[::4, 320:1600:4, 0]
    assert np.abs(reference - aligned).mean() < 0.5 * np.abs(reference - stationary).mean()
    for pose in (reflection(sign * 0.48, 1), reflection(0, 1, angle=sign * np.deg2rad(14))):
        assert np.mean(np.abs(front.astype(float) - pose)) > 3
        assert np.mean(pose[:, :, 0] == 0) < 0.02
assert np.mean(np.abs(front.astype(float) - reflection(0, 1, extension=1))) > 2
assert np.array_equal(front, reflection(0, 1))
program["u_daylight"].value = 0.5
assert np.max(np.abs(2 * reflection(0, 1).astype(float) - front)) <= 1
program["u_daylight"].value = 0
assert not reflection(0, 1).any()
print("Daylight reflection, visor on / off", shielded.mean(), front.mean())
print("Peak scratch brightness with hood / without", hood.max(), day.max())
