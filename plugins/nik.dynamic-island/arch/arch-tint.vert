#version 440
// Arch wireframe tint: the item's own quad, passing UVs to the fragment stage.
layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 vUv;

// Keep this block identical in arch-tint.vert and arch-tint.frag.
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 c0;
    vec4 c1;
    vec4 c2;
    vec4 c3;
    vec4 c4;
    vec4 c5;
    vec4 c6;
    vec4 c7;
};

out gl_PerVertex { vec4 gl_Position; };

void main() {
    vUv = qt_MultiTexCoord0;
    gl_Position = qt_Matrix * qt_Vertex;
}
