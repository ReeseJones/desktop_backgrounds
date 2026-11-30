#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float uTime;
    float uBrightness;
    float uColorBalance;
    float uSceneMode;
    vec2 uResolution;
    vec4 uColorBg;
    vec4 uColorPrimary;
    vec4 uColorSecondary;
    vec4 uColorAccent;
    vec2 uOffset;
    float uTwinkleEnabled;
};

layout(binding = 1) uniform sampler2D uCloudTex;
layout(binding = 2) uniform sampler2D uStarsTex;

const float TWO_PI = 6.28318530718;

mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

vec3 decodeHdr(vec3 e) {
    e = clamp(e, vec3(0.0), vec3(0.996));
    vec3 y = e * e;
    return y / (1.0 - y);
}

// Analytical ACES filmic tone-mapping fit by Krzysztof Narkowicz
vec3 aces(vec3 x) {
    return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0);
}

// Exact closed-form inverse of Narkowicz ACES for star/photon re-blending on ACES-baked clouds
vec3 invAces(vec3 y) {
    y = clamp(y, vec3(0.0), vec3(0.996));
    vec3 b = 0.59 * y - 0.03;
    vec3 disc = max(b * b + 0.56 * y * (2.51 - 2.43 * y), vec3(0.0));
    return max((b + sqrt(disc)) / (5.02 - 4.86 * y), vec3(0.0));
}

// Interleaved Gradient Noise by Jorge Jimenez
float interleavedGradientNoise(vec2 p) {
    return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

void main() {
    vec2 res = max(uResolution, vec2(1.0));
    vec2 aspect = vec2(res.x / res.y, 1.0);
    vec2 screenUv = (qt_TexCoord0 - 0.5) * aspect;
    vec2 offsetClamped = clamp(uOffset, vec2(-1.5), vec2(1.5));
    vec2 uv = ((qt_TexCoord0 - 0.5) - vec2(offsetClamped.x, -offsetClamped.y) * 0.5) * aspect;
    float px = 1.0 / max(min(res.x, res.y), 720.0);
    float bal = clamp(uColorBalance, -1.0, 1.0);

    vec3 secondaryCol = clamp(uColorSecondary.rgb, 1e-4, 1.0);
    vec3 accentCol = clamp(uColorAccent.rgb, 1e-4, 1.0);

    vec4 cloudSample = texture(uCloudTex, qt_TexCoord0);
    vec4 starSample = texture(uStarsTex, qt_TexCoord0);

    vec3 col = cloudSample.rgb;

    vec3 starRgb = vec3(0.0);
    if (starSample.a > 0.0) {
        vec3 starWeights = decodeHdr(starSample.rgb);
        vec3 coolAccent = mix(vec3(0.86, 0.94, 1.00), accentCol, 0.55);
        vec3 pureWhite = vec3(0.96, 0.97, 1.00);
        vec3 softSecondary = mix(vec3(0.90, 0.86, 1.00), secondaryCol, 0.40);

        float phase = fract(uTime * (1.2 + starSample.a * 1.8) * (1.0 / TWO_PI) + starSample.a * 11.0);
        float tri = 1.0 - abs(2.0 * phase - 1.0);
        float wave = tri * tri * (3.0 - 2.0 * tri);
        float twinkle = mix(1.0, 0.68 + 0.32 * wave, clamp(uTwinkleEnabled, 0.0, 1.0));
        starRgb = (starWeights.x * pureWhite + starWeights.y * coolAccent + starWeights.z * softSecondary) * twinkle;
    }

    if (uSceneMode < 0.5) {
        // Scene 0: Cosmic Plasma Nebula
        if (starSample.a > 0.0) {
            float vigFactor = clamp(1.0 - 0.26 * dot(screenUv * vec2(0.82, 1.0), screenUv * vec2(0.82, 1.0)), 0.68, 1.0);
            float bright = clamp(uBrightness, 0.35, 1.85);
            col = aces(invAces(col) + starRgb * cloudSample.a * vigFactor * bright);
        }
    } else if (uSceneMode < 1.5) {
        // Scene 1: Event Horizon Vortex — razor-sharp native-res shadow mask & photon ring
        vec2 tiltUV = rot2(0.22) * uv;
        float rScreen = length(tiltUV);
        float rShadow = 0.165;
        float rPhoton = rShadow * 1.045;

        if (starSample.a > 0.0 || rScreen < 0.30) {
            float behindHorizon = smoothstep(rShadow - 0.004, rShadow + 0.012, rScreen);
            float starMask = smoothstep(rShadow + 0.004, rShadow + 0.024, rScreen);
            float frontAlpha = cloudSample.a;
            float vigFactor = clamp(1.0 - 0.28 * dot(screenUv * vec2(0.80, 1.0), screenUv * vec2(0.80, 1.0)), 0.65, 1.0);
            float bright = clamp(uBrightness, 0.35, 1.85);

            vec3 photonCol = vec3(0.0);
            if (rScreen > rShadow - 0.01 && rScreen < 0.30) {
                vec2 normUV = tiltUV / max(rScreen, 1e-4);
                vec3 primaryCol = clamp(uColorPrimary.rgb, 1e-4, 1.0);
                vec3 violetCol = mix(mix(primaryCol, secondaryCol, 0.5), secondaryCol, clamp(0.60 + bal * 0.40, 0.0, 1.0));
                vec3 hotCore = mix(mix(accentCol, vec3(0.95, 0.97, 1.0), 0.52), mix(secondaryCol, vec3(0.95, 0.97, 1.0), 0.52), clamp(0.22 + bal * 0.25, 0.0, 1.0));

                float photonDist = abs(rScreen - rPhoton);
                float photonCore = exp(-(photonDist * photonDist) / max(10.0 * px * px, 1e-7));
                float photonBloom = exp(-photonDist / 0.015) * smoothstep(rShadow - 0.008, rShadow + 0.006, rScreen);
                float dopplerRing = 0.78 + 0.34 * clamp(-normUV.x, -1.0, 1.0);
                photonCol = (mix(violetCol, hotCore, 0.65) * photonBloom * 0.55 + hotCore * photonCore * 1.35) * dopplerRing;
            }

            vec3 hdr = invAces(col);
            hdr *= mix(behindHorizon, 1.0, clamp(frontAlpha * 3.0, 0.0, 1.0));
            hdr += (starRgb * starMask * behindHorizon + photonCol * (1.0 - 0.92 * frontAlpha)) * (1.0 - 0.55 * frontAlpha) * vigFactor * bright;
            col = aces(hdr);
        }
    } else {
        // Scene 2: Deep-Space Plasma Aurora
        if (starSample.a > 0.0) {
            float vigFactor = clamp(1.0 - 0.25 * dot(screenUv * vec2(0.82, 1.0), screenUv * vec2(0.82, 1.0)), 0.68, 1.0);
            float bright = clamp(uBrightness, 0.35, 1.85);
            col = aces(invAces(col) + starRgb * vigFactor * bright);
        }
    }

    // Full-LSB triangular Interleaved Gradient Noise dithering to eliminate dark-gradient banding
    float ign = interleavedGradientNoise(gl_FragCoord.xy);
    float triDither = (ign < 0.5) ? (sqrt(2.0 * ign) - 1.0) : (1.0 - sqrt(2.0 - 2.0 * ign));
    col = clamp(col + triDither * (1.0 / 255.0), 0.0, 1.0);

    fragColor = vec4(col, 1.0) * qt_Opacity;
}
