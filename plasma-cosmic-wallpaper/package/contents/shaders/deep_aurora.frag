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

// Hardware bilinearly-filtered C^2 quintic value noise backed by 256x256 RGBA LUT (hardware Repeat)
vec4 vnoise4(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    return texture(uNoiseTex, (i + u + 0.5) * (1.0 / 256.0));
}

float fbm2(vec2 p) {
    float v = 0.0;
    float amp = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80) * 2.02;
    for (int i = 0; i < 2; ++i) {
        v += amp * vnoise4(p).g;
        p = m * p + vec2(9.2, 23.7);
        amp *= 0.5;
    }
    return v / 0.75;
}

float fbm3(vec2 p) {
    float v = 0.0;
    float amp = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80) * 2.02;
    for (int i = 0; i < 3; ++i) {
        v += amp * vnoise4(p).r;
        p = m * p + vec2(9.2, 23.7);
        amp *= 0.5;
    }
    return v / 0.875;
}

// Pack coarse spine warp (R), 2x higher-frequency fine fold (G), and longitudinal flow (B)
vec3 fbm3_spine(vec2 p) {
    float fold = 0.0;
    float fine = 0.0;
    float flow = 0.0;
    float amp = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80) * 2.02;
    for (int i = 0; i < 3; ++i) {
        vec4 n = vnoise4(p);
        fold += amp * n.r;
        flow += amp * n.b;
        if (i >= 1) {
            fine += (amp * 2.0) * n.g;
        }
        p = m * p + vec2(9.2, 23.7);
        amp *= 0.5;
    }
    return vec3(fold / 0.875, fine / 0.75, flow / 0.875);
}

// Pack 4-octave coarse rays (R) and 3-octave 2.02x fine rays (A) in one loop
vec2 fbm4_rays(vec2 p) {
    float coarse = 0.0;
    float fine = 0.0;
    float amp = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80) * 2.02;
    for (int i = 0; i < 4; ++i) {
        vec4 n = vnoise4(p);
        coarse += amp * n.r;
        if (i >= 1) {
            fine += (amp * 2.0) * n.a;
        }
        p = m * p + vec2(9.2, 23.7);
        amp *= 0.5;
    }
    return vec2(coarse / 0.9375, fine / 0.875);
}

// Analytical ACES filmic tone-mapping fit by Krzysztof Narkowicz
vec3 aces(vec3 x) {
    return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0);
}

