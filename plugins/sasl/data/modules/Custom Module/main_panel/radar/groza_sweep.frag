#version 330 core
in vec2 v_uv;
out vec4 fragColor;

uniform float time;
uniform float arcs[5];
uniform float sym_brt;
uniform bool u_drift;
uniform float u_driftPhase;
uniform float u_driftRate;
uniform float u_driftBrightness;
uniform float u_sweepAngleDeg;
uniform float u_velocityDegPerSec;
uniform float u_previousAngleDeg;


float grain(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

// Interpolate in space only, keeping the grain coarse after filtering.
float beamNoise(vec2 p) {
    vec2 cell = floor(p);
    vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
    float a = mix(grain(cell), grain(cell + vec2(1, 0)), f.x);
    float b = mix(grain(cell + vec2(0, 1)), grain(cell + vec2(1, 1)), f.x);
    return mix(a, b, f.y);
}

// Groza, Part 2 §11 and TUSUR §3.6. Gradients of either sign let nearby
// glints converge and separate without changing the beat at a given range.
float driftFlecks(float radius, float receiverNoise) {
    float offset = 2.4 * beamNoise(vec2(radius / 54.0, 17.0))
                 + 0.36 * beamNoise(vec2(radius / 13.0, 83.0));
    float depth = 0.85 * min(1.0, u_driftRate / 0.5);
    float beat = 1.0 - depth * (0.5 - 0.5 * cos(6.2831853 * (u_driftPhase - offset)));

    // Outside the narrow flicker sector only the time average is visible.
    // Keep the outer end legible for fine steering. Thresholds are visual fits.
    float resolved = 1.0 - smoothstep(10.0, 18.0, u_driftRate);
    float visibility = resolved * mix(0.68, 1.0, smoothstep(0.0, 360.0, radius));
    float gain = mix(1.0 - 0.5 * depth, beat, visibility);
    float textureLevel = beamNoise(vec2(radius / 7.5, 41.0));
    // Lift bright Doppler crests above the grain and deepen the gaps.
    // Fade back to the original average as the beat becomes unresolved.
    float speckle = mix(0.15, 0.72, smoothstep(0.16, 0.84, textureLevel));
    float crest = smoothstep(0.18, 0.65, gain * speckle);
    speckle *= 1.0 + resolved * mix(-0.25, 0.28, crest);
    // Keep the 30 Hz grain visible through bloom, with mean gain near unity.
    float grainGain = mix(0.26, 1.74, smoothstep(0.16, 0.84, receiverNoise));
    // Bloom already lifts the gaps. Keep the extra pedestal small
    // so the beat survives at the brightness end stop.
    float washout = smoothstep(0.85, 1.0, u_driftBrightness);
    return mix(gain * speckle, 0.52, 0.035 * washout) * mix(grainGain, 1.0, 0.20 * washout);
}

void main() {
    vec2 p = v_uv * vec2(1024, 752) - vec2(512, 115);
    float radius = length(p);
    if (radius > 512.0) discard;

    float angle = degrees(atan(p.x, p.y));
    float lower = min(u_previousAngleDeg, u_sweepAngleDeg);
    float upper = max(u_previousAngleDeg, u_sweepAngleDeg);
    float nearest = clamp(angle, lower, upper);

    // Distance to the live beam and to the path it covered this frame.
    // The swept arc bridges successive dot positions even at low frame rates.
    float across = radius * radians(angle - u_sweepAngleDeg);
    float beamDist = abs(across);
    float pathDist = radius * radians(abs(angle - nearest));
    // About 70 ms of hot phosphor behind each moving range dot.
    // Arc length contracts on inner rings and as the antenna turns around.
    float behind = -across * sign(u_velocityDegPerSec);
    float tailLength = radius * radians(abs(u_velocityDegPerSec)) * 0.070;
    if (pathDist > 9.0 && (u_drift || behind <= 0.0 || behind >= tailLength)) discard;

    float markDist = 1024.0;
    float spot = 0.0;
    if (!u_drift) {
        for (int i = 0; i < 5; ++i) {
            if (arcs[i] > 0.0)
                markDist = min(markDist, abs(radius - arcs[i] * 509.0));
        }
        // Round leading cap, then a continuous taper into the thin stored arc.
        float motion = smoothstep(0.0, 15.0, tailLength);
        float age = clamp(behind / max(tailLength, 0.001), 0.0, 1.0);
        float width = mix(1.0, 0.73, motion);
        float head = length(vec2(beamDist, markDist / width));
        spot = 1.0 - smoothstep(2.2, 7.5, head);
        if (behind > 0.0 && age < 1.0) {
            float taper = width * mix(1.0, 0.16, smoothstep(0.0, 0.80, age));
            float tail = 1.0 - smoothstep(2.2, 7.5, markDist / taper);
            spot = max(spot, motion * tail * (1.0 - smoothstep(0.12, 1.0, age)));
        }
        // Only the live channel extends beyond this frame's swept sector.
        if (pathDist > 9.0) {
            fragColor = vec4(sym_brt * spot, 0.0, 0.0, 0.0);
            return;
        }
    }

    float line = 1.0 - smoothstep(0.6, 4.2, beamDist);
    // The blue channel gates both echoes and marks. Measure the feather in
    // pixels so the reveal follows the beam even at the outermost ring.
    float swept = 1.0 - smoothstep(0.5, 2.4, pathDist);
    // Receiver grain continues at 30 Hz even at the Doppler null.
    float tick = mod(floor(time * 30.0), 4096.0);
    vec2 seed = floor(1024.0 * vec2(grain(vec2(tick, 17)), grain(vec2(tick, 83))));
    float coarse = beamNoise(vec2(radius / 8.5, 0.25) + seed);
    float detail = beamNoise(vec2(radius / 2.55, across / 2.125) + seed.yx);
    float patchiness = smoothstep(0.24, 0.76, mix(coarse, detail, 0.35));
    if (u_drift) {
        float glint = line * driftFlecks(radius, mix(detail, coarse, 0.25));
        // Live glints also gate terrain returns. Only a faint trace persists.
        fragColor = vec4(0.009 * line + 0.46 * glint, 0.022, swept, 0.62 * glint);
        return;
    }

    // Sparse receiver noise follows the current line only. Keep it below
    // the white pulse threshold and out of the stored trace and echo glare.
    float fleck = smoothstep(0.76, 0.95, detail) * (0.25 + 0.75 * patchiness);
    float live = max(sym_brt * spot, 0.30 * line * fleck);
    float footprint = line * mix(0.72, 1.0, patchiness);

    // Keep the stored arc thin after bloom. Complementary weights on
    // adjacent rows or columns keep the line continuous between samples.
    float mark = 0.09 * (1.0 - smoothstep(0.1, 0.9, markDist));
    fragColor = vec4(live, sym_brt * mark, swept, footprint);
}
