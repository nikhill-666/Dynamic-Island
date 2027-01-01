#version 440
// Arch wireframe tint. The mask is the original 2 s logo turn as a white
// image whose alpha carries the line + glow coverage; the horizontal ramp of
// theme colours replaces the original fixed orange-to-blue gradient.
layout(location = 0) in vec2 vUv;
layout(location = 0) out vec4 fragColor;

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

layout(binding = 1) uniform sampler2D mask;

void main() {
    float x = clamp(vUv.x, 0.0, 1.0);
    vec3 c;
    if (x < 0.15) c = mix(c0.rgb, c1.rgb, x / 0.15);
    else if (x < 0.33) c = mix(c1.rgb, c2.rgb, (x - 0.15) / 0.18);
    else if (x < 0.49) c = mix(c2.rgb, c3.rgb, (x - 0.33) / 0.16);
    else if (x < 0.63) c = mix(c3.rgb, c4.rgb, (x - 0.49) / 0.14);
    else if (x < 0.79) c = mix(c4.rgb, c5.rgb, (x - 0.63) / 0.16);
    else if (x < 0.94) c = mix(c5.rgb, c6.rgb, (x - 0.79) / 0.15);
    else c = mix(c6.rgb, c7.rgb, (x - 0.94) / 0.06);

    float a = texture(mask, vUv).a;
    fragColor = vec4(c * a, a) * qt_Opacity;
}
