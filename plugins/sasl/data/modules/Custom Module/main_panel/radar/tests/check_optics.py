"""Exercise the daylight composite with an unpowered tube and no direct sun."""
from pathlib import Path

import moderngl as gl
import numpy as np

root = Path(__file__).resolve().parents[1]
ctx = gl.create_standalone_context()
program = ctx.program(
    vertex_shader=(root / "groza_radar.vert").read_text(),
    fragment_shader=(root / "groza_bloom.frag").read_text(),
)
quad = ctx.buffer(np.array([0, 0, 1024, 0, 0, 752, 1024, 752], "f4"))
vao = ctx.simple_vertex_array(program, quad, "a_pos")
target = ctx.simple_framebuffer((512, 376), components=4)
target.use()
program["u_vertical"].value = True
program["u_drive"].value = 0


def render(x, removed=0, day=1):
    program["u_daylight"].value = day
    program["u_optics"].value = (x, 0.32, 0.72, 0, 1, 0, 0, 1, 0, removed, 0)
    vao.render(gl.TRIANGLE_STRIP)
    return np.frombuffer(target.read(components=4), np.uint8).reshape(376, 512, 4) / 255


def shadow(frame):
    # Blue is the reflected fraction, alpha also covers the shaded backing.
    return (frame[:, :, 3] - frame[:, :, 2]) / (1 - frame[:, :, 2])


left, right = render(-0.3), render(0.3)
bare = render(-0.3, removed=1)
assert not render(-0.3, day=0).any()
# Idle at dusk with the scope knob at maximum and cockpit lights on.
program["u_drive"].value = 1
program["u_overdrive"].value = 1
program["u_opacity"].value = 0
program["u_cockpit_light"].value = 0.75
dusk = render(-0.3, day=0.045)
assert not dusk[:, :, :3].any() and dusk[:, :, 3].mean() > 0.5
program["u_drive"].value = 0
program["u_overdrive"].value = 0
program["u_cockpit_light"].value = 0
# The fixed bezel remains when the hood is removed. Its shadow hugs the
# bowed top edge and builds up in the corners, leaving the centre clear.
open_shade = shadow(bare)
assert 0 <= open_shade[175, 254] < 0.01
assert 0.12 < open_shade[175, 14] < 0.30
assert open_shade[23, 24] > open_shade[23, 254] > open_shade[175, 254]
front = render(0, removed=1)
assert front[175, 254, 2] < 0.10
# Straight-on, the fixed lip should be dark and neutral on all four sides.
lip = front[[175, 175, 10, 341], [14, 496, 256, 256], :3]
assert lip.max() < 0.025 and np.ptp(lip, axis=1).max() <= 1.01 / 255
# Allow smooth changes across the bottom, but no alternating code pattern.
bottom = front[10, 224:288, :3]
assert np.abs(np.diff(bottom, axis=0)).sum(axis=0).max() < 5 / 255
print("Exposed bezel AO, centre / edge / corner", open_shade[175, 254], open_shade[175, 14], open_shade[23, 24])
shade = shadow(left)
assert shade[175, 14] > shade[175, 254] + 0.2
assert shade[23, 24] > shade[23, 254] > shade[175, 254]
# Reproject the backing across the 1.227 mm gap for a 600 mm eye shift.
depth = 0.32 * 0.203098 + 0.72 * 0.979158 + 0.001227
shift = round(0.6 * 0.001227 / depth * 512 / 0.0990173)
assert np.abs(shade[:, :-shift] - shadow(right)[:, shift:]).max() < 0.015
assert np.mean(np.abs(left[:, :, 2] - right[:, :, 2])) > 0.02
# The cool side glare swaps edges with the eye. Cabin bounce stays warm.
for frame, edge in ((left, -40), (right, 40)):
    glare = frame[190:270, edge, :3].mean(axis=0)
    centre = frame[190:270, 256, :3].mean(axis=0)
    opposite = frame[190:270, -edge, 2].mean()
    assert glare[2] > glare[0] and glare[2] > opposite + 0.04
    assert centre[0] > centre[2] + 0.02
print(ctx.info["GL_RENDERER"], "centre, edge, corner", shade[175, 254], shade[175, 14], shade[23, 24])
