#version 440

layout(location = 0) in vec4 qt_VertexPosition;
layout(location = 1) in vec2 atlasUV;
layout(location = 2) in vec4 cellBounds;
layout(location = 3) in vec4 animation;

layout(location = 0) out vec2 uv;
layout(location = 1) out vec4 bounds;
layout(location = 2) out vec4 sweep;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 accentColor;
    vec4 baseColor;
};

void main() {
    gl_Position = qt_Matrix * qt_VertexPosition;
    uv = atlasUV;
    bounds = cellBounds;
    sweep = animation;
}
