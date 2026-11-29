#version 440
// Bake with: qsb --qt6 --qsbversion 64 -o lyric-gaussian.frag.qsb lyric-gaussian.frag
// A normalized, separable Gaussian. Each linear texture fetch combines two
// adjacent taps exactly; the source is padded by the kernel's six-pixel radius.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 stepPx;
    vec4 weights;
    vec3 offsets;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 a = stepPx * offsets.x;
    vec2 b = stepPx * offsets.y;
    vec2 c = stepPx * offsets.z;
    fragColor = qt_Opacity * (weights.x * texture(source, uv)
        + weights.y * (texture(source, uv - a) + texture(source, uv + a))
        + weights.z * (texture(source, uv - b) + texture(source, uv + b))
        + weights.w * (texture(source, uv - c) + texture(source, uv + c)));
}
