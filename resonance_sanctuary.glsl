// Resonance Sanctuary — Optimized 60FPS Bi-Directional Audio-Visual Instrument Shader
// Host provides:
//   iResolution, iTime, iFrame
//   uCamPos (vec3), uCamTarget (vec3)
//   uAudio (vec4: bass, mid, high, energy from Web Audio AnalyserNode)
//   uRipples[8] (vec4: worldX, worldZ, birthTime, pitchNorm)
//   uCorePulse (float: 0..1), uPillarAngle (float), uPillarPulse (float)
//   uMood (float: 0=Golden Pentatonic, 1=Indigo Hirajoshi, 2=Aurora Lydian)

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float PI  = 3.14159265358979;
const float TAU = 6.28318530717959;
// Clamp to [0,1].
float saturate(float x) { return clamp(x, 0.0, 1.0); }
vec3 saturate(vec3 x) { return clamp(x, 0.0, 1.0); }
// Squared length.
float dot2(vec2 v) { return dot(v, v); }
float dot2(vec3 v) { return dot(v, v); }
// 2D rotation matrix. `rot2(a) * v` rotates v counter-clockwise by a radians. (cos, sin) is renormalized because GLSL ES leaves trig precision undefined: on SwiftShader and some mobile GPUs a raw cos/sin pair is far enough from unit length that rotations stop preserving distances.
mat2 rot2(float a) {
    vec2 cs = normalize(vec2(cos(a), sin(a)));
    return mat2(cs.x, cs.y, -cs.y, cs.x);
}

// ---- shader-skills library: hash ----
// PCG-style 1D integer hash.
uint pcgHash(uint v) {
    uint state = v * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}
// 3D integer hash, three decorrelated outputs.
uvec3 pcg3d(uvec3 v) {
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    return v;
}
// Map a uint to [0,1) using the top 24 bits, so the result can never round up to 1.0.
float uintToUnit(uint h) { return float(h >> 8u) * (1.0 / 16777216.0); }
vec2 uintToUnit(uvec2 h) { return vec2(h >> 8u) * (1.0 / 16777216.0); }
vec3 uintToUnit(uvec3 h) { return vec3(h >> 8u) * (1.0 / 16777216.0); }
vec4 uintToUnit(uvec4 h) { return vec4(h >> 8u) * (1.0 / 16777216.0); }
// Random float in [0,1) for an integer-valued 2D input.
float hash12(vec2 p) {
    uvec2 q = uvec2(ivec2(floor(p)));
    return uintToUnit(pcgHash(q.x + pcgHash(q.y)));
}
// Random vec2 in [0,1)^2 for an integer-valued 2D input.
vec2 hash22(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x2545u))).xy;
}
// Random vec3 in [0,1)^3 for an integer-valued 3D input.
vec3 hash33(vec3 p) { return uintToUnit(pcg3d(uvec3(ivec3(floor(p))))); }

