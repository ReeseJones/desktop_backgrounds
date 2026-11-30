#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float uBlend;
};

layout(binding = 1) uniform sampler2D uBaseTex;
layout(binding = 2) uniform sampler2D uNextTex;

void main() {
    vec3 col = texture(uBaseTex, qt_TexCoord0).rgb;
    if (uBlend > 0.0005) {
        vec3 nextCol = texture(uNextTex, qt_TexCoord0).rgb;
        col = mix(col, nextCol, uBlend);
    }
    fragColor = vec4(col, 1.0);
}
