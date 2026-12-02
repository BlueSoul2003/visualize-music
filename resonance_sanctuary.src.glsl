// Resonance Sanctuary — Optimized 60FPS Bi-Directional Audio-Visual Instrument Shader
// Host provides:
//   iResolution, iTime, iFrame
//   uCamPos (vec3), uCamTarget (vec3)
//   uAudio (vec4: bass, mid, high, energy from Web Audio AnalyserNode)
//   uRipples[8] (vec4: worldX, worldZ, birthTime, pitchNorm)
//   uCorePulse (float: 0..1), uPillarAngle (float), uPillarPulse (float)
//   uMood (float: 0=Golden Pentatonic, 1=Indigo Hirajoshi, 2=Aurora Lydian)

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
