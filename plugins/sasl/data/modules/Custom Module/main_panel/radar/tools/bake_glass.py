"""Bake GrozaGlass_NML.png and GrozaGlass_MAP.png offline with Python, ModernGL, NumPy and Pillow."""
from pathlib import Path

import moderngl as gl
import numpy as np
from PIL import Image

radar = Path(__file__).resolve().parents[1]
textures = radar.parents[6] / "objects" / "textures_rus"


def source(name):
    with Image.open(textures / f"GrozaGlass_{name}.png") as image:
        return np.asarray(image, dtype=np.float32)


def wear_samples(width, height):
    # Compile the actual reticle functions and layer calls so the hash, wipe
    # paths, grain sizes and offsets stay in sync with the live shader.
    shader = (radar / "groza_reticle.frag").read_text(encoding="utf-8")
    functions = shader[:shader.index("void main()")]
    layers = shader[shader.index("vec2 wear = scratch"):shader.index("wear = (wear + grains")]
    fragment = functions + """
    uniform vec2 offset;
    void main() {
        vec2 glass = gl_FragCoord.xy + offset;
        vec2 toLight = vec2(0), halfXY = vec2(0);
    """ + layers + """
        // With halfXY zero the reflection factor is exactly one.
        fragColor = vec4(wear.y, grains, 0, 1);
    }
    """
    ctx = gl.create_standalone_context()
    program = ctx.program(vertex_shader=(radar / "groza_radar.vert").read_text(),
                          fragment_shader=fragment)
    vertices = ctx.buffer(np.array([0, 0, 1024, 0, 0, 752, 1024, 752], "f4"))
    quad = ctx.simple_vertex_array(program, vertices, "a_pos")
    target = ctx.simple_framebuffer((width, height), components=2, dtype="f4")
    target.use()
    for offset in ((-0.25, -0.25), (0.25, -0.25), (-0.25, 0.25), (0.25, 0.25)):
        program["offset"].value = offset
        quad.render(gl.TRIANGLE_STRIP)
        data = target.read(components=2, dtype="f4")
        yield np.frombuffer(data, np.float32).reshape(height, width, 2)[::-1]
    ctx.release()


def bake():
    marking = source("Scale")[:, :, 3] / 255
    relief = source("NRM")[:, :, :2]
    gloss = source("MAT")[:, :, 1]
    height, width = marking.shape
    # The OBJ stretches the outermost UVs across the side and bottom bezels.
    # Fade to polished glass there to avoid dragging grains into long streaks.
    u = np.arange(width) + 0.5
    v = height - np.arange(height)[:, None] - 0.5
    margin = np.minimum(np.minimum(u, width - u), v)
    clear = (1 - marking) * np.clip((margin - 4) / 5, 0, 1).astype("f4")
    dx, dy, roughness = np.zeros((3, height, width), "f4")
    for sample, sx, sy in zip(wear_samples(width, height), (-1, 1, -1, 1), (-1, -1, 1, 1)):
        groove, grain = sample.transpose(2, 0, 1)
        # Recessed tracks and raised particles, in texels. Differences
        # between half-pixel averages give slopes in +U and +V.
        z = 0.24 * grain - 0.19 * groove
        dx += sx * z
        dy += sy * z
        roughness += (86 * groove + 138 * grain) / 4

    # Recover the engraved slopes, correcting the source's 127 neutral.
    xy = (relief - 127) / 127
    slopes = xy / np.sqrt(1 - (xy**2).sum(axis=2, keepdims=True))
    # Add a rounded shoulder to each side of the raised scale. The PNG
    # row direction is opposite to +V. Smooth before differentiating so
    # diagonal strokes retain continuous highlights at lower mip levels.
    crown = marking
    for axis in (0, 1):
        crown = (np.roll(crown, 1, axis) + 2 * crown + np.roll(crown, -1, axis)) / 4
    row, col = np.gradient(crown)
    slopes[:, :, 0] -= 1.25 * col
    slopes[:, :, 1] += 1.25 * row
    bevel = np.minimum(1, 4 * np.hypot(row, col))
    slopes[:, :, 0] -= dx * clear
    slopes[:, :, 1] -= dy * clear
    # Shallow convex pane. Centre on the glass quad, not the unused top
    # of the atlas. A three-code tilt at the sides deflects a near-normal
    # reflection by about 2.7 degrees. Hold it constant on stretched UVs.
    slopes[:, :, 0] += (3 / 127) * np.clip((u - 1024) / 1021, -1, 1)
    slopes[:, :, 1] += (3 / 127) * np.clip((v - 706) / 1021, -0.69, 0.69)
    nz = 1 / np.sqrt(1 + (slopes**2).sum(axis=2))
    normal = np.zeros((height, width, 3), "uint8")
    # Rotate the entire normal field up 5.88 degrees. This redirects a
    # straight-on mirror ray by 11.75 degrees toward the upper cabin,
    # preserving angular differences between bevels and clear glass.
    sin_pitch = 13 / 127
    slopes[:, :, 1] = slopes[:, :, 1] * np.sqrt(1 - sin_pitch**2) + sin_pitch
    # Dither sub-code changes to avoid broad steps in the reflected image.
    rng = np.random.default_rng(154)
    normal[:, :, :2] = np.floor(128 + 127 * slopes * nz[:, :, None]
                                + rng.random(slopes.shape, dtype=np.float32))
    # XP12 material_gloss uses red for F0 with NORMAL_METALNESS and
    # green for gloss. Keep F0 below the 8% dielectric limit.
    material = np.zeros_like(normal)
    # Stronger head-on reflections on clear glass. Keep the markings matte.
    material[:, :, 0] = np.rint(20 - 5 * marking)
    base = (230 + 9 * (1 - marking)) * (gloss / 255)
    polished = base + (242 - base) * bevel * 0.75
    material[:, :, 1] = np.clip(np.rint(polished - roughness * clear), 0, 255)
    Image.fromarray(normal).save(textures / "GrozaGlass_NML.png")
    Image.fromarray(material).save(textures / "GrozaGlass_MAP.png")


if __name__ == "__main__":
    bake()
