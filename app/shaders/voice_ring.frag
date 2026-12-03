// Voice ring shader: the same picture voice_ring.dart's path painter draws (halo, bloom, fringes, core, white
// line, specular), traced per pixel instead of stroked, blurred and snapshotted. Each pixel finds its nearest
// point on each of the six rings (the projected circle's inverse as the first guess, then Gauss-Newton on the
// bent curve) and every stroke becomes an analytic gaussian-blurred band around that distance: no layers, no
// offscreen images, sharp at any resolution. See voice_ring.dart for the port's source and MIT license.
#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
// scale (device px per unit), dark, fullCore, R, angle, intensity, haloK, bloomK, specX, specY, specR, specA,
// fringe, lineWidth, haloSigma, coreSigma
uniform float uP[16];
// aLobe, aFine, p1, p2, p3, p4, k, skinMean, bendMean, c1, s1
uniform float uField[11];
// per ring: ux, uz, vx, vy, vz, radius, alpha
uniform float uRings[42];
// the sweep's 37 colours (r, g, b in 0..1) at stops i / 36
uniform float uPal[111];

out vec4 fragColor;

const float TAU = 6.28318530718;

float skin(float x0, float y0, float z0) {
  float x = x0 * uField[6], y = y0 * uField[6], z = z0 * uField[6];
  return uField[0] * (0.55 * sin(2.1 * x + 1.3 * y + uField[2]) + 0.45 * sin(1.7 * z - 1.9 * y + uField[3])) +
      uField[1] * sin(4.3 * x - 3.1 * z + uField[4]) * sin(3.7 * y + 2.9 * x + uField[5]) - uField[7];
}

// The ring's point at angle th, y up, centred: auraFrame's bend applied to the projected circle.
vec2 curve(float th, float ux, float uz, float vx, float vy, float vz, float rk) {
  float c = cos(th), s = sin(th);
  float x = ux * c + vx * s, y = vy * s, z = uz * c + vz * s;
  float len = max(1e-9, sqrt(x * x + y * y));
  float bend = 1.0 + skin(x, y, z) - uField[8] - uField[9] * x / len - uField[10] * y / len;
  return rk * bend * vec2(x, y);
}

float erf1(float x) {
  float s = sign(x);
  float a = abs(x);
  float t = 1.0 / (1.0 + 0.3275911 * a);
  float y = 1.0 - (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t - 0.284496736) * t + 0.254829592) * t *
      exp(-a * a);
  return s * y;
}

// Coverage of a stroke of width w at distance d from its centre line, blurred by a gaussian of sigma sg.
float band(float d, float w, float sg) {
  float k = 0.70710678 / sg;
  return 0.5 * (erf1((d + 0.5 * w) * k) - erf1((d - 0.5 * w) * k));
}

vec4 comp(vec4 dst, vec4 src, bool plus) {
  return clamp(plus ? dst + src : src + dst * (1.0 - src.a), 0.0, 1.0);
}

