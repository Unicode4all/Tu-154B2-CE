#version 330 core
in vec2 v_uv;
out vec4 fragColor;

uniform sampler2D u_scale;
uniform sampler2D u_cabin;
uniform sampler2D u_relief;
uniform sampler2D u_light;
uniform float u_drive;
uniform float u_daylight;
// Eye XYZ, cockpit RGB, swivel sine/cosine, extension and visor state.
uniform float u_optics[10];

// A filtered silhouette spreads light just beyond the rims. Linear texture
// filtering combines adjacent texels at the fractional sample positions.
float blurredScale(vec2 stepUV, float center) {
    vec2 x = vec2(stepUV.x, 0.0);
    vec2 y = vec2(0.0, stepUV.y);
    float sides = textureLod(u_scale, v_uv + x, 0.0).a
                + textureLod(u_scale, v_uv - x, 0.0).a
                + textureLod(u_scale, v_uv + y, 0.0).a
                + textureLod(u_scale, v_uv - y, 0.0).a;
    float corners = textureLod(u_scale, v_uv + x + y, 0.0).a
                  + textureLod(u_scale, v_uv + x - y, 0.0).a
                  + textureLod(u_scale, v_uv - x + y, 0.0).a
                  + textureLod(u_scale, v_uv - x - y, 0.0).a;
    return (4.0 * center + 2.0 * sides + corners) / 16.0;
}

vec3 glassRandom(vec2 cell) {
    vec3 h = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
    h += dot(h, h.yzx + 33.33);
    return fract((h.xxy + h.yzz) * h.zyx);
}

// Keep the soft footprint inside its cell so no neighbour lookups are needed.
// Small grains cover only a fraction of a texel and scatter less light.
float dust(vec2 pos, float pitch, float size) {
    vec2 cell = floor(pos / pitch);
    vec3 rnd = glassRandom(cell + vec2(37.0, 91.0));
    float radius = size * (0.32 + 0.68 * rnd.z * rnd.z);
    float extent = radius + 0.75;
    vec2 delta = pos - (cell + 0.5) * pitch - (rnd.xy - 0.5) * (pitch - 2.0 * extent);
    float coverage = 1.0 - smoothstep(max(0.0, radius - 0.75), extent, length(delta));
    return coverage * min(1.0, radius * radius) * smoothstep(0.24, 0.88, rnd.z);
}

// Fixed in glass space. Each wiping pass leaves occasional groups of
// parallel tracks. The small scuffs have independent directions.
vec2 scratch(vec2 pos, float pitch, vec2 toLight, vec2 halfXY, float wipe) {
    vec2 cell = floor(pos / pitch);
    vec3 rnd = glassRandom(cell);
    vec3 detail = fract(rnd.yzx * vec3(19.73, 23.41, 31.17));
    float depth = smoothstep(0.18, 0.96, detail.x);
    vec2 center = (cell + 0.5) * pitch;
    float halfLen = pitch * (0.075 + 0.33 * rnd.z * rnd.z);
    vec2 offset = (rnd.xy - 0.5) * (pitch - 2.0 * halfLen - 4.0);

    // Tangent to a broad circular wipe, with some scatter between strokes.
    vec2 radial = center - vec2(840.0, -180.0);
    float radius = max(length(radial), 180.0);
    float angle = mix(3.141593, 0.52, wipe) * (detail.z - 0.5);
    vec2 axis = vec2(cos(angle), sin(angle));
    if (wipe > 0.0)
        axis = mat2(radial.y, -radial.x, radial.x, radial.y) * axis / radius;
    vec2 local = pos - center - offset;
    float x = dot(local, axis);
    float t = x / halfLen;
    float y = dot(local, vec2(-axis.y, axis.x)) + wipe * 0.5 * x * x / radius;

    // Uneven contact breaks up the reflected line without temporal noise.
    float phase = detail.y * 100.0;
    float contact = 0.64 + 0.24 * sin(0.31 * x + phase) + 0.12 * sin(1.37 * x + phase);
    float line = (1.0 - smoothstep(0.0, 0.85 + 0.48 * depth, abs(y)))
               * (1.0 - smoothstep(0.28, 1.0, abs(t))) * contact;
    if (wipe > 0.0) {
        float gap = 2.0 + 3.5 * rnd.y;
        float companion = 1.0 - smoothstep(0.0, 1.05, abs(y - gap));
        line += 0.48 * companion * smoothstep(0.25, 0.8, detail.y)
              * (1.0 - smoothstep(0.1, 0.66, abs(t + 0.21)))
              * (1.0 - 0.65 * contact);
    }
    // Broad, uniform light has no preferred direction. At the edge of a
    // bright patch, scratches pointing towards it catch more of the light.
    float alignment = dot(axis, toLight);
    float crt = 0.675 + 0.65 * (alignment * alignment - 0.5 * dot(toLight, toLight));
    // A groove scatters across its tangent. Its facets face the half-vector
    // when the eye and the broad cabin source lie across the same groove.
    vec2 tangent = axis - wipe * (x / radius) * vec2(-axis.y, axis.x);
    float along = dot(tangent, halfXY);
    float reflection = 0.14 + 0.86 * exp(-42.0 * along * along);
    return line * depth * vec2(crt, reflection);
}

