#version 330 core
in vec2 v_uv;
out vec4 fragColor;

uniform sampler2D render_target;
uniform sampler2D u_core;
uniform bool u_vertical;
uniform float u_drive = 1.0;
uniform float u_overdrive = 0.0;
uniform bool u_scanTrail;
uniform float u_opacity = 1.0;
uniform float u_liveAngle; // degrees, same convention as the sweep pass
const float beamGlow = 0.5;
uniform float u_daylight = 0.0;
uniform float u_cockpit_light = 0.0;
// Eye XYZ, sun XYZ, sine/cosine of swivel, extension, visor removed, clear sun.
uniform float u_optics[11];

// Intersect the ray with a fitted glazing plane (dot(n, hit) = 1).
// Coordinates are metres relative to the stowed glass on the centreline.
vec3 pane(vec3 p, vec3 ray, vec3 n) {
    float t = (1.0 - dot(n, p)) / max(0.001, dot(n, ray));
    return p + t * ray;
}

float opening(vec2 uv, float feather) {
    vec2 d = abs(uv - 0.5);
    return 1.0 - smoothstep(0.5 - feather, 0.5 + feather, max(d.x, d.y));
}

// Symmetric approximations of the side, brow and outer windscreen panes
// in Cockpit_glass_out.obj. Keep the opaque roof and aft wall out of the sky.
float windows(vec3 p, vec3 ray, float feather) {
    p.x *= sign(ray.x);
    ray.x = abs(ray.x);
    vec3 side = pane(p, ray, vec3(1.0114, 0.7429, -0.3091));
    float v = (side.y - 0.06) / 0.375;
    float u = (side.z - 0.39 - 0.12 * v) / max(0.26, 0.47 - 0.14 * v);
    float light = opening(vec2(u, v), feather);
    vec3 brow = pane(p, ray, vec3(0.7532, 1.2648, -0.3895));
    light = max(light, opening(vec2((brow.x - 0.40) / 0.29, (brow.z - 0.29) / 0.17), feather));
    vec3 front = pane(p, ray, vec3(0.9008, 1.4437, -1.2354));
    v = (front.y - 0.13) / 0.35;
    u = (front.x - 0.21) / max(0.38, 0.55 - 0.13 * v);
    return max(light, opening(vec2(u, v), feather));
}

// The hood flares towards the observer. Project *incoming* light through
// its rim. The cockpit mesh already clips the observer's line of sight.
float rimDistance(vec2 p, vec3 ray) {
    vec2 hit = p + ray.xy * (0.120 / max(ray.z, 0.001));
    vec2 d = abs(hit + vec2(0.0, 0.0035)) - vec2(0.049, 0.0195);
    return length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0) - 0.012;
}

float throughHood(vec2 p, vec3 ray, float feather) {
    if (u_optics[9] > 0.5) return 1.0;
    return 1.0 - smoothstep(-feather, feather, rimDistance(p, ray));
}

// Approximate the cosine-weighted sky obscured by the four inner walls.
// The near lip casts a tight contact shadow over a broader cavity gradient.
float cavityLight(vec2 p) {
    vec2 gap = max(vec2(0.048, 0.034) - abs(p), vec2(0.0));
    vec2 wall = gap * inversesqrt(gap * gap + vec2(0.018 * 0.018));
    float lip = exp(-min(gap.x, gap.y) / 0.0035);
    return (0.36 + 0.64 * wall.x) * (0.36 + 0.64 * wall.y) * (1.0 - 0.55 * lip);
}

// Fixed bezel AO in backing coordinates. Fit the bowed walls and rounded
// corners of the 46-vertex opening in Groza_Screen, in millimetres.
float bezelAO(vec2 backing) {
    vec2 p = abs(backing * 1000.0);
    vec2 gap = vec2(47.65, 34.18) - p - vec2(0.0021, 0.0020) * p.yx * p.yx;
    vec2 corner = max(vec2(5.5) - gap, vec2(0.0));
    float distanceIn = max(0.0, max(5.5, min(gap.x, gap.y)) - length(corner));
    float contact = exp(-distanceIn / 2.4);
    vec2 walls = exp(-max(gap, vec2(0.0)) / 9.0);
    return min(0.86, 0.49 * contact + 0.32 * (walls.x + walls.y));
}