void main() {
  vec2 fc = FlutterFragCoord().xy;
  float mid = uSize.x * 0.5;
  vec2 p = vec2(fc.x - mid, mid - fc.y);
  float scale = uP[0];
  bool dark = uP[1] > 0.5;
  float R = uP[3], I = uP[5], lw = uP[13], fringe = uP[12];
  float aa = 0.45 / scale;

  // nearest distance to each ring, and to its two fringe copies (scaled about the centre)
  float d[6];
  float sd[6]; // signed: positive outside the ring
  float dHi[6];
  float dLo[6];
  float al[6];
  for (int k = 0; k < 6; k++) {
    float ux = uRings[k * 7], uz = uRings[k * 7 + 1], vx = uRings[k * 7 + 2];
    float vy = uRings[k * 7 + 3], vz = uRings[k * 7 + 4], rk = uRings[k * 7 + 5];
    al[k] = uRings[k * 7 + 6];
    // first guess: the plain projected circle's angle under this pixel
    float s0 = p.y / (rk * vy);
    float c0 = (p.x / rk - vx * s0) / ux;
    float th = atan(s0, c0);
    for (int it = 0; it < 3; it++) {
      vec2 q = curve(th, ux, uz, vx, vy, vz, rk);
      vec2 dq = (curve(th + 0.002, ux, uz, vx, vy, vz, rk) - curve(th - 0.002, ux, uz, vx, vy, vz, rk)) / 0.004;
      th -= dot(q - p, dq) / max(dot(dq, dq), 1e-6);
    }
    vec2 q = curve(th, ux, uz, vx, vy, vz, rk);
    d[k] = length(q - p);
    sd[k] = length(p) >= length(q) ? d[k] : -d[k];
    dHi[k] = length(q * (1.0 + fringe) - p);
    dLo[k] = length(q * (1.0 - fringe) - p);
  }

  // the sweep's colour under this pixel (screen angle, clockwise from +x, turned by the frame's angle)
  float t = mod(atan(fc.y - mid, fc.x - mid) - uP[4], TAU) / TAU * 36.0;
  vec3 spec = vec3(0.0);
  for (int i = 0; i < 36; i++) {
    if (i == int(floor(t))) {
      vec3 a = vec3(uPal[i * 3], uPal[i * 3 + 1], uPal[i * 3 + 2]);
      vec3 b = vec3(uPal[i * 3 + 3], uPal[i * 3 + 4], uPal[i * 3 + 5]);
      spec = mix(a, b, t - float(i));
    }
  }

  // 1-2 · halo and bloom: wide faint strokes on one softened layer
  vec4 L = vec4(0.0);
  float sh = uP[14];
  for (int h = 0; h < 4; h++) {
    float wk = h == 0 ? 0.7 : (h == 1 ? 0.42 : (h == 2 ? 0.24 : 0.12));
    float ak = h == 0 ? 0.045 : (h == 1 ? 0.075 : (h == 2 ? 0.11 : 0.16));
    float a = clamp(ak * uP[6], 0.0, 1.0);
    for (int k = 0; k < 6; k++) {
      float c = a * band(d[k], R * wk, sh);
      L = comp(L, vec4(spec * c, c), dark);
    }
  }
  // The bloom strokes overlap enough to clip before the painter's blur (that clipping is what whitens the
  // glow), so they are summed sharp and clipped at sample points across the rings (the rings run side by side,
  // so the blur that matters is across them), then weighted by the gaussian.
  vec4 B = vec4(0.0);
  float wsum = 0.0;
  // each sample's edge ramps over one sample step: the sum is then a smooth interpolation, not a staircase
  float step = 0.6 * sh;
  for (int j = 0; j < 11; j++) {
    float o = (float(j) - 5.0) * step;
    float wgt = exp(-0.5 * (o / sh) * (o / sh));
    vec4 X = vec4(0.0);
    for (int b = 0; b < 3; b++) {
      float wk = b == 0 ? 16.0 : (b == 1 ? 8.0 : 4.0);
      float ak = b == 0 ? 0.05 : (b == 1 ? 0.11 : 0.2);
      for (int k = 0; k < 6; k++) {
        float c = clamp(ak * uP[7] * al[k], 0.0, 1.0) * clamp((0.5 * lw * wk - abs(sd[k] + o)) / step + 0.5, 0.0, 1.0);
        X = comp(X, vec4(spec * c, c), dark);
      }
    }
    B += X * wgt;
    wsum += wgt;
  }
  vec4 C = comp(L, B / wsum, dark);

  // 3 · chromatic fringes either side of each ring
  for (int k = 0; k < 6; k++) {
    float c = clamp(0.16 * I * al[k], 0.0, 1.0) * band(dHi[k], lw * 1.4, aa);
    C = comp(C, vec4(vec3(0.4706, 0.9098, 0.8392) * c, c), dark);
  }
  for (int k = 0; k < 6; k++) {
    float c = clamp(0.22 * I * al[k], 0.0, 1.0) * band(dLo[k], lw * 1.4, aa);
    C = comp(C, vec4(vec3(0.2510, 0.2824, 1.0) * c, c), dark);
  }

  // 4-5 · core, white-hot line and specular, on their own lightly blurred layer
  vec4 K = vec4(0.0);
  float sc = uP[15];
  for (int k = 0; k < 6; k++) {
    float a = uP[2] > 0.5 ? 1.0 : clamp(0.7 * al[k] * (0.75 + 0.25 * I), 0.0, 1.0);
    float c = a * band(d[k], lw, sc);
    K = comp(K, vec4(spec * c, c), dark);
  }
  for (int k = 0; k < 6; k++) {
    float c = clamp(0.55 * al[k], 0.0, 1.0) * band(d[k], lw * 0.45, sc);
    K = comp(K, vec4(c, c, c, c), dark);
  }
  // white radial highlight: alpha 1 at its centre, 0.45 at 35 %, 0 at its radius
  float u = clamp(length(fc - vec2(uP[8], uP[9])) / max(uP[10], 1e-6), 0.0, 1.0);
  float g = u < 0.35 ? mix(1.0, 0.45098, u / 0.35) : mix(0.45098, 0.0, (u - 0.35) / 0.65);
  for (int k = 0; k < 6; k++) {
    float c = clamp(uP[11] * al[k], 0.0, 1.0) * g * band(d[k], lw * 2.2, sc);
    K = comp(K, vec4(c, c, c, c), dark);
  }
  fragColor = K + C * (1.0 - K.a);
}
