#version 440

layout(location = 0) in vec2 uv;
layout(location = 1) in vec4 bounds;
layout(location = 2) in vec4 sweep;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 accentColor;
    vec4 baseColor;
};
layout(binding = 1) uniform sampler2D atlas;

// Sample only this glyph's padded cell. Apply the sweep before the blur,
// so unlit strokes ahead of the singer can't emit light.
float reveal(float dx) {
    return sweep.z * (1.0 - smoothstep(0.0, 1.0, sweep.x + dx * sweep.y));
}

void main() {
    vec2 texel = 1.0 / vec2(textureSize(atlas, 0));
    vec2 lo = bounds.xy + 0.5 * texel;
    vec2 hi = bounds.zw - 0.5 * texel;
    float ink = texture(atlas, clamp(uv, lo, hi)).a;
    float lit = reveal(0.0);
    vec4 stroke = ink * mix(0.30 * baseColor, accentColor, lit);
    float halo = 0.0;
    // Skip the entire blur ahead of the sweep. The reveal varies only in
    // X, so a dark column needs no samples. Keep the full kernel on lit ink.
    if (sweep.w > 0.5 && sweep.x - sweep.w * abs(sweep.y) < 1.0) {
        const float weight[5] = float[5](1.0, 4.0, 6.0, 4.0, 1.0);
        vec2 stepUV = texel * (0.5 * sweep.w);
        for (int i = 0; i < 5; ++i) {
            float dx = float(i - 2);
            float column = i == 2 ? lit : reveal(dx * 0.5 * sweep.w);
            if (column <= 0.0)
                continue;
            vec2 center = uv + vec2(dx * stepUV.x, 0.0);
            vec2 dy = vec2(0.0, stepUV.y);
            float mid = i == 2 ? ink : texture(atlas, clamp(center, lo, hi)).a;
            float inner = texture(atlas, clamp(center - dy, lo, hi)).a
                        + texture(atlas, clamp(center + dy, lo, hi)).a;
            float outer = texture(atlas, clamp(center - 2.0 * dy, lo, hi)).a
                        + texture(atlas, clamp(center + 2.0 * dy, lo, hi)).a;
            halo += weight[i] * column * (outer + 4.0 * inner + 6.0 * mid);
        }
        stroke += accentColor * ((1.0 - stroke.a) * halo * (0.5 / 256.0) * smoothstep(0.5, 3.0, sweep.w));
    }
    // A slight dark edge keeps the strokes readable over bright wallpapers.
    float shadow = texture(atlas, clamp(uv - vec2(0.0, 2.0) * texel, lo, hi)).a;
    stroke.a += (1.0 - stroke.a) * shadow * 0.30;
    fragColor = stroke * qt_Opacity;
}
