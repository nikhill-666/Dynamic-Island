#version 440
// Weyland-Yutani badge tint + CRT glitch/static. Recolours the yellow W in
// the theme accent and grey triangles/text in the theme foreground, then
// adds slice displacement, RGB ghost split, scanlines/grain and sparse snow
// driven by glitchTime. glitchAmount = 0 leaves the clean static badge.
layout(location = 0) in vec2 vUv;
layout(location = 0) out vec4 fragColor;

// Keep this block identical in weyland-tint.vert and weyland-tint.frag.
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 wColor;
    vec4 restColor;
    float glitchTime;
    float glitchAmount;
};

layout(binding = 1) uniform sampler2D frames;

float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec3 tintOf(vec4 s) {
    float wMix = smoothstep(0.12, 0.45, s.r - s.b);
    return mix(restColor.rgb, wColor.rgb, wMix);
}

void main() {
    float strength = clamp(glitchAmount, 0.0, 1.0);
    float t = glitchTime;

    // Stepped horizontal tear bands + occasional stronger burst.
    float band = floor(vUv.y * 26.0);
    float stepT = floor(t * 12.0);
    float burst = step(0.72, hash11(floor(t * 1.45) * 4.1 + 2.3));
    float bandRand = hash21(vec2(band, stepT));
    float activeBand = max(step(0.84, bandRand),
        burst * step(0.52, hash21(vec2(band * 1.7, stepT * 0.61))));
    float dir = hash21(vec2(band * 3.1, stepT * 1.7)) * 2.0 - 1.0;
    float shift = dir * (0.010 + 0.034 * burst) * activeBand * strength;

    vec2 uv = vec2(vUv.x + shift, vUv.y);
    float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
    vec4 s = texture(frames, uv) * inside;

    // RGB ghost split from shifted copies.
    float splitAmt = (0.0025 + 0.008 * burst + 0.004 * activeBand) * strength;
    vec2 uvL = vUv + vec2(splitAmt + shift, 0.0);
    vec2 uvR = vUv - vec2(splitAmt - shift, 0.0);
    float inL = step(0.0, uvL.x) * step(uvL.x, 1.0);
    float inR = step(0.0, uvR.x) * step(uvR.x, 1.0);
    vec4 sL = texture(frames, uvL) * inL;
    vec4 sR = texture(frames, uvR) * inR;

    vec3 base = tintOf(s);
    float alpha = s.a;

    // CRT scanlines, pixel grain and sparse white snow.
    float scan = 0.88 + 0.12 * sin(vUv.y * 420.0 + t * 17.0);
    vec2 px = floor(vUv * vec2(380.0, 192.0));
    float grainPx = hash21(px + floor(t * 26.0) * vec2(1.7, 3.1));
    float grain = (grainPx - 0.5) * (0.16 + 0.22 * burst + 0.10 * activeBand) * strength;
    base = base * scan + vec3(grain);
    base += vec3(0.28) * step(0.984, grainPx) * strength;

    float ghost = strength * (0.28 + 0.52 * burst + 0.32 * activeBand);
    vec3 prem = base * alpha;
    prem.r += (0.95 * sL.a) * ghost * 0.42;
    prem.g += (0.90 * sR.a) * ghost * 0.34;
    prem.b += (0.85 * sR.a) * ghost * 0.34;
    alpha = max(alpha, max(sL.a, sR.a) * ghost * 0.55);

    // Faint TV snow across the badge slot (keeps the backdrop mostly clear).
    float snowPx = hash21(floor(vUv * vec2(380.0, 192.0)) + floor(t * 32.0) * vec2(2.3, 5.1));
    float snow = step(0.994, snowPx) * strength * (0.45 + 0.55 * burst);
    prem += vec3(0.65, 0.68, 0.66) * snow * 0.32;
    alpha = max(alpha, snow * 0.28);

    // Occasional frame-level flicker.
    float flick = 1.0 - step(0.94, hash11(floor(t * 19.0) + 4.2)) * 0.30 * strength;
    prem *= flick;

    fragColor = vec4(prem, alpha) * qt_Opacity;
}