// ---- shader-skills library: noise ----
// Quintic fade 6t^5 - 15t^4 + 10t^3: C2-continuous interpolation weights for lattice noise.
vec2 quinticFade(vec2 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
vec3 quinticFade(vec3 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
// Derivative of quinticFade: 30 t^2 (t - 1)^2.
vec2 quinticFadeDeriv(vec2 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
vec3 quinticFadeDeriv(vec3 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
// Unit gradient for a 2D lattice point.
vec2 latticeGradient(vec2 cell) {
    float a = TAU * hash12(cell);
    return vec2(cos(a), sin(a));
}
// 2D gradient (Perlin-style) noise with analytic derivatives. Returns vec3(value, d/dx, d/dy). Gradient noise has less grid-aligned blockiness than value noise. Prefer it for fBm.
vec3 gradientNoiseD(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = quinticFade(f), du = quinticFadeDeriv(f);
    vec2 ga = latticeGradient(i);
    vec2 gb = latticeGradient(i + vec2(1.0, 0.0));
    vec2 gc = latticeGradient(i + vec2(0.0, 1.0));
    vec2 gd = latticeGradient(i + vec2(1.0, 1.0));
    float va = dot(ga, f);
    float vb = dot(gb, f - vec2(1.0, 0.0));
    float vc = dot(gc, f - vec2(0.0, 1.0));
    float vd = dot(gd, f - vec2(1.0, 1.0));
    float k = va - vb - vc + vd;
    float value = va + u.x * (vb - va) + u.y * (vc - va) + u.x * u.y * k;
    vec2 deriv = ga + u.x * (gb - ga) + u.y * (gc - ga) + u.x * u.y * (ga - gb - gc + gd)
               + du * (vec2(vb - va, vc - va) + u.yx * k);
    return vec3(value, deriv);
}
// 2D gradient noise.
float gradientNoise(vec2 p) { return gradientNoiseD(p).x; }
// Dot product of a hashed 3D gradient with the offset to its lattice corner.
float latticeGradDot(vec3 cell, vec3 corner, vec3 f) {
    vec3 g = hash33(cell + corner) * 2.0 - 1.0;
    return dot(g, f - corner);
}
// 3D gradient noise.
float gradientNoise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f);
    return mix(mix(mix(latticeGradDot(i, vec3(0, 0, 0), f), latticeGradDot(i, vec3(1, 0, 0), f), u.x),
                   mix(latticeGradDot(i, vec3(0, 1, 0), f), latticeGradDot(i, vec3(1, 1, 0), f), u.x), u.y),
               mix(mix(latticeGradDot(i, vec3(0, 0, 1), f), latticeGradDot(i, vec3(1, 0, 1), f), u.x),
                   mix(latticeGradDot(i, vec3(0, 1, 1), f), latticeGradDot(i, vec3(1, 1, 1), f), u.x), u.y), u.z);
}
// 3D gradient noise with analytic derivatives. Returns vec4(value, d/dx, d/dy, d/dz); value equals gradientNoise(p). The trilinear blend is expanded as a polynomial in the fade weights, so the gradient is the same blend of the corner gradients plus the chain-rule term of the fade.
vec4 gradientNoiseD(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f), du = quinticFadeDeriv(f);
    vec3 g000 = hash33(i) * 2.0 - 1.0;
    vec3 g100 = hash33(i + vec3(1, 0, 0)) * 2.0 - 1.0;
    vec3 g010 = hash33(i + vec3(0, 1, 0)) * 2.0 - 1.0;
    vec3 g110 = hash33(i + vec3(1, 1, 0)) * 2.0 - 1.0;
    vec3 g001 = hash33(i + vec3(0, 0, 1)) * 2.0 - 1.0;
    vec3 g101 = hash33(i + vec3(1, 0, 1)) * 2.0 - 1.0;
    vec3 g011 = hash33(i + vec3(0, 1, 1)) * 2.0 - 1.0;
    vec3 g111 = hash33(i + vec3(1, 1, 1)) * 2.0 - 1.0;
    float v000 = dot(g000, f);
    float v100 = dot(g100, f - vec3(1, 0, 0));
    float v010 = dot(g010, f - vec3(0, 1, 0));
    float v110 = dot(g110, f - vec3(1, 1, 0));
    float v001 = dot(g001, f - vec3(0, 0, 1));
    float v101 = dot(g101, f - vec3(1, 0, 1));
    float v011 = dot(g011, f - vec3(0, 1, 1));
    float v111 = dot(g111, f - vec3(1, 1, 1));
    // value = v000 + kx u.x + ky u.y + kz u.z + kxy u.x u.y + kyz u.y u.z + kzx u.z u.x + kxyz u.x u.y u.z
    float kx = v100 - v000, ky = v010 - v000, kz = v001 - v000;
    float kxy = v000 - v100 - v010 + v110;
    float kyz = v000 - v010 - v001 + v011;
    float kzx = v000 - v100 - v001 + v101;
    float kxyz = -v000 + v100 + v010 - v110 + v001 - v101 - v011 + v111;
    float value = v000 + kx * u.x + ky * u.y + kz * u.z
                + kxy * u.x * u.y + kyz * u.y * u.z + kzx * u.z * u.x + kxyz * u.x * u.y * u.z;
    vec3 grad = g000 + (g100 - g000) * u.x + (g010 - g000) * u.y + (g001 - g000) * u.z
              + (g000 - g100 - g010 + g110) * u.x * u.y
              + (g000 - g010 - g001 + g011) * u.y * u.z
              + (g000 - g100 - g001 + g101) * u.z * u.x
              + (-g000 + g100 + g010 - g110 + g001 - g101 - g011 + g111) * u.x * u.y * u.z
              + du * vec3(kx + kxy * u.y + kzx * u.z + kxyz * u.y * u.z,
                          ky + kxy * u.x + kyz * u.z + kxyz * u.x * u.z,
                          kz + kyz * u.y + kzx * u.x + kxyz * u.x * u.y);
    return vec4(value, grad);
}
const int FBM_MAX_OCTAVES = 12;
// Fractional Brownian motion over 2D gradient noise. Each octave is rotated to hide lattice alignment. persistence 0.5 is the classic look (H = 1). Lower is smoother, higher is rougher.
float fbm(vec2 p, int octaves, float lacunarity, float persistence) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return 1.4 * sum / norm;
}
// 2D fBm with the usual defaults (lacunarity 2.01 so octave peaks never re-align, persistence 0.5).
float fbm(vec2 p, int octaves) { return fbm(p, octaves, 2.01, 0.5); }
// fBm over 3D gradient noise.
float fbm(vec3 p, int octaves, float lacunarity, float persistence) {
    const mat3 octaveRotation = mat3(0.00, 0.80, 0.60,
                                     -0.80, 0.36, -0.48,
                                     -0.60, -0.48, 0.64);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec3(17.13, -3.71, 5.29);
    }
    return sum / norm;
}

// ---- shader-skills library: sdf3d ----
// Box with rounded edges. The outer size stays b; r is the edge radius (r <= min(b)).
float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}
// Torus in the XZ plane. t.x = major radius, t.y = tube radius.
float sdTorus(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.xz) - t.x, p.y);
    return length(q) - t.y;
}
// Vertical capped cylinder from y = -h to y = +h, radius r.
float sdCylinder(vec3 p, float h, float r) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}
// Capped cone (frustum) from y = -h (radius r1) to y = +h (radius r2). Set r2 = 0 for a pointed cone. Exact everywhere, including the base cap. Points below the base are outside.
float sdCappedCone(vec3 p, float h, float r1, float r2) {
    vec2 q = vec2(length(p.xz), p.y);
    vec2 top = vec2(r2, h);
    vec2 side = vec2(r2 - r1, 2.0 * h);
    vec2 toCap = vec2(q.x - min(q.x, (q.y < 0.0) ? r1 : r2), abs(q.y) - h);
    vec2 toSide = q - top + side * clamp(dot(top - q, side) / dot2(side), 0.0, 1.0);
    float s = (toSide.x < 0.0 && toCap.y < 0.0) ? -1.0 : 1.0;
    return s * sqrt(min(dot2(toCap), dot2(toSide)));
}
// Regular octahedron with "radius" s (vertex distance from center). Bound version.
float sdOctahedron(vec3 p, float s) {
    p = abs(p);
    return (p.x + p.y + p.z - s) * 0.57735027;
}

// ---- shader-skills library: operators ----
// Shape a with shape b cut out of it.
float opSubtract(float a, float b) { return max(a, -b); }
// Round a shape by r. Grows it outward; shrink the inner shape by r first to keep its size.
float opRound(float d, float r) { return d - r; }

