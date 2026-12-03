#version 320 es
// @duration 1.9
// Soap Bubble: a close effect for Omarchy (HyprWindowShade close shader).
// https://github.com/JWebGit/omarchy-soapbubble  ·  MIT License
//
// The closing window rounds itself into a real, perfectly circular soap bubble (a flat pane of film first,
// which inflates into a dome as its outline rounds). The window content shrinks
// into it and fades out completely as its surface turns into film (a stylised hand-over: a real thin film
// does not refract what is behind it), and so does its reflection: once round it mirrors only the room.
// The film is physically shaded: Fresnel + spectral thin-film interference (35 x 10 nm bins, CIE 1931 2-degree observer x D65, water dispersion, the full Airy
// multiple-beam sum, exact sRGB).
// One process drives everything: the film's drainage. Gravity (and the stretch of the rounding window) thins
// the film, fastest at the top, and it drains faster and faster as it thins. Every look follows from the
// thickness: the interference colours and their bands sliding down, the silver edges, the black spots and
// the growing black cap (common black film, ~30 nm, then Newton black, ~6 nm), plumes of thinner film rising
// from the bottom and a whitish pool of thick liquid gathering there. (In a real bubble evaporation does the
// final thinning and grows the black film; here drainage stands in for both.) The film ruptures at the first
// of 8 candidate points near the top to reach the critical thickness, inside the black film; the film's very
// thinnest spot, a few degrees away (median 6°, at most ~14°), got there 0-0.3 s earlier (median ~70 ms;
// only 8 points are searched).
// From there a thin, colourless rim of collected water (dim, ragged, flapping) retracts at Taylor-Culick speed through
// that same film (blended halfway towards a uniform sweep so the pop reads): it races through the black film
// and slows in the coloured film and the bottom pool, motion-blurred over a 1/120 s exposure where it
// outruns the frame rate. Behind the rim trail droplet streaks, clear watery beads and a fine twinkling mist
// that linger, fall and fade one by one. The bubble sinks and drifts in the air (scaled to the window's box),
// and rings down in its own shape modes (l = 2 and l = 4) from the shape its rounding hands over: more for
// wide and tall windows, none of l = 2 for a square one.
// Reflections give it its depth: a room with a faint horizon (lighter above, darker below), a ceiling light,
// one arched window light (a rounded softbox with a curved top) placed high and grazing, so its reflection
// bends and squeezes towards the rim, and the closing window's own content (blurred, mirrored). The light's
// core blows out to white and its edges keep the film's colours; it is kept bright over the black film on
// purpose (real black film would dim it), so the light always reads. The concave inside of the far wall shows
// a dimmer, upside-down twin of the light, as large as the front image, seen through the front film and still
// through the hole until the rim, wrapping round, sweeps the far wall too. The reflection shifts slightly
// (parallax) as the bubble sinks and drifts. A close shader gets no backdrop texture, so the rest of the
// screen cannot be mirrored.
// Every hard edge (outline, hole and rim, reflections, drops) is anti-aliased to about one pixel from the
// screen-space derivatives, so it stays crisp without stair steps or sparkle.
// Timeline (at the default 1.9 s), smooth and continuously moving: window -> bubble 0-0.42 s; sink and
// drift from 0.15 s to the end; colours from the start of the float; first black spots ~0.7-1.0 s, the cap
// growing into the pop; pop at 1.25 s (the rim starts at full speed, has swept the front by ~1.48 s and the
// far wall by ~1.55 s; the film of a real bubble this size, ~20 cm, is gone in a few tens of milliseconds,
// so this is slowed down to be seen); droplets and mist until ~1.85 s.
// Everything stays inside the window's own box (a close snapshot is monitor-sized, see window_rect).
//
// Uniforms used: tex, progress, seed, surface_size, window_rect (HyprWindowShade close path).
// The duration below is the default; the plugin passes the configured one as path@seconds. The shader
// cannot read the configured duration (HyprWindowShade's duration uniform is not set for close shaders), so
// another duration replays the same timeline faster or slower: the 1/120 s motion blur and the droplets'
// lifetimes scale with it.
// Film colours are the natural thin-film interference colours.
precision highp float;

in vec2 v_texcoord;
out vec4 fragColor;
uniform sampler2D tex;

uniform float progress;
uniform float seed;
uniform vec2 surface_size;
uniform vec4 window_rect;

const float PI = 3.14159265;
vec2 gEnvOff = vec2(0.0);   // bubble offset (sink, drift) in radii, for the reflection's parallax
float gRfl = 0.0;           // floor of the arch's reflectance (grey), so the window light stays bright on black film
float gD = 0.0;             // drainage state (the one driving state), D* at the rupture
float gDn = 0.0;            // drainage normalised to 1 at the rupture
float gDs = 0.8;            // D* (drainage at the rupture)
float gHz = 1.0;            // horizon strength, fades in as the window rounds up
float gWr = 1.0;            // weight of the window content in the bubble's reflection: 1 -> 0 over the rounding's first 0.24 s (0 before the hand-over)
float gRdW = 0.0;           // change of the reflected direction across one pixel (for the reflection's edges)
const vec3 L_KEY = vec3(-0.6617, -0.7471, -0.0640);   // the arched window light, up-left and grazing (normalised)
const float DUR = 1.9;       // seconds; the timeline below is in fractions of it (another configured duration replays it faster or slower)

// timeline (fractions of the whole effect)
const float T_WRAP = 0.221053;     // window -> bubble (0-0.42 s, long ease-out tail into the float)
const float T_POP = 0.657895;      // the drainage rate is set so that h first reaches H_CRIT at 1.25 s
const float T_FRONT = 0.157895;    // the rim sweeps the whole sphere in 0.3 s
const float POP_A = 0.15;          // sweep clock: V0 x + (1 - V0)(1 + a) x^2 / (x + a), x = time since the pop / T_FRONT
const float DROP_LIFE = 0.60;     // max droplet life in seconds (big beads and mist; ordinary beads live 0.6 x that)
const float BEAD_LIFE = 0.36;     // ordinary beads: 0.6 DROP_LIFE; the smallest fall out of view first (see dropLayer)
// the shape modes' hand-over: at k = K_HAND (x = X_HAND of the rounding, 0.285 s) the outline's leftover shape
// rings down freely. l = 2: Lamb/Kornek f2 = sqrt(9.6 sigma / (rho_air R^3)) / 2 pi = 2.25 Hz for a 20 cm bubble,
// damped at G2 per second; l = 4: f4 = 2.89 f2 (Kornek et al. 2010, eq. 9), damped at G4 = 9.5 per second:
// Lamb viscous scaling, ratio about 4-4.5 vs l = 2 (Lamb's (l - 1)(2 l + 1) gives 5.4); a defensible choice,
// not a measured film value.
const float K_HAND = 0.9, X_HAND = 0.679539;
const float G2 = 2.2, WD2 = 13.964938;      // WD = sqrt(w^2 - G^2), w2 = 2 pi 2.25
const float G4 = 9.5, WD4 = 39.736588;      // w4 = 2.89 w2, G4 = 4.3 G2
// sweep clock and its inverse (time fraction at which the front reaches effective distance gE)
const float POP_V0 = 1.1;   // the rim starts at 1.1x its average speed and eases to ~0.99x (a Culick rim is at speed at once)
float popTp(float p) { float x = (p - T_POP) / T_FRONT; return x <= 0.0 ? x : POP_V0 * x + (1.0 - POP_V0) * (1.0 + POP_A) * x * x / (x + POP_A); }
float popRate(float p) { float x = max((p - T_POP) / T_FRONT, 0.0); return POP_V0 + (1.0 - POP_V0) * (1.0 + POP_A) * x * (x + 2.0 * POP_A) / ((x + POP_A) * (x + POP_A)); }
float popAt(float gE) {   // inverse of popTp: (V0 + c) x^2 + (V0 a - tp) x - tp a = 0
    float tp = clamp(gE / 3.14159265, 0.0, 1.0);
    float c = (1.0 - POP_V0) * (1.0 + POP_A), A2 = POP_V0 + c, B = POP_V0 * POP_A - tp;
    return T_POP + T_FRONT * (-B + sqrt(B * B + 4.0 * A2 * tp * POP_A)) / (2.0 * A2);
}
const int N_BEAD = 1700;           // small watery film drops (a density: ~1000 are born per close over both faces) ...
const int N_MIST = 3200;           // ... and the fine mist after them (front face only; the back-face layer is skipped for cost)

// Spectral tables (generated by tools/spectral_consts.py with colour-science 0.4.7):
// 35 bins of 10 nm over 380-730 nm (centres LAM). WRGB[i] = exact sRGB XYZ->linear-RGB matrix (IEC 61966-2-1)
// applied to the bin integral of the CIE 1931 2deg CMFs x the CIE D65 spectrum (1 nm), normalised so a perfect
// reflector gives Y = 1; a final per-channel scale (0.9997 / 1.0002 / 0.9996) makes it exactly (1, 1, 1).
// D65-weighted luminance outside 380-730 nm: 0.004 %. NW[i] = refractive index of water at the bin centre,
// Cauchy fit n = 1.3242 + 0.003078 / lambda^2 (lambda in um; 1.3331 at 589.3 nm, 1.3430 at 404.7 nm).
const float DLAM = 10.0;          // bin width (nm)
const int NS = 35;
const float LAM[NS] = float[NS](385.0, 395.0, 405.0, 415.0, 425.0, 435.0, 445.0, 455.0, 465.0, 475.0, 485.0, 495.0, 505.0, 515.0, 525.0, 535.0, 545.0, 555.0, 565.0, 575.0, 585.0, 595.0, 605.0, 615.0, 625.0, 635.0, 645.0, 655.0, 665.0, 675.0, 685.0, 695.0, 705.0, 715.0, 725.0);
const float NW[NS] = float[NS](1.34497, 1.34393, 1.34297, 1.34207, 1.34124, 1.34047, 1.33974, 1.33907, 1.33844, 1.33784, 1.33729, 1.33676, 1.33627, 1.33581, 1.33537, 1.33495, 1.33456, 1.33419, 1.33384, 1.33351, 1.33319, 1.33289, 1.33261, 1.33234, 1.33208, 1.33183, 1.33160, 1.33137, 1.33116, 1.33096, 1.33076, 1.33057, 1.33039, 1.33022, 1.33006);
const vec3 WRGB[NS] = vec3[NS](
    vec3(0.000103, -0.000088, 0.000616), vec3(0.000470, -0.000404, 0.002839), vec3(0.001741, -0.001514, 0.010688),
    vec3(0.005789, -0.005120, 0.036517), vec3(0.013917, -0.012655, 0.093202), vec3(0.020428, -0.019588, 0.155568),
    vec3(0.019925, -0.021510, 0.198427), vec3(0.009661, -0.016021, 0.204795), vec3(-0.006923, -0.004218, 0.175648),
    vec3(-0.025252, 0.012829, 0.118921), vec3(-0.040257, 0.030526, 0.067062), vec3(-0.054524, 0.050448, 0.033717),
    vec3(-0.074201, 0.079302, 0.014607), vec3(-0.089395, 0.111963, -0.000143), vec3(-0.088901, 0.138581, -0.009432),
    vec3(-0.068729, 0.149852, -0.014196), vec3(-0.033822, 0.146589, -0.016273), vec3(0.011803, 0.132890, -0.016306),
    vec3(0.064437, 0.109237, -0.014736), vec3(0.120092, 0.081742, -0.012519), vec3(0.166400, 0.051128, -0.009665),
    vec3(0.198115, 0.023927, -0.006937), vec3(0.212680, 0.004657, -0.004850), vec3(0.197386, -0.006516, -0.003168),
    vec3(0.156963, -0.009996, -0.001923), vec3(0.112565, -0.009253, -0.001122), vec3(0.074579, -0.006993, -0.000636),
    vec3(0.044598, -0.004481, -0.000343), vec3(0.025244, -0.002627, -0.000183), vec3(0.013232, -0.001403, -0.000093),
    vec3(0.006352, -0.000683, -0.000043), vec3(0.002914, -0.000316, -0.000020), vec3(0.001531, -0.000166, -0.000010),
    vec3(0.000732, -0.000079, -0.000005), vec3(0.000347, -0.000038, -0.000002));

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}
vec3 hash32(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yzz) * p3.zyx);
}
float vnoise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash12(i), hash12(i + vec2(1, 0)), u.x),
               mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) {
    float s = 0.0, a = 0.5;
    for (int i = 0; i < 4; i++) { s += a * vnoise(p); p = mat2(1.6, 1.2, -1.2, 1.6) * p; a *= 0.5; }
    return s;
}
float sq(float x) { return x * x; }   // pow(x, 2.0) is undefined for x < 0 in GLSL
float maxc(vec3 c) { return max(c.r, max(c.g, c.b)); }

