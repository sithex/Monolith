#version 440
// Bake with: qsb --qt6 --qsbversion 64 -o page-reveal.frag.qsb page-reveal.frag
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 pageRect;
    vec2 stageSize;
    float progress;
    int mode;
    int direction;
    bool exiting;
};
layout(binding = 1) uniform sampler2D source;

float reveal(vec2 uv) {
    float along = direction == 2 ? 1.0 - uv.y : (direction < 0 ? uv.x : 1.0 - uv.x);
    float across = direction == 2 ? uv.x : uv.y;
    if (mode == 2) {
        // Five strips share the same page texture. A later strip starts 7% later.
        float strip = clamp(floor(across * 5.0), 0.0, 4.0);
        along = 0.72 * along + 0.07 * strip;
    } else if (mode == 3) {
        along = 0.74 * along + 0.26 * across;
    }
    // Explicit endpoints also cover a viewport edge that falls on a sample.
    float coverage = progress <= 0.0 ? 0.0 : (progress >= 1.0 ? 1.0 : step(along, progress));
    return exiting ? 1.0 - coverage : coverage;
}

void main() {
    vec2 uv = (pageRect.xy + pageRect.zw * qt_TexCoord0) / stageSize;
    float coverage = mode == 0 ? 1.0 : reveal(uv);
    fragColor = qt_Opacity * coverage * texture(source, qt_TexCoord0);
}