// ---- shader-skills library: domain ----
// Polar repetition into n sectors around the origin. Returns the point rotated into the sector centered on +X. Single evaluation: exact for shapes symmetric about their sector's center line. For asymmetric or per-sector-varying shapes, evaluate this sector and its neighbor and take the min (see references/sdf-library-guide.md).
vec2 domPolar(vec2 p, float n) {
    if (dot(p, p) < 1e-20) return p;
    float sector = TAU / n;
    float id = floor(atan(p.y, p.x) / sector + 0.5);
    return rot2(-id * sector) * p;
}

// ---- shader-skills library: raymarch ----
#define ZERO (min(iFrame, 0))
vec2 map(vec3 p);
// Surface normal from 4 tetrahedral samples (cheaper than 6 central differences, and still centered). eps should scale with distance, e.g. 0.0005 * t: that filters distant detail and avoids sparkling.
vec3 calcNormal(vec3 p, float eps) {
    vec3 n = vec3(0.0);
    for (int i = ZERO; i < 4; i++) {
        vec3 e = 0.5773 * (2.0 * vec3((((i + 3) >> 1) & 1), ((i >> 1) & 1), (i & 1)) - 1.0);
        n += e * map(p + e * eps).x;
    }
    return normalize(n);
}
// Ambient occlusion from 5 distance samples along the normal. Compares the expected distance with the actual one. scale is the sampling reach in scene units (about 0.12 for a unit-sized object). Returns 0 (occluded) .. 1 (open).
float calcAO(vec3 p, vec3 n, float scale) {
    float occ = 0.0;
    float weight = 1.0;
    for (int i = ZERO; i < 5; i++) {
        float h = 0.01 + scale * float(i) / 4.0;
        float d = map(p + h * n).x;
        occ += (h - d) * weight;
        weight *= 0.95;
    }
    return clamp(1.0 - 3.0 * occ / max(scale / 0.12, 1e-3), 0.0, 1.0);
}

// ---- shader-skills library: intersect ----
// Ray vs plane dot(p, n) + h = 0 (unit n). Returns t, which is negative when the plane is behind the ray or parallel to it.
float iPlane(vec3 ro, vec3 rd, vec3 n, float h) {
    float denom = dot(rd, n);
    if (abs(denom) < 1e-8) return -1.0;
    return -(dot(ro, n) + h) / denom;
}

// ---- shader-skills library: camera ----
// Camera-to-world matrix looking from ro toward ta, with roll in radians. Columns are (right, up, forward).
mat3 cameraMatrix(vec3 ro, vec3 ta, float roll) {
    vec3 w = normalize(ta - ro);
    vec3 up = vec3(sin(roll), cos(roll), 0.0);
    vec3 u = normalize(cross(w, up));
    vec3 v = cross(u, w);
    return mat3(u, v, w);
}
// Focal length (the z of the view-space ray) for a vertical field of view in degrees.
float fovToFocal(float fovDegrees) { return 1.0 / tan(radians(fovDegrees) * 0.5); }
// Primary ray direction for screen point uv. focal is about 1.5-2.5 for natural framing (see fovToFocal).
vec3 cameraRay(mat3 cam, vec2 uv, float focal) {
    return normalize(cam * vec3(uv, focal));
}

// ---- shader-skills library: shading ----
// Schlick Fresnel. u is VoH for lights and NoV for environment reflections and rims. f0 = 0.04 for dielectrics (plastic, skin, stone, water ~0.02); for metals f0 = base color.
vec3 fresnelSchlick(float u, vec3 f0) {
    float m = clamp(1.0 - u, 0.0, 1.0);
    float m2 = m * m;
    return f0 + (1.0 - f0) * (m2 * m2 * m);
}
// GGX / Trowbridge-Reitz normal distribution. alpha = roughness^2.
float distributionGGX(float NoH, float alpha) {
    float a2 = alpha * alpha;
    float d = NoH * NoH * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d);
}
// Height-correlated Smith visibility. Already contains the 1 / (4 NoL NoV) term.
float visibilitySmithGGX(float NoV, float NoL, float alpha) {
    float a2 = alpha * alpha;
    float gv = NoL * sqrt(NoV * NoV * (1.0 - a2) + a2);
    float gl = NoV * sqrt(NoL * NoL * (1.0 - a2) + a2);
    return 0.5 / max(gv + gl, 1e-6);
}
// Microfacet specular for one light: pi * D * V * F * NoL (artist units). roughness is perceptual, in [0,1].
vec3 specularGGX(vec3 n, vec3 v, vec3 l, float roughness, vec3 f0) {
    vec3 h = normalize(v + l);
    float NoL = clamp(dot(n, l), 0.0, 1.0);
    float NoV = max(dot(n, v), 1e-4);
    float NoH = clamp(dot(n, h), 0.0, 1.0);
    float VoH = clamp(dot(v, h), 0.0, 1.0);
    float alpha = max(roughness, 0.045);
    alpha *= alpha;
    return PI * distributionGGX(NoH, alpha) * visibilitySmithGGX(NoV, NoL, alpha) * fresnelSchlick(VoH, f0) * NoL;
}
// Complete metallic-roughness shading for one light (diffuse + specular, NoL included, artist units). Multiply by light color and shadow. Keep albedo around 0.05-0.7 (linear); brighten lights, not albedo.
vec3 shadePBR(vec3 n, vec3 v, vec3 l, vec3 albedo, float roughness, float metallic) {
    vec3 f0 = mix(vec3(0.04), albedo, metallic);
    float NoL = clamp(dot(n, l), 0.0, 1.0);
    vec3 F = fresnelSchlick(max(dot(n, v), 0.0), f0);
    vec3 diffuse = albedo * (1.0 - metallic) * (1.0 - F) * NoL;
    return diffuse + specularGGX(n, v, l, roughness, f0);
}
// Split-sum environment specular without a lookup texture (Karis 2014, after Lazarov). Multiply by the sky or environment color in the reflection direction.
vec3 envBRDFApprox(vec3 f0, float NoV, float roughness) {
    vec4 r = roughness * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
    float a = min(r.x * r.x, exp2(-9.28 * NoV)) * r.x + r.y;
    vec2 ab = vec2(-1.04, 1.04) * a + r.zw;
    return f0 * ab.x + ab.y;
}
// Hemisphere light: sky color from above blended to ground color from below.
vec3 hemisphereLight(vec3 n, vec3 skyColor, vec3 groundColor) {
    return mix(groundColor, skyColor, 0.5 + 0.5 * n.y);
}
// Rim light from the viewing angle: strongest at silhouettes.
float rimLight(vec3 n, vec3 v, float power) {
    return pow(clamp(1.0 - dot(n, v), 0.0, 1.0), power);
}

