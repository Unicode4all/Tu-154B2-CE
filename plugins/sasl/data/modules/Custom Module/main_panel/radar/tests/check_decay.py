"""Exercise the actual Groza shaders with isolated synthetic returns."""

from pathlib import Path
import numpy as np
import moderngl as gl

root = Path(__file__).resolve().parents[1]
c = gl.create_standalone_context()
print(c.info["GL_RENDERER"])
w, h = 1024, 752
v = c.buffer(np.array([[0, 0], [w, 0], [0, h], [w, h]], "f4"))


def prog(name):
    p = c.program(
        vertex_shader=(root / "groza_radar.vert").read_text(),
        fragment_shader=(root / ("groza_" + name + ".frag")).read_text(),
    )
    return p, c.simple_vertex_array(p, v, "a_pos")


persist, emit, bloom = map(prog, ["persistence", "emission", "bloom"])


def target(scale=1, dtype="f1"):
    t = c.texture((w * scale, h * scale), 4, dtype=dtype)
    t.repeat_x = t.repeat_y = False
    return t, c.framebuffer([t])


old, new, beam, echo, light, blur = [target() for _ in range(6)]
out = target(2, "f1")


def run(shader, dst, **args):
    p, vao = shader
    dst[1].use()
    for i, (name, val) in enumerate(args.items()):
        if isinstance(val, tuple):
            val[0].use(i)
            val = i
        p[name].value = val
    vao.render(gl.TRIANGLE_STRIP)


levels = [-i * np.log2(10) / 3 for i in range(7)]


def step(t, dt):
    global old, new
    run(
        persist,
        new,
        u_prev=old,
        u_beam=beam,
        render_target=echo,
        u_logLevel=levels,
        u_clock=round(t * 256) % 4096 / 256,
        u_dt=-1 if dt < 0 else (round(t * 256) - round((t - dt) * 256)) / 256,
        u_angle=0,
        u_from=0,
    )
    old, new = new, old


def measure():
    run(emit, light, u_history=old, u_beam=beam, render_target=echo, u_isolate=True)
    run(bloom, blur, render_target=light, u_core=light, u_vertical=False)
    run(
        bloom,
        out,
        render_target=blur,
        u_core=light,
        u_vertical=True,
        u_opacity=1.0,
        u_daylight=0.0,
    )
    rgb = np.frombuffer(
        out[1].read(viewport=(0, 752, 2048, 256), components=3, dtype="f4"), np.float32
    ).reshape(-1, 3)
    return (rgb @ [0.2126, 0.7152, 0.0722]).reshape(256, 2048).mean(0, keepdims=True)


# Broad returns and a one-texel vertical line between patches.
pixels = np.zeros((h, w, 4), "u1")
strengths = [1, 3, 8, 16, 32, 64, 128, 255]
for i, k in enumerate(strengths):
    pixels[:, i * 128 : i * 128 + 96, 0] = k
pixels[:, 110::128, 0] = 128
echo[0].write(pixels)
pixels[:] = 0
pixels[:, :, 2] = 255
beam[0].write(pixels)
step(14, -1)
pixels[:] = 0
beam[0].write(pixels)
start = measure()
samples = np.arange(96, 2048, 256)
# Start at 14 s so all samples cross the 16 s timestamp wrap.
for fps in [24, 60, 144]:
    pixels[:, :, 2] = 255
    beam[0].write(pixels)
    step(14, -1)
    pixels[:] = 0
    beam[0].write(pixels)
    for i in range(1, 3 * fps + 1):
        step(14 + i / fps, 1 / fps)
    end = measure()
    ratio = end / start.clip(min=1e-10)
    print(fps, "RGBA8 %", np.round(ratio[:, samples] * 100, 3), "line", ratio[:, 220])
    assert np.all(abs(ratio[0, samples] - 0.1) < 0.006)
    assert abs(ratio[0, 220] - 0.1) < 0.004
# Re-evaluate the same hits on a custom curve, then skip past expiry.
levels[3:] = [-2.5, -3, -4, -5]
step(17, 0)
assert abs(measure()[0, 96 + 256 * 7] / start[0, 96 + 256 * 7] - 2**-2.5) < 0.002
step(28, 11)
step(30, 2)
assert measure().max() == 0
print("custom and long frame passed")

# Pilot WXR palette in XP 12.4.4: clear, cyan, green, yellow, red, magenta.
radar = prog("radar")
bands = np.array([[0, 0, 0, 0], [0, 255, 255, 255], [0, 255, 0, 255],
                  [244, 255, 0, 255], [255, 0, 0, 255], [255, 0, 255, 255]], "u1")
wx = (c.texture((6, 1), 4, bands),)
wx[0].filter = (gl.NEAREST, gl.NEAREST)
swept = (c.texture((1, 1), 4, bytes([0, 0, 255, 0])),)


def palette_response(mode, contrast=1.0):
    echo[1].clear()
    run(radar, echo, u_returns=wx, u_beam=swept, u_weather=mode in (2, 3),
        u_contourMode=mode == 3, u_ground=mode == 1, u_drift=mode == 4,
        u_groundContrast=contrast)
    line = echo[1].read(viewport=(0, 350, w, 1), components=4)
    return np.frombuffer(line, "u1").reshape(w, 4)[np.arange(1, 12, 2) * w // 12, 1]


weather = palette_response(2)
contour = palette_response(3)
assert weather[0] == weather[1] == 0 < weather[2] < weather[3] < weather[4] <= weather[5]
assert np.array_equal(contour[:4], weather[:4]) and not contour[4:].any()
low, high = palette_response(1, 0.0), palette_response(1)
# At maximum contrast weak terrain rounds to zero on the live beam
# but still deposits a faint trace in the stored channel.
assert high[0] == high[1] == high[2] == 0 < low[2] < high[3] < low[3] < high[4] == low[4]
stored = echo[1].read(viewport=(5 * w // 12, 350, 1, 1), components=4)
assert stored[0] > 0
drift = palette_response(4)
assert not drift[:3].any() and 0 < drift[3] < drift[4]
print("WXR palette passed", weather, contour, low, high, drift)
