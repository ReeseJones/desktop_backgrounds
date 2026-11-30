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

// Interleaved Gradient Noise by Jorge Jimenez (for banding-free TPDF dithering)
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

    vec3 primaryCol = pow(max(clamp(uColorPrimary.rgb, 0.0, 1.0), vec3(1e-4)), vec3(1.25));
    vec3 secondaryCol = pow(max(clamp(uColorSecondary.rgb, 0.0, 1.0), vec3(1e-4)), vec3(1.25));
    vec3 accentCol = pow(max(clamp(uColorAccent.rgb, 0.0, 1.0), vec3(1e-4)), vec3(1.25));

    vec4 cloudSample = texture(uCloudTex, qt_TexCoord0);
    vec4 starSample = texture(uStarsTex, qt_TexCoord0);

    vec3 col = decodeHdr(cloudSample.rgb);
    vec3 starWeights = decodeHdr(starSample.rgb);

    vec3 coolAccent = mix(vec3(0.86, 0.94, 1.00), clamp(accentCol, 0.0, 1.0), 0.55);
    vec3 pureWhite = vec3(0.96, 0.97, 1.00);
    vec3 softSecondary = mix(vec3(0.90, 0.86, 1.00), clamp(secondaryCol, 0.0, 1.0), 0.40);

    float twinkle = mix(
        1.0,
        0.84 + 0.16 * sin(uTime * (1.2 + starSample.a * 1.8) + starSample.a * 11.0 * TWO_PI),
        clamp(uTwinkleEnabled, 0.0, 1.0)
    );
    vec3 starRgb = (starWeights.x * pureWhite + starWeights.y * coolAccent + starWeights.z * softSecondary) * twinkle;

    float vigFactor = 1.0;
    if (uSceneMode < 0.5) {
        // Scene 0: Cosmic Plasma Nebula
        col += starRgb * cloudSample.a;
        vigFactor = 1.0 - 0.26 * dot(screenUv * vec2(0.82, 1.0), screenUv * vec2(0.82, 1.0));
        vigFactor = clamp(vigFactor, 0.68, 1.0);
    } else if (uSceneMode < 1.5) {
        // Scene 1: Event Horizon Vortex — razor-sharp native-res shadow mask & photon ring
        vec2 tiltUV = rot2(0.22) * uv;
        float rScreen = length(tiltUV);
        float rShadow = 0.165;
        float rPhoton = rShadow * 1.045;

        float behindHorizon = smoothstep(rShadow - 0.004, rShadow + 0.012, rScreen);
        float starMask = smoothstep(rShadow + 0.004, rShadow + 0.024, rScreen);
        float frontAlpha = cloudSample.a;

        // Clamp any low-res cloud bleed inside shadow while keeping foreground disk unmasked
        col *= mix(behindHorizon, 1.0, clamp(frontAlpha * 3.0, 0.0, 1.0));

        vec2 normUV = tiltUV / max(rScreen, 1e-4);
        vec3 violetCol = mix(mix(primaryCol, secondaryCol, 0.5), secondaryCol, clamp(0.60 + bal * 0.40, 0.0, 1.0));
        vec3 hotCore = mix(mix(accentCol, vec3(0.95, 0.97, 1.0), 0.52), mix(secondaryCol, vec3(0.95, 0.97, 1.0), 0.52), clamp(0.22 + bal * 0.25, 0.0, 1.0));

        float photonDist = abs(rScreen - rPhoton);
        float photonCore = exp(-(photonDist * photonDist) / max(10.0 * px * px, 1e-7));
        float photonBloom = exp(-photonDist / 0.015) * smoothstep(rShadow - 0.008, rShadow + 0.006, rScreen);
        float dopplerRing = 0.78 + 0.34 * clamp(-normUV.x, -1.0, 1.0);
        vec3 photonCol = (mix(violetCol, hotCore, 0.65) * photonBloom * 0.55 + hotCore * photonCore * 1.35) * dopplerRing;

        col += (starRgb * starMask * behindHorizon + photonCol * (1.0 - 0.92 * frontAlpha)) * (1.0 - 0.55 * frontAlpha);

        vigFactor = 1.0 - 0.28 * dot(screenUv * vec2(0.80, 1.0), screenUv * vec2(0.80, 1.0));
        vigFactor = clamp(vigFactor, 0.65, 1.0);
    } else {
        // Scene 2: Deep-Space Plasma Aurora
        col += starRgb;
        vigFactor = 1.0 - 0.25 * dot(screenUv * vec2(0.82, 1.0), screenUv * vec2(0.82, 1.0));
        vigFactor = clamp(vigFactor, 0.68, 1.0);
    }

    col *= vigFactor;
    col *= clamp(uBrightness, 0.35, 1.85);
    col = aces(col);

    // Full-LSB triangular Interleaved Gradient Noise dithering to eliminate dark-gradient banding
    float ign = interleavedGradientNoise(gl_FragCoord.xy);
    float triDither = (ign < 0.5) ? (sqrt(2.0 * ign) - 1.0) : (1.0 - sqrt(2.0 - 2.0 * ign));
    col = clamp(col + triDither * (1.0 / 255.0), 0.0, 1.0);

    fragColor = vec4(col, 1.0) * qt_Opacity;
}