// Diffuse light, specular light, backing shadow and warm cabin contribution.
vec4 faceLight() {
    vec3 axis = vec3(0.0, -0.999609, -0.027948);
    float s = u_optics[6], c = u_optics[7];
    mat3 swivel = mat3(c) + (1.0 - c) * outerProduct(axis, axis)
                + s * mat3(0.0, axis.z, -axis.y, -axis.z, 0.0, 0.0, axis.y, 0.0, 0.0);
    mat3 face = swivel * mat3(1,0,0, 0,0.979158,-0.203098, 0,0.203098,0.979158);
    vec3 centre = vec3(-0.023148, -0.170755, -0.181483)
                + swivel * vec3(-0.000052, 0.170755, 0.181483)
                + u_optics[8] * vec3(0.0, 0.045944, 0.248645);
    vec3 eye = vec3(u_optics[0], u_optics[1], u_optics[2]);
    vec3 sun = vec3(u_optics[3], u_optics[4], u_optics[5]);
    // Fit to Groza_Screen UVs including the bottom margin. Intersect the
    // sightline with the glass 1.227 mm forward, leaving echo UVs untouched.
    vec2 p = v_uv * vec2(0.0990173, 0.0727074) - vec2(0.0489072, 0.0337383);
    vec3 view = transpose(face) * (eye - centre) - vec3(p, -0.001227);
    if (view.z <= 0.0) return vec4(0.0);
    // Keep contact shading on the backing as the observer moves.
    vec2 backing = p - view.xy * (0.001227 / view.z);
    float ao = bezelAO(backing);
    // Removing the deep hood leaves only a shallow retaining lip.
    float bezelShadow = 0.72 * ao * sqrt(ao);
    float ambient = mix(cavityLight(backing), 1.0 - bezelShadow, u_optics[9]);
    p += view.xy * (0.001227 / view.z);
    vec3 hit = centre + face * vec3(p, 0.0);
    // Optical curvature of the tube behind the flat engraved cover.
    // Only bend the reflected ray. Keep the beam and shadow in screen space.
    vec3 normal = normalize(vec3(p / 0.32, 1.0));
    vec3 incident = normalize(view);
    vec3 reflected = reflect(-incident, normal);
    vec3 localSun = transpose(face) * sun;
    float direct = u_optics[10] * max(localSun.z, 0.0) * throughHood(backing, localSun, 0.002);
    if (direct > 0.0) direct *= windows(hit, sun, 0.035);
    // At most seated eye positions the mirror ray hits the dark inner
    // hood. Within its opening the cabin is dimmer than the windows.
    float rim = rimDistance(p, reflected);
    float aperture = mix(1.0 - smoothstep(-0.022, 0.022, rim), 1.0, u_optics[9]);
    // A mirror ray missing the opening sees the lit lip fading into the
    // dark rubber lining. The highlight travels with the reflected rim.
    vec3 ray = face * reflected;
    float lining = 0.025 + 0.16 * exp(-max(rim, 0.0) / 0.034);
    // Broad off-axis skylight scattered by the side lips. The far lip
    // brightens as the observer moves towards the opposite seat.
    float side = smoothstep(0.10, 0.68, abs(ray.x));
    float haze = side * (0.23 + 0.34 * smoothstep(-0.3, 0.35, ray.y));
    // The uncovered pane already has X-Plane glass reflections. Reduce
    // the uniform cabin fill while retaining directional window glints.
    float cabin = (0.21 + 0.16 * smoothstep(-0.15, 0.45, ray.y))
                * mix(1.0, 0.24, u_optics[9]);
    float warm = mix(lining, cabin, aperture);
    if (aperture > 0.0) cabin += windows(hit, ray, 0.12);
    float fresnel = 1.0 + 24.0 * pow(max(0.0, 1.0 - dot(incident, normal)), 5.0);
    float specular = fresnel * mix(lining, cabin, aperture);
    float glint = smoothstep(0.997, 0.99996, dot(reflected, localSun));
    // The deep hood usually excludes the panes altogether. Approximate
    // indirect light from the upper cabin as a broad source at the rim.
    // It casts a soft shadow even when the sun itself is behind the case.
    vec3 upperCabin = transpose(face) * (vec3(0.0, 0.44, 1.0) - centre);
    float indirect = throughHood(backing, upperCabin, 0.043);
    float bounce = ambient * mix(0.035 + 0.095 * indirect, 0.18, u_optics[9]);
    // The white backing is a separate, externally lit mesh. Suppressing
    // glare alone leaves it exposed even deep inside the hood. Fade this
    // correction out at twilight and wherever direct rays clear the rim.
    float hoodShadow = 1.0 - ambient * mix(0.32, 0.64, indirect);
    // now it counts internal dynamic lighting
    // Natural daylight illumination.
    float daylightExposure =
        smoothstep(0.0, 0.24, u_daylight);

    // Sunlight clearing the hood opening suppresses its corresponding shadow.
    daylightExposure *=
        (1.0 - smoothstep(0.0, 0.12, direct));

    // Cockpit dynamic illumination.
    float cockpitExposure =
        smoothstep(0.0, 0.35, u_cockpit_light);

    // Combine the independent illumination sources.
    float aoExposure = 1.0 -
        (1.0 - daylightExposure) *
        (1.0 - cockpitExposure);

    // Final artificial AO shadow.
    float shadow = mix(hoodShadow, bezelShadow, u_optics[9])
                 * aoExposure;
    float total = specular + haze + 2.5 * direct * glint;
    float diffuse = bounce + 3.4 * direct;
    float warmShare = 0.63 * warm / max(0.63 * total + 0.11 * diffuse, 0.001);
    // The device blends over the opaque backing. As coverage increases at
    // the lip, let it mask the backing without painting in blue skylight.
    // The glass OBJ still supplies the actual surface reflections.
    float rimMask = mix(smoothstep(0.35, 0.85, ao), smoothstep(0.025, 0.36, ao), u_optics[9]);
    float transmission = exp(-6.0 * ao * mix(rimMask, 1.0, u_optics[9]));
    warmShare = mix(warmShare, 0.28, rimMask);
    return vec4(u_daylight * transmission * vec2(diffuse, total), shadow, warmShare);
}

