#version 440
// Weyland-Yutani badge tint/glitch: the item's own quad, passing UVs to the
// fragment stage.
layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 vUv;

// Keep this block identical in weyland-tint.vert and weyland-tint.frag.
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 wColor;
    vec4 restColor;
    float glitchTime;
    float glitchAmount;
};

out gl_PerVertex { vec4 gl_Position; };

void main() {
    vUv = qt_MultiTexCoord0;
    gl_Position = qt_Matrix * qt_Vertex;
}
