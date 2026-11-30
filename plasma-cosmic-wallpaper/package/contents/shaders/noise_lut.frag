#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
};

// "Hash without Sine" by Dave Hoskins (MIT License)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

void main() {
    vec2 cell = mod(floor(qt_TexCoord0 * 256.0), 256.0);
    float r = hash12(cell);
    float g = hash12(cell + vec2(37.0, 17.0));
    float b = hash12(cell + vec2(91.0, 53.0));
    float a = hash12(cell + vec2(149.0, 211.0));
    fragColor = vec4(r, g, b, a);
}
