#version 330 core
in vec2 v_uv;
out vec4 fragColor;

uniform sampler2D render_target;
uniform sampler2D u_prev;
uniform sampler2D u_beam;
uniform float u_clock;
uniform float u_dt;
uniform float u_angle;
uniform float u_from;
uniform float u_logLevel[7];

// Log-linear segments in emitted light. Continue down to black after 6 s.
float level(float age) {
    int i = min(5, int(age));
    float logY = mix(u_logLevel[i], u_logLevel[i+1], min(age - float(i), 1.0));
    return exp2(logY - max(age - 6.0, 0.0) * 1.10730936);
}

// The old bloom shoulder for a uniform patch, applied once at deposition.
float mapped(float drive) {
    float x = 1.0 - exp(-3.0 * drive);
    return 2.5 * x / (1.0 + 1.5 * x);
}

void main() {
    // All reads are 1:1. R = peak drive, G + high nibble of B = hit time
    // in 1/256 s ticks. Low nibble + A = square-root encoded luminance.
    vec4 old = round(texelFetch(u_prev, ivec2(gl_FragCoord.xy), 0) * 255.0);
    float hit = old.g * 16.0 + floor(old.b / 16.0);
    float now = round(u_clock * 256.0);
    // Unwrap relative to the preceding draw, even across a long frame.
    float before = round((u_clock - u_dt) * 256.0);
    float age = (mod(before - hit, 4096.0) + now - before) / 256.0;
    float peak = u_dt < 0.0 || u_dt >= 15.0 || age >= 15.0 ? 0.0 : old.r / 255.0;
    float y = peak > 0.0 ? mapped(peak) * level(age) : 0.0;

    vec4 beam = texture(u_beam, v_uv);
    float fresh = round(max(texture(render_target, v_uv).r, beam.g) * beam.b * 255.0) / 255.0;
    if (fresh > 0.0) {
        vec2 p = v_uv * vec2(1024, 752) - vec2(512, 115);
        float travel = u_angle - u_from;
        float fraction = abs(travel) < 0.00001 ? 0.0 :
            clamp((u_angle - degrees(atan(p.x, p.y))) / travel, 0.0, 1.0);
        float ticks = round(max(u_dt, 0.0) * fraction * 256.0);
        float deposit = mapped(fresh) * level(ticks / 256.0);
        if (deposit >= y && ticks < 3840.0) {
            peak = fresh;
            hit = mod(now - ticks, 4096.0);
            y = deposit;
        }
    }
    float code = round(sqrt(y) * 4095.0);
    fragColor = vec4(peak, floor(hit / 16.0) / 255.0,
                     (mod(hit, 16.0) * 16.0 + floor(code / 256.0)) / 255.0,
                     mod(code, 256.0) / 255.0);
}
