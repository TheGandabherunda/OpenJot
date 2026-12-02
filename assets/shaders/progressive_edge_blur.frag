#version 460 core
#include <flutter/runtime_effect.glsl>

// Single-pass rotated dual-ring bilinear progressive Gaussian blur.
// Uses 9 total texture samples (zero exp() ALU loops, single BackdropFilterLayer)
// so home scrolling and modal sheet transitions stay locked at high refresh rates.

uniform vec2 u_size;      // input texture size in physical pixels
uniform vec4 u_band;      // band rect in physical pixels: x, y, width, height
uniform float u_sigma;    // max blur sigma at the outer edge (physical pixels)
uniform float u_edge;     // 0 = top, 1 = bottom, 2 = left, 3 = right
uniform vec4 u_curve0;    // falloff curve samples t = 0/7 .. 3/7
uniform vec4 u_curve1;    // falloff curve samples t = 4/7 .. 7/7
uniform vec4 u_tint;      // premultiplied tint color (r*a, g*a, b*a, a)

uniform sampler2D u_texture;

out vec4 frag_color;

float strength(float t) {
  float x = clamp(t, 0.0, 1.0) * 7.0;
  vec4 lo = max(vec4(0.0), 1.0 - abs(vec4(x) - vec4(0.0, 1.0, 2.0, 3.0)));
  vec4 hi = max(vec4(0.0), 1.0 - abs(vec4(x) - vec4(4.0, 5.0, 6.0, 7.0)));
  return clamp(dot(u_curve0, lo) + dot(u_curve1, hi), 0.0, 1.0);
}

// Returns 1.0 at the outer blurred edge and 0.0 at the inner edge.
float progress(vec2 p) {
  vec2 local = (p - u_band.xy) / u_band.zw;
  if (u_edge < 0.5) return clamp(1.0 - local.y, 0.0, 1.0);
  if (u_edge < 1.5) return clamp(local.y, 0.0, 1.0);
  if (u_edge < 2.5) return clamp(1.0 - local.x, 0.0, 1.0);
  return clamp(local.x, 0.0, 1.0);
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  vec2 uv = p / u_size;
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif

  vec2 halfTexel = 0.5 / u_size;
  vec2 minUv = halfTexel;
  vec2 maxUv = vec2(1.0) - halfTexel;
  uv = clamp(uv, minUv, maxUv);

  float s = strength(progress(p));
  float sigma = u_sigma * s;

  vec4 color = texture(u_texture, uv);
  if (sigma >= 0.35) {
    vec2 px = 1.0 / u_size;
    float r1 = max(1.0, sigma * 0.55);
    float r2 = max(1.5, sigma * 1.15);
    float d2 = r2 * 0.70710678;

    vec4 sum = color * 0.22;
    // Inner orthogonal bilinear ring
    sum += (
      texture(u_texture, clamp(uv + vec2(r1, 0.0) * px, minUv, maxUv)) +
      texture(u_texture, clamp(uv - vec2(r1, 0.0) * px, minUv, maxUv)) +
      texture(u_texture, clamp(uv + vec2(0.0, r1) * px, minUv, maxUv)) +
      texture(u_texture, clamp(uv - vec2(0.0, r1) * px, minUv, maxUv))
    ) * 0.115;

    // Outer diagonal bilinear ring
    sum += (
      texture(u_texture, clamp(uv + vec2(d2, d2) * px, minUv, maxUv)) +
      texture(u_texture, clamp(uv + vec2(-d2, d2) * px, minUv, maxUv)) +
      texture(u_texture, clamp(uv + vec2(d2, -d2) * px, minUv, maxUv)) +
      texture(u_texture, clamp(uv - vec2(d2, d2) * px, minUv, maxUv))
    ) * 0.08;

    color = sum;
  }

  if (u_tint.a > 0.0) {
    float tintFactor = s * s * s;
    color = color * (1.0 - u_tint.a * tintFactor) + u_tint * tintFactor;
  }
  frag_color = color;
}