// the film model. One driving state, the drainage D. At every point the raw thickness is
//   hRaw = (H0 - Hd) exp(-lam D) + Hd - Cd D
// a young, micrometre-thick film H0 (no colours yet) thinning toward a gravity profile Hd (thin at the
// top, thick below) that itself keeps losing liquid at the top (Cd). hRaw keeps falling as long as D grows.
// hFilm maps it to the physical film: under ~75 nm it jumps to ~30 nm (common black film) and, past that, thins to
// Newton black (~6 nm) as hRaw nears H_CRIT. The film ruptures where hRaw first reaches H_CRIT.
const vec3 UPV = vec3(0.0, -0.9063, 0.4226);   // the top of the bubble, seen from 25 deg above its equator
const float H_CRIT = -100.0;
float heightY(vec3 P) { return -asin(clamp(dot(P, UPV), -1.0, 1.0)) / 1.5708; }   // -1 top .. 1 bottom
vec3 sphereP(vec2 s) { float L = length(s); return L > 1e-5 ? vec3(s / L * sin(L), cos(L)) : vec3(0.0, 0.0, 1.0); }
// (H0 - Hd, Hd, Cd, lam) from height y and the two noise fields (n: swirl, dim: spots)
vec4 hParams(float y, float n, float dim) {
    float u = clamp(0.5 - 0.5 * y, 0.0, 1.0);                       // 1 at the top
    float H0 = 1400.0 + 300.0 * (1.0 - u) + 400.0 * (n - 0.5);   // a thin young film, so the colours come early
    float Hd = 1100.0 * (1.0 - u) * (1.0 - u) * (1.0 + 0.9 * (n - 0.5)) + 260.0 * (n - 0.5) * (1.0 - u);
    float Cd = 200.0 * pow(u, 16.0) * (1.0 + 0.6 * (dim - 0.5));
    float lam = 2.0 * (1.0 + 0.15 * (dim - 0.5) * u);
    return vec4(H0 - Hd, Hd, Cd, lam);
}
float hRawAt(vec4 q, float D) { return q.x * exp(-q.w * D) + q.y - q.z * D; }
float hFilm(float x) {
    float z = (x - 30.0) / 12.0;
    float sf = 30.0 + 12.0 * (max(z, 0.0) + log(1.0 + exp(-abs(z))));    // soft floor at common black film
    // below ~75 nm the film jumps to common black film (a sharp-edged first-order thinning, as in real films)
    float cbf = 30.0 + (sf - 30.0) / (1.0 + exp(-(x - 75.0) / 4.0));
    float nb = 1.0 / (1.0 + exp(-(x + 88.0) / 9.0));   // past it: Newton black, still spreading into the rupture
    return 6.0 + (cbf - 6.0) * nb;
}
// the drainage pool: the liquid from above gathers at the bottom (2-3 um, colours wash out)
float poolH(float yb) { float pool = smoothstep(0.42, 0.95, yb); return 2800.0 * pool * pool * (0.45 + 0.55 * gDn); }

// film thickness in nm. s = surface coordinates on the sphere (azimuthal equidistant, y down),
// t = seconds. Gravity drains the film: thin at the top, thick at the bottom, slow turbulent swirls.
float filmThickness(vec2 s, float t, float sd, float now) {
    float sec = now;
    t *= 0.18;                               // calm drift
    vec2 p = s * 1.45 + sd * vec2(3.1, 1.7);
    float a = 0.22 * t;
    p = mat2(cos(a), sin(a), -sin(a), cos(a)) * p;
    vec2 w = vec2(fbm(p + vec2(0.0, 0.35 * t)), fbm(p + vec2(5.2, 1.3) - 0.3 * t));
    float n = fbm(p * 1.2 + 2.4 * w + vec2(1.7, 9.2) + vec2(0.0, -0.25 * t));
    float y0 = heightY(sphereP(s));
    float y = y0 + 0.35 * (w.x - 0.5);   // gentler swirl warp of the drainage (later, tidier black film)
    // black spots: thinner patches (faster local drainage) that drift up with the flow
    vec2 sp = s * 1.55 + sd * vec2(2.9, -1.3);
    sp.y -= 1.05 * gDn;
    float dim = fbm(sp * 1.55 + vec2(8.1, 2.4)) * 0.62 + fbm(sp * 3.80 + vec2(1.7, 11.0)) * 0.28 + fbm(sp * 8.50 + vec2(4.2, 6.6)) * 0.10;
    float h = hRawAt(hParams(y, n, dim), gD);
    // a slow ripple of horizontal bands riding the flow, while the film is still young (thick)
    float drain = clamp(0.5 + 0.5 * y, 0.0, 1.0);
    h += 55.0 * exp(-3.0 * gDn) * sin(11.0 * y - 2.6 * sec + 3.0 * (n - 0.5)) * (0.3 + drain);
    // buoyant plumes of thinner film rising from the bottom (marginal regeneration)
    float pl = 0.0;
    for (int i = 0; i < 5; i++) {
        vec3 ph = hash32(vec2(float(i) * 7.13 + 1.7, sd * 3.31 + 0.5));
        float x0 = (ph.x - 0.5) * 1.7;
        float per = 3.0 + 2.0 * ph.y;
        float yh = 1.5 - 2.1 * fract(ph.z + sec / per);
        float xw = x0 + 0.07 * sin(3.0 * s.y + 1.3 * sec + 6.0 * ph.y);
        float wid = 0.07 + 0.05 * clamp(s.y - yh, 0.0, 1.5);
        float stem = exp(-sq((s.x - xw) / wid)) * smoothstep(yh - 0.02, yh + 0.12, s.y);
        vec2 hd = (s - vec2(xw, yh)) / vec2(0.22, 0.14);
        pl += (0.55 * stem + exp(-dot(hd, hd))) * smoothstep(-0.6, -0.1, yh) * (1.0 - smoothstep(1.15, 1.5, yh));
    }
    pl = min(pl, 1.0) * smoothstep(-0.6, -0.1, y);
    h = mix(h, h * 0.38 + 25.0, pl);
    h += poolH(y0 + 0.08 * (w.y - 0.5));
    return clamp(hFilm(h), 5.0, 4000.0);
}

// the same film at the rupture, cheap: first octaves of the swirl and spot fields (+ the mean of the
// rest), frozen at the pop time. Used for the rupture search and the rim's speed. P on the sphere.
vec4 hParamsCheap(vec3 P, float sd, out float y0) {
    float l = length(P.xy);
    vec2 s = P.xy * (l > 1e-5 ? asin(min(l, 1.0)) / l : 1.0);
    float t = T_POP * DUR * 0.18;
    vec2 q = s * 1.45 + sd * vec2(3.1, 1.7);
    float a = 0.22 * t;
    q = mat2(cos(a), sin(a), -sin(a), cos(a)) * q;
    float wx = 0.5 * vnoise(q + vec2(0.0, 0.35 * t)) + 0.219;
    float n = 0.5 * vnoise(q * 1.2 + 2.4 * vec2(wx, 0.469) + vec2(1.7, 9.2) + vec2(0.0, -0.25 * t)) + 0.219;
    vec2 sp = s * 1.55 + sd * vec2(2.9, -1.3);
    sp.y -= 1.05;
    float dim = (0.5 * vnoise(sp * 1.55 + vec2(8.1, 2.4)) + 0.219) * 0.62 + 0.469 * 0.38;
    y0 = heightY(P);
    return hParams(y0 + 0.35 * (wx - 0.5), n, dim);
}
float popThickness(vec3 P, float sd) {
    float y0;
    vec4 q = hParamsCheap(P, sd, y0);
    return hFilm(hRawAt(q, gDs) + 2800.0 * pow(smoothstep(0.42, 0.95, y0), 2.0));   // at the rupture (D*, pool at gDn = 1)
}

// Taylor-Culick retraction is a momentum balance: the rim gathers the film it has crossed
// (mass m(s) = rho * integral of h) and surface tension pulls it with 2 sigma, so d(m v)/dt = 2 sigma and
// the rim reaches distance s at T(s) ~ sqrt(integral_0^s m). In a uniform film this is Culick's constant
// speed ~ sqrt(sigma / (rho h)); here it races through black film (30 nm) and slows, with its inertia
// (no jumps), in coloured film (hundreds of nm). Trapezoid over NSW segments of the great circle through
// P; normalised per direction so the antipode is still reached at tp = 1 (a fixed total sweep time).
// h0 / hN: thickness at the rupture point and its antipode (shared by all directions).
// Returns (effective distance, d(effective)/d(geodesic) at P, liquid collected per rim length).
const int NSW = 6;
const float SWEEP_PHYS = 0.5;      // half way between a uniform sweep and full physics, so the rim crosses
                                   // the visible bubble at a readable pace (1 = full Taylor-Culick speed)
const float SHUTTER = 1.0 / 120.0;   // motion-blur exposure, s (half a frame at 60 Hz)
const float H_SPEED = 100.0;        // films under ~100 nm retract slower than Culick (McEntee & Mysels):
                                    // counted as 100 nm, so black film is at most ~1.5-2x faster than the coloured film
vec3 sweepDist(vec3 P, vec3 rp, vec3 ax, float sd, float h0, float hN) {
    float cg = clamp(dot(P, rp), -1.0, 1.0);
    float g = acos(cg);
    vec3 u = P - rp * cg;
    float lu = length(u);
    u = lu > 1e-4 ? u / lu : ax;
    const float DA = PI / float(NSW);
    float hPrev = max(h0, H_SPEED), wPrev = 0.0;
    float M = 0.0, Q = 0.0, Mg = 0.0, Qg = 0.0, mass = 0.0;
    for (int j = 1; j <= NSW; j++) {
        float aj = float(j) * DA;
        float hj = max(j == NSW ? hN : popThickness(cos(aj) * rp + sin(aj) * u, sd), H_SPEED);
        float wj = hj * sin(aj);                    // film swept per radian of rim, at distance aj
        float x = clamp(g - (aj - DA), 0.0, DA);
        float f = x / DA;
        float Mx = M + 0.5 * (hPrev + mix(hPrev, hj, f)) * x;
        Qg += 0.5 * (M + Mx) * x;
        if (x > 0.0) Mg = Mx;
        mass += 0.5 * (wPrev + mix(wPrev, wj, f)) * x;
        float M1 = M + 0.5 * (hPrev + hj) * DA;
        Q += 0.5 * (M + M1) * DA;
        M = M1; hPrev = hj; wPrev = wj;
    }
    Q = max(Q, 1e-3);
    float gE = PI * sqrt(max(Qg, 0.0) / Q);
    float kS = Qg > 1e-6 ? PI * Mg / (2.0 * sqrt(Qg * Q)) : PI * sqrt(max(h0, H_SPEED) / (2.0 * Q));
    // blended with a uniform sweep (SWEEP_PHYS of the way to the full physical arrival times), so the
    // visible part of the pop keeps a readable pacing instead of being over in one frame
    gE = mix(g, gE, SWEEP_PHYS);
    kS = mix(1.0, kS, SWEEP_PHYS);
    return vec3(gE, clamp(kS, 0.05, 10.0), mass / max(sin(g), 0.05));
}

