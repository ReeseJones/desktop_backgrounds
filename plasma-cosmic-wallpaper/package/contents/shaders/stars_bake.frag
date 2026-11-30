#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float uStarDensity;
    float uDeflect;
    vec2 uResolution;
    vec2 uOffset;
};

// "Hash without Sine" by Dave Hoskins (MIT License)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

// Perceptual HDR packing for 8-bit FBO targets: preserves HDR highlights and dark-end precision
vec3 encodeHdr(vec3 c) {
    c = max(c, vec3(0.0));
    return sqrt(c / (1.0 + c));
}

// Decompose star tint into linear weights: (pureWhite, coolAccent, softSecondary)
vec3 starWeightsFromHash(float h) {
    vec3 coolAccentW = vec3(0.0, 1.0, 0.0);
    vec3 iceNeutralW = vec3(0.65, 0.35, 0.0);
    vec3 pureWhiteW = vec3(1.0, 0.0, 0.0);
    vec3 softSecondaryW = vec3(0.0, 0.0, 1.0);
    if (h < 0.30) {
        return mix(coolAccentW, iceNeutralW, h / 0.30);
    } else if (h < 0.72) {
        return mix(iceNeutralW, pureWhiteW, (h - 0.30) / 0.42);
    }
    return mix(pureWhiteW, softSecondaryW, (h - 0.72) / 0.28);
}

void starLayer(
    vec2 uv,
    float scale,
    float baseProb,
    float corePx,
    float px,
    float spikeStrength,
    float layerGain,
    inout vec3 accWeights,
    inout float maxContrib,
    inout float bestPhase
) {
    vec2 sp = uv * scale;
    vec2 id = floor(sp);
    vec2 gv = fract(sp) - 0.5;

    float prob = clamp(baseProb * uStarDensity, 0.0, 0.94);

    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            vec2 offsCell = vec2(float(x), float(y));
            vec2 cid = id + offsCell;
            float existHash = hash12(cid + vec2(41.7, 17.3));
            float exist = smoothstep(1.0 - prob, 1.0 - prob + 0.06, existHash);
            if (exist <= 0.001) {
                continue;
            }

            vec2 rnd = hash22(cid + vec2(5.1, 9.8));
            float lumHash = hash12(cid + vec2(83.2, 11.4));
            float colorHash = hash12(cid + vec2(27.9, 64.1));

            vec2 offset = offsCell + (rnd - 0.5) * 0.70 - gv;
            float distCell = length(offset);
            float boundFade = smoothstep(1.05, 0.65, distCell);
            if (boundFade <= 0.001) {
                continue;
            }

            float dUV = distCell / scale;
            float mag = mix(0.24, 1.35, pow(lumHash, 2.8));
            float coreR = corePx * px * mix(0.65, 1.05, lumHash);
            float haloFactor = smoothstep(0.82, 1.0, lumHash);
            float haloR = px * mix(2.2, 6.2, lumHash);

            float core = exp(-(dUV * dUV) / max(coreR * coreR, 1e-10));
            float halo = 0.28 * haloFactor * exp(-dUV / max(haloR, 1e-6));

            float spikes = 0.0;
            if (spikeStrength > 0.001 && lumHash > 0.84) {
                vec2 pUV = abs(offset) / scale;
                float spikeAmp = smoothstep(0.84, 0.99, lumHash) * spikeStrength;
                float sx = exp(-pUV.x / max(0.75 * px, 1e-6)) * exp(-pUV.y / max(18.0 * px, 1e-5));
                float sy = exp(-pUV.y / max(0.75 * px, 1e-6)) * exp(-pUV.x / max(18.0 * px, 1e-5));
                spikes = spikeAmp * (sx + sy) * 0.65;
            }

            float contrib = (core * 1.15 + halo + spikes) * mag * exist * boundFade * layerGain;
            if (contrib > maxContrib) {
                maxContrib = contrib;
                bestPhase = 0.05 + 0.90 * rnd.y;
            }

            accWeights += starWeightsFromHash(colorHash) * contrib;
        }
    }
}

void main() {
    vec2 res = max(uResolution, vec2(1.0));
    vec2 aspect = vec2(res.x / res.y, 1.0);
    vec2 offsetClamped = clamp(uOffset, vec2(-1.5), vec2(1.5));
    vec2 uv = ((qt_TexCoord0 - 0.5) - vec2(offsetClamped.x, -offsetClamped.y) * 0.5) * aspect;
    float px = 1.0 / max(min(res.x, res.y), 720.0);

    vec2 starUV = uv;
    if (uDeflect > 0.5) {
        vec2 tiltUV = rot2(0.22) * uv;
        float rScreen = length(tiltUV);
        starUV = uv * (1.0 - 0.012 / max(rScreen * rScreen, 0.038));
    }

    vec3 accWeights = vec3(0.0);
    float maxContrib = 0.0;
    float bestPhase = 0.0;

    starLayer(starUV, 44.0, 0.25, 0.82, px, 0.0, 0.55, accWeights, maxContrib, bestPhase);
    starLayer(starUV + vec2(3.7, 1.9), 23.0, 0.18, 1.02, px, 0.0, 0.85, accWeights, maxContrib, bestPhase);
    starLayer(starUV + vec2(8.1, 4.3), 10.5, 0.13, 1.25, px, 0.65, 1.15, accWeights, maxContrib, bestPhase);

    fragColor = vec4(encodeHdr(accWeights), bestPhase);
}
