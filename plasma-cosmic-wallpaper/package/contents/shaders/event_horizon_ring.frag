#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float uBrightness;
    float uColorBalance;
    vec2 uResolution;
    vec4 uColorPrimary;
    vec4 uColorSecondary;
    vec4 uColorAccent;
    vec2 uOffset;
    vec4 uBoxNorm;
};

layout(binding = 1) uniform sampler2D uCloudTex;

mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

// Analytical ACES filmic tone-mapping fit by Krzysztof Narkowicz
vec3 aces(vec3 x) {
    return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0);
}

void main() {
    vec2 res = max(uResolution, vec2(1.0));
    vec2 aspect = vec2(res.x / res.y, 1.0);
    vec2 screenTex = uBoxNorm.xy + qt_TexCoord0 * uBoxNorm.zw;
    vec2 screenUv = (screenTex - 0.5) * aspect;
    vec2 offsetClamped = clamp(uOffset, vec2(-1.5), vec2(1.5));
    vec2 uv = ((screenTex - 0.5) - vec2(offsetClamped.x, -offsetClamped.y) * 0.5) * aspect;

    vec2 tiltUV = rot2(0.22) * uv;
    float rScreen = length(tiltUV);
    if (rScreen >= 0.25) {
        fragColor = vec4(0.0);
        return;
    }

    float px = 1.0 / max(min(res.x, res.y), 720.0);
    float bal = clamp(uColorBalance, -1.0, 1.0);
    float rShadow = 0.165;
    float rPhoton = rShadow * 1.045;

    vec3 cloudRgb = texture(uCloudTex, clamp(screenTex, vec2(0.0), vec2(1.0))).rgb;

    float behindHorizon = smoothstep(rShadow - 0.004, rShadow + 0.012, rScreen);
    float coverAlpha = 1.0 - behindHorizon;

    float isForeground = smoothstep(-0.015, 0.030, tiltUV.y);
    float fgMask = clamp(max(cloudRgb.r, max(cloudRgb.g, cloudRgb.b)) * 2.4, 0.0, 1.0) * isForeground;

    vec2 normUV = tiltUV / max(rScreen, 1e-4);
    vec3 primaryCol = clamp(uColorPrimary.rgb, 1e-4, 1.0);
    vec3 secondaryCol = clamp(uColorSecondary.rgb, 1e-4, 1.0);
    vec3 accentCol = clamp(uColorAccent.rgb, 1e-4, 1.0);

    vec3 violetCol = mix(mix(primaryCol, secondaryCol, 0.5), secondaryCol, clamp(0.60 + bal * 0.40, 0.0, 1.0));
    vec3 hotCore = mix(
        mix(accentCol, vec3(0.95, 0.97, 1.0), 0.52),
        mix(secondaryCol, vec3(0.95, 0.97, 1.0), 0.52),
        clamp(0.22 + bal * 0.25, 0.0, 1.0)
    );

    float photonDist = abs(rScreen - rPhoton);
    float photonCore = exp(-(photonDist * photonDist) / max(10.0 * px * px, 1e-7));
    float photonBloom = exp(-photonDist / 0.015) * smoothstep(rShadow - 0.008, rShadow + 0.006, rScreen) * smoothstep(0.25, 0.22, rScreen);
    float dopplerRing = 0.78 + 0.34 * clamp(-normUV.x, -1.0, 1.0);
    vec3 photonCol = (mix(violetCol, hotCore, 0.65) * photonBloom * 0.55 + hotCore * photonCore * 1.35) * dopplerRing;

    float vigFactor = clamp(1.0 - 0.28 * dot(screenUv * vec2(0.80, 1.0), screenUv * vec2(0.80, 1.0)), 0.65, 1.0);
    vec3 photonAdd = aces(photonCol * vigFactor * clamp(uBrightness, 0.35, 1.85)) * (1.0 - 0.92 * fgMask);

    vec3 outRgb = cloudRgb * coverAlpha + photonAdd;
    fragColor = vec4(outRgb, coverAlpha) * qt_Opacity;
}