// ---- shader-skills library: color ----
// Exact sRGB decode (EOTF): encoded [0,1] -> linear.
vec3 srgbToLinear(vec3 c) {
    c = max(c, 0.0);
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}
// Oklab -> linear sRGB. The result can fall outside [0,1] for saturated colors, so clamp after tonemapping.
vec3 oklabToLinearSrgb(vec3 lab) {
    vec3 lms = lab * mat3(1.0, 0.3963377774, 0.2158037573,
                          1.0, -0.1055613458, -0.0638541728,
                          1.0, -0.0894841775, -1.2914855480);
    lms = lms * lms * lms;
    return lms * mat3(4.0767416621, -3.3077115913, 0.2309699292,
                      -1.2684380046, 2.6097574011, -0.3413193965,
                      -0.0041960863, -0.7034186147, 1.7076147010);
}
// OkLCh (lightness, chroma, hue in radians) -> linear sRGB. Hue sweeps keep lightness constant. L about 0.4-0.9, C about 0.05-0.2 stays mostly in gamut.
vec3 oklchToLinearSrgb(vec3 lch) {
    return oklabToLinearSrgb(vec3(lch.x, lch.y * cos(lch.z), lch.y * sin(lch.z)));
}
// Approximate linear sRGB color of a blackbody at temperature kelvin (1000-15000 K), normalized to max channel 1. Uses the Krystek (1985) Planckian-locus fit -> XYZ -> sRGB.
vec3 blackbody(float kelvin) {
    float T = clamp(kelvin, 1000.0, 15000.0);
    float u = (0.860117757 + 1.54118254e-4 * T + 1.28641212e-7 * T * T) / (1.0 + 8.42420235e-4 * T + 7.08145163e-7 * T * T);
    float v = (0.317398726 + 4.22806245e-5 * T + 4.20481691e-8 * T * T) / (1.0 - 2.89741816e-5 * T + 1.61456053e-7 * T * T);
    float x = 3.0 * u / (2.0 * u - 8.0 * v + 4.0);
    float y = 2.0 * v / (2.0 * u - 8.0 * v + 4.0);
    vec3 xyz = vec3(x / y, 1.0, (1.0 - x - y) / y);
    vec3 rgb = xyz * mat3(3.2406, -1.5372, -0.4986,
                          -0.9689, 1.8758, 0.0415,
                          0.0557, -0.2040, 1.0570);
    rgb = max(rgb, 0.0);
    return rgb / max(max(rgb.r, rgb.g), max(rgb.b, 1e-6));
}

// ---- shader-skills library: tonemap ----
// AgX: log encoding plus a sigmoid inside an inset/outset gamut. Mid-grey 0.18 maps to about 0.5 display. Minimal implementation after Troy Sobotka's AgX and Benjamin Wrensch's polynomial fit (both MIT).
vec3 tonemapAgX(vec3 c) {
    const mat3 inset = mat3(0.842479062253094, 0.0423282422610123, 0.0423756549057051,
                            0.0784335999999992, 0.878468636469772, 0.0784336,
                            0.0792237451477643, 0.0791661274605434, 0.879142973793104);
    const mat3 outset = mat3(1.19687900512017, -0.0528968517574562, -0.0529716355144438,
                             -0.0980208811401368, 1.15190312990417, -0.0980434501171241,
                             -0.0990297440797205, -0.0989611768448433, 1.15107367264116);
    const float minEv = -12.47393, maxEv = 4.026069;
    c = inset * max(c, 0.0);
    c = clamp((log2(max(c, 1e-10)) - minEv) / (maxEv - minEv), 0.0, 1.0);
    vec3 x2 = c * c, x4 = x2 * x2;
    c = 15.5 * x4 * x2 - 40.14 * x4 * c + 31.96 * x4 - 6.868 * x2 * c + 0.4298 * x2 + 0.1191 * c - 0.00232;
    c = outset * c;
    return pow(max(c, 0.0), vec3(2.2));
}

// ---- shader-skills library: volume ----
// Analytic height fog for density a * exp(-b * y) along the ray segment [0, t]. Thick near the ground, thin above. Returns the fog amount in [0,1].
float heightFog(vec3 ro, vec3 rd, float t, float a, float b) {
    float base = a * exp(-ro.y * b);
    float amount = (abs(rd.y) < 1e-4) ? base * t
                                       : base * (1.0 - exp(-t * rd.y * b)) / (rd.y * b);
    return 1.0 - exp(-max(amount, 0.0));
}

