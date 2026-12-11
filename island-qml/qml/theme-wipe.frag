#version 440
// Bake with: /usr/lib/qt6/bin/qsb --qt6 --qsbversion 64 -o theme-wipe.frag.qsb theme-wipe.frag
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 sizeRatio;
    float edgeNorm;
};
layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D frozen;

void main() {
    vec4 livePx = texture(source, qt_TexCoord0);
    vec2 frozenUv = qt_TexCoord0 * sizeRatio;
    vec4 oldPx = (frozenUv.x >= 0.0 && frozenUv.x <= 1.0 && frozenUv.y >= 0.0 && frozenUv.y <= 1.0)
        ? texture(frozen, frozenUv)
        : vec4(0.0);
    float showOld = step(edgeNorm, qt_TexCoord0.x);
    fragColor = qt_Opacity * mix(livePx, oldPx, showOld);
}
