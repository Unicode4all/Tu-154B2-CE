#version 330 core
in vec2 v_uv;
out vec4 fragColor;

uniform sampler2D render_target;
uniform sampler2D u_history;
uniform bool u_isolate;
uniform sampler2D u_beam;

void main() {
    // Resolve packed history before any bilinear samples in the optics passes.
    vec4 h = round(texelFetch(u_history, ivec2(gl_FragCoord.xy), 0) * 255.0);
    float root = (mod(h.b, 16.0) * 256.0 + h.a) / 4095.0;
    float scaled = root * root * 255.0;
    vec4 beam = u_isolate ? vec4(0.0) : texture(u_beam, v_uv);
    float live = beam.a * (1.0 - exp(-6.0 * texture(render_target, v_uv).g));
    fragColor = vec4(max(beam.r, live), floor(scaled) / 255.0, fract(scaled), live);
}