// Motion blur is active while the rim sweeps.
float rimLiveMB(float p) { float tp = popTp(p); return step(0.0, tp) * (1.0 - smoothstep(0.9, 1.05, tp)); }

// rupture point and drainage state at rupture. 8 jittered points around the top (the same for every
// pixel; depends only on the seed); for each, the drainage D at which its hRaw reaches H_CRIT is solved
// (Newton), and the point that gets there first ruptures. Only these 8 points (about 17° x 13° apart) are
// searched, so the hole lands inside the black cap but a few degrees (median 6°, at most ~14° over 200 seeds)
// from the smooth film's own thinnest spot, which reached H_CRIT 0-0.3 s before the pop (median ~70 ms).
// Returns (point, D*).
vec4 rupturePoint(float sd) {
    float best = 1e9;
    vec3 bp = sphereP(vec2(0.0, -1.13));
    for (int j = 0; j < 2; j++) {
        for (int i = 0; i < 4; i++) {
            vec2 jit = hash32(vec2(float(i) + 3.1 * sd, float(j) - 1.7 * sd)).xy - 0.5;
            vec2 s = vec2(-0.45 + 0.30 * float(i), -0.95 - 0.22 * float(j)) + jit * vec2(0.20, 0.10);
            vec3 P = sphereP(s);
            float y0;
            vec4 q = hParamsCheap(P, sd, y0);
            float D = 1.0;
            for (int it = 0; it < 4; it++) {   // 4 Newton steps: converged to well under 1/255
                float e = q.x * exp(-q.w * D);
                D -= (e + q.y - q.z * D - H_CRIT) / min(-q.w * e - q.z, -1.0);
                D = clamp(D, 0.05, 4.0);
            }
            if (D < best) { best = D; bp = P; }
        }
    }
    return vec4(bp, best);
}

// reflectance of a free-standing soap film (water, air on both sides) for incidence cosine ci:
// per 10 nm bin, Fresnel s and p reflectances at the dispersive index n(lambda) and the full Airy
// multiple-beam sum for a symmetric film, R = 2r(1 - cos d) / (1 + r^2 - 2r cos d) with r the one-surface intensity
// reflectance (Rs or Rp) and d = 4 pi n h cos(theta_t) / lambda;
// then integrated against CIE 1931 x D65 into linear sRGB (WRGB). The phase changes by ~d * DLAM / lambda across a
// bin, so cos d is replaced by its exact box-bin average under a linearised phase, cos(d) * sinc(d * DLAM / (2 lambda)):
// this is anti-aliasing of the spectral sampling, not a coherence model. Thick films whiten because the spectral
// integral itself averages many fringes, as in real white light. Applying the bin average to cos d before the
// (mildly non-linear) Airy formula is exact to first order in r (r ~ 0.02 - 0.1 here, so within a few per cent).
// Fresnel terms at the two ends of n(lambda): n only spans 1.330-1.345, so the refraction cosine and the
// Fresnel reflectances are taken there and interpolated linearly in n per bin (error up to ~5e-5 in ct, Rs, Rp:
// far below one 8-bit step). .x = cos(theta_t), .y = Rs, .z = Rp (intensity reflectances of one surface).
void fresnelEnds(float ci, out vec3 fA, out vec3 fZ) {
    float s2 = 1.0 - ci * ci;
    float nA = NW[0], nZ = NW[NS - 1];
    float ctA = sqrt(max(0.0, 1.0 - s2 / (nA * nA))), ctZ = sqrt(max(0.0, 1.0 - s2 / (nZ * nZ)));
    float rsA = (ci - nA * ctA) / (ci + nA * ctA), rsZ = (ci - nZ * ctZ) / (ci + nZ * ctZ);
    float rpA = (nA * ci - ctA) / (nA * ci + ctA), rpZ = (nZ * ci - ctZ) / (nZ * ci + ctZ);
    fA = vec3(ctA, rsA * rsA, rpA * rpA); fZ = vec3(ctZ, rsZ * rsZ, rpZ * rpZ);
}
// one bin: 0.5 (fs + fp) of the Airy sum, over one common denominator. f = (ct, Rs, Rp) at this bin's n.
float filmBin(float h, float coh, float n, float l, vec3 f) {
    float ct = f.x, Rs = f.y, Rp = f.z;
    float d = 4.0 * PI * n * h * ct / l;
    float x = d * (0.5 * DLAM / l);
    float c = cos(d) * (x > 1e-4 ? sin(x) / x : 1.0) * coh;
    float Ds = 1.0 + Rs * Rs - 2.0 * Rs * c, Dp = 1.0 + Rp * Rp - 2.0 * Rp * c;
    return (1.0 - c) * (Rs * Dp + Rp * Ds) / (Ds * Dp);
}
// thick films (> ~2 um) lose their colours (white)
float filmCoh(float h) { return 1.0 - smoothstep(1500.0, 3000.0, h); }
vec3 filmReflectance(float h, float ci) {
    vec3 fA, fZ;
    fresnelEnds(ci, fA, fZ);
    float coh = filmCoh(h);
    vec3 acc = vec3(0.0);
    for (int i = 0; i < NS; i++) {
        float n = NW[i];
        acc += WRGB[i] * filmBin(h, coh, n, LAM[i], mix(fA, fZ, (n - NW[0]) / (NW[NS - 1] - NW[0])));
    }
    return clamp(acc, 0.0, 1.0);   // negative (out-of-gamut) components clipped
}
// the same for the front and back film at once (one incidence, shared Fresnel terms)
void filmReflectance2(float h, float h2, float ci, out vec3 R1, out vec3 R2) {
    vec3 fA, fZ;
    fresnelEnds(ci, fA, fZ);
    float coh = filmCoh(h), coh2 = filmCoh(h2);
    vec3 acc = vec3(0.0), acc2 = vec3(0.0);
    for (int i = 0; i < NS; i++) {
        float n = NW[i], l = LAM[i];
        vec3 f = mix(fA, fZ, (n - NW[0]) / (NW[NS - 1] - NW[0]));
        acc += WRGB[i] * filmBin(h, coh, n, l, f);
        acc2 += WRGB[i] * filmBin(h2, coh2, n, l, f);
    }
    R1 = clamp(acc, 0.0, 1.0); R2 = clamp(acc2, 0.0, 1.0);
}