// ---- shader-skills library: atmosphere ----
// Cheap analytic sky: horizon-to-zenith gradient, darker ground below the horizon, sun glow lobes. Returns linear radiance (roughly 0-2; the glow can exceed 1 near the sun).
vec3 simpleSky(vec3 rd, vec3 sunDir) {
    float y = max(rd.y, 0.0);
    vec3 zenith = vec3(0.12, 0.28, 0.62);
    vec3 horizon = vec3(0.62, 0.74, 0.88);
    vec3 col = mix(horizon, zenith, pow(y, 0.5));
    col = mix(col, vec3(0.28, 0.26, 0.24), 1.0 - smoothstep(-0.08, 0.0, rd.y));
    float mu = max(dot(rd, sunDir), 0.0);
    col += vec3(1.0, 0.75, 0.45) * (0.25 * pow(mu, 8.0) + 0.6 * pow(mu, 64.0) + 2.0 * pow(mu, 512.0));
    return col;
}
// Sun disk with antialiased edge and limb darkening (Neckel 1996). angularRadius in radians (the real sun is 0.00476; art often uses 3-10x). pixelAngle is the angular size of a pixel (about 2 / (iResolution.y * focal)). Returns a 0..1 shape tinted by limb darkening; multiply by a bright sun color (10-50).
vec3 sunDisk(vec3 rd, vec3 sunDir, float angularRadius, float pixelAngle) {
    float ang = acos(clamp(dot(rd, sunDir), -1.0, 1.0));
    float edge = 1.0 - smoothstep(angularRadius - pixelAngle, angularRadius + pixelAngle, ang);
    float r = clamp(ang / angularRadius, 0.0, 1.0);
    float muLimb = sqrt(max(1.0 - r * r, 0.0));
    vec3 limb = pow(vec3(muLimb), vec3(0.397, 0.503, 0.652));
    return edge * limb;
}

// ---- shader-skills library: post ----
// Natural (cos^4) vignette for a pinhole camera: uv is the screen point, focal the camera focal length. Wider lenses vignette more. Multiply HDR color before tonemapping.
float vignette(vec2 uv, float focal) {
    float f2 = focal * focal;
    float k = f2 / (f2 + dot(uv, uv));
    return k * k;
}
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
const float CAM_FOV_DEG      = 38.0;
const float EXPOSURE         = 1.12;
const float FOG_DENSITY      = 0.020;
const float FOG_FALLOFF      = 0.35;
const float CORE_BASE_Y      = 2.25;

// Material IDs
const float MAT_CONCRETE     = 1.0;
const float MAT_BRASS        = 2.0;
const float MAT_CORE         = 3.0;
const float MAT_BASALT       = 4.0;

vec2 minMat(vec2 a, vec2 b) {
    return (a.x < b.x) ? a : b;
}

vec3 getCorePos(float t) {
    return vec3(0.0, CORE_BASE_Y + 0.14 * sin(t * 0.9) + 0.12 * uCorePulse + 0.08 * uAudio.x, 0.0);
}

vec3 getSunDir() {
    float elev = mix(0.24, 0.13, clamp(uMood * 0.5, 0.0, 1.0));
    float azim = -2.30 + 0.35 * uMood;
    float ce = cos(elev);
    return normalize(vec3(cos(azim) * ce, sin(elev), sin(azim) * ce));
}

vec3 pitchColor(float pitchNorm) {
    float hue = mix(0.75, 4.25, clamp(pitchNorm, 0.0, 1.0)) + uMood * 0.85;
    return max(oklchToLinearSrgb(vec3(0.76, 0.16, hue)), vec3(0.0));
}

