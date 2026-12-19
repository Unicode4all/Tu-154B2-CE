#version 330 core
uniform sampler2D panel;
uniform float origin[2];
uniform float strength;
out vec4 stripe;

void main() {
    ivec2 p = ivec2(floor(gl_FragCoord.xy)) - ivec2(origin[0], origin[1]);
    // All three emitters read the SAME source pixel, including at thin glyph edges.
    vec3 rgb = texelFetch(panel, ivec2(p.x / 3, p.y), 0).rgb;
    int channel = p.x % 3;
    vec3 emission = vec3(0.0);
    emission[channel] = rgb[channel];
    // Blend over the original instrument. A dark panel contributes no light.
    float peak = max(rgb.r, max(rgb.g, rgb.b));
    stripe = vec4(emission, strength * smoothstep(0.0, 0.12, peak));
}
