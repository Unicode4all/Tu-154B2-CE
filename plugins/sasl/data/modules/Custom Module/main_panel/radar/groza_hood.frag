//  This shader imitates illumination of the hood insides. It allows greater control over illumination
// And it doesn't unexpectedly spill behind

#version 330 core
in vec2 v_uv;
out vec4 fragColor;

uniform float u_angle, u_spot, u_left, u_right;

uniform sampler2D u_emission;

// Integrate the current line, excluding packed persistence in green/blue.
// Spread the samples so one bright range mark cannot flash the whole floor.
float beamPower(vec2 axis) {
    float total = 0.0;
    for (int i = 0; i < 16; ++i) {
        vec2 pixel = vec2(512.0, 115.0) + axis * (50.0 + 29.0 * float(i));
        total += textureLod(u_emission, pixel / vec2(1024, 752), 0.0).r;
    }
    return 1.0 - exp(-4.0 * total / 16.0);
}

void main() {
    // Side walls use azimuth. Unwrap the floor by width instead so its
    // centre is continuous across the -180/+180 degree angle seam.
    bool floorUV = v_uv.x > 0.65;
    float depth = 296.0 + 144.0 * v_uv.y;
    float x = (v_uv.x - 0.825) * 360.0;
    float y = -9.2 + 0.00195 * x * x - 0.09 * max(330.0 - depth, 0.0);
    float angle = floorUV ? degrees(atan(x, y)) : (v_uv.x - 0.32) * 400.0;
    vec2 d = vec2((angle - u_angle) / 8.0, (depth - 342.0) / 11.0);
    float r2 = dot(d, d);
    float core = exp(-r2);
    float halo = exp(-0.15 * r2);
    float wash = mix(u_left, u_right, smoothstep(-65.0, 65.0, angle));
    float edge = smoothstep(304.0, 320.0, depth) * (1.0 - smoothstep(365.0, 407.0, depth));
    float bounce = 0.10 * wash;
    if (floorUV) {
        vec2 axis = vec2(sin(radians(u_angle)), cos(radians(u_angle)));
        float power = beamPower(axis);
        float reach = clamp((depth - 308.0) / 95.0, 0.0, 1.0);
        // The extended source softens and displaces the cap shadow away
        // from the live line. Scattered phosphor light fills the penumbra.
        float centre = -axis.x * (7.0 + 20.0 * reach) / max(0.65, axis.y);
        float distanceMM = abs(x - centre);
        float shadow = 1.0 - smoothstep(2.4 + reach, 5.5 + 6.0 * reach, distanceMM);
        float floorWeight = 1.0 - smoothstep(26.0, 43.0, abs(x));
        float fill = 0.05 * (u_left + u_right) + u_spot * (0.008 + 0.045 * power);
        float contrast = 0.38 + 0.58 * power;
        bounce = mix(bounce, fill * (1.0 - contrast * shadow), floorWeight);
    }
    float energy = edge * (u_spot * (0.72 * core + 0.28 * halo) + bounce);
    float alpha = 0.82 * sqrt(clamp(energy, 0.0, 1.0));
    fragColor = vec4(vec3(0.79, 1.0, 0.36) * alpha, alpha);
}