// -----------------------------------------------------------------------------
// Bounding-Culled Scene SDF: vec2(distance, materialId)
// -----------------------------------------------------------------------------
vec2 map(vec3 p) {
    float t = iTime;
    vec2 res = vec2(1e5, 0.0);

    // Cheap outer bounding sphere around the central sanctuary
    float dTempleBound = length(p - vec3(0.0, 2.20, 0.0)) - 4.35;
    if (dTempleBound < 0.25) {
        // 1. Stepped Floating Concrete Plinth
        float dPlinth = 1e5;
        if (p.y < 1.05) {
            float dStep0 = sdRoundBox(p - vec3(0.0, 0.14, 0.0), vec3(2.85, 0.10, 2.85), 0.03);
            float dStep1 = sdRoundBox(p - vec3(0.0, 0.34, 0.0), vec3(2.35, 0.11, 2.35), 0.025);
            float dStep2 = sdRoundBox(p - vec3(0.0, 0.54, 0.0), vec3(1.85, 0.10, 1.85), 0.02);
            dPlinth = min(dStep0, min(dStep1, dStep2));
            float dBasin = sdCylinder(p - vec3(0.0, 0.68, 0.0), 0.16, 1.15);
            dPlinth = opSubtract(dPlinth, dBasin);
        }

        // 2. Eight Radial Fluted Tapered Columns
        vec3 qCol = p;
        qCol.xz = domPolar(qCol.xz, 8.0);
        vec3 colLocal = qCol - vec3(1.92, 2.25, 0.0);
        float dCol = sdCappedCone(colLocal, 1.80, 0.16, 0.125);
        if (dCol < 0.08) {
            float fluteAngle = atan(colLocal.z, colLocal.x + 1e-6);
            dCol += 0.0055 * cos(fluteAngle * 10.0) * (1.0 - smoothstep(1.40, 1.65, abs(colLocal.y)));
            float dColBase = sdCylinder(colLocal - vec3(0.0, -1.72, 0.0), 0.08, 0.20);
            float dColCap  = sdCylinder(colLocal - vec3(0.0,  1.72, 0.0), 0.07, 0.18);
            dCol = min(dCol, min(dColBase, dColCap));
        }

        // 3. Cantilevered Brutalist Roof Slab with Open Sky Oculus
        float dRoof = 1e5;
        if (p.y > 3.40) {
            dRoof = sdRoundBox(p - vec3(0.0, 4.18, 0.0), vec3(2.55, 0.22, 2.55), 0.04);
            float dOculus = sdCylinder(p - vec3(0.0, 4.18, 0.0), 0.35, 1.18);
            dRoof = opSubtract(dRoof, dOculus);
            float dRoofLip = sdRoundBox(p - vec3(0.0, 3.92, 0.0), vec3(2.15, 0.06, 2.15), 0.02);
            dRoofLip = opSubtract(dRoofLip, sdCylinder(p - vec3(0.0, 3.92, 0.0), 0.20, 1.32));
            dRoof = min(dRoof, dRoofLip);
        }

        float dConcrete = min(dPlinth, min(dCol, dRoof));
        res = minMat(res, vec2(dConcrete, MAT_CONCRETE));

        // 4. Brushed Brass Trim & Reactive Gyroscopic Rings (culled near center)
        vec3 corePos = getCorePos(t);
        vec3 pcRaw = p - corePos;
        float rCore = length(pcRaw);
        float dBrass = 1e5;
        if (p.y < 1.0) {
            dBrass = min(dBrass, sdTorus(p - vec3(0.0, 0.64, 0.0), vec2(1.18, 0.028)));
        }
        if (p.y > 3.6) {
            dBrass = min(dBrass, sdTorus(p - vec3(0.0, 3.97, 0.0), vec2(1.20, 0.032)));
        }
        if (rCore < 1.45) {
            vec3 r1 = pcRaw;
            r1.yz = rot2(0.55 + t * 0.35 + uAudio.y * 0.6 + uCorePulse * 0.8) * r1.yz;
            r1.xz = rot2(t * 0.24 + uAudio.x * 0.4) * r1.xz;
            float dRing1 = sdTorus(r1, vec2(0.92 + 0.10 * uCorePulse + 0.06 * uAudio.y, 0.024 + 0.006 * uCorePulse));

            vec3 r2 = pcRaw;
            r2.xy = rot2(-0.65 - t * 0.42 - uAudio.z * 0.65 - uCorePulse * 0.9) * r2.xy;
            r2.yz = rot2(0.40 + t * 0.28 + uAudio.y * 0.45) * r2.yz;
            float dRing2 = sdTorus(r2, vec2(0.70 + 0.08 * uCorePulse, 0.018 + 0.005 * uAudio.x));
            dBrass = min(dBrass, min(dRing1, dRing2));

            // 5. Interactive Resonant Crystal Core
            vec3 pc = pcRaw;
            pc.xz = rot2(t * 0.55 + uCorePulse * 1.1) * pc.xz;
            pc.xy = rot2(0.25 * sin(t * 0.7) + 0.35 * uCorePulse) * pc.xy;
            float coreRadius = 0.45 + 0.11 * uCorePulse + 0.07 * uAudio.x;
            float dCore = opRound(sdOctahedron(pc, coreRadius), 0.025);
            res = minMat(res, vec2(dCore, MAT_CORE));
        } else {
            // Safe outer bound to core+rings so rays never overshoot
            res = minMat(res, vec2(rCore - 1.15, MAT_BRASS));
        }
        res = minMat(res, vec2(dBrass, MAT_BRASS));
    } else {
        res = minMat(res, vec2(dTempleBound, MAT_CONCRETE));
    }

    // 6. Distant Minimalist Basalt Monoliths (annular bounding shell cull)
    float rXZ = length(p.xz);
    float dPylonBound = max(abs(rXZ - 13.5) - 1.35, p.y - 5.45);
    if (dPylonBound < 0.30) {
        vec3 qPylon = p;
        qPylon.xz = domPolar(qPylon.xz, 6.0);
        float dPylon = sdRoundBox(qPylon - vec3(13.5, 2.4, 0.0), vec3(0.55, 2.8, 0.95), 0.05);
        res = minMat(res, vec2(dPylon, MAT_BASALT));
    } else {
        res = minMat(res, vec2(dPylonBound, MAT_BASALT));
    }

    return res;
}

// -----------------------------------------------------------------------------
// Fast Tuned Raymarching & Shadows
// -----------------------------------------------------------------------------
vec2 marchPrimary(vec3 ro, vec3 rd, float tmin, float tmax) {
    float t = tmin;
    for (int i = ZERO; i < 84; i++) {
        vec2 h = map(ro + rd * t);
        if (abs(h.x) < max(0.0008 * t, 0.0004)) return vec2(t, h.y);
        t += h.x;
        if (t > tmax) break;
    }
    return vec2(-1.0, 0.0);
}

vec2 marchReflection(vec3 ro, vec3 rd, float tmin, float tmax) {
    float t = tmin;
    for (int i = ZERO; i < 38; i++) {
        vec2 h = map(ro + rd * t);
        if (abs(h.x) < max(0.0028 * t, 0.0018)) return vec2(t, h.y);
        t += h.x * 1.05;
        if (t > tmax) break;
    }
    return vec2(-1.0, 0.0);
}

float shadowFast(vec3 ro, vec3 rd, float tmin, float tmax, float k) {
    float res = 1.0;
    float t = tmin;
    for (int i = ZERO; i < 26; i++) {
        float h = map(ro + rd * t).x;
        if (h < 0.001) return 0.0;
        res = min(res, k * h / t);
        t += clamp(h, 0.025, 0.75);
        if (res < 0.01 || t > tmax) break;
    }
    res = clamp(res, 0.0, 1.0);
    return res * res * (3.0 - 2.0 * res);
}