// exact IEC 61966-2-1 sRGB transfer (display encoding <-> linear)
vec3 srgbToLinear(vec3 c) {
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}
vec3 linearToSrgb(vec3 c) {
    c = clamp(c, 0.0, 1.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

// the room the bubble reflects (linear radiance). rd: reflected direction, y down, z towards the viewer.
// .rgb = room, .a = studio softbox radiance (kept apart so its reflection can stay near-white)
// the horizon's light/dark step, also re-added after the window content is mixed in so it survives
vec3 horizonStep(vec3 rd) {
    vec3 r = normalize(rd + vec3(-0.35 * gEnvOff.x, -0.55 * gEnvOff.y, 0.0));
    float up = -r.y;
    float aaH = max(mix(0.035, 0.25, smoothstep(-0.8, 0.0, r.z)), gRdW);   // see environmentStudio
    return vec3(0.20, 0.21, 0.23) * (smoothstep(-aaH, aaH, up - 0.04) - 0.5) * gHz;
}
vec4 environmentStudio(vec3 rd, float boxSize) {
    // parallax: as the bubble sinks and drifts its reflection slides a little the other way (the room is
    // tens of bubble radii away; the offset is exaggerated x8 so the shift shows, see gEnvOff)
    rd = normalize(rd + vec3(-0.35 * gEnvOff.x, -0.55 * gEnvOff.y, 0.0));
    float up = -rd.y;
    // a faint horizon: a lighter room above, a darker floor below, with a soft but definite line at grazing
    // angles (the outline). Seen face-on (rd towards the viewer) the same step would reflect as a straight line
    // through the bubble's middle, a seam, so there it is blended over a broad band.
    float face = smoothstep(-0.8, 0.0, rd.z);
    float aaH = max(mix(0.035, 0.25, face), gRdW);                  // never narrower than ~1 px on the sphere
    float hz = mix(0.5, smoothstep(-aaH, aaH, up - 0.04), gHz);
    vec3 c = mix(vec3(0.030, 0.030, 0.036) * (0.7 + 0.6 * smoothstep(-0.9, 0.0, up)),
                 vec3(0.24, 0.25, 0.28) + vec3(0.10, 0.11, 0.12) * smoothstep(0.0, 0.8, up), hz);
    c += vec3(0.05, 0.055, 0.06) * exp(-(up - 0.04) * (up - 0.04) / mix(0.0012, 0.03, face));     // light pooled just above the line
    c *= 0.80 + 0.40 * vnoise(rd.xy * 2.5 + rd.z * 1.7 + 7.0);        // faint, blurry room structure
    // a bright sky / ceiling dome above (a bubble's colours are vivid wherever it mirrors something bright)
    c += vec3(0.50, 0.54, 0.60) * smoothstep(0.25, 0.95, up);
    // one arched window light (rounded softbox with a curved top, no panes), sharp-edged, up-left and grazing:
    // on the sphere its reflection sits towards the rim, where the curvature bends and squeezes it
    vec3 L = L_KEY;
    vec3 X = normalize(cross(vec3(0.0, 1.0, 0.0), L));
    vec3 Y = cross(L, X);
    float dl = dot(rd, L);
    vec2 uv = vec2(dot(rd, X), dot(rd, Y)) / max(dl, 0.05) / (1.3 * boxSize);
    // arch: a rectangle 0.26 wide (half), 0.24 below its centre line, closed on top by a half circle
    vec2 aq = vec2(abs(uv.x), 0.06 - uv.y);   // arch top towards the ceiling
    vec2 bq = abs(aq - vec2(0.0, -0.15)) - vec2(0.26, 0.15);
    float ad = min(length(max(bq, 0.0)) + min(max(bq.x, bq.y), 0.0), length(aq) - 0.26);
    float aaU = max(0.018, 3.0 * gRdW / max(dl, 0.05) / (1.3 * boxSize));   // ~1 px on screen (x3: the light is ~18x over white, so its visible edge is the first third of the ramp)
    float box = (1.0 - smoothstep(-aaU, aaU, ad)) * smoothstep(0.0, 0.2, dl);
    float key = 18.0 * box * (0.85 + 0.15 * smoothstep(-0.2, 0.36, -uv.y));   // a window light is far brighter than the room: the core may blow out (see the shoulder in main)
    // broad, dim fill from the right
    vec3 F = normalize(vec3(0.85, -0.1, 0.5));
    c += vec3(0.9, 0.95, 1.0) * 0.4 * pow(max(dot(rd, F), 0.0), 6.0);
    return vec4(c, key);
}

// the closing window's own content as the bubble's surroundings. Only the window snapshot is available to a
// close shader (no backdrop texture), so this is the faithful stand-in: the reflected direction is mapped onto the
// window (mirrored, as a reflection is; the rim of the bubble sees its edges) and read with a wide 5-tap blur
// (a curved film shows its surroundings soft and squeezed). Mixed with the plain studio so a dark window still
// shows some film; the softbox stays as the one light source. While the window rounds up, the content's share
// fades out (gWr, on the rounding's clock, see main): once it is a bubble it mirrors only the room, and exactly
// what a black window shows. The rest (the room's 55 %, the horizon, the 0.02 floor) stays as it was.
const float SCREEN_ENV = 0.45;   // how much of the window content is mixed in (less keeps the room's horizon and depth)
vec3 screenEnv(vec3 rd) {
    vec4 wr = window_rect.z > 0.0 ? window_rect : vec4(0.0, 0.0, 1.0, 1.0);
    vec2 m = rd.xy / (1.0 + abs(rd.z));
    vec2 u = 0.5 + vec2(-0.48, 0.48) * m;
    const float o = 0.13;
    vec3 acc = 0.4 * textureLod(tex, wr.xy + clamp(u, 0.02, 0.98) * wr.zw, 0.0).rgb;
    acc += 0.15 * textureLod(tex, wr.xy + clamp(u + vec2(o, 0.0), 0.02, 0.98) * wr.zw, 0.0).rgb;
    acc += 0.15 * textureLod(tex, wr.xy + clamp(u - vec2(o, 0.0), 0.02, 0.98) * wr.zw, 0.0).rgb;
    acc += 0.15 * textureLod(tex, wr.xy + clamp(u + vec2(0.0, o), 0.02, 0.98) * wr.zw, 0.0).rgb;
    acc += 0.15 * textureLod(tex, wr.xy + clamp(u - vec2(0.0, o), 0.02, 0.98) * wr.zw, 0.0).rgb;
    return srgbToLinear(clamp(acc, 0.0, 1.0));
}
vec3 screenEnv2(vec3 rd) {   // cheaper 2-tap version for the dimmer back-face reflection
    vec4 wr = window_rect.z > 0.0 ? window_rect : vec4(0.0, 0.0, 1.0, 1.0);
    vec2 u = 0.5 + vec2(-0.48, 0.48) * rd.xy / (1.0 + abs(rd.z));
    vec3 acc = 0.5 * textureLod(tex, wr.xy + clamp(u + vec2(0.09, 0.09), 0.02, 0.98) * wr.zw, 0.0).rgb;
    acc += 0.5 * textureLod(tex, wr.xy + clamp(u - vec2(0.09, 0.09), 0.02, 0.98) * wr.zw, 0.0).rgb;
    return srgbToLinear(clamp(acc, 0.0, 1.0));
}
// the studio with the window content mixed in; the ceiling light and the horizon stay. The light (.a) is the same
// for the front and the back face, so only the films the twin's light crosses dim it.
vec4 envMix(vec3 rd, vec4 st, vec3 scr) {
    vec3 dome = vec3(0.50, 0.54, 0.60) * smoothstep(0.25, 0.95, -rd.y);
    // = mix(st - dome, 1.6 scr + 0.02, SCREEN_ENV) with the content (scr) scaled by gWr; with gWr = 0 it is the
    // black window's look exactly (scr = 0)
    vec3 c = max(dome + mix(st.rgb - dome, 1.6 * gWr * scr + 0.02, SCREEN_ENV) + SCREEN_ENV * horizonStep(rd), 0.0);
    return vec4(c, st.a * 0.85);
}
// the content's texture taps are skipped once it has faded out (gWr is the same for the whole frame)
vec4 environment(vec3 rd, float boxSize) { return envMix(rd, environmentStudio(rd, boxSize), gWr > 0.0 ? screenEnv(rd) : vec3(0.0)); }
vec4 environmentBack(vec3 rd, float boxSize) { return envMix(rd, environmentStudio(rd, boxSize), gWr > 0.0 ? screenEnv2(rd) : vec3(0.0)); }

// what a film of reflectance Rf shows of an environment sample. The softbox spans a range of film
// thicknesses and angles, which averages its reflection towards white with coloured fringes.
vec3 reflectEnv(vec3 Rf, vec4 env) {
    // 0.28: every film point mirrors the light at its own thickness, so the light keeps the film's colours.
    // The floor gRfl lifts only the brightness: a grey offset brings the channel mean up to the floor, so the arch
    // never drops below it (bright over black film, a few per cent dimmer there than a per-channel floor) and
    // coloured film keeps its colours.
    vec3 Rk = mix(Rf, vec3(dot(Rf, vec3(0.3333))), 0.28);
    Rk += max(gRfl - dot(Rk, vec3(0.3333)), 0.0);
    return Rf * env.rgb + Rk * vec3(1.0, 0.97, 0.93) * env.a;
}

// the Culick rim's colour: a grey of the thicker film it collects, the room and the light's specular
vec3 rimColour(float h, float ci, vec4 env) {
    vec3 rimFilm = vec3(dot(filmReflectance(clamp(h + 180.0, 25.0, 1400.0), ci), vec3(0.3333)));
    vec3 rimCol = rimFilm * 0.55 + 0.16 * min(env.rgb + env.a, vec3(1.0));
    return rimCol + vec3(0.95, 0.96, 0.97) * (0.18 * env.a + 0.05 * pow(ci, 8.0));
}

float sdRoundBox(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}
// the same distance with the inner max(q.x, q.y) blended (n.x n.y / (n.x + n.y), the harmonic mean): equal at the
// outline and in the rounded corners, but its gradient has no ridge along the inner box's diagonals
float sdPillow(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + r;
    vec2 n = max(-q, vec2(1e-4));
    return length(max(q, 0.0)) - n.x * n.y / (n.x + n.y) - r;
}

// fisheye of a sphere: magnified centre, compressed rim
vec2 sphereLens(vec2 q, float k) {
    float r = length(q);
    if (r < 1e-4) return q;
    float rs = asin(min(r, 1.0)) / (PI * 0.5);
    return q * mix(1.0, rs / r, k);
}
// disc -> square (inverse elliptical grid mapping), so the whole window fits in the disc
vec2 discToSquare(vec2 d) {
    float x2 = d.x * d.x, y2 = d.y * d.y, t = 2.0 * sqrt(2.0);
    float u = 0.5 * sqrt(max(0.0, 2.0 + x2 - y2 + t * d.x)) - 0.5 * sqrt(max(0.0, 2.0 + x2 - y2 - t * d.x));
    float v = 0.5 * sqrt(max(0.0, 2.0 - x2 + y2 + t * d.y)) - 0.5 * sqrt(max(0.0, 2.0 - x2 + y2 - t * d.y));
    return clamp(vec2(u, v), -1.0, 1.0);
}

// premultiplied "over"
void over(inout vec4 dst, vec4 src) { dst = src + dst * (1.0 - src.a); }

// a water drop as a little glass bead (premultiplied, display encoding, before coverage):
// Fresnel reflection of the room/softbox, a dark edge (total internal reflection), the light's glint
// and the refracted softbox focused on the far side
vec4 beadShade(vec2 dp, float r, vec3 Lk, float rimK) {
    vec2 q = dp / max(r, 0.5);
    float qq = min(dot(q, q), 1.0);
    float nz = sqrt(1.0 - qq);
    vec3 rd = vec3(2.0 * nz * q, 2.0 * nz * nz - 1.0);
    vec4 env = environmentStudio(rd, 0.45);   // drops keep the cheap studio (no texture reads per drop)
    float F = 0.02 + 0.98 * pow(1.0 - nz, 5.0);
    // clear water (no film colour): Fresnel reflection, glint and the focused softbox only
    vec3 col = F * (env.rgb + vec3(1.0, 0.97, 0.93) * env.a);
    vec2 hq = q - normalize(Lk + vec3(0.0, 0.0, 1.0)).xy;
    col += vec3(1.0, 0.98, 0.95) * 1.4 * exp(-dot(hq, hq) / 0.018);
    vec2 cq = q + Lk.xy * 0.45;
    col += vec3(1.0, 0.97, 0.92) * 0.55 * exp(-dot(cq, cq) / 0.06);
    float dark = 0.05 + 0.25 * rimK * smoothstep(0.45, 1.0, sqrt(qq));   // rimK 1.25: big beads, a darker limb
    float da = max(dark, maxc(col));   // a glint can exceed 1 here; the caller clips after its coverage
    vec3 uc = clamp(col / max(da, 1e-4), 0.0, 1.0);
    return vec4(linearToSrgb(uc) * da, da);
}

// film drops shed by the retracting rim (N_BEAD small watery beads and N_MIST fine mist streaks), found per
// fragment by cell hashing in
// emission space instead of looping over every drop: the drop's motion is inverted to the emission point
// (fixed-point iteration with its mean motion), then the 3x3 neighbouring cells are tested. Each cell holds
// a drop with the probability the drop distribution has there (uniform in rim distance g from the
// rupture, clumped towards the 16 rim finger valleys in angle), so the counts and the streams match.
// layer: 0/1 beads front/back face, 2/3 mist front/back. d: px from the bubble centre.
// a bead's launch speed (in radii, the distance it flies before drag stops it) and its pinch-off delay after
// the rim passes (progress units) vary smoothly over the film (where the rim was thicker or flapped harder), so
// the emission-point inversion below includes them exactly and the bead cells can be small (many drops)
float beadSpd(vec2 qe, float sd) { return 0.30 * (0.7 + 0.5 * vnoise(qe * 5.0 + vec2(sd * 3.1, 1.7))); }
float beadLag(vec2 qe, float sd) { return 0.008 * (0.3 + 0.7 * vnoise(qe * 7.0 + vec2(4.3, sd * 2.3))); }
vec4 dropLayer(int layer, vec2 d, float R, float p, float sd, vec3 rp, vec3 ax, vec3 ay, vec3 Lk, vec3 gl) {
    // gl = (geodesic, effective distance, its slope) at this pixel on this face: the rim's arrival
    // near here is linearised from it, so drops leave where and when the variable-speed rim passes.
    // the rim outruns every drop (it crosses the sphere in ~0.3 s at ~10 R/s; beads leave at <= 4 R/s and stop
    // within ~0.1 s and 0.2-0.36 R, mist within ~0.07 R, and both then sink at <= 1.2 R/s): well ahead of the
    // rim on this face there is nothing yet (margin 0.3 rad; output unchanged)
    if (gl.y > PI * max(popTp(p), 0.0) + 0.3) return vec4(0.0);
    bool bead = layer < 2;
    float sgn = (layer & 1) == 0 ? 1.0 : -1.0;
    float N = bead ? float(N_BEAD) : float(N_MIST);
    float wv = bead ? 0.70 : 0.40;                       // pull towards the finger valleys
    float jit = bead ? 0.06 : 0.10;                      // angular jitter (half range)
    float cell = (bead ? 0.028 : 0.085) * R;
    float k1 = bead ? 0.72 : 0.48, k2 = bead ? 0.28 : 0.42;
    // drag stops the beads within 0.2-0.36 R (beadSpd) and the mist within ~0.07 R, then they sink at a constant
    // terminal speed; vt in bubble radii per second. Beads 1.2 R/s in this slow motion is about 0.6 m/s real
    // (a 20 cm bubble), roughly the terminal speed of a 200 um drop; still slower than real for the bigger ones,
    // so they stay in the box
    float drag = bead ? 11.0 : 32.0, vt = bead ? 1.2 : 0.22;
    // invert pos = e + offset(e) with the mean motion
    vec2 e = d;
    // 5 fixed-point steps for the mist (4 changes up to 16/255 in a few pixels); the beads fall faster and further,
    // so they take up to 7 slightly bolder steps, stopping once a step moves less than 5 % of a cell (fewer drops
    // that the 3x3 cell search below finds only in part)
    for (int it = 0; it < (bead ? 7 : 5); it++) {
        vec2 qe = e / R;
        float l2 = dot(qe, qe);
        if (l2 > 1.0) { qe /= sqrt(l2); l2 = 1.0; }
        vec3 P = vec3(qe, sgn * sqrt(1.0 - l2));
        float cg = clamp(dot(P, rp), -1.0, 1.0);
        float gE = clamp(gl.y + (acos(cg) - gl.x) * gl.z, 0.0, PI);
        float age = max((p - popAt(gE) - (bead ? beadLag(qe, sd) : 0.0)) * DUR, 0.0);
        vec3 tang = P - rp * cg;
        tang /= max(length(tang), 1e-3);
        vec3 dir = normalize(tang * k1 + P * k2);
        float spd = bead ? beadSpd(qe, sd) : 0.07;
        vec2 off = dir.xy * (R * spd * (1.0 - exp(-age * drag))) + vec2(0.0, R * vt * (age - (1.0 - exp(-age * drag)) / drag));
        vec2 en = mix(e, d - off, bead ? 0.85 : 0.7);
        if (bead && it >= 4 && dot(en - e, en - e) < 0.0025 * cell * cell) { e = en; break; }
        e = en;
    }
    // drop density per steradian: N / (2 pi * 0.86 pi) / sin(g), times the valley clumping (normalised lobes)
    float phase = wv * (1.57079632 - sd * 5.1) / 16.0 + (1.0 - wv) * (PI / 16.0 - PI);
    float hw = (1.0 - wv) * PI / 16.0;
    float sig2 = (hw * hw + jit * jit) / 3.0;
    const float PER = 2.0 * PI / 16.0;
    float lobeN = PER / sqrt(2.0 * PI * sig2);
    float base = N / (2.0 * PI * 0.86 * PI) * cell * cell / (R * R);
    float biasMax = lobeN * (1.0 + 2.0 * exp(-(0.5 * PER) * (0.5 * PER) / (2.0 * sig2))) * 1.0001;
    vec4 acc = vec4(0.0);
    vec2 c0 = floor(e / cell);
    for (int j = -1; j <= 1; j++)
    for (int i = -1; i <= 1; i++) {
        vec2 cid = c0 + vec2(float(i), float(j));
        vec3 h = hash32(cid * vec2(1.0, 1.37) + sd * 13.0 + float(layer) * 71.0);
        vec2 ep = (cid + 0.1 + 0.8 * h.xy) * cell;
        vec2 qe = ep / R;
        float l2 = dot(qe, qe);
        if (l2 > 0.99) continue;
        float zz = sqrt(1.0 - l2);
        vec3 P = vec3(qe, sgn * zz);
        float cg = clamp(dot(P, rp), -1.0, 1.0);
        if (cg > 0.96) continue;
        // the cheap rejections first (same drops): shedding (needs only P.y), then the probability's
        // upper bound without the angle (the valley clumping is at most biasMax)
        if (fract(h.z * 53.3 + h.y * 7.1) > mix(0.25, 1.0, 1.0 - smoothstep(0.22, 0.5, -P.y))) continue;
        float g = acos(cg);
        if (g < 0.08 * PI || g > 0.94 * PI) continue;
        // drops not yet born, or older than any drop lives, whatever their own jitter: skip them early
        float gE = clamp(gl.y + (g - gl.x) * gl.z, 0.0, PI);
        float pb0 = popAt(gE);
        if (p <= pb0) continue;
        if ((p - pb0 - (bead ? 0.008 : 0.003)) * DUR >= DROP_LIFE * (bead ? 1.0 : 0.9)) continue;
        float pden = max(sin(g), 0.05) * max(zz, 0.08);
        if (fract(h.z * 91.7) > base * biasMax / pden) continue;
        float phi = atan(dot(P, ay), dot(P, ax));
        float x = phi - phase;
        x -= PER * floor(x / PER + 0.5);
        float bias = lobeN * (exp(-x * x / (2.0 * sig2)) + exp(-(x - PER) * (x - PER) / (2.0 * sig2)) + exp(-(x + PER) * (x + PER) / (2.0 * sig2)));
        float prob = base * bias / (max(sin(g), 0.05) * max(zz, 0.08));
        if (fract(h.z * 91.7) > prob) continue;
        // the rim sheds what it collected; crossing black film it carries little liquid, so few drops (tested above)
        vec3 h2 = hash32(cid * vec2(1.31, 0.87) + sd * 7.0 + float(layer) * 37.0 + 5.0);
        float birth = pb0 + (bead ? beadLag(qe, sd) : 0.003 * (0.3 + 0.7 * h2.y));
        float age = (p - birth) * DUR;
        // a handful of beads are big (about 5-7 px across): shed from the thick bottom pool or the late, thick rim
        bool big = bead && (P.y > 0.45 || g > 0.78 * PI) && fract(h2.z * 31.7 + h.x * 5.3) < 0.035;
        // mist dies sooner so the cloud stays a fur in the opened sector, not a firework. Ordinary beads all get
        // the same clock (BEAD_LIFE) so that their size alone sets when they vanish (smallest first, below);
        // big beads and mist linger and fade out each on its own clock
        float life = min(bead && !big ? BEAD_LIFE : DROP_LIFE * (bead ? 0.75 + 0.25 * h2.y : 0.50 + 0.40 * fract(h.x * 43.1 + h.y * 17.9)), max((1.0 - birth) * DUR, 0.05));
        float u = age / life;
        if (u <= 0.0 || u >= 1.0) continue;
        vec3 tang = P - rp * cg;
        tang /= max(length(tang), 1e-3);
        vec3 dir = tang * k1 + P * k2;                     // onward along the sweep, slightly outward
        dir += (h2 - 0.5) * (bead ? 0.04 : 0.10);
        dir /= max(length(dir), 1e-3);
        float a = max(age, 0.0);
        float hs = fract(h.x * 43.1 + h.y * 17.9);
        // mist (10-50 um) stops within ~0.07 R of where it was shed (Schiller-Naumann drag at ~8 m/s); the cloud
        // is still ~R wide because the rim sheds it all along its path
        float spd = bead ? beadSpd(qe, sd) : 0.07 * (0.8 + 0.4 * hs);
        float ed = exp(-a * drag);
        vec2 pos = ep + dir.xy * (R * spd * (1.0 - ed)) + vec2(0.0, R * vt * (a - (1.0 - ed) / drag));
        vec2 dp = d - pos;
        if (dot(dp, dp) > 64.0) continue;   // 8 px covers the largest extent (big bead r 3.6 + 1.5 soft edge = 5.1 px; mist ~4.5 px)
        float dsc = clamp(R / 290.0, 0.7, 1.8);
        float fade = smoothstep(0.0, 0.012, a) * (1.0 - smoothstep(0.65, 1.0, u));
        float hr = fract(h.z * 17.3 + h2.z * 3.7);
        if (bead && big) {
            // a bit larger than v17q so they read at 1x: about 5-7 px across (was 4-6), radius capped at 3.6
            float r = min((2.2 + 1.05 * hr) * dsc, 3.6);
            float dist = length(dp);
            if (dist > r + 1.5) continue;
            float cov = smoothstep(-0.75, 0.75, r - dist) * min(1.0, r * 0.9);   // smooth ~1 px edge
            over(acc, min(beadShade(dp, r, Lk, 1.25) * (cov * fade), vec4(1.0)));   // coverage <= 1, or "over" would subtract what is behind
        } else if (bead) {
            // ordinary beads are about pixel-sized (0.8-1.9 px across at a 290 px bubble): drawn through a ~1 px pixel
            // filter with their coverage scaled to their real area, so a small bead is a faint dot, not a star.
            // The smallest drops fall out of view first (area falls linearly in time over a span that grows with
            // the starting area, ~ d0^2): the area starts to shrink at u = 0.25-0.35 and is gone at u = 0.45-1.0
            // of BEAD_LIFE, the biggest last
            float sz = hr * hr;
            float r0 = min((0.40 + 0.55 * sz) * dsc, 1.0);
            float u0 = 0.25 + 0.10 * sz, u1 = 0.45 + 0.55 * sz;
            float af = 1.0 - smoothstep(u0, u1, u);       // area fraction left
            if (af <= 0.0) continue;
            float re = r0 * sqrt(af);
            float rf = sqrt(re * re + 0.25);                // pixel filter (~1 px)
            float dist = length(dp);
            if (dist > rf + 1.5) continue;
            float cov = smoothstep(-0.75, 0.75, rf - dist) * (re / rf) * (re / rf);   // integrated coverage ~ pi re^2
            over(acc, min(beadShade(dp, rf, Lk, 1.0) * (cov * fade), vec4(1.0)));
        } else {
            vec2 vel = dir.xy * (R * spd * drag * ed) + vec2(0.0, R * vt * (1.0 - ed));
            float r0 = (0.30 + 0.45 * hr) * dsc;   // slightly larger mist, readable
            float r = sqrt(r0 * r0 + 0.25);          // pixel filter (~1 px): no sparkle, same light
            float mk = (r0 / r) * (r0 / r);
            float stretch = clamp(length(vel) * 0.0035, 0.0, 1.6);
            if (length(dp) > r + 1.5 + stretch) continue;
            vec2 along = length(vel) > 1e-3 ? normalize(vel) : vec2(1.0, 0.0);
            vec2 ac = vec2(-along.y, along.x);
            vec2 q = vec2(dot(dp, along) / max(r + stretch, 0.35), dot(dp, ac) / max(r, 0.22));
            // faint glints that twinkle as the tiny drops tumble
            float tw = 0.35 + 0.65 * pow(0.5 + 0.5 * sin(a * 47.0 + hs * 31.0), 3.0);
            float ma = (exp(-dot(q, q) / 0.60) * 0.55 + exp(-dot(q, q) / 0.16) * 0.28) * 1.25 * mk * tw * fade;
            ma = min(ma, 1.0);
            over(acc, vec4(vec3(0.93, 0.96, 0.99) * ma, ma));
        }
    }
    return acc;
}

// drainage acceleration, C2: pow(tq, 16) up to the rupture (tq = 1), then the extra acceleration ramps out
// linearly over 0.08 (no curvature step) and the drainage goes on at a constant rate
float accDrain(float tq) {
    float xa = clamp(tq - 1.0, 0.0, 0.08), xl = max(tq - 1.08, 0.0);
    return tq < 1.0 ? pow(tq, 16.0) : 1.0 + xa * (16.0 + xa * (120.0 - 500.0 * xa)) + 25.6 * xl;
}

void main() {
    vec4 wr = window_rect.z > 0.0 ? window_rect : vec4(0.0, 0.0, 1.0, 1.0);
    vec2 local = (v_texcoord - wr.xy) / max(wr.zw, vec2(1e-5));
    vec2 size = max((surface_size.x > 1.0 ? surface_size : vec2(1920.0, 1080.0)) * wr.zw, vec2(8.0));
    vec2 half_ = size * 0.5;
    vec2 d = (local - 0.5) * size;           // px from the window centre, y down
    // pixels more than 2 px outside the window's box are always transparent: skip all the work
    // (the 2 px margin keeps every 2x2 derivative quad that touches the box fully alive)
    if (any(lessThan(local * size, vec2(-2.0))) || any(greaterThan((local - 1.0) * size, vec2(2.0)))) { fragColor = vec4(0.0); return; }
    float p = clamp(progress, 0.0, 1.0);
    float sd = fract(seed * 7.31) * 10.0;
    float t = p * DUR;

    // ---- shape: window rectangle -> perfect circle (in screen pixels) ----
    float R0 = 0.47 * min(size.x, size.y);
    // k = 1 - (1-x)^3 (1+3x): starts from rest, peak speed at a third, long gentle settle (k' and k'' -> 0)
    float xk = clamp(p / T_WRAP, 0.0, 1.0);
    float k = 1.0 - (1.0 - xk) * (1.0 - xk) * (1.0 - xk) * (1.0 + 3.0 * xk);
    // the drainage. Gravity drains the film from rest (S, C1 at 0) and the morph's stretch thins it
    // (0.2 k): D grows monotonically, never pauses. Its rate is set by where the film first reaches H_CRIT.
    vec4 rup = rupturePoint(sd);
    float tP = T_POP * DUR;
    float S = (t * t / (t + 0.25)) / (tP * tP / (tP + 0.25));
    // thin films drain faster as they thin (the film's own instability): the drainage accelerates into the
    // rupture (monotonic), so the visible change keeps rising into the pop
    float tq = t / tP;
    // after the rupture it goes on speeding up a little (the film is still unstable), then holds its rate
    float acc = accDrain(tq);
    gDn = (0.2 * k + 1.3 * S + 0.3 * acc) / (0.2 + 1.3 + 0.3);
    gD = rup.w * gDn;
    gDs = rup.w;
    // how much of the window has turned into film (the rest is still the window's own surface)
    float fk = 1.0 - exp(-(gDn / 0.175) * (gDn / 0.175));
    gHz = fk;
    // the window's content fades out of the bubble on the rounding's own clock xk (0 -> 1 over 0.42 s), not on
    // fk: fk is the drainage film fraction, it stays low and then rises fast, which squeezed a fade into ~90 ms
    // and made a bright window snap dark. On xk the fade is spread evenly: the reflection runs xk 0.05 -> 0.58
    // (0.02 -> 0.244 s) and the ghost xk 0.15 -> 0.65 (0.063 -> 0.273 s), both ending with zero slope and both
    // before the shape modes' hand-over (0.285 s), so the settled bubble shows only the room and the film
    gWr = 1.0 - smoothstep(0.05, 0.58, xk);
    float gGh = 1.0 - smoothstep(0.15, 0.65, xk);
    // a free bubble is a little heavier than air (its film), so it sinks from rest, accelerating gently
    // (the air inside and around it is most of its inertia), and the air in the room makes it drift. Real speeds
    // would carry a 20 cm bubble ~0.6 radii in 0.9 s, more than the window's box allows, so the sink is scaled to
    // the room the box leaves (at most 6 % of the radius).
    // from rest at 0.15 s, easing to a terminal speed (tau = tl^2 / (tl + 0.3)); it never stops, and the hole
    // and the drops ride along with it
    float tl0 = max(t - 0.15, 0.0);
    float tl = tl0 * tl0 / (tl0 + 0.3);
    float tlEnd = (DUR - 0.15) * (DUR - 0.15) / (DUR - 0.15 + 0.3);
    float sinkMax = max(min(0.06 * R0, half_.y - R0 - 3.0), 0.0);
    float driftMax = max(min(0.035 * R0, half_.x - R0 - 3.0), 0.0);
    vec2 bubOff = vec2(driftMax * (sin(1.2 * tl + sd) - sin(sd)) * 0.5, sinkMax * tl / tlEnd);
    d -= bubOff;
    gEnvOff = bubOff / max(R0, 1.0) * 8.0;   // exaggerated x8 (the box keeps the real sink to <= 6 % of R)
    // the settle is the bubble's shape modes (l = 2 alternately wide and tall, volume kept, and l = 4), not a radius
    // pulse (the air inside cannot be compressed)
    float R = R0;
    vec2 b = mix(half_, vec2(R), k);
    // at k = K_HAND the rounding hands the outline's leftover shape to the bubble's free modes, value and rate
    // matched (no jolt): its aspect e = (W - H) / (W + H) rings down as l = 2 (wide <-> tall, volume kept) and its
    // squareness as l = 4 (square <-> diamond, faster, dies sooner). A wide or tall window hands over much more
    // than a mid one (~12 % vs ~3 %), so its long axis is still long at the hand-over and swings on through round.
    // Before the hand-over the outline is the rounding itself.
    float dlt = 0.0, a4 = 0.0;
    {
        float Tw = T_WRAP * DUR, th = X_HAND * Tw;
        if (t > th) {
            float s = t - th;
            float kph = 12.0 * X_HAND * (1.0 - X_HAND) * (1.0 - X_HAND) / Tw;   // dk/dt at the hand-over
            vec2 bh = mix(half_, vec2(R), K_HAND), db = (vec2(R) - half_) * kph;
            float sh = bh.x + bh.y, eh = (bh.x - bh.y) / sh;
            float deh = ((db.x - db.y) * sh - (bh.x - bh.y) * (db.x + db.y)) / (sh * sh);
            float e2 = exp(-G2 * s) * (eh * cos(WD2 * s) + (deh + G2 * eh) / WD2 * sin(WD2 * s));
            // the rounded outline's own l = 4 near the circle is al (1 - k), al from its aspect (fitted, 0.5 %)
            float ar = max(half_.x, half_.y) / max(min(half_.x, half_.y), 1.0);
            float al = -0.08 * (1.0 + ar);
            float c4h = al * (1.0 - K_HAND), dc4h = -al * kph;
            float c4 = exp(-G4 * s) * (c4h * cos(WD4 * s) + (dc4h + G4 * c4h) / WD4 * sin(WD4 * s));
            // the window's box: a wide window has almost no room to swing tall (R = 0.47 x its short side), a tall
            // one none to swing wide. Where a mode's swing would not fit, its amplitude eases down (over the first
            // ~0.1 s, value and rate still matched at the hand-over), so it rings smaller instead of hitting the box
            vec2 room = (half_ - 2.0 - abs(bubOff)) / max(b, vec2(1.0)) - 1.0;
            float A4 = length(vec2(c4h, (dc4h + G4 * c4h) / WD4));
            float rm4 = max(min(room.x, room.y), 0.0);
            float f4 = min(1.0, 0.5 * rm4 / max(A4 * 0.70, 1e-4));    // l = 4 gets at most half the room
            float A2 = length(vec2(eh, (deh + G2 * eh) / WD2));
            float rm2 = max(eh > 0.0 ? room.y : room.x, 0.0) - min(A4 * f4, 0.5 * rm4);   // the swing past round
            float f2 = min(1.0, max(rm2, 0.0) / max(A2 * 0.77, 1e-4));                 // its first peak ~0.77 A
            e2 *= mix(1.0, f2, smoothstep(0.0, 0.10, s));
            c4 *= mix(1.0, f4, smoothstep(0.0, 0.06, s));
            a4 = c4 - al * (1.0 - k);
            // the scale (1 + dlt, 1 - dlt) that gives the rounding's current outline the aspect e2
            dlt = (b.y * (1.0 + e2) - b.x * (1.0 - e2)) / (b.x * (1.0 - e2) + b.y * (1.0 + e2));
            // and a smooth limit as a last guard (2 px margin), normally not reached
            float r4 = max(min(room.x, room.y), 1e-4);
            if (a4 > 0.0) a4 = r4 * tanh(a4 / r4);
            vec2 rm = max((half_ - 2.0 - abs(bubOff)) / (max(b, vec2(1.0)) * (1.0 + abs(a4))) - 1.0, vec2(1e-4));
            dlt = dlt > 0.0 ? rm.x * tanh(dlt / rm.x) : -rm.y * tanh(-dlt / rm.y);
        }
    }
    // the modes scale the coordinates (an exact ellipse once round, with no switch between shapes)
    vec2 dw = d / vec2(1.0 + dlt, 1.0 - dlt);
    if (a4 != 0.0) {   // l = 4: the radius times 1 + a4 cos(4 phi)
        float x2 = dw.x * dw.x, y2 = dw.y * dw.y, r2 = x2 + y2;
        dw /= 1.0 + a4 * (r2 > 1e-6 ? (x2 * x2 - 6.0 * x2 * y2 + y2 * y2) / (r2 * r2) : 1.0);
    }
    float rc = min(mix(0.0, R, pow(k, 0.8)), min(b.x, b.y));
    float sdf = sdRoundBox(dw, b, rc);
    float aaS = max(fwidth(sdf), 1e-3);                     // ~1 px smooth coverage
    float inside = 1.0 - smoothstep(-0.75 * aaS, 0.75 * aaS, sdf);
    // "pillow" coordinate: 0 at the middle, 1 on the outline; exactly the sphere's r once round
    float m = min(b.x, b.y);
    float rho = clamp(1.0 + sdPillow(dw, b, rc) / m, 0.0, 1.0);
    vec2 gd = vec2(sdPillow(dw + vec2(0.5, 0.0), b, rc) - sdPillow(dw - vec2(0.5, 0.0), b, rc),
                   sdPillow(dw + vec2(0.0, 0.5), b, rc) - sdPillow(dw - vec2(0.0, 0.5), b, rc));
    gd = length(gd) > 1e-5 ? normalize(gd) : vec2(0.0);
    // while it rounds, the surface is a smooth dome: a superellipse (exponent 4 -> 2, the sphere once round) sets
    // the height and the direction of the normal inside, the outline's distance takes over near the edge so the
    // silhouette stays exact. A distance field alone gives flat bands meeting in ridges (a hipped roof): an X of
    // creases and streaky reflections that a stretched film cannot have. Once round both are the sphere.
    float rP0 = rho;   // the pillow's own coordinate (ridge-free), for the edge band below
    {
        float ee = mix(4.0, 2.0, k);
        vec2 uv = abs(dw) / max(b, vec2(1.0));
        vec2 up = pow(max(uv, vec2(1e-6)), vec2(ee - 1.0));   // u^(ee-1), reused for u^ee
        vec2 gS = sign(dw) * up / max(b, vec2(1.0));
        float ar = max(half_.x, half_.y) / max(min(half_.x, half_.y), 1.0);   // the window's aspect, not the morph's
        float wO = max(smoothstep(0.80, 1.0, rho), smoothstep(6.0, 14.0, ar));   // thin strips keep the ridge-free pillow
        vec2 gm = mix(length(gS) > 1e-12 ? normalize(gS) : vec2(0.0), gd, wO);
        gd = length(gm) > 1e-5 ? normalize(gm) : gd;
        rho = mix(min(pow(uv.x * up.x + uv.y * up.y, 1.0 / ee), 1.0), rho, wO);
    }
    float dl = length(d);
    // a film on a flat frame is a flat pane: the dome's tilt grows with the rounding (k), while the pillow edge
    // (outer fifth) keeps the outline's bright, exact limb. The film's own coordinates (thickness, drainage) keep
    // the full dome, so only the light and the reflections see the flatter pane. Once round: the sphere.
    float rhoN = rho * mix(k, 1.0, smoothstep(0.80, 1.0, rP0));
    float z = sqrt(max(0.0, 1.0 - rhoN * rhoN));
    vec3 nrm = vec3(gd * rhoN, z);          // outward normal of the front face (y down, z to the viewer)
    gRdW = min(2.0 * length(fwidth(nrm)), 0.5);   // a mirror turns the direction twice as fast as the normal

    // ---- rupture (burst; needs derivatives, so evaluated outside any branch) ----
    // Taylor-Culick retraction. The cap ahead of the rim keeps its iridescent film (sheen, reflections,
    // bright spherical edge); behind the rim the film is gone and so is the window: a real hole. The
    // rim grows small scallops (16 modes) whose valleys trail short ligaments with a bulb at the tip.
    vec3 rp = rup.xyz;   // where the film first reaches H_CRIT (see rupturePoint)
    float tp = clamp(popTp(p), -0.01, 1.3);
    float popped = step(T_POP, p);
    float front = PI * max(tp, 0.0);                           // geodesic radius of the hole
    vec3 PF = nrm, PB = vec3(nrm.xy, -z);
    float gF = acos(clamp(dot(PF, rp), -1.0, 1.0));
    float gB = acos(clamp(dot(PB, rp), -1.0, 1.0));
    vec3 refA = abs(rp.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
    vec3 ax = normalize(cross(rp, refA));
    vec3 ay = normalize(cross(ax, rp));
    // variable-speed front. gEF / gEB: effective distance from the rupture (see sweepDist), compared
    // with the uniform-sweep front; kSF / kSB: effective units per radian here; collF: liquid in the rim.
    float gEF = gF, gEB = gB, kSF = 1.0, kSB = 1.0, collF = 0.0, collB = 0.0;
    // (needed to the end: the drops' birth times come from it; the last drop dies after p = 1)
    if (popped > 0.0 && length(d) < 1.5 * R + 24.0) {
        float h0 = popThickness(rp, sd), hN = popThickness(-rp, sd);
        vec3 swF = sweepDist(PF, rp, ax, sd, h0, hN);
        vec3 swB = z > 0.0 ? sweepDist(PB, rp, ax, sd, h0, hN) : swF;   // on and outside the outline PB = PF
        gEF = swF.x; kSF = swF.y; collF = swF.z;
        gEB = swB.x; kSB = swB.y; collB = swB.z;
    }
    // the rim maths only once the film has ruptured (before it every use is multiplied by popped = 0);
    // the never-true per-pixel terms keep the compiler from treating the branch as uniform-only (radeonsi
    // would inline `progress` and recompile every frame); they test the two edge derivatives, which pins
    // those to straight-line code (a derivative moved into the branch went wrong near the window edges)
    const float nmode = 16.0;
    float phiF = 0.0, phiB = 0.0, phs = 0.0, grow = 0.0, flap = 0.0, phiFw = 0.0, phiBw = 0.0, lobeF = 0.0,
          lobeB = 0.0, fingerF = 0.0, fingerB = 0.0, amp = 0.0, indentF = 0.0, indentB = 0.0, frontF = 0.0,
          frontB = 0.0, ligLen = 0.0, tipF = 0.0, tipB = 0.0, tL = 0.0, tLB = 0.0, aaL = 0.0, aaLB = 0.0,
          ligMaskF = 0.0, ligMaskB = 0.0, bulbF = 0.0, bulbB = 0.0, pxEF = 0.0, pxEB = 0.0, aaF = 0.0, aaB = 0.0,
          effRate = 0.0, mbF = 0.0, mbB = 0.0, rawAliveF = 0.0, rawAliveB = 0.0, rimPx = 1.8, rimD = 0.0, mbPx = 0.0,
          rimProf = 0.0, rimPxB = 1.8, rimDB = 0.0, mbPxB = 0.0, rimProfB = 0.0;
    if (popped > 0.0 || aaS > 1e9 || gRdW < -1.0) {
        phiF = atan(dot(PF, ay), dot(PF, ax));
        phiB = atan(dot(PB, ay), dot(PB, ax));
        phs = sd * 5.1;
        grow = smoothstep(0.18, 0.55, tp) * (1.0 - smoothstep(0.72, 0.98, tp));
        flap = 0.5 + 0.5 * sin(16.0 * t + 5.0 * gF + phs);
        phiFw = phiF + 0.10 * (vnoise(vec2(phiF * 0.65, sd + 2.2)) - 0.5);
        phiBw = phiB + 0.10 * (vnoise(vec2(phiB * 0.65, sd + 6.1)) - 0.5);
        lobeF = clamp(0.5 + 0.5 * sin(nmode * phiFw + phs) + 0.18 * sin((nmode + 3.0) * phiFw - 0.7 * phs), 0.0, 1.0);
        lobeB = clamp(0.5 + 0.5 * sin(nmode * phiBw + phs + 0.9) + 0.18 * sin((nmode + 3.0) * phiBw - 0.7 * phs), 0.0, 1.0);
        fingerF = pow(1.0 - lobeF, 1.6);
        fingerB = pow(1.0 - lobeB, 1.6);
        // small-amplitude scallops only, not sawtooth fingers
        amp = (0.030 + 0.018 * flap) * grow;     // flapping edge (Lhuissier & Villermaux), more ragged
        indentF = amp * fingerF + 0.010 * grow * (vnoise(vec2(phiF * 1.8, sd + tp * 2.4)) - 0.5)
                      + 0.012 * grow * (vnoise(vec2(phiF * 9.0, sd + tp * 6.0)) - 0.5);
        indentB = amp * 0.75 * fingerB + 0.008 * grow * (vnoise(vec2(phiB * 1.8, sd + 4.0 + tp * 2.4)) - 0.5);
        frontF = front - indentF;
        frontB = front - indentB;
        ligLen = (0.045 + 0.020 * flap) * grow;
        tipF = fingerF * fingerF * fingerF;
        tipB = fingerB * fingerB * fingerB;
        // ligaments a little shorter and narrower with the thinner rim, measured in real distance
        tL = (frontF - gEF) / max(ligLen * 0.75 * kSF, 1e-3);
        tLB = (frontB - gEB) / max(ligLen * 0.75 * 0.85 * kSB, 1e-3);
        aaL = min(fwidth(tL), 0.5), aaLB = min(fwidth(tLB), 0.5);   // ligament ends at least ~1 px soft
        ligMaskF = tipF * smoothstep(-0.08 - aaL, 0.02 + aaL, tL) * (1.0 - smoothstep(0.82 - aaL, 1.15 + aaL, tL));
        ligMaskB = tipB * smoothstep(-0.08 - aaLB, 0.02 + aaLB, tLB) * (1.0 - smoothstep(0.82 - aaLB, 1.15 + aaLB, tLB));
        bulbF = tipF * exp(-sq((tL - 0.88) / 0.12));
        bulbB = tipB * exp(-sq((tLB - 0.88) / 0.12));
        pxEF = max(fwidth(gEF - frontF), 1e-5);                // effective units per pixel across the edge (incl. the scallops)
        pxEB = max(fwidth(gEB - frontB), 1e-5);
        aaF = clamp(0.75 * pxEF, 1e-3, 0.15), aaB = clamp(0.75 * pxEB, 1e-3, 0.15);   // ~1 px
        // sub-frame motion blur. The front advances at a constant rate in effective units; where the
        // real rim is much faster than average (black film: 1 / kS large) it would jump across the film between
        // frames, so the film it crossed during the exposure fades out along that path and the rim smears.
        effRate = PI * popRate(p) / (T_FRONT * DUR);   // rate of the eased clock
        // even in coloured film the rim moves tens of px per 60 Hz frame: a light blur there too
        mbF = rimLiveMB(p) * effRate * SHUTTER * max(0.35, smoothstep(1.4, 3.2, 1.0 / kSF));
        mbB = rimLiveMB(p) * effRate * SHUTTER * max(0.35, smoothstep(1.4, 3.2, 1.0 / kSB));
        rawAliveF = max(smoothstep(frontF - mbF - aaF, frontF + aaF, gEF), ligMaskF);
        rawAliveB = max(smoothstep(frontB - mbB - aaB, frontB + aaB, gEB), ligMaskB);
        // the Culick rim as a thin liquid line: ~2 px in black film, thickening to ~4 px as it collects
        // liquid (rim radius ~ sqrt(collected film per length)); never under 1.8 px so it stays anti-aliased.
        rimPx = clamp(1.8 + 2.2 * sqrt(max(collF, 0.0) / 700.0), 1.8, 4.0);
        rimD = (gEF - frontF) / pxEF;                          // signed px from the rim, + = film side
        // smeared over the path it covered during the exposure, same total light
        mbPx = mbF / pxEF;
        rimProf = exp(-sq(max(abs(rimD + 0.5 * mbPx) - 0.5 * mbPx, 0.0) / (0.6 * rimPx))) * rimPx / (rimPx + mbPx);
        // the same Culick line where the rim runs over the back wall, seen through the hole
        rimPxB = clamp(1.8 + 2.2 * sqrt(max(collB, 0.0) / 700.0), 1.8, 4.0);
        rimDB = (gEB - frontB) / pxEB, mbPxB = mbB / pxEB;
        rimProfB = exp(-sq(max(abs(rimDB + 0.5 * mbPxB) - 0.5 * mbPxB, 0.0) / (0.6 * rimPxB))) * rimPxB / (rimPxB + mbPxB);
    }
    float aliveF = mix(1.0, rawAliveF, popped);
    float aliveB = mix(1.0, rawAliveB, popped);
    float rimLive = popped * smoothstep(0.0, 0.03, tp) * (1.0 - smoothstep(0.78, 1.04, tp));   // rim fades in
    float ligWet = (ligMaskF * 0.10 + bulbF * 0.14) * rimLive;
    float hole = popped * (1.0 - rawAliveF);
    // the rim's brightness flickers along it as the edge flaps
    float flk = 0.55 + 0.9 * (0.5 + 0.5 * sin(23.0 * phiF + 45.0 * t + phs));
    float flkB = 0.55 + 0.9 * (0.5 + 0.5 * sin(23.0 * phiB + 45.0 * t + phs));   // the far rim's own flapping

    // where both faces are gone and no far rim is near (< 1e-4), the film block below adds nothing: skip it
    float rimABc = (rimProfB * 0.33 * flkB + ligMaskB * 0.10 + bulbB * 0.14) * rimLive * max(fk, 0.45 * popped);
    bool filmGone = aliveF == 0.0 && aliveB == 0.0 && rimABc < 1e-4;
    vec4 outc = vec4(0.0);
    float hF0s = -1.0;   // the front film thickness, kept for the rim brush when the film block computed it
    if (inside > 0.0 && !filmGone) {
        // window seen through the bubble: squeezed into the disc, compressed towards the rim
        vec2 q = d / b;
        vec2 qc = q / max(1.0, length(q));
        vec2 src = mix(q, discToSquare(sphereLens(qc, 0.55)), k);
        vec4 win = textureLod(tex, wr.xy + clamp(0.5 + 0.5 * src, 0.0, 1.0) * wr.zw, 0.0);   // explicit LOD (non-uniform branch)
        // a real bubble does not contain the window: while it rounds, the content shrinks into the ball
        // and dissolves completely (stylised: a thin film does not refract), gone by the hand-over of the shape
        // modes; from then on it is a plain bubble, the film and the room only
        // the ghost goes with the film (nothing of the window is left in the hole)
        float ca = win.a * (1.0 - 0.9 * fk) * gGh * aliveF;    // the window's surface is what became film (its old share, then faded out by gGh)
        vec3 cl = srgbToLinear(win.rgb / max(win.a, 1e-4)) * ca;    // linear, premultiplied

        // film optics; the film thickens a little just ahead of the rim (collected liquid)
        float ci = max(z, max(0.03, sqrt(1.0 / max(R, 8.0))));   // limb shaded half a pixel in
        vec2 s = gd * asin(min(rho, 1.0));                        // surface coordinates (the full dome)
        // the film ahead of the rim is undisturbed (no aureole); the thickening stays close to it
        float hBoost = 160.0 * popped * exp(-max(gEF - frontF, 0.0) / kSF * 30.0) * aliveF * rimLive
                     * clamp(sqrt(max(collF, 0.0) / 700.0), 0.0, 1.0);   // grows with the liquid the rim has collected
        // the film fades in over fk = 2^-12..2^-8 (log scale), never faster than it would by itself, so a dark window
        // shows no step; below 2^-12 it is invisible and its maths is skipped
        float fkOn = fk * smoothstep(-12.0, -8.0, log2(max(fk, 1e-12)));
        float fkF = fkOn * aliveF, fkB = fkOn * aliveB;
        // the thicknesses only where they are used (a gone face with no rim close by needs none)
        float rimA = (rimProf * rimLive * 0.33 * flk + ligWet) * max(fk, 0.45 * popped) * (1.0 - hole);
        float hF0 = 0.0;
        if (fkF > 0.0 || rimA > 1e-4) { hF0 = filmThickness(s, t, sd, t); hF0s = hF0; }
        // aureole (McEntee & Mysels): thin film ahead of the rim is pushed into a faint thicker zone
        float aure = 45.0 * popped * exp(-max(gEF - frontF, 0.0) / kSF * 7.0) * aliveF * rimLive * (1.0 - smoothstep(90.0, 200.0, hF0));
        float hF = clamp(hF0 + hBoost + aure, 5.0, 4000.0);
        // no timed nucleus: the hole starts in the black film that h itself produces (Newton black in some seeds)
        // the far rim thickens the back film ahead of it the same way (its own distance and collected liquid)
        float hBoostB = 160.0 * popped * exp(-max(gEB - frontB, 0.0) / kSB * 30.0) * aliveB * rimLive
                      * clamp(sqrt(max(collB, 0.0) / 700.0), 0.0, 1.0);
        float hB = clamp((fkB > 0.0 || rimABc > 1e-4 ? filmThickness(vec2(-s.x, s.y) * 1.07 + vec2(2.3, 0.0), t * 1.1, sd + 3.7, t) : 0.0) + hBoostB, 5.0, 4000.0);
        // the back wall and its upside-down twin stay through the hole: the far film is only gone where
        // the rim has swept over it (aliveB), so it vanishes with the rim, not by a timer
        vec3 RF = vec3(0.0), RB = vec3(0.0);
        if (fkF > 0.0 && fkB > 0.0) {   // both films in one pass
            vec3 f1, f2;
            filmReflectance2(hF, hB, ci, f1, f2);
            RF = min(f1 * fkF, vec3(0.85)); RB = min(f2 * fkB, vec3(0.85));
        } else if (fkF > 0.0) RF = min(filmReflectance(hF, ci) * fkF, vec3(0.85));
        else if (fkB > 0.0) RB = min(filmReflectance(hB, ci) * fkB, vec3(0.85));
        vec3 rdF = vec3(2.0 * ci * nrm.xy, 2.0 * ci * ci - 1.0);   // mirror direction on the front face
        vec3 rdB = vec3(-2.0 * ci * nrm.xy, 2.0 * ci * ci - 1.0);  // inside of the back face (concave)
        vec3 TF = 1.0 - RF, TB = 1.0 - RB;
        vec4 envF = environment(rdF, 1.0);
        // floor for the arch's reflectance: a share of a plain (non-interfering) film's Fresnel reflectance
        float fres = 0.02 + 0.98 * pow(1.0 - ci, 5.0);
        float rPlain = 2.0 * fres / (1.0 + fres);
        gRfl = 1.0 * rPlain * fkF;
        vec3 col = TF * TB * cl + reflectEnv(RF, vec4(envF.rgb, 0.0));
        vec3 hl = reflectEnv(RF, vec4(vec3(0.0), envF.a));   // the key light's reflection, kept apart for the shoulder
        gRfl = 1.0 * rPlain * fkB;
        // the inside of the far wall: the same light size (for a distant light a convex and a concave mirror of one
        // radius give the same image size, point-reflected through the centre)
        vec4 envB = environmentBack(rdB, 1.0);
        // The twin's ray enters through the front film here (T_F) and, for the light's direction, leaves through the
        // far wall on the opposite side (T_B there): its light is dimmed by T_F x T_B(exit). The exit point's film is
        // not known here, so this pixel's TF stands in for both (TF^2, within a few per cent of the films' T).
        // The far wall's room reflection is drawn at 0.9 (a chosen faintness, close to the same factor).
        if (fkB > 0.0) { col += TF * reflectEnv(RB, vec4(envB.rgb, 0.0)) * 0.9; hl += TF * TF * reflectEnv(RB, vec4(vec3(0.0), envB.a)); }
        // the pooled liquid is micrometres of soapy water: no colours, a little milky (micelles, micro-bubbles)
        float milk = max(smoothstep(1500.0, 3200.0, hF) * fkF, 0.6 * smoothstep(1500.0, 3200.0, hB) * fkB);
        col += milk * (0.05 + 0.13 * min(envF.rgb + 0.3 * envF.a, vec3(1.0))) * vec3(0.95, 0.96, 0.98);
        float trans = dot(TF * TB, vec3(0.3333));
        float a = 1.0 - trans * (1.0 - ca);
        // Culick rim: collected soapy water (thicker film + softbox specular), not a grey glow; the real rim is
        // ~0.3 mm: dim, its brightness flickering along it as the edge flaps (flk)
        // the far rim on the back wall, seen through the hole and (dimmed by it) through the intact front film
        float rimAB = rimABc * mix(dot(TF, vec3(0.3333)), 1.0, hole);
        if (rimA > 1e-4) {   // only where the rim shows at all
            // the rim is micrometre-thick water, far past the coherence of daylight: colourless
            col += rimColour(hF, ci, envF) * rimA;
        }
        // the far rim is the same water tube seen from the inside: as bright, lit by what the back surface sees
        if (rimAB > 1e-4) {
            col += rimColour(hB, ci, envB) * rimAB;
        }
        // exposure shoulder for the light only: linear up to 0.75 of the headroom above everything else (film,
        // milk and rims; it comes last, so the light itself never pushes the sum past white), then it rolls
        // smoothly (C1) into white, per channel, so the core blows out while its edges and the dimmer film keep
        // their colours
        vec3 room = max(1.0 - col, vec3(1e-3)), kn = 0.75 * room;
        col += min(hl, kn) + (room - kn) * (1.0 - exp(-max(hl - kn, 0.0) / (room - kn)));
        a = max(a, max(maxc(col), (rimA + rimAB) * 0.9));
        // back to the display's (sRGB-ish) encoding, premultiplied. The rims' own reflection of the light can
        // push the sum past 1 (up to ~1.24, on any window, not only white ones): clip it to white here (a white
        // glint), so the brush and drops drawn over it see coverage <= 1
        vec3 u = clamp(col / max(a, 1e-5), 0.0, 1.0);
        outc = vec4(min(linearToSrgb(u) * a, vec3(1.0)), min(a, 1.0)) * inside;
    }

    bool inBox = all(greaterThan(local, vec2(0.0))) && all(lessThan(local, vec2(1.0)));
    if (popped > 0.5 && inBox) {
        vec4 burst = vec4(0.0);
        // ---- the dusty brush at the rim: thin wet highlight, dusty body, fine streaks (no shadow: a spray of water casts none worth seeing) ----
        if (rimLive > 0.0 && dl < R + 22.0) {
            vec2 s = gd * asin(min(rho, 1.0));
            float behind = (frontF - gEF) / kSF;                // real radians behind the rim
            float ageBand = mix(0.014, 0.10, smoothstep(0.10, 0.70, tp));   // half the band
            float inBand = smoothstep(-0.010, 0.008, behind) * (1.0 - smoothstep(ageBand * 0.28, ageBand, behind));
            inBand *= rimLive;
            // drops and streaks detach from the rim and trail it: the brush starts just behind the line
            inBand *= smoothstep(0.5 * rimPx, 1.5 * rimPx, -rimD);
            float outside = max(dl - R, 0.0);
            inBand *= 1.0 - smoothstep(2.0, 14.0, outside);
            // the hole-side half of the thin rim line (the film side is drawn in the film block)
            float rimLight = rimProf * (1.0 - smoothstep(-0.5, 0.5, rimD)) * rimLive * (1.0 - smoothstep(2.0, 10.0, outside));
            if (inBand > 0.0 || rimLight > 0.002) {
                vec3 fcol = filmReflectance(clamp((hF0s >= 0.0 ? hF0s : filmThickness(s, t, sd, t)) + 80.0, 25.0, 1400.0), 0.55);
                vec3 fenc = linearToSrgb(fcol);              // fcol is linear; this block composites encoded values
                vec3 sprayTint = mix(vec3(0.82, 0.79, 0.73), fenc, 0.28);
                vec3 rimTint = mix(vec3(0.90, 0.88, 0.82), fenc, 0.20);
                vec4 col = outc;
                float rla = rimLight * mix(0.11, 0.25, smoothstep(0.05, 0.40, tp)) * flk;
                col = vec4(rimTint * rla, rla) + col * (1.0 - rla);
                // unresolved dusty body of the band
                float va = inBand * (1.0 - smoothstep(0.0, ageBand * 0.75, max(behind, 0.0))) * mix(0.08, 0.20, smoothstep(0.10, 0.50, tp));
                col = vec4(sprayTint * va, va) + col * (1.0 - va);
                if (inBand > 0.012) {
                    // resolved fine streaks: hairs with a droplet at the tip, in (angle, distance) cells
                    const float csP = 0.0085, csG = 0.0090;
                    vec2 ic = floor(vec2(phiF / csP, gF / csG));
                    vec3 accC = vec3(0.0);
                    float accA = 0.0;
                    float dsc = clamp(R / 290.0, 0.7, 1.8);
                    for (int oy = -1; oy <= 2; oy++) {
                        for (int ox = -1; ox <= 1; ox++) {
                            vec2 id = ic + vec2(float(ox), float(oy));
                            vec3 rh = hash32(id + vec2(sd * 3.1, 19.7));
                            if (rh.x < 0.14) continue;
                            vec3 rh2 = hash32(id + vec2(sd * 1.7, 8.3));
                            vec2 ctr = (id + rh.xy) * vec2(csP, csG);
                            vec2 dlt = vec2(phiF, gF) - ctr;
                            dlt.x = dlt.x - 2.0 * PI * floor(dlt.x / (2.0 * PI) + 0.5);
                            float arc = max(sin(max(ctr.y, 0.08)), 0.08);
                            vec2 dpx = vec2(dlt.x * arc, dlt.y) * R;
                            float ang = (rh2.x - 0.5) * 0.40;
                            vec2 along = vec2(sin(ang), cos(ang));
                            vec2 acr = vec2(-along.y, along.x);
                            float len = mix(4.0, 18.0, rh.z) * dsc;
                            float wid0 = mix(0.32, 0.95, rh2.y * rh2.y) * dsc;
                            float wid = sqrt(wid0 * wid0 + 0.36);   // pixel filter (~1 px), same light
                            float wk = wid0 / wid;
                            float ua = dot(dpx, along) / max(len, 0.4);
                            float ub = dot(dpx, acr) / max(wid, 0.16);
                            float taper = 1.0 + 0.70 * clamp(ua, 0.0, 1.0);
                            float hair = exp(-ub * ub * taper * taper * 2.8) * (1.0 - smoothstep(0.70, 1.12, abs(ua)));
                            vec2 tip = dpx - along * len * 0.88;
                            float trad0 = mix(0.30, 0.85, rh2.z) * dsc;
                            float trad = sqrt(trad0 * trad0 + 0.25);   // pixel filter
                            float tk = (trad0 / trad) * (trad0 / trad);
                            float tdd = length(tip) / max(trad, 0.20);
                            float drop = exp(-tdd * tdd * 2.5);
                            float glint = 0.50 * exp(-ub * ub * 11.0) * exp(-ua * ua * 3.0) + 0.40 * exp(-tdd * tdd * 8.0);
                            float sa = (hair * 0.55 * wk + drop * 0.40 * tk + glint * 0.16 * wk) * inBand * mix(0.50, 1.0, rh.y);
                            accC = accC + (sprayTint * sa + vec3(0.07) * glint * sa) * (1.0 - accA);
                            accA = accA + sa * (1.0 - accA);
                        }
                    }
                    accA = min(accA, 0.62);
                    accC = min(accC, vec3(accA));
                    col = vec4(accC, accA) + col * (1.0 - accA);
                }
                outc = col;
            }
        }
        // ---- film drops: ~10^3 small watery beads (a handful big) and a fine mist, shed all along the sweep ----
        // drops live to the end of the effect; the beads (big ones) fall up to ~2 R from the centre, the mist
        // stays within 1.5 R
        if (dl < 2.0 * R + 8.0) {
            vec3 Lk = L_KEY;          // the arched window light (see environment)
            for (int layer = 0; layer < (dl < 1.5 * R + 8.0 ? 3 : 2); layer++)   // layer 3 (back-face mist) skipped; front mist denser
                over(burst, dropLayer(layer, d, R, p, sd, rp, ax, ay, Lk, (layer & 1) == 0 ? vec3(gF, gEF, kSF) : vec3(gB, gEB, kSB)));
        }
        // keep the drops inside the window's box: they fade out near its edges
        vec2 eb = min(local, 1.0 - local) * size;
        burst *= smoothstep(0.0, 24.0, min(eb.x, eb.y));
        over(outc, burst);
    }
    if (!inBox) outc = vec4(0.0);
    // clamped to 1, exactly what an 8-bit target does anyway, so a 10-bit or float target never gets
    // coverage above 1 (clamping the coverage a itself, earlier, would dim the highlights' colours)
    fragColor = min(outc, vec4(1.0));
}