// Same glass pose and upper-cabin source as faceLight in groza_bloom.
// Already on the glass quad, so no CRT-to-glass parallax correction here.
vec3 cabinLight(vec2 screen, out vec2 halfXY, out vec3 front) {
    vec3 axis = vec3(0.0, -0.999609, -0.027948);
    float s = u_optics[6], c = u_optics[7];
    mat3 swivel = mat3(c) + (1.0 - c) * outerProduct(axis, axis)
                + s * mat3(0.0, axis.z, -axis.y, -axis.z, 0.0, 0.0, axis.y, 0.0, 0.0);
    mat3 face = swivel * mat3(1,0,0, 0,0.979158,-0.203098, 0,0.203098,0.979158);
    vec3 centre = vec3(-0.023148, -0.170755, -0.181483)
                + swivel * vec3(-0.000052, 0.170755, 0.181483)
                + u_optics[8] * vec3(0.0, 0.045944, 0.248645);
    vec3 eye = vec3(u_optics[0], u_optics[1], u_optics[2]);
    vec2 p = screen * vec2(0.0990173, 0.0727074) - vec2(0.0489072, 0.0337383);
    vec3 view = transpose(face) * (eye - centre) - vec3(p, 0.0);
    vec3 source = transpose(face) * (vec3(0.0, 0.44, 1.0) - centre);
    halfXY = normalize(normalize(view) + normalize(source)).xy;
    vec2 hit = p + source.xy * (0.120 / max(source.z, 0.001));
    vec2 d = abs(hit + vec2(0.0, 0.0035)) - vec2(0.049, 0.0195);
    float rim = length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0) - 0.012;
    float indirect = 1.0 - smoothstep(-0.043, 0.043, rim);
    float exposure = mix(0.035 + 0.095 * indirect, 0.52, u_optics[9]);
    vec3 tint = clamp(vec3(u_optics[3], u_optics[4], u_optics[5]), 0.0, 1.0);
    // Reflect the eye ray off the curved inner face. The engraved cover
    // stays in glass UVs. Only the sampled region of the bake moves.
    front = vec3(0.0);
    if (u_daylight > 0.0 && view.z > 0.0) {
        vec3 ray = reflect(-normalize(view), normalize(vec3(p / 0.26, 1.0)));
        vec3 direction = face * ray;
        // Intersect a cabin plane 1.25 m behind the stowed probe. This
        // accounts for the glass position as well as rotation and extension.
        vec3 origin = centre + face * vec3(p, 0.0) - vec3(-0.0232, 0.0, 0.0);
        vec3 forward = vec3(0.0, 0.25, 0.968246);
        vec3 up = vec3(0.0, 0.968246, -0.25);
        float depth = dot(direction, forward);
        float travel = (1.25 - dot(origin, forward)) / max(depth, 0.05);
        vec3 point = origin + direction * travel;
        // Match the projection in tools/bake_cabin.py. Fade off-camera
        // rays before the edge rather than wrapping the opposite window.
        vec2 ndc = vec2(point.x, dot(point, up)) / (1.25 * vec2(2.0, 1.375));
        float border = max(abs(ndc.x), abs(ndc.y));
        float visible = (1.0 - smoothstep(0.86, 1.0, border)) * step(0.05, depth);
        vec2 uv = clamp(0.5 + 0.5 * ndc, vec2(0.002), vec2(0.998));
        vec3 cabin = textureLod(u_cabin, uv, 0.0).rgb;
        float value = dot(cabin, vec3(0.30, 0.59, 0.11));
        float transmission = mix(0.085, 1.0, u_optics[9]);
        front = mix(vec3(value), cabin, 0.4) * vec3(0.56, 0.46, 0.41)
              * (u_daylight * transmission * visible);
        if (u_drive <= 0.0) front *= smoothstep(0.0, 0.18, u_daylight);
    }
    return tint * exposure * step(0.0, view.z);
}

