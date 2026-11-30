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
    float uOpaqueOutput;
};

layout(binding = 1) uniform sampler2D uNoiseTex;

mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

// Hardware bilinearly-filtered C^2 quintic value noise backed by 256x256 RGBA LUT (hardware Repeat)
vec4 vnoise4(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    return texture(uNoiseTex, (i + u + 0.5) * (1.0 / 256.0));
}

float fbm4(vec2 p) {
    float v = 0.0;
    float amp = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80) * 2.02;
    for (int i = 0; i < 4; ++i) {
        v += amp * vnoise4(p).r;
        p = m * p + vec2(13.7, 29.3);
        amp *= 0.5;
    }
    return v / 0.9375;
}

// Evaluate two independent 3-octave warp fields in parallel using RG channels
vec2 fbm3_rg(vec2 p) {
    vec2 v = vec2(0.0);
    float amp = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80) * 2.02;
    for (int i = 0; i < 3; ++i) {
        v += amp * vnoise4(p).rg;
        p = m * p + vec2(13.7, 29.3);
        amp *= 0.5;
    }
    return v / 0.875;
}

// Evaluate two independent 3-octave warp fields in parallel using BA channels
vec2 fbm3_ba(vec2 p) {
    vec2 v = vec2(0.0);
    float amp = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80) * 2.02;
    for (int i = 0; i < 3; ++i) {
        v += amp * vnoise4(p).ba;
        p = m * p + vec2(13.7, 29.3);
        amp *= 0.5;
    }
    return v / 0.875;
}

// Evaluate 4-octave detail (R) and 3-octave dust (G) from shared vnoise4 fetches
vec2 fbm4_3_rg(vec2 p) {
    float detail = 0.0;
    float dust = 0.0;
    float amp = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80) * 2.02;
    for (int i = 0; i < 4; ++i) {
        vec4 n = vnoise4(p);
        detail += amp * n.r;
        if (i < 3) {
            dust += amp * n.g;
        }
        p = m * p + vec2(13.7, 29.3);
        amp *= 0.5;
    }
    return vec2(detail / 0.9375, dust / 0.875);
}

float ridgedFbm4(vec2 p) {
    float v = 0.0;
    float amp = 0.55;
    float weight = 1.0;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80) * 2.06;
    for (int i = 0; i < 4; ++i) {
        float n = 1.0 - abs(2.0 * vnoise4(p).b - 1.0);
        n = n * n * weight;
        weight = clamp(n * 1.45, 0.15, 1.0);
        v += n * amp;
        p = m * p + vec2(7.1, 19.4);
        amp *= 0.48;
    }
    return v * 1.03;
}

// Analytical ACES filmic tone-mapping fit by Krzysztof Narkowicz
vec3 aces(vec3 x) {
    return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0);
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

    float t = uTime * 0.042;
    float bal = clamp(uColorBalance, -1.0, 1.0);

    vec3 bgCol = clamp(uColorBg.rgb, 0.0, 1.0);
    vec3 primaryCol = clamp(uColorPrimary.rgb, 1e-4, 1.0);
    vec3 secondaryCol = clamp(uColorSecondary.rgb, 1e-4, 1.0);
    vec3 accentCol = clamp(uColorAccent.rgb, 1e-4, 1.0);

    // Deep-space backdrop tinted directly by Space Void (uColorBg)
    vec3 col = mix(bgCol * 0.72, bgCol * 1.25 + primaryCol * 0.025,
                   smoothstep(-0.7, 0.7, screenUv.y - screenUv.x * 0.25));

    // Align and gently curve the main cosmic nebula corridor diagonally
    vec2 np = rot2(-0.42) * uv;
    float spine = 0.14 * sin(np.x * 1.9 + t * 0.35) + 0.06 * cos(np.x * 3.6 - t * 0.2);
    float bandDist = abs(np.y - spine);
    float corridor = exp(-bandDist * bandDist * 4.4);
    float broadAura = exp(-bandDist * bandDist * 1.25);

    // Double domain-warped volumetric nebula clouds (4-channel packed float32 FBM)
    vec2 p = np * 2.15 + vec2(t * 0.18, -t * 0.08);
    vec2 q = fbm3_rg(p + vec2(t * 0.20, -t * 0.14));
    vec2 r = fbm3_ba(p + 2.05 * q + vec2(1.7, 9.2) + vec2(-t * 0.14, t * 0.16));

    float cloudBase = fbm4(p + 1.85 * r);
    vec2 detailDust = fbm4_3_rg(p * 1.9 + 2.4 * r - vec2(t * 0.14, 0.0));
    float cloudDetail = detailDust.x;
    float dustNoise = detailDust.y;

    float density = smoothstep(0.24, 0.84, cloudBase * 0.72 + cloudDetail * 0.36);
    float cloudBody = density * mix(0.22, 1.0, corridor) + broadAura * 0.16 * cloudBase;

    // Dark cosmic dust lanes for volumetric depth and high-contrast structure
    float dustRidge = 1.0 - abs(2.0 * dustNoise - 1.0);
    float dustMask = smoothstep(0.50, 0.88, dustRidge) * corridor;

    // Fine sinuous ionized plasma filaments along warped coordinates
    float filRaw = ridgedFbm4(p * 1.55 + 1.45 * r + vec2(0.0, t * 0.12));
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

    float vig = clamp(1.0 - 0.26 * dot(screenUv * vec2(0.82, 1.0), screenUv * vec2(0.82, 1.0)), 0.68, 1.0);
    col *= vig * clamp(uBrightness, 0.35, 1.85);
    col = aces(col);
    float ign = interleavedGradientNoise(gl_FragCoord.xy);
    float triDither = (ign < 0.5) ? (sqrt(2.0 * ign) - 1.0) : (1.0 - sqrt(2.0 - 2.0 * ign));
    col = clamp(col + triDither * (1.0 / 255.0), 0.0, 1.0);

    float outAlpha = (uOpaqueOutput > 0.5) ? 1.0 : (1.0 - 0.40 * dustMask);
    fragColor = vec4(col, outAlpha);
}
