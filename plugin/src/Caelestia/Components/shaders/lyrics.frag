#version 440

layout(location = 0) in vec2 uv;
layout(location = 1) in vec4 bounds;
layout(location = 2) in vec4 sweep;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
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
    float alpha = ink * mix(0.30, 1.0, reveal(0.0));
    float halo = 0.0;
    if (sweep.w > 0.5) {
        // Binomial approximation of a Gaussian with a contracting radius.
        const float weight[5] = float[5](1.0, 4.0, 6.0, 4.0, 1.0);
        for (int i = 0; i < 5; ++i) {
            for (int j = 0; j < 5; ++j) {
                vec2 offset = vec2(i - 2, j - 2) * (0.5 * sweep.w);
                vec2 sampleUV = clamp(uv + offset * texel, lo, hi);
                halo += weight[i] * weight[j] * texture(atlas, sampleUV).a * reveal(offset.x);
            }
        }
        alpha += (1.0 - alpha) * halo * (0.5 / 256.0) * smoothstep(0.5, 3.0, sweep.w);
    }
    // A slight dark edge keeps white strokes readable over bright wallpapers.
    float shadow = texture(atlas, clamp(uv - vec2(0.0, 2.0) * texel, lo, hi)).a;
    fragColor = vec4(vec3(alpha), alpha + (1.0 - alpha) * shadow * 0.30) * qt_Opacity;
}