void main() {
    // Map the engraved quad to the CRT, independently of the observer.
    vec2 quad = (v_uv - vec2(0.00150064, 0.00150416)) / vec2(0.99699881, 0.68610784);
    vec2 screen = mix(vec2(0.02875214, 0.02919130), vec2(0.95670505, 0.89886493), quad);
    if (screen.y >= 1.0) discard;
    float brightness = u_drive > 0.0 ? textureLod(u_light, screen, 0.0).r : 0.0;
    vec2 halfXY;
    vec3 front;
    vec3 ambient = cabinLight(screen, halfXY, front);
    if (brightness < 0.002 && u_daylight <= 0.0 && max(ambient.r, max(ambient.g, ambient.b)) < 0.002) discard;

    float marking = textureLod(u_scale, v_uv, 0.0).a;
    vec2 texel = 1.0 / vec2(textureSize(u_scale, 0));
    vec2 toLight = vec2(0.0);
    vec3 light = vec3(0.0);
    if (brightness >= 0.002) {
        // The local gradient points towards nearby emitters. Let opposing
        // sources cancel and soften the direction on uniformly lit areas.
        vec2 dx = vec2(4.0 / 1024.0, 0.0);
        vec2 dy = vec2(0.0, 4.0 / 752.0);
        vec2 gradient = vec2(textureLod(u_light, screen + dx, 0.0).r - textureLod(u_light, screen - dx, 0.0).r,
                             textureLod(u_light, screen + dy, 0.0).r - textureLod(u_light, screen - dy, 0.0).r);
        toLight = gradient * inversesqrt(dot(gradient, gradient) + 0.0025);

        // Subtract the upward reflection bias baked into GrozaGlass_NML.
        // Only local relief should brighten an engraved edge.
        vec2 tilt = textureLod(u_relief, v_uv, 0.0).rg - vec2(128, 141) / 255.0;
        float bevel = smoothstep(3.0, 16.0, length(tilt) * 255.0);
        float facing = dot(tilt, toLight) * inversesqrt(max(dot(tilt, tilt), 0.0001));
        float edge = bevel * smoothstep(0.0, 0.5, marking) * (1.0 - smoothstep(0.90, 1.0, marking));
        float blur = mix(blurredScale(1.5 * texel, marking), blurredScale(3.5 * texel, marking), 0.35);
        float halo = 4.0 * blur * (1.0 - blur);
        vec3 core = vec3(0.72, 1.0, 0.23) * (0.65 * edge * (0.75 + 0.25 * facing));
        vec3 glow = vec3(0.45, 1.0, 0.08) * (0.18 * halo);
        light = (core + glow) * brightness;
    }
    if (marking < 1.0) {
        vec2 glass = v_uv / texel;
        vec2 wear = scratch(glass, 29.0, toLight, halfXY, 0.0)
                  + scratch(glass + vec2(19, 37), 72.0, toLight, halfXY, 1.0)
                  + scratch(glass + vec2(63, 11), 158.0, toLight, halfXY, 1.0);
        // Settled grains scatter in every direction, unlike the grooves.
        float grains = dust(glass, 13.0, 0.88)
                     + dust(glass + vec2(7, 23), 47.0, 1.65);
        wear = (wear + grains * vec2(0.64, 0.42)) * (1.0 - marking);
        if (brightness > 0.008) {
            vec3 tint = mix(vec3(0.43, 1.0, 0.07), vec3(0.66, 1.0, 0.18), brightness);
            light += tint * (0.54 * wear.x * mix(0.55, 1.0, brightness) * brightness);
        }
        ambient *= wear.y;
    } else {
        ambient = vec3(0.0);
    }
    light = light * u_drive + ambient + front * (1.0 - 0.38 * marking);
    fragColor = vec4(light, max(light.r, max(light.g, light.b)));
}