// Emission stores the low byte of green in blue. The horizontal pass
// instead stores three square-root encoded blur channels for the vertical pass.
vec3 readTap(vec2 uv) {
    vec4 tap = texture(render_target, uv);
    if (u_vertical) return tap.rgb * tap.rgb;
    // Soften the dots' contribution to bloom only. Alpha preserves the
    // live echo underneath, and faint receiver grain keeps its normal glow.
    if (u_scanTrail) {
        // Spread extra light only where the moving beam hits a return.
        float echoGlow = min(1.0, 1.85 * tap.a);
        tap.r = max(echoGlow, tap.r - 0.80 * max(tap.r - 0.10, 0.0));
    }
    tap.g += tap.b / 255.0;
    return tap.rgb;
}

// Stationary sub-code dither preserves mean light below one RGBA8 step.
// Each row and column visits all 256 thresholds. No time-varying noise.
vec4 quantize(vec4 color) {
    ivec2 px = ivec2(gl_FragCoord.xy);
    int index = (px.x * 97 + px.y * 151) & 255;
    return floor(color * 255.0 + (float(index) + 0.5) / 256.0) / 255.0;
}

vec4 composite(vec3 emission, float opacity, vec4 light) {
    float reflection = 1.0 - exp(-0.11 * light.x - 0.63 * light.y);
    float coverage = max(emission.r, max(emission.g, emission.b)) * opacity;
    float alpha = mix(mix(coverage, 1.0, light.z), 1.0, reflection);
    // Cancel the device brightness boost for passive reflections only.
    vec3 tint = mix(vec3(0.86, 0.95, 1.0), vec3(1.36, 1.09, 1.0), light.w);
    vec3 reflected = tint / (1.0 + 3.0 * u_overdrive);
    // Round passive light and coverage together, without the repeating
    // threshold pattern. Keep sub-code dithering for faint CRT returns.
    vec4 color = vec4(mix(emission * u_drive, reflected, reflection), alpha);
    if (coverage <= 0.0) return floor(color * 255.0 + 0.5) / 255.0;
    return quantize(color);
}