// -----------------------------------------------------------------------------
// Material & Surface Shading
// -----------------------------------------------------------------------------
void getMaterial(vec3 p, vec3 n, float id, out vec3 albedo, out float roughness, out float metallic, out vec3 emissive) {
    emissive = vec3(0.0);

    if (id < 1.5) {
        float grain = fbm(p.xz * 2.2 + p.y * 1.4, 2);
        float bands = smoothstep(0.0, 0.06, abs(fract(p.y * 1.65) - 0.5));
        vec3 baseCol = srgbToLinear(vec3(0.65, 0.63, 0.60));
        albedo = baseCol * (0.88 + 0.12 * grain) * mix(0.91, 1.0, bands);
        roughness = clamp(0.76 - 0.12 * grain, 0.54, 0.90);
        metallic = 0.0;

        if (uPillarPulse > 0.005 && p.y > 0.55 && p.y < 3.95) {
            float rXZ = length(p.xz);
            if (rXZ > 1.55 && rXZ < 2.35) {
                float ang = atan(p.z, p.x + 1e-6);
                float dAng = abs(atan(sin(ang - uPillarAngle), cos(ang - uPillarAngle)));
                float colMask = 1.0 - smoothstep(0.08, 0.32, dAng);
                float waveY = 1.0 - smoothstep(0.0, 0.5, abs(p.y - (0.65 + (1.0 - uPillarPulse) * 3.2)));
                vec3 pCol = pitchColor(fract(uPillarAngle / TAU + 0.5));
                emissive = pCol * colMask * uPillarPulse * (1.4 + 2.8 * waveY);
            }
        }
    } else if (id < 2.5) {
        albedo = srgbToLinear(vec3(0.86, 0.70, 0.40));
        roughness = 0.26;
        metallic = 0.96;
        emissive = blackbody(2700.0) * (0.28 * uCorePulse + 0.15 * uAudio.y);
    } else if (id < 3.5) {
        albedo = srgbToLinear(vec3(0.96, 0.68, 0.28));
        roughness = 0.12;
        metallic = 0.1;
        vec3 coreTint = mix(blackbody(2550.0), pitchColor(0.55), clamp(uMood * 0.38, 0.0, 0.75));
        emissive = coreTint * (4.4 + 7.2 * uCorePulse + 4.0 * uAudio.x);
    } else {
        albedo = srgbToLinear(vec3(0.15, 0.16, 0.19));
        roughness = 0.80;
        metallic = 0.0;
    }
}

vec3 evalSky(vec3 rd, vec3 sunDir, float pixelAngle) {
    vec3 sky = simpleSky(rd, sunDir) * mix(0.82, 0.52, clamp(uMood * 0.5, 0.0, 1.0));

    vec3 warmH = srgbToLinear(vec3(0.95, 0.64, 0.40));
    vec3 indigoH = srgbToLinear(vec3(0.55, 0.46, 0.82));
    vec3 auroraH = srgbToLinear(vec3(0.32, 0.80, 0.72));
    vec3 moodTint = (uMood < 1.0) ? mix(warmH, indigoH, uMood) : mix(indigoH, auroraH, uMood - 1.0);

    sky += moodTint * (0.36 + 0.22 * uAudio.y) * pow(1.0 - max(rd.y, 0.0), 5.0);
    sky += sunDisk(rd, sunDir, 0.025, pixelAngle) * blackbody(4100.0) * 16.0;
    return sky;
}

vec3 shadeHit(vec3 p, vec3 n, vec3 v, float id, vec3 sunDir, bool isReflection) {
    vec3 albedo, emissive;
    float roughness, metallic;
    getMaterial(p, n, id, albedo, roughness, metallic, emissive);

    float ao = isReflection ? 0.85 : calcAO(p, n, 0.35);
    float sh = isReflection ? 1.0 : shadowFast(p + n * 0.02, sunDir, 0.05, 16.0, 12.0);

    vec3 sunCol = blackbody(4200.0) * 2.85;
    vec3 col = shadePBR(n, v, sunDir, albedo, roughness, metallic) * sunCol * sh;

    // Resonant crystal core point light
    vec3 corePos = getCorePos(iTime);
    vec3 toCore = corePos - p;
    float coreDist2 = dot(toCore, toCore);
    float coreDist = sqrt(max(coreDist2, 1e-4));
    vec3 lCore = toCore / coreDist;
    float coreAtten = 1.0 / (coreDist2 + 0.50);
    float coreSh = (isReflection || id > 2.5) ? 1.0 : shadowFast(p + n * 0.02, lCore, 0.08, max(coreDist - 0.55, 0.10), 8.0);
    vec3 coreTint = mix(blackbody(2450.0), pitchColor(0.55), clamp(uMood * 0.35, 0.0, 0.7));
    vec3 coreCol = coreTint * (5.2 + 9.5 * uCorePulse + 5.8 * uAudio.x) * coreAtten;
    col += shadePBR(n, v, lCore, albedo, roughness, metallic) * coreCol * coreSh;

    // Hemisphere ambient fill + split-sum environment specular
    vec3 skyFill = srgbToLinear(vec3(0.28, 0.38, 0.56)) * 0.55;
    vec3 groundFill = srgbToLinear(vec3(0.20, 0.17, 0.15)) * 0.30;
    vec3 diffAmb = hemisphereLight(n, skyFill, groundFill) * albedo * (1.0 - metallic);

    vec3 rDir = reflect(-v, n);
    vec3 envSpecCol = evalSky(rDir, sunDir, 0.02);
    vec3 f0 = mix(vec3(0.04), albedo, metallic);
    vec3 specAmb = envSpecCol * envBRDFApprox(f0, max(dot(n, v), 0.0), roughness);

    col += (diffAmb + specAmb) * ao;

    if (id > 2.5 && id < 3.5) {
        float rim = rimLight(n, v, 2.0);
        col += emissive * (0.75 + (0.9 + 0.8 * uAudio.z) * rim);
    } else {
        col += emissive;
    }

    return col;
}

