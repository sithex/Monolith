#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 boxSize;
    float pad;
    float radius;
};

float sdRoundedBox(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + vec2(r);
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float erfcApprox(float z) {
    float az = abs(z);
    float t = 1.0 / (1.0 + 0.3275911 * az);
    float y = 1.0 - (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t - 0.284496736) * t + 0.254829592) * t * exp(-az * az);
    float erfVal = z >= 0.0 ? y : -y;
    return 1.0 - erfVal;
}

void main() {
    vec2 totalSize = boxSize + vec2(2.0 * pad);
    vec2 pos = qt_TexCoord0 * totalSize - vec2(pad);
    vec2 halfSize = 0.5 * boxSize;
    float r = clamp(radius, 0.0, min(halfSize.x, halfSize.y));

    float d1 = sdRoundedBox(pos - halfSize, halfSize, r);
    // Keep the island interior clear so translucent glass never darkens,
    // while reaching full shadow right at the outer border edge (d1 >= 0) with no 1px seam.
    if (d1 <= -0.5) {
        fragColor = vec4(0.0);
        return;
    }

    float d2 = sdRoundedBox(pos - halfSize - vec2(0.0, 10.0), halfSize, r);
    // surface.css:29,31: 0 0 24px rgba(0,0,0,.30) and 0 10px 36px rgba(0,0,0,.42)
    float a1 = 0.30 * 0.5 * erfcApprox(d1 / (12.0 * 1.41421356));
    float a2 = 0.42 * 0.5 * erfcApprox(d2 / (18.0 * 1.41421356));
    float alpha = 1.0 - (1.0 - a1) * (1.0 - a2);
    float edgeCut = smoothstep(-0.5, 0.0, d1);
    float fadeOut = smoothstep(pad, max(0.0, pad - 6.0), max(d1, d2));
    float outAlpha = alpha * edgeCut * fadeOut * qt_Opacity;
    fragColor = vec4(0.0, 0.0, 0.0, outAlpha);
}
