#version 330 core
in vec2 v_uv;
out vec4 fragColor;

uniform sampler2D u_source;
uniform bool u_vertical;

vec2 emission(vec2 uv) {
    // Nothing beyond the tube can light the opposite edge of the glass.
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0))))
        return vec2(0.0);
    vec3 tap = textureLod(u_source, uv, 0.0).rgb;
    if (u_vertical) {
        vec2 root = 3.0 * tap.rg * tap.rg;
        return root * root;
    }

    // Match the integrated direct + scatter gains in groza_bloom. Decode
    // the low byte before weighting, so faint history fades continuously.
    float energy = 5.45 * tap.r + 3.0 * (tap.g + tap.b / 255.0);
    // Suppress the dim sweep floor while retaining the power of hot spots.
    return vec2(energy * energy / (energy + 0.6));
}

void main() {
    // Near and diffuse light travel in parallel through both Gaussian passes.
    // Horizontal samples average 2x2 source pixels. The intermediate target
    // keeps every such row, including thin arcs between output texels.
    vec2 stepUV = (u_vertical ? vec2(0, 1) : vec2(1, 0)) / vec2(1024, 752);
    const vec2 sigma = vec2(8.0, 24.0);
    vec2 sum = vec2(0.0), total = vec2(0.0);
    for (int i = 1; i < 64; i += 2) {
        float d = float(i);
        vec2 w = exp(-0.5 * d * d / (sigma * sigma));
        sum += w * (emission(v_uv + d * stepUV) + emission(v_uv - d * stepUV));
        total += 2.0 * w;
    }
    vec2 light = sum / total;
    if (!u_vertical) {
        // Fourth-root encoding keeps precision in the fading trace and
        // headroom for hot horizontal lines before they spread vertically.
        fragColor = vec4(sqrt(sqrt(light) / 3.0), 0.0, 1.0);
        return;
    }
    float flux = mix(light.x, light.y, 0.7);
    float transmission = 1.0 / (1.0 + 10.0 * flux);
    float brightness = 1.0 - transmission * transmission;
    fragColor = vec4(brightness, 0.0, 0.0, 1.0);
}