// Interleaved Gradient Noise by Jorge Jimenez
float interleavedGradientNoise(vec2 p) {
    return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

vec3 auroraCurtain(
    vec2 p,
    float baseY,
    float slope,
    float amp1,
    float freq1,
    float speed1,
    float phase,
    float curtainHeight,
    float time,
    vec3 edgeColor,
    vec3 midColor,
    vec3 topColor
) {
    // Stage 1 spatial early-out before any FBM evaluations
    if (abs(p.x) > 1.32) {
        return vec3(0.0);
    }
    float spineBase = baseY + slope * p.x;
    float maxDefl = abs(amp1) * 1.45 + 0.085;
    if (p.y > spineBase + maxDefl + 0.065 || p.y < spineBase - maxDefl - curtainHeight * 4.2) {
        return vec3(0.0);
    }

    // Smooth, sweeping organic fold + fine ripple + longitudinal flow packed in one 3-tap FBM
    vec3 spineNoise = fbm3_spine(vec2(p.x * 0.95 + time * 0.05 + phase, phase * 2.3));
    float foldWarp = (spineNoise.x - 0.5) * 0.14;
    float fineFold = (spineNoise.y - 0.5) * 0.022;

    float wave = amp1 * sin(p.x * freq1 + time * speed1 + phase)
               + (amp1 * 0.42) * cos(p.x * (freq1 * 1.8) - time * (speed1 * 0.7) + phase * 1.5)
               + foldWarp + fineFold;

    float spineY = spineBase + wave;
    // In Qt Quick, smaller y is higher up on screen
    float upDist = spineY - p.y;

    // Stage 2 spatial early-out once exact spine offset is known
    if (upDist < -0.065 || upDist > curtainHeight * 4.2) {
        return vec3(0.0);
    }

    // Crisp luminous ionized plasma arc + subtle soft glow around the rim
    float crispRim = exp(-(upDist * upDist) / 0.000042);
    float softRim = exp(-(upDist * upDist) / 0.00045) * 0.35;

    // Upward-rising translucent silk drapery
    float above = smoothstep(-0.012, 0.007, upDist);
    float heightFade = exp(-max(upDist, 0.0) / max(curtainHeight, 0.03));

    // Silky fine magnetic plasma striations curving slightly upward with the folds
    float rayCoordX = p.x + foldWarp * 1.6 - upDist * 0.12;
    vec2 rays = fbm4_rays(vec2(rayCoordX * 14.0 + time * 0.16 + phase, upDist * 0.75 - time * 0.22));
    float rayPattern = smoothstep(0.24, 0.80, rays.x * 0.55 + rays.y * 0.45);
    float curtainDensity = mix(0.28, 1.35, rayPattern) * above * heightFade;

    // Natural brightening/fading waves along the length of the ribbon
    float flowWave = smoothstep(0.18, 0.84, spineNoise.z);
    float longitudinal = mix(0.22, 1.0, flowWave) * smoothstep(1.32, 0.52, abs(p.x));

    float hRatio = clamp(max(upDist, 0.0) / max(curtainHeight * 1.65, 0.05), 0.0, 1.0);
    vec3 gradCol = mix(edgeColor, midColor, smoothstep(0.0, 0.35, hRatio));
    gradCol = mix(gradCol, topColor, smoothstep(0.32, 0.96, hRatio));

    vec3 rimCol = edgeColor * (crispRim * (0.55 + 0.75 * rayPattern) + softRim);
    vec3 curtainCol = gradCol * curtainDensity * 0.85;

    return (rimCol + curtainCol) * longitudinal;
}

void main() {
    vec2 res = max(uResolution, vec2(1.0));
    vec2 aspect = vec2(res.x / res.y, 1.0);
    vec2 screenUv = (qt_TexCoord0 - 0.5) * aspect;
    vec2 offsetClamped = clamp(uOffset, vec2(-1.5), vec2(1.5));
    vec2 uv = ((qt_TexCoord0 - 0.5) - vec2(offsetClamped.x, -offsetClamped.y) * 0.5) * aspect;

    float t = uTime * 0.32;
    float bal = clamp(uColorBalance, -1.0, 1.0);

    vec3 bgCol = clamp(uColorBg.rgb, 0.0, 1.0);
    vec3 primaryCol = clamp(uColorPrimary.rgb, 1e-4, 1.0);
    vec3 secondaryCol = clamp(uColorSecondary.rgb, 1e-4, 1.0);
    vec3 accentCol = clamp(uColorAccent.rgb, 1e-4, 1.0);

    // Deep cosmos backdrop tinted directly by Space Void (uColorBg)
    vec3 skyTop = bgCol * 0.68;
    vec3 skyBot = bgCol * 1.22 + mix(primaryCol, secondaryCol, bal * 0.5 + 0.5) * 0.03;
    vec3 col = mix(skyTop, skyBot, smoothstep(-0.55, 0.55, qt_TexCoord0.y - 0.5));

    // Faint diagonal cosmic Milky Way dust veil (tightened early-out)
    vec2 dustRot = rot2(-0.34) * uv;
    if (abs(dustRot.y) < 0.92) {
        vec2 dustP = dustRot * 1.9 + vec2(t * 0.010, -t * 0.006);
        float mist = fbm3(dustP + 0.75 * fbm2(dustP * 1.7));
        float mistBand = exp(-pow(dustRot.y * 2.3, 2.0));
        vec3 mistCol = mix(primaryCol * 0.50, secondaryCol * 0.46, clamp(0.45 + bal * 0.45, 0.0, 1.0));
        col += mistCol * smoothstep(0.34, 0.84, mist) * mistBand * 0.28;
    }

    // Aurora palette derived from the 4 shared base colors + uColorBalance
    vec3 cyanEdge = mix(accentCol, mix(accentCol, primaryCol, 0.28), clamp(bal * 0.35 + 0.15, 0.0, 1.0));
    vec3 cobaltMid = mix(primaryCol * 1.15, mix(primaryCol, secondaryCol, 0.45), bal * 0.5 + 0.5);
    vec3 violetTop = mix(mix(primaryCol, secondaryCol, 0.45), secondaryCol * 1.05, clamp(0.60 + bal * 0.40, 0.0, 1.0));
    vec3 amethystEdge = mix(mix(accentCol, primaryCol, 0.35), mix(secondaryCol, accentCol, 0.35), clamp(0.45 + bal * 0.50, 0.0, 1.0));

    // Gently tilted celestial arc frame
    vec2 ap = rot2(-0.22) * uv;

    // 4 layered translucent cosmic plasma aurora curtains
    col += auroraCurtain(
        ap, 0.10, -0.14, 0.085, 2.2, 0.24, 0.4, 0.34, t,
        cyanEdge, cobaltMid, violetTop
    ) * 0.88;

    col += auroraCurtain(
        ap, 0.01, -0.08, 0.075, 2.9, -0.20, 2.2, 0.28, t,
        mix(cyanEdge, amethystEdge, 0.40), mix(cobaltMid, violetTop, 0.45), violetTop
    ) * 0.76;

    col += auroraCurtain(
        ap, 0.23, -0.18, 0.065, 1.9, 0.18, 4.1, 0.26, t,
        amethystEdge, mix(cobaltMid, violetTop, 0.65), violetTop * 0.92
    ) * 0.62;

    col += auroraCurtain(
        ap, -0.09, -0.02, 0.060, 2.6, 0.16, 5.6, 0.24, t,
        cyanEdge * 0.88, cobaltMid * 0.92, violetTop * 0.88
    ) * 0.52;

    float vig = clamp(1.0 - 0.25 * dot(screenUv * vec2(0.82, 1.0), screenUv * vec2(0.82, 1.0)), 0.68, 1.0);
    col *= vig * clamp(uBrightness, 0.35, 1.85);
    col = aces(col);
    float ign = interleavedGradientNoise(gl_FragCoord.xy);
    float triDither = (ign < 0.5) ? (sqrt(2.0 * ign) - 1.0) : (1.0 - sqrt(2.0 - 2.0 * ign));
    col = clamp(col + triDither * (1.0 / 255.0), 0.0, 1.0);

    fragColor = vec4(col, 1.0);
}
