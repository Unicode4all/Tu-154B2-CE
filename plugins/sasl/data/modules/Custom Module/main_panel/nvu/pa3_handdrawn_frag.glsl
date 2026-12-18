#version 330 core

// Hand-drawn schematic map effect
// Simulates a Soviet aviation navigator's route chart drawn with pencils and
// a straight-edge ruler: cream paper grain, pencil stroke texture, ruler-line
// wobble, and subtle aging.

in  vec2 v_uv;
out vec4 frag_color;

uniform sampler2D tex;
uniform vec2  tex_size   = vec2(2048.0, 2048.0);
uniform float lam_enable = 1.0;   // 0.0 = off, 1.0 = full laminate sheen

// ── Noise primitives ────────────────────────────────────────────────────────

float hash(vec2 p) {
    p = fract(p * vec2(127.1, 311.7));
    p += dot(p, p + 19.19);
    return fract(p.x * p.y);
}

// Smooth value noise
float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);          // smoothstep
    return mix(
        mix(hash(i),              hash(i + vec2(1,0)), f.x),
        mix(hash(i + vec2(0,1)), hash(i + vec2(1,1)), f.x),
        f.y);
}

// fBm: layered noise
float fbm(vec2 p) {
    float v = 0.0, a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * vnoise(p);
        p  = p * 2.07 + vec2(3.71, 1.93);
        a *= 0.5;
    }
    return v;    // not normalised – caller adjusts
}

// ── Main ────────────────────────────────────────────────────────────────────

void main() {
    vec2 px = v_uv * tex_size;   // pixel coordinate in texture space

    // ── 1. UV displacement – ruler-drawn line wobble ──────────────────────
    //
    // A real ruler line is nearly straight.  We add low-frequency lateral
    // displacement (≈1-2 px) to simulate the ruler shifting slightly across
    // the paper, plus a tiny high-frequency tremor.

    float wobble_lo = 1.6;       // px, low-frequency (ruler drift)
    float wobble_hi = 0.35;      // px, high-frequency (hand tremor)

    vec2 disp = vec2(
        fbm(px * 0.007 + vec2(0.0,  5.3)) - 0.5,
        fbm(px * 0.007 + vec2(8.2,  0.0)) - 0.5
    ) * wobble_lo;

    disp += vec2(
        vnoise(px * 0.55 + vec2(12.7, 0.0)) - 0.5,
        vnoise(px * 0.55 + vec2( 0.0, 7.3)) - 0.5
    ) * wobble_hi;

    vec2 uv_d = clamp((px + disp) / tex_size, 0.0, 1.0);
    vec4 src  = texture(tex, uv_d);

    // ── 2. Paper texture ──────────────────────────────────────────────────
    //
    // Aged Soviet-era cream paper with fine fibrous grain and slow colour
    // patches (yellowing/foxing).

    float grain =
        vnoise(px * 5.8)  * 0.028 +   // fine grain
        vnoise(px * 2.1)  * 0.018 +   // medium fibre
        fbm(px * 0.22)    * 0.025;    // coarse wash

    float yellowing = fbm(px * 0.035) * 0.9;   // 0..~0.9, not normalised
    vec3  paper = vec3(0.925, 0.905, 0.860)
                - vec3(grain)
                + vec3(0.012,  0.006, -0.014) * yellowing;

    // ── 3. Ink / pencil detection ─────────────────────────────────────────
    //
    // We compare source luminance to the background (≈0.905) and measure how
    // much darker it is – that is the "ink coverage".

    float lum = dot(src.rgb, vec3(0.299, 0.587, 0.114));
    float ink = clamp((0.905 - lum) / 0.40, 0.0, 1.0);
    ink = pow(ink, 0.75);    // gamma: keeps thin lines visible

    // ── 4. Pencil stroke texture ──────────────────────────────────────────
    //
    // Real pencil lines show:
    //   • pressure variation (darker in the middle of a stroke)
    //   • fibre gaps where the pencil skips over paper grain
    //   • soft, slightly fuzzy edges

    float pressure = 0.68 + 0.32 * vnoise(px * 1.1 + vec2(0.5));
    float fibre    = vnoise(px * 9.0) * 0.14;      // paper grain lifted
    float edge_fuzz = (vnoise(px * 14.0) - 0.5) * 0.07;

    float pencil = clamp(ink + edge_fuzz, 0.0, 1.0)
                 * pressure
                 * (1.0 - fibre * ink);   // gaps only where there's ink

    // ── 5. Ink hue – preserve navigator's colour coding ───────────────────
    //
    // Darken the source hues slightly; pencil/India-ink colours are deep and
    // slightly matte.  We also cool very warm marks (red pencil stays red,
    // but gets a touch of desaturation typical of wax-pencil on paper).

    float sat_squeeze = 0.88;
    vec3  ink_hue = mix(vec3(lum), src.rgb, sat_squeeze) * 0.72;

    // ── 6. Compose ────────────────────────────────────────────────────────

    vec3 color = mix(paper, ink_hue, pencil);

    // Fine overall grain (paper surface scatter)
    color += (hash(px + vec2(0.5)) - 0.5) * 0.010;

    // Very mild edge vignette – paper ages faster at the scroll edges
    vec2 vig = v_uv * (1.0 - v_uv);
    float vignette = smoothstep(0.0, 0.14, vig.x) * smoothstep(0.0, 0.04, vig.y);
    color = mix(color * 0.955, color, vignette);

    // ── 7. Laminated paper specular ───────────────────────────────────────
    //
    // A clear plastic laminate sits on top of the scroll.  It produces a
    // broad specular reflection from the cockpit overhead lighting.
    //
    // Model: light source at upper-left.  The half-vector projects as a
    // diagonal highlight band running lower-left → upper-right.  A very-
    // low-frequency noise field warps the film surface, giving the highlight
    // the gentle undulating shape of real laminate that isn't perfectly flat.
    //
    // Two contributions:
    //   • Primary lobe  — wide, bright, cool-white (the main reflection)
    //   • Iridescent rim — narrow secondary band just past the lobe, with a
    //                      slight blue-violet thin-film colour shift

    // Signed distance along the highlight gradient (UV space)
    vec2  lam_axis   = normalize(vec2(0.55, 0.85));   // ~57° — band direction
    float band_pos   = dot(v_uv - vec2(0.5, 0.5), lam_axis) + 0.16;

    // Film-warp: very low-freq noise makes the band gently undulate
    float film_warp  = (fbm(px * 0.0018 + vec2(2.3, 0.0)) - 0.5) * 0.12;
    band_pos        += film_warp;

    // Primary specular lobe (Gaussian falloff)
    float spec_main  = exp(-band_pos * band_pos * 12.0) * 0.24;

    // Iridescent rim: thin-film fringe offset past the lobe
    float rim_pos    = band_pos - 0.24;
    float spec_rim   = exp(-rim_pos * rim_pos * 90.0) * 0.055;

    // Colours: cool-white lobe, blue-violet rim
    vec3  lam_main   = vec3(0.86, 0.92, 1.00) * spec_main;
    vec3  lam_rim    = vec3(0.60, 0.72, 1.00) * spec_rim;

    color += (lam_main + lam_rim) * lam_enable;

    frag_color = vec4(clamp(color, 0.0, 1.0), 1.0);
}
