#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float uTime;
    float uBrightness;
    float uStarDensity;
    float uColorBalance;
    vec2 uResolution;
    vec4 uColorBg;
    vec4 uColorPrimary;
    vec4 uColorSecondary;
    vec4 uColorAccent;
    vec2 uOffset;
};

layout(binding = 1) uniform sampler2D uNoiseTex;

const float TWO_PI = 6.28318530718;

mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

// Hardware bilinearly-filtered C^2 quintic value noise backed by pre-baked 256x256 RGBA LUT
vec4 vnoise4(vec2 p) {
    vec2 i = mod(floor(p), 256.0);
    vec2 f = fract(p);
    vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    return texture(uNoiseTex, (i + u + 0.5) / 256.0);
}

float fbm(vec2 p) {
    float v = 0.0;
    float amp = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80) * 2.03;
    for (int i = 0; i < 5; ++i) {
        v += amp * vnoise4(p).r;
        p = m * p + vec2(11.3, 27.9);
        amp *= 0.5;
    }
    return v * (0.984375 / 0.96875);
}

float fbm4(vec2 p) {
    float v = 0.0;
    float amp = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80) * 2.03;
    for (int i = 0; i < 4; ++i) {
        v += amp * vnoise4(p).g;
        p = m * p + vec2(11.3, 27.9);
        amp *= 0.5;
    }
    return v / 0.9375;
}

float ridgedFbm3(vec2 p) {
    float v = 0.0;
    float amp = 0.55;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80) * 2.05;
    for (int i = 0; i < 3; ++i) {
        float n = 1.0 - abs(2.0 * vnoise4(p).b - 1.0);
        v += n * n * amp;
        p = m * p + vec2(5.7, 17.1);
        amp *= 0.48;
    }
    return v;
}

vec3 encodeHdr(vec3 c) {
    c = max(c, vec3(0.0));
    return sqrt(c / (1.0 + c));
}

