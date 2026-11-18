// Voice glow layer shader: a GLSL port of VoiceGlowShaders.metal from voice-glow by Jakub Antalik
// (MIT License, https://github.com/Jakubantalik/Libraries.dev, packages/voice-glow/ports/ios).
// One layer of the glow: CSS-style radial-gradient lobes composited source-over (first lobe on top), the
// optional highlight above them, masked by the ellipse the glow rises in, cut to the layer's geometry.
// kind: 0 = edge stroke ring, 1 = inner light, 2 = bloom (gradients only), 3 = the mask alone.
#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uLobes[56];  // 7 lobes × (cx, cy, rx, ry, r, g, b, a)
uniform float uHi[11];     // cx, cy, rx, ry, r, g, b, a0, p1, a1, p2
uniform float uMask[6];    // cx, cy, rx, ry, mid, tail (tail < 0: none)
uniform float uP[11];      // kind, radius, border, fadeStop, cornerFade, insetBlur, shadow rgba, opacity
uniform float uHasHi;
uniform float uHasMask;

out vec4 fragColor;

float roundedRectSDF(vec2 p, vec2 halfSize, float radius) {
  vec2 q = abs(p) - halfSize + radius;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

vec4 srcOver(vec4 src, vec4 dst) { return src + dst * (1.0 - src.a); }

float maskAlpha(float d, float mid, float tail) {
  if (d >= 1.0) return 0.0;
  if (d <= mid) return mix(1.0, 0.5, d / max(mid, 1e-4));
  if (tail < 0.0) return mix(0.5, 0.0, (d - mid) / max(1.0 - mid, 1e-4));
  if (d <= 0.85) return mix(0.5, tail, (d - mid) / max(0.85 - mid, 1e-4));
  return mix(tail, 0.0, (d - 0.85) / 0.15);
}

float ellipseDistance(vec2 p, vec2 c, vec2 r) {
  if (r.x <= 0.0 || r.y <= 0.0) return 1e6;
  return length((p - c) / r);
}

void main() {
  vec2 position = FlutterFragCoord().xy;
  int kind = int(uP[0] + 0.5);
  float radius = uP[1];
  float borderWidth = uP[2];
  float fadeStop = uP[3];
  float cornerFade = uP[4];
  float insetBlur = uP[5];
  vec4 shadow = vec4(uP[6], uP[7], uP[8], uP[9]);
  float opacity = uP[10];

  vec2 center = uSize * 0.5;
  vec2 rel = position - center;

  float m = 1.0;
  if (uHasMask > 0.5) {
    float d = ellipseDistance(position, vec2(uMask[0], uMask[1]), vec2(uMask[2], uMask[3]));
    m = maskAlpha(d, uMask[4], uMask[5]);
  }
  if (kind == 3) {
    fragColor = vec4(m);
    return;
  }

  float outerSDF = roundedRectSDF(rel, center, radius);
  float outerCov = 1.0 - smoothstep(-0.5, 0.5, outerSDF);
  float geom = 1.0;
  if (kind == 0) {
    float innerR = max(radius - borderWidth, 0.0);
    float innerSDF = roundedRectSDF(rel, center - borderWidth, innerR);
    float innerCov = 1.0 - smoothstep(-0.5, 0.5, innerSDF);
    geom = max(outerCov - innerCov, 0.0);
  } else if (kind == 1) {
    float y = position.y;
    float x = position.x;
    float v = max(max(0.0, 1.0 - y / cornerFade), max(0.0, 1.0 - (uSize.y - y) / cornerFade));
    float h = max(max(0.0, 1.0 - x / cornerFade), max(0.0, 1.0 - (uSize.x - x) / cornerFade));
    geom = outerCov * (v + h * (1.0 - v));
  }
  if (geom * m <= 0.0) {
    fragColor = vec4(0.0);
    return;
  }

  vec4 col = vec4(0.0);
  for (int i = 6; i >= 0; i--) {
    float d = ellipseDistance(position, vec2(uLobes[i * 8], uLobes[i * 8 + 1]), vec2(uLobes[i * 8 + 2], uLobes[i * 8 + 3]));
    float a = uLobes[i * 8 + 7] * max(0.0, 1.0 - d / fadeStop);
    if (a > 0.0) col = srcOver(vec4(uLobes[i * 8 + 4], uLobes[i * 8 + 5], uLobes[i * 8 + 6], 1.0) * a, col);
  }

  if (uHasHi > 0.5) {
    float d = ellipseDistance(position, vec2(uHi[0], uHi[1]), vec2(uHi[2], uHi[3]));
    float a0 = uHi[7];
    float p1 = uHi[8];
    float a1 = uHi[9];
    float p2 = uHi[10];
    float a = d <= p1 ? mix(a0, a1, d / max(p1, 1e-4)) : (d < p2 ? mix(a1, 0.0, (d - p1) / max(p2 - p1, 1e-4)) : 0.0);
    if (a > 0.0) col = srcOver(vec4(uHi[4], uHi[5], uHi[6], 1.0) * a, col);
  }

  if (kind == 1 && shadow.a > 0.0) {
    float e = -outerSDF;
    float s = shadow.a * (1.0 - smoothstep(1.0 - insetBlur, 1.0 + insetBlur, e));
    col = srcOver(vec4(shadow.rgb, 1.0) * s, col);
  }

  fragColor = col * (geom * m * opacity);
}