// Fast analytic water normals + 8 interactive sonic ripples
void evalWater(vec3 p, float t, out vec3 normalOut, out vec3 ringGlowOut) {
    float rCenter = length(p.xz);
    float baseAmp = 0.011 + 0.015 * uAudio.x;
    float basePhase = rCenter * 4.2 - t * 1.7;
    float dwdr = (4.2 * cos(basePhase) - 0.15 * sin(basePhase)) * exp(-rCenter * 0.16) * baseAmp;
    vec2 grad = (p.xz / max(rCenter, 0.001)) * dwdr;

    ringGlowOut = vec3(0.0);
    for (int i = 0; i < 8; i++) {
        vec4 rp = uRipples[i];
        float age = t - rp.z;
        if (rp.z > -10.0 && age > 0.0 && age < 6.0) {
            vec2 delta = p.xz - rp.xy;
            float d = length(delta);
            float front = age * 3.4;
            float distFromFront = d - front;
            if (abs(distFromFront) < 2.2) {
                float env = exp(-distFromFront * distFromFront * 1.45) * exp(-age * 0.58);
                float k = 11.5;
                float s = sin(distFromFront * k);
                float c = cos(distFromFront * k);
                float slope = (k * c - 2.9 * distFromFront * s) * env * 0.028;
                grad += (delta / max(d, 0.001)) * slope;
                float crest = smoothstep(0.45, 1.0, c) * env;
                ringGlowOut += pitchColor(rp.w) * crest * 1.35;
            }
        }
    }

    // Fast analytic micro-ripples (replaces 3x fBm finite differences)
    vec2 d1 = vec2(0.86, 0.51);
    vec2 d2 = vec2(-0.42, 0.91);
    float p1 = dot(p.xz, d1) * 2.1 + t * 0.75;
    float p2 = dot(p.xz, d2) * 3.4 - t * 0.95;
    grad += d1 * (cos(p1) * 0.018) + d2 * (cos(p2) * 0.014);

    float fade = exp(-rCenter * 0.032);
    normalOut = normalize(vec3(-grad.x * fade, 1.0, -grad.y * fade));
}

vec3 coreHalo(vec3 ro, vec3 rd, float maxT, float t) {
    vec3 corePos = getCorePos(t);
    vec3 oc = corePos - ro;
    float proj = clamp(dot(oc, rd), 0.0, maxT);
    vec3 closest = ro + rd * proj;
    float d = length(closest - corePos);
    float glow = exp(-d * 2.1) * 0.42 + exp(-d * 6.0) * 0.60;
    float power = 0.90 + 1.45 * uCorePulse + 0.95 * uAudio.x;
    vec3 coreTint = mix(blackbody(2400.0), pitchColor(0.55), clamp(uMood * 0.35, 0.0, 0.7));
    return coreTint * glow * power;
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec2 uv = (2.0 * fragCoord - iResolution.xy) / iResolution.y;
    float t = iTime;

    vec3 ro = uCamPos;
    vec3 target = uCamTarget;
    float focal = fovToFocal(CAM_FOV_DEG - 1.2 * uCorePulse);
    mat3 cam = cameraMatrix(ro, target, 0.0);
    vec3 rd = cameraRay(cam, uv, focal);
    float pixelAngle = 2.0 / (iResolution.y * focal);
    vec3 sunDir = getSunDir();

    vec2 hit = marchPrimary(ro, rd, 0.05, 48.0);
    float tScene = hit.x;
    float tWater = iPlane(ro, rd, vec3(0.0, 1.0, 0.0), 0.0);
    bool hitScene = (tScene > 0.0);
    bool hitWater = (tWater > 0.0 && tWater < 48.0 && (!hitScene || tWater < tScene));

    vec3 col = evalSky(rd, sunDir, pixelAngle);
    float tFinal = 48.0;

    if (hitWater) {
        tFinal = tWater;
        vec3 wp = ro + rd * tWater;
        vec3 wn, ringGlow;
        evalWater(wp, t, wn, ringGlow);
        vec3 v = -rd;

        vec3 rDir = reflect(rd, wn);
        vec3 reflCol = evalSky(rDir, sunDir, pixelAngle * 2.0);
        // Only march water reflection if ray points near sanctuary/pylons
        if (tWater < 28.0) {
            vec2 rHit = marchReflection(wp + wn * 0.04, rDir, 0.06, 26.0);
            if (rHit.x > 0.0) {
                vec3 rp = wp + wn * 0.04 + rDir * rHit.x;
                vec3 rn = calcNormal(rp, max(0.002, 0.0014 * rHit.x));
                reflCol = shadeHit(rp, rn, -rDir, rHit.y, sunDir, true);
                float rFog = heightFog(wp, rDir, rHit.x, FOG_DENSITY, FOG_FALLOFF);
                reflCol = mix(reflCol, evalSky(rDir, sunDir, 0.02), rFog);
            }
            reflCol += coreHalo(wp, rDir, (rHit.x > 0.0) ? rHit.x : 22.0, t) * 0.72;
        }

        vec3 waterBase = srgbToLinear(vec3(0.020, 0.038, 0.056));
        vec3 F = fresnelSchlick(max(dot(wn, v), 0.0), vec3(0.02));
        col = mix(waterBase, reflCol, clamp(F.x * 1.18, 0.03, 0.98));

        // Shadow on water only near sanctuary footprint
        if (length(wp.xz) < 12.0) {
            float wSh = shadowFast(wp + wn * 0.03, sunDir, 0.08, 12.0, 9.0);
            col *= mix(0.68, 1.0, wSh);
        }
        col += ringGlow;
    } else if (hitScene) {
        tFinal = tScene;
        vec3 pHit = ro + rd * tScene;
        vec3 n = calcNormal(pHit, max(0.0008, 0.0007 * tScene));
        col = shadeHit(pHit, n, -rd, hit.y, sunDir, false);
    }

    col += coreHalo(ro, rd, tFinal, t);
    float fogAmt = heightFog(ro, rd, tFinal, FOG_DENSITY, FOG_FALLOFF);
    vec3 fogCol = evalSky(normalize(vec3(rd.x, max(rd.y, 0.02), rd.z)), sunDir, 0.04);
    col = mix(col, fogCol, fogAmt);

    col *= vignette(uv, focal);
    col *= EXPOSURE;
    col = tonemapAgX(col);
    col = linearToSrgb(col);
    col += ditherTPDF(fragCoord, iFrame);

    fragColor = vec4(saturate(col), 1.0);
}