void main() {
    vec2 res = max(uResolution, vec2(1.0));
    vec2 aspect = vec2(res.x / res.y, 1.0);
    vec2 screenUv = (qt_TexCoord0 - 0.5) * aspect;
    vec2 offsetClamped = clamp(uOffset, vec2(-1.5), vec2(1.5));
    vec2 uv = ((qt_TexCoord0 - 0.5) - vec2(offsetClamped.x, -offsetClamped.y) * 0.5) * aspect;

    float t = uTime * 0.28;
    float bal = clamp(uColorBalance, -1.0, 1.0);

    vec2 tiltUV = rot2(0.22) * uv;
    float rScreen = length(tiltUV);
    float rShadow = 0.165;

    vec3 bgCol = clamp(uColorBg.rgb, 0.0, 1.0);
    vec3 primaryCol = pow(max(clamp(uColorPrimary.rgb, 0.0, 1.0), vec3(1e-4)), vec3(1.25));
    vec3 secondaryCol = pow(max(clamp(uColorSecondary.rgb, 0.0, 1.0), vec3(1e-4)), vec3(1.25));
    vec3 accentCol = pow(max(clamp(uColorAccent.rgb, 0.0, 1.0), vec3(1e-4)), vec3(1.25));

    vec3 deepVoid = bgCol;
    vec3 sapphireCol = mix(primaryCol, mix(primaryCol, secondaryCol, 0.35), bal * 0.5 + 0.5);
    vec3 violetCol = mix(mix(primaryCol, secondaryCol, 0.5), secondaryCol, clamp(0.60 + bal * 0.40, 0.0, 1.0));
    vec3 cyanPlasma = mix(accentCol, mix(accentCol, primaryCol, 0.28), clamp(bal * 0.35 + 0.15, 0.0, 1.0));
    vec3 hotCore = mix(mix(accentCol, vec3(0.95, 0.97, 1.0), 0.52), mix(secondaryCol, vec3(0.95, 0.97, 1.0), 0.52), clamp(0.22 + bal * 0.25, 0.0, 1.0));

    float behindHorizon = smoothstep(rShadow - 0.004, rShadow + 0.012, rScreen);

    // Distant cosmic nebula mist surrounding the gravity well (skip inside shadow)
    vec3 col = mix(deepVoid * 0.78, deepVoid * 1.18, smoothstep(-0.6, 0.6, screenUv.y));
    if (rScreen >= rShadow - 0.01) {
        float outerAngle = mod(t * 0.09, TWO_PI) + 0.65 / (rScreen + 0.35);
        vec2 outerSwirl = rot2(outerAngle) * tiltUV;
        float bgMist = fbm(outerSwirl * 2.6 + vec2(t * 0.04, -t * 0.03));
        float bgVeil = smoothstep(0.32, 0.86, bgMist) * exp(-rScreen * 0.95) * smoothstep(rShadow, rShadow + 0.28, rScreen);
        col += mix(sapphireCol, violetCol, clamp(0.45 + bal * 0.35, 0.0, 1.0)) * bgVeil * 0.34;
    }

    vec2 normUV = tiltUV / max(rScreen, 1e-4);

    // Gravitationally lensed upper and lower arches (spatial early-out outside halo band)
    if (rScreen > rShadow - 0.006 && rScreen < 0.80) {
        float lensDelta = max(rScreen - rShadow, 0.0);
        float lensAngle = mod(t * 0.42, TWO_PI) + 1.15 / (rScreen + 0.28);
        vec2 lensCoord = rot2(lensAngle) * (normUV * (0.30 + lensDelta * 1.65));
        float lensWarp = fbm4(lensCoord * 2.1 + vec2(1.7, -2.3));
        float lensNoise = fbm4(lensCoord * 2.5 + vec2(lensWarp * 0.55, -lensWarp * 0.45));
        float lensFilament = smoothstep(0.24, 0.84, fbm4(lensCoord * 3.4 + vec2(-lensWarp * 0.60, t * 0.08)));

        float lensProfile = exp(-lensDelta / 0.095) * smoothstep(rShadow - 0.004, rShadow + 0.022, rScreen);
        float archBias = 0.38 + 0.62 * pow(abs(normUV.y), 1.15);
        float dopplerLens = 0.72 + 0.42 * clamp(-normUV.x, -1.0, 1.0);

        vec3 lensTint = mix(violetCol, cyanPlasma, lensFilament * (0.72 - 0.20 * bal));
        vec3 lensGlow = lensTint * lensProfile * archBias * dopplerLens * (0.56 + 0.68 * lensNoise) * 1.08;
        col += lensGlow * behindHorizon;
    }

    // Tilted 3D relativistic accretion disk (spatial early-out outside disk annulus)
    vec2 diskP = vec2(tiltUV.x, tiltUV.y * 3.10);
    float rDisk = length(diskP);
    float frontAlpha = 0.0;
    vec3 diskContrib = vec3(0.0);

    if (rDisk > 0.12 && rDisk < 0.965) {
        float baseTwist = 1.45 / (rDisk + 0.34);
        float outerMix = smoothstep(0.23, 0.54, rDisk);

        float innerGas = 0.0;
        float innerWisps = 0.0;
        if (outerMix < 0.999) {
            float innerAngle = mod(t * 0.92, TWO_PI) + baseTwist;
            vec2 innerP = rot2(innerAngle) * diskP;
            float innerWarp = fbm4(innerP * 2.1 + vec2(3.1, -1.9));
            innerGas = fbm4(innerP * 2.7 + vec2(innerWarp * 0.55, -innerWarp * 0.45));
            innerWisps = ridgedFbm3(innerP * 3.0 + vec2(innerGas * 0.60, -innerGas * 0.45));
        }

        float outerGas = 0.0;
        float outerWisps = 0.0;
        if (outerMix > 0.001) {
            float outerDiskAngle = mod(t * 0.40, TWO_PI) + baseTwist * 0.85;
            vec2 outerP = rot2(outerDiskAngle) * diskP;
            float outerWarp = fbm4(outerP * 1.8 + vec2(-4.2, 2.7));
            outerGas = fbm4(outerP * 2.4 + vec2(outerWarp * 0.55, -outerWarp * 0.45));
            outerWisps = ridgedFbm3(outerP * 2.8 + vec2(outerGas * 0.55, -outerGas * 0.40));
        }

        float dGas = mix(innerGas, outerGas, outerMix);
        float dFilaments = mix(innerWisps, outerWisps, outerMix);

        float innerCutoff = smoothstep(0.180, 0.265, rDisk);
        float outerFalloff = exp(-max(rDisk - 0.23, 0.0) * 2.85) * smoothstep(0.96, 0.48, rDisk);

        float baseBody = smoothstep(0.14, 0.86, dGas);
        float softWisps = smoothstep(0.24, 0.92, dFilaments);
        float diskStructure = mix(0.42, 1.0, baseBody) * (0.74 + 0.38 * softWisps);
        float diskDensity = innerCutoff * outerFalloff * diskStructure;

        float approach = clamp(-diskP.x / max(rDisk, 0.08), -1.0, 1.0);
        float dopplerBoost = 0.72 + 0.58 * approach;

        float radialHeat = smoothstep(0.68, 0.21, rDisk);
        vec3 diskOuterCol = mix(sapphireCol, violetCol, clamp(0.45 + 0.45 * bal + 0.25 * (1.0 - approach), 0.0, 1.0));
        vec3 diskInnerCol = mix(cyanPlasma, hotCore, radialHeat * 0.65 + 0.20 * max(approach, 0.0));
        vec3 diskColor = mix(diskOuterCol, diskInnerCol, clamp(radialHeat * 0.82 + softWisps * 0.30, 0.0, 1.0));

        float iscoRing = exp(-pow((rDisk - 0.245) / 0.044, 2.0)) * (0.56 + 0.48 * softWisps);

        float isForeground = smoothstep(-0.015, 0.030, tiltUV.y);
        float diskOcclusion = mix(behindHorizon, 1.0, isForeground);
        frontAlpha = clamp((diskDensity * 1.45 + iscoRing * 0.90) * isForeground, 0.0, 1.0);

        diskContrib += diskColor * diskDensity * dopplerBoost * diskOcclusion * 1.38;
        diskContrib += mix(cyanPlasma, hotCore, 0.50) * iscoRing * dopplerBoost * diskOcclusion * 0.78;
    }

    col *= behindHorizon * (1.0 - 0.55 * frontAlpha);
    col += diskContrib;

    // Subtle soft axial plasma bloom
    float coreHalo = exp(-rScreen * 3.1) * behindHorizon;
    col += mix(sapphireCol, violetCol, 0.4 + 0.3 * bal) * coreHalo * 0.14;

    fragColor = vec4(encodeHdr(col), clamp(frontAlpha, 0.0, 1.0));
}
