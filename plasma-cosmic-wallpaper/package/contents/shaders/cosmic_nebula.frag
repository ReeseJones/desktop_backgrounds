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
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80) * 2.02;
    for (int i = 0; i < 5; ++i) {
        v += amp * vnoise4(p).r;
        p = m * p + vec2(13.7, 29.3);
        amp *= 0.5;
    }
    return v * (0.984375 / 0.96875);
}

// Evaluate two offset fields simultaneously using R and G channels in 5 texture fetches
vec2 fbm2(vec2 p1, vec2 p2) {
    vec2 v = vec2(0.0);
    float amp = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80) * 2.02;
    for (int i = 0; i < 5; ++i) {
        v.x += amp * vnoise4(p1).r;
        v.y += amp * vnoise4(p2).g;
        p1 = m * p1 + vec2(13.7, 29.3);
        p2 = m * p2 + vec2(13.7, 29.3);
        amp *= 0.5;
    }
    return v * (0.984375 / 0.96875);
}

float ridgedFbm(vec2 p) {
    float v = 0.0;
    float amp = 0.55;
    float weight = 1.0;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80) * 2.06;
    for (int i = 0; i < 5; ++i) {
        float n = 1.0 - abs(2.0 * vnoise4(p).b - 1.0);
        n = n * n * weight;
        weight = clamp(n * 1.45, 0.15, 1.0);
        v += n * amp;
        p = m * p + vec2(7.1, 19.4);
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

    float t = uTime * 0.042;
    float bal = clamp(uColorBalance, -1.0, 1.0);

    vec3 bgCol = clamp(uColorBg.rgb, 0.0, 1.0);
    vec3 primaryCol = pow(max(clamp(uColorPrimary.rgb, 0.0, 1.0), vec3(1e-4)), vec3(1.25));
    vec3 secondaryCol = pow(max(clamp(uColorSecondary.rgb, 0.0, 1.0), vec3(1e-4)), vec3(1.25));
    vec3 accentCol = pow(max(clamp(uColorAccent.rgb, 0.0, 1.0), vec3(1e-4)), vec3(1.25));

    // Deep-space backdrop tinted directly by Space Void (uColorBg)
    vec3 col = mix(bgCol * 0.72, bgCol * 1.25 + primaryCol * 0.025,
                   smoothstep(-0.7, 0.7, screenUv.y - screenUv.x * 0.25));

    // Align and gently curve the main cosmic nebula corridor diagonally
    vec2 np = rot2(-0.42) * uv;
    float spine = 0.14 * sin(np.x * 1.9 + t * 0.35) + 0.06 * cos(np.x * 3.6 - t * 0.2);
    float bandDist = abs(np.y - spine);
    float corridor = exp(-bandDist * bandDist * 4.4);
    float broadAura = exp(-bandDist * bandDist * 1.25);

    // Double domain-warped volumetric nebula clouds
    vec2 p = np * 2.15 + vec2(t * 0.18, -t * 0.08);
    vec2 q = fbm2(
        p + vec2(t * 0.22, -t * 0.15),
        p + vec2(5.2, 1.3) + vec2(-t * 0.16, t * 0.20)
    );
    vec2 r = fbm2(
        p + 2.05 * q + vec2(1.7, 9.2) + vec2(t * 0.18, t * 0.10),
        p + 2.05 * q + vec2(8.3, 2.8) + vec2(-t * 0.12, -t * 0.19)
    );

    float cloudBase = fbm(p + 1.85 * r);
    float cloudDetail = fbm(p * 1.9 + 2.4 * r - vec2(t * 0.14, 0.0));
    float dustNoise = fbm(p * 2.35 - 1.5 * q + vec2(4.1, 7.3));

    float density = smoothstep(0.24, 0.84, cloudBase * 0.72 + cloudDetail * 0.36);
    float cloudBody = density * mix(0.22, 1.0, corridor) + broadAura * 0.16 * cloudBase;

    // Dark cosmic dust lanes for volumetric depth and high-contrast structure
    float dustRidge = 1.0 - abs(2.0 * dustNoise - 1.0);
    float dustMask = smoothstep(0.50, 0.88, dustRidge) * corridor;

    // Fine sinuous ionized plasma filaments along warped coordinates
    float filRaw = ridgedFbm(p * 1.55 + 1.45 * r + vec2(0.0, t * 0.12));
    float plasmaFilaments = pow(clamp(filRaw * 0.92, 0.0, 1.0), 3.6) * (0.28 + 0.85 * corridor);
    float hotVeins = pow(clamp(filRaw * 0.96, 0.0, 1.0), 7.5) * corridor;

    // Color palette controlled smoothly by the 4 base colors + uColorBalance (-1 primary/accent .. +1 secondary)
    vec3 deepSapphire = mix(primaryCol, secondaryCol, clamp(bal * 0.35 + 0.15, 0.0, 1.0)) * 0.85;
    vec3 royalViolet = mix(primaryCol * 0.65 + secondaryCol * 0.35, secondaryCol, clamp(0.65 + bal * 0.35, 0.0, 1.0));
    vec3 electricCyan = mix(accentCol, mix(accentCol, primaryCol, 0.35), clamp(bal * 0.35 + 0.15, 0.0, 1.0));
    vec3 amethystGlow = mix(mix(primaryCol, accentCol, 0.45), mix(secondaryCol, vec3(1.0), 0.18), clamp(0.5 + bal * 0.5, 0.0, 1.0));
    vec3 hotCore = mix(accentCol, vec3(0.95, 0.97, 1.0), 0.45);

    float colorWave = smoothstep(0.28, 0.76, q.x * 0.65 + r.y * 0.35);
    vec3 nebulaGas = mix(deepSapphire, royalViolet, clamp(colorWave + bal * 0.26, 0.0, 1.0));
    nebulaGas = mix(nebulaGas, electricCyan * 0.68, smoothstep(0.60, 0.90, cloudDetail) * 0.48 * (1.0 - max(bal, 0.0) * 0.45));

    col += nebulaGas * cloudBody * 0.86;
    col = mix(col, bgCol * 0.25, 0.58 * dustMask);

    // Luminous ionized plasma arcs & glowing filament cores
    vec3 filamentTint = mix(electricCyan, amethystGlow, clamp(0.28 + r.x * 0.45 + bal * 0.30, 0.0, 1.0));
    col += filamentTint * plasmaFilaments * 1.18;
    col += mix(hotCore, mix(secondaryCol, vec3(1.0), 0.45), clamp(0.25 + bal * 0.30, 0.0, 1.0)) * hotVeins * 1.35;

    // Subtle soft ambient nebula core bloom
    col += mix(deepSapphire, electricCyan, 0.35) * broadAura * 0.085;

    fragColor = vec4(encodeHdr(col), 1.0 - 0.40 * dustMask);
}
