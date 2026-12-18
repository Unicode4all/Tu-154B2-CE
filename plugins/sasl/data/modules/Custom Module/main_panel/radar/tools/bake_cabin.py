"""Render a fixed aft-facing reflection from Groza's glass using aircraft OBJ8 meshes."""
from pathlib import Path
import moderngl as gl
import numpy as np
from scipy.spatial.transform import Rotation
from PIL import Image, ImageFilter

objects = Path(__file__).resolve().parents[8] / "objects"
parts = ("cockpit_1_RUS", "cockpit_2", "cockpit_details", "cockpit_chairs",
         "cockpit_windows_RUS", "cockpit_eng_panel_RUS", "azs_panels",
         "cockpit_center_panel_RUS", "cockpit_lamps_RUS")


def geometry(path):
    # Rest pose only. Resolve nested pivot translations and the zero key
    # of movable parts. Skip invisible alternatives at dataref zero.
    vertices, indices, batches = [], [], []
    offset = np.zeros(3, dtype="f4")
    rotation = np.eye(3)
    hidden = False
    stack = []
    for line in path.read_text(encoding="latin1").splitlines():
        fields = line.split()
        if not fields:
            continue
        op, *args = fields
        if op == "TEXTURE":
            texture = objects / args[0]
        elif op == "VT":
            vertices.append(args[:8])
        elif op in ("IDX", "IDX10"):
            indices.extend(args)
        elif op == "ANIM_begin":
            stack.append((offset.copy(), rotation, hidden))
        elif op == "ANIM_end":
            offset, rotation, hidden = stack.pop()
        elif op == "ANIM_trans":
            offset += rotation @ np.array(args[:3], dtype="f4")
        elif op == "ANIM_trans_key" and float(args[0]) == 0:
            offset += rotation @ np.array(args[1:4], dtype="f4")
        elif op == "ANIM_rotate_begin":
            axis = np.array(args[:3], dtype=float)
        elif op == "ANIM_rotate" or (op == "ANIM_rotate_key" and float(args[0]) == 0):
            if op == "ANIM_rotate":
                axis = np.array(args[:3], dtype=float)
            degrees = float(args[3] if op == "ANIM_rotate" else args[1])
            rotation = rotation @ Rotation.from_rotvec(axis * np.deg2rad(degrees)).as_matrix()
        elif op == "ANIM_hide" and float(args[0]) <= 0 <= float(args[1]):
            hidden = True
        elif op == "TRIS" and not hidden:
            batches.append((int(args[0]), int(args[1]), offset.copy(), rotation))
    mesh = np.array(vertices, dtype="f4")[np.array(indices, dtype=int)]
    result = []
    for first, count, translation, basis in batches:
        batch = mesh[first:first+count].copy()
        batch[:, :3] = batch[:, :3] @ basis.T + translation
        batch[:, 3:6] = batch[:, 3:6] @ basis.T
        result.append(batch)
    return texture, np.concatenate(result)


def bake():
    ctx = gl.create_standalone_context()
    program = ctx.program(vertex_shader="""#version 330
        in vec3 position, normal;
        in vec2 uv;
        out vec2 tex;
        out float shade;
        void main() {
            vec3 p = position - vec3(-0.0233, -1.569, -21.587);
            // Positive aircraft X appears on the right in a mirror.
            float z = dot(p.yz, vec2(0.25, 0.968246));
            float y = dot(p.yz, vec2(0.968246, -0.25));
            gl_Position = vec4(p.x / 2.0, y / 1.375, 1.02*z - 0.18, z);
            tex = uv;
            shade = 0.58 + 0.42 * max(0.0, dot(normal, vec3(-0.6,0.65,-0.46)));
        }""", fragment_shader="""#version 330
        uniform sampler2D albedo;
        in vec2 tex;
        in float shade;
        out vec4 color;
        void main() {
            vec4 base = texture(albedo, tex);
            if (base.a < 0.5) discard;
            color = vec4(base.rgb * shade, 1);
        }""")
    target = ctx.simple_framebuffer((2048, 1408))
    target.use()
    target.clear(0.86, 0.92, 1.0, 1.0)
    ctx.enable(gl.DEPTH_TEST)
    for name in parts:
        path, mesh = geometry(objects / (name + ".obj"))
        with Image.open(path) as src:
            pixels = src.convert("RGBA").transpose(Image.Transpose.FLIP_TOP_BOTTOM)
        texture = ctx.texture(pixels.size, 4, pixels.tobytes())
        texture.build_mipmaps()
        texture.use(0)
        buffer = ctx.buffer(mesh)
        vao = ctx.simple_vertex_array(program, buffer, "position", "normal", "uv")
        vao.render()
        vao.release()
        buffer.release()
        texture.release()
    photo = Image.frombytes("RGB", target.size, target.read()).transpose(Image.Transpose.FLIP_TOP_BOTTOM)
    # Prefilter the distant cockpit for the slightly hazy front surface.
    photo = photo.resize((768, 528), Image.Resampling.LANCZOS).filter(ImageFilter.GaussianBlur(2.2))
    photo.save(objects / "textures_rus/GrozaGlass_Cabin.png")
    ctx.release()


if __name__ == "__main__":
    bake()
