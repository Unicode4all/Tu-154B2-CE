#version 330 core
uniform sampler2D raster;
uniform bool vertical;
uniform float drive;
in vec2 uv;
out vec4 color;

// Independent per-texel samples avoid diagonal lines when the CRT is magnified.
float grain(uvec2 p) {
    uint state = (p.x + 65536u * p.y) * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return float((word >> 22u) ^ word) / 4294967296.0;
}

// Separable Gaussian filters for the beam spot, local bloom and glass scatter.
// The two output samples per native pixel are mirror images at +/- 0.25.
vec3 phosphor() {
    ivec2 extent = textureSize(raster, 0);
    vec2 p = uv * vec2(extent);
    ivec2 stepDir = vertical ? ivec2(0, 1) : ivec2(1, 0);
    if (fract(vertical ? p.y : p.x) > 0.5) stepDir = -stepDir;

    const vec3 sigma = vec3(0.43, 1.15, 3.3);
    vec3 sum = vec3(0.0), norm = vec3(0.0);
    for (int i = -9; i <= 9; ++i) {
        float d = float(i) + 0.25;
        vec3 weight = exp(-0.5 * d * d / (sigma * sigma));
        ivec2 q = ivec2(p) + i * stepDir;
        norm += weight;
        if (any(lessThan(q, ivec2(0))) || any(greaterThanEqual(q, extent))) continue;
        vec3 sampleRGB = texelFetch(raster, q, 0).rgb;
        // The DDS glyphs have a near-black outline and green peaks at 217/255.
        // Undo the source tint before either RGBA8 filter pass. The device
        // and popup apply the actual dimmer after sampling the finished CRT.
        float ink = clamp((sampleRGB.g / drive - 0.02) / 0.83, 0.0, 1.0);
        // Decode the square-root packed horizontal pass before filtering.
        sum += weight * (vertical ? sampleRGB * sampleRGB : vec3(ink));
    }
    return sum / norm;
}

void main() {
    if (drive <= 0.0) {
        color = vec4(0.0, 0.0, 0.0, 1.0);
        return;
    }
    vec3 light = phosphor();
    if (!vertical) {
        color = vec4(sqrt(light), 1.0);
        return;
    }

    // Limit the spot separately so
    // solid cursor blocks stay green and their inverse characters stay dark.
    float spot = min(1.0, 1.27 * light.r);
    // Reduce scatter inside dense inverse video (the selected fields).
    float density = smoothstep(0.35, 0.65, light.g);
    float bloom = (0.49 * light.g + 0.52 * light.b) * (0.5 + 0.5 * drive)
                * (1.0 - 0.72 * density);
    vec2 edge = abs(2.0 * uv - 1.0);
    float face = 0.8 * (1.0 - 0.32 * dot(edge, edge))
               * (1.0 - smoothstep(0.82, 1.02, max(edge.x, edge.y)));
    vec3 rgb = vec3(0.115, 1.0, 0.07) * spot
             + vec3(0.009, 0.116, 0.012) * face
             + vec3(0.015, 1.0, 0.055) * bloom * (1.0 - spot);
    // Break up dark contours before the device samples this RGBA8 texture.
    // Anchor the noise to the tube so it cannot crawl as the camera moves.
    uvec2 p = uvec2(gl_FragCoord.xy);
    // Subtract the local mean to keep noise out of broad, smooth areas.
    uvec2 dx = uvec2(1, 0), dy = uvec2(0, 1);
    float noise = grain(p) - 0.25 * (grain(p + dx) + grain(p - dx)
                                   + grain(p + dy) + grain(p - dy));
    float dark = 1.0 - smoothstep(0.08, 0.32, rgb.g);
    float span = min(2.4 * dark, 0.24 * rgb.g * 255.0) * (1.0 - spot);
    // Modulate all channels together to preserve the phosphor hue.
    rgb *= 1.0 + noise * span / max(255.0 * rgb.g, 1.0);
    color = vec4(rgb, 1.0);
}
