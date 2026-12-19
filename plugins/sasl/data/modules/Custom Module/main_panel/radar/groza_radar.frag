#version 330 core
// Radar returns shader, converts raw return values to green intensity 0..1
in vec2 v_uv;
out vec4 fragColor;

uniform sampler2D u_returns; // X-Plane pilot WXR (RGBA palette)
uniform float u_gain = 0.09; // Increased for better signal visibility
uniform float u_bias = 0.06; // Lower threshold for weak returns
uniform float u_gamma = 0.25; // Higher gamma for better mid-tone contrast
uniform float u_brightness = 0.02; // Slight brightness boost for weak signals
uniform float u_contrast = 1.8; // Higher contrast for better differentiation
uniform bool u_ground;
uniform float u_tuning = 1.0;
uniform float u_groundContrast = 1.0;

// Sweep reveal controls
uniform sampler2D u_beam;
uniform float u_uvYOffset = 115.0 / 752.0; // vertical UV offset applied to returns sampling
// Contour mode (shows black voids in areas with most intensity)
uniform bool u_weather;
uniform bool u_drift;
uniform bool u_contourMode = true; // contour mode switch
uniform float u_contourThreshold = 0.8; // cloud core threshold [0..1]

const vec2 kViewportSize = vec2(1024.0, 752.0);
// Display geometry assumptions in UV of the returns texture:
// - Center of the scope is at bottom middle of the returns UV (0.5, 0.0)
// - We only display the upper semicircle (p.y >= 0)
// - Radius is within [0..1] in returns UV space
const vec2 kCenterUV = vec2(0.5, 0.0);
const float kRadiusUV = 0.5;
uniform float u_innerRadius = 0.0;
float kAspectRatio = kViewportSize.x / kViewportSize.y; // ~1.36

// XP 12.4.4 world/maps/RADAR.png encodes classes, not scalar red.
// Decode filtered colors continuously. Green and yellow both have G=1,
// red and magenta have G=0. Alpha distinguishes them from empty pixels.
float returnSignal(vec2 uv) {
    vec4 c = textureLod(u_returns, uv, 0.0);
    float strong = clamp(c.a - c.g, 0.0, c.r);
    float yellow = clamp((c.r - strong) * (255.0 / 244.0), 0.0, c.g);
    float cyan = min(c.g, c.b);
    float green = max(c.g - yellow - cyan, 0.0);
    if (u_weather) {
        // Green and yellow stay below the cutoff, red and magenta above.
        return 0.20 * cyan + 0.45 * green + 0.67 * yellow
             + 0.90 * strong + 0.10 * (c.b - cyan);
    }
    // MAP green fills most of the scan. Preserve contrast for sparse hits.
    if (u_ground) return (4.0 * green + 150.0 * yellow + 180.0 * strong) / 255.0;
    // Drift uses the original video curve. Only bright spots should register.
    return (180.0 / 255.0) * yellow + strong;
}

// Convert raw return value at UV to post-processed intensity 0..1
float sampleIntensity(float r) {
    // Contour mode. Zero out cloud 'core' when enabled and above threshold.
    float contourMask = 1.0 - (u_contourMode ? step(u_contourThreshold, r) : 0.0);
    r *= contourMask;
    // Apply bias and gain for initial signal processing
    float i = (r - u_bias) * u_gain;

    // Soft clamp to preserve dynamic range while preventing harsh cutoffs
    i = smoothstep(0.0, 1.0, i);

    // Apply gamma correction for better perceptual response
    i = pow(max(i, 1e-4), u_gamma);

    // Apply contrast and brightness adjustments
    i = (i - 0.5) * u_contrast + 0.5 + u_brightness;

    // Final clamp to valid range with headroom for bright returns
    return clamp(i, 0.0, 1.5);
}

// Groza's MAP video amplifier has a limited background channel and a
// separate highlight threshold. Use the decoded MAP levels.
float groundIntensity(float signal) {
    // Attenuate even strong residual MAP hits at the tuning stops.
    signal *= smoothstep(0.0, 0.45, u_tuning);
    const float land = 50.0 / 255.0;
    const float landmark = 180.0 / 255.0;
    float background = min(signal / land, 1.0);
    float threshold = land * clamp(u_groundContrast, 0.0, 1.0);
    // Clockwise raises the threshold. Keep the peak fixed as it moves.
    float highlight = clamp((signal - threshold) / (landmark - threshold), 0.0, 1.0);
    return 0.032 * background + 0.34 * highlight;
}

// Even a uniform return should have a brighter interior. Probe opposite
// sides of the pixel at increasing radii. An edge on either side reduces
// the glow, so small gaps and bays in an echo remain visible.
float echoProfile(vec2 uv, float signal) {
    const int pairs = 32;
    const mat2 turn = mat2(-0.737369, 0.675490, -0.675490, -0.737369);
    vec2 direction = vec2(1.0, 0.0);
    float support = 0.0;
    for (int i = 0; i < pairs; ++i) {
        float t = (float(i) + 0.5) / float(pairs);
        vec2 offset = direction * (1.0 + 100.0 * t * t) / kViewportSize;
        vec2 a = uv + offset;
        vec2 b = uv - offset;
        if (min(a.y, b.y) >= 0.0 && min(a.x, b.x) >= 0.0 && max(a.x, b.x) <= 1.0) {
            float weaker = min(returnSignal(a), returnSignal(b));
            support += smoothstep(u_bias, signal, weaker);
        }
        // Golden-angle spacing, with more samples near the boundary.
        direction = turn * direction;
    }
    return mix(0.43, 2.0, smoothstep(0.13, 1.0, support / float(pairs)));
}

void main() {
    vec2 uv = v_uv - vec2(0.0, u_uvYOffset);
    vec2 p = (uv - kCenterUV) * vec2(kAspectRatio, 1.0);
    float radius = length(p) / (kRadiusUV * kAspectRatio);
    // Skip the expensive weather probes outside the swept footprint.
    // Persistence applies the fractional coverage once, after sampling.
    vec4 beam = texture(u_beam, v_uv);
    if (p.y < 0.0 || radius < u_innerRadius || beam.b <= 0.0) discard;

    float signal = returnSignal(uv);
    float strength = u_ground ? groundIntensity(signal) : sampleIntensity(signal);
    if (strength <= 0.0) discard;
    if (u_weather) strength *= echoProfile(uv, signal);
    float intensity = 1.0 - exp(-1.5 * strength);
    // Short tangential streaks in the afterglow follow the scan geometry.
    // Only the stored return is textured. Keep live strength in green.
    vec2 polar = vec2(radius * 512.0 / 1.9, atan(p.x, p.y) * 74.0);
    // Offset neighbouring rows so the angular cell edges do not line up.
    polar.y += fract(floor(polar.x) * 0.618034);
    vec3 h = fract(floor(polar).xyx * vec3(0.1031, 0.1030, 0.0973));
    h += dot(h, h.yzx + 33.33);
    float grain = fract((h.x + h.y) * h.z);
    if (u_drift) {
        fragColor = vec4(0.10 * intensity, intensity, 0.0, 1.0);
        return;
    }
    float gain = mix(0.55, 1.45, smoothstep(0.18, 0.82, grain));
    // Boost the stored echo before adding the independently driven range mark.
    float deposit = 0.076 * sqrt(intensity) * gain + beam.g;
    fragColor = vec4(deposit, 0.48 * intensity, 0.0, 1.0);
}
