#version 440
// Bake with: qsb --qt6 --qsbversion 64 -o page-flow.frag.qsb page-flow.frag
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 sampleStep;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    vec2 uv = qt_TexCoord0;
    fragColor = qt_Opacity * (
        0.28 * texture(source, uv)
        + 0.20 * (texture(source, uv - sampleStep) + texture(source, uv + sampleStep))
        + 0.12 * (texture(source, uv - 2.0 * sampleStep) + texture(source, uv + 2.0 * sampleStep))
        + 0.04 * (texture(source, uv - 3.0 * sampleStep) + texture(source, uv + 3.0 * sampleStep)));
}