// In scan mode only echoes drive projected glare. Red also contains range dots.
float flareSource(vec2 uv) {
    vec4 source = textureLod(u_core, uv, 0.0);
    if (u_scanTrail) return source.a;
    return max(source.a, u_overdrive * smoothstep(0.045, 0.38, source.r));
}

void main() {
    vec4 light = vec4(0.0);
    if (u_vertical) {
        if (u_daylight > 0.0 || u_cockpit_light > 0.0)
            light = faceLight();
        if (u_opacity <= 0.0 || u_drive <= 0.0) {
            // At twilight a single rounded RGB step can light the idle scope
            // at full device gain. Fade reflections but keep the hood shadow.
            light.xy *= smoothstep(0.0, 0.18, u_daylight);
            fragColor = composite(vec3(0.0), 0.0, light);
            return;
        }
    }
    // A separable Gaussian spreads the light beyond the thin range marks.
    // Red and green hold the fast beam and persistent returns respectively.
    // Linear filtering at half pixels combines two adjacent taps per sample.
    const float weight[11] = float[](0.053526, 0.104932, 0.096008, 0.081812, 0.064930, 0.047995,
                                     0.033041, 0.021185, 0.012651, 0.007036, 0.003645);
    // A tighter Gaussian softens the edges of echoes and range marks.
    // Reuse the halo samples and carry the horizontal result in blue.
    const float softWeight[5] = float[](0.186570, 0.292534, 0.099178, 0.014153, 0.000850);
    vec2 stepUV = (u_vertical ? vec2(0, 1) : vec2(1, 0)) / vec2(textureSize(render_target, 0));
    vec3 center = readTap(v_uv);
    vec2 halo = center.rg * weight[0];
    float soft = (u_vertical ? center.b : center.g) * softWeight[0];
    for (int i = 1; i <= 10; ++i) {
        vec2 offset = stepUV * (2.0 * float(i) - 0.5);
        vec3 pair = readTap(v_uv + offset) + readTap(v_uv - offset);
        halo += pair.rg * weight[i];
        if (i < 5) soft += (u_vertical ? pair.b : pair.g) * softWeight[i];
    }
    if (!u_vertical) {
        fragColor = quantize(vec4(sqrt(vec3(halo, soft)), 1.0));
        return;
    }

    // Keep the core yellow-green. The surrounding phosphor stays greener
    // and fades into black without lifting the unswept part of the scope.
    vec4 core = texture(u_core, v_uv);
    core.g += core.b / 255.0;
    vec2 origin = vec2(512.0, 115.0);
    vec2 sizePx = vec2(textureSize(u_core, 0));
    vec2 p = v_uv * sizePx - origin;
    float daylight = smoothstep(0.0, 0.85, u_daylight);
    float pulse = smoothstep(0.45, 0.95, core.r);
    // Only the phosphor image gets the soft focus.
    // The persistent image is already tone mapped. Linear optical weights
    // preserve the same decay for a point, a thin arc and a broad return.
    float direct = 0.65 * mix(core.g, soft, 0.70);
    float scatter = 0.35 * halo.g;
    float dim = max(0.0, 1.0 - u_opacity / 0.80);
    scatter += dim * dim * dim * 0.36 * max(halo.g - soft, 0.0);
    float trail = direct + scatter;

    // Apply the original shoulder only to the instantaneous beam. Blend
    // into the remaining headroom above the displayed trail.
    float spot = 3.8 * core.r + (u_scanTrail ? 3.0 * core.a : 0.0);
    float liveHalo = beamGlow * (1.65 + 8.5 * dim * dim * dim / (1.0 + 5.0 * spot)) * halo.r;
    float live = 1.0 - exp(-spot - liveHalo - 1.2 * pulse);
    live = 2.5 * live / (1.0 + 1.5 * live);
    // Lift swept echoes and thin arcs after decay. Fade the extra gain
    // out under the live beam so its peaks retain their contrast.
    float gain = 4.5 * daylight;
    if (u_scanTrail)
        gain += (1.0 + gain) * 1.25 * (1.0 - smoothstep(0.0, 0.65, live));
    float visibleTrail = trail * (1.0 + gain) / (1.0 + gain * trail);
    float intensity = mix(visibleTrail, 1.0, live);
    vec3 tint = mix(vec3(0.57, 1.0, 0.14), vec3(0.73, 1.0, 0.24),
                    (direct + spot) / max(0.000001, trail + spot + liveHalo));
    vec3 rgb = mix(tint, vec3(0.97, 1.0, 0.70), 0.35 * pulse) * intensity;

    float hot = 0.0;
    float flare = max(daylight, u_overdrive);
    float glare = beamGlow * flare;
    if (flare > 0.0) {
        // Let the real backing show through weak echoes first. Glare is
        // independent of CRT emission and never feeds back into history.
        float veil = light.x + light.y;
        // Retain glare on the image without washing out faint returns.
        rgb /= 1.0 + veil * mix(1.15, 0.30, live);

        vec2 axis = vec2(sin(radians(u_liveAngle)), cos(radians(u_liveAngle)));
        float along = dot(p, axis);
        float across = abs(dot(p, vec2(axis.y, -axis.x)));

        // Only strong local peaks lighten the core. The projected centre
        // samples below drive the soft green halo exclusively.
        hot = 0.35 * flare * smoothstep(0.55, 1.0, u_scanTrail ? core.a : core.r);
        if (along > 0.0 && along < 512.0 && across < 112.0) {
            vec2 uv = (origin + along * axis) / sizePx;
            vec2 stepUV = axis / sizePx;
            float echo = flareSource(uv);
            float diffuse = echo * 0.4;
            for (int i = 1; i <= 3; ++i) {
                vec2 d = stepUV * (float(i) * 2.5);
                diffuse += 0.1 * (flareSource(uv + d) + flareSource(uv - d));
            }
            // Compensate for the device's 4x peak drive in the lateral
            // glare only. Keep strong glints close to the sweep at high power.
            float width = mix(14.0, 39.0, diffuse) * mix(1.0, 0.36, u_overdrive);
            float skirt = across / width;
            float glow = glare * diffuse * exp(-skirt * skirt) / (1.0 + 3.0 * u_overdrive);
            glow *= 1.0 - smoothstep(90.0, 112.0, across);
            rgb = mix(rgb, max(rgb, vec3(0.77, 1.0, 0.33)), glow);
        }

        float glow = glare * (1.0 - exp(-10.0 * halo.r));
        rgb = mix(rgb, max(rgb, vec3(0.73, 1.0, 0.27)), glow);
        rgb = mix(rgb, vec3(1.0, 1.0, 0.89), hot);
    }
    // Alpha holds only the live beam times return strength. Lift its
    // core after glare so bright terrain cannot wash the sweep back to green.
    float hit = u_scanTrail ? smoothstep(0.02, 0.55, core.a) : 0.0;
    rgb = mix(rgb, vec3(1.0, 1.0, 0.90), 0.96 * hit);
    hot = max(hot, 0.85 * hit);
    // Only the tube coverage follows the knob, including the hot core.
    float opacity = mix(u_opacity, sqrt(u_opacity), hot);
    fragColor = composite(rgb, opacity, light);
}
