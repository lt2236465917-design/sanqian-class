#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uPhase;
uniform float uDark;
out vec4 fragColor;

// Each wave contributes curvature along its direction of travel.
// The three components are the xx, xy and yy terms of the surface Hessian.
vec3 wave(vec2 p, vec2 dir, float frequency, float phase) {
  float bend = cos(dot(p, dir) * frequency + phase);
  return bend * vec3(dir.x * dir.x, dir.x * dir.y, dir.y * dir.y);
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec2 p = (uv - 0.5) * uSize / vec2(108.0, 76.0);
  float t = uPhase;

  // Low swells advect the smaller ripples. Integer harmonics close the loop.
  vec2 swell = vec2(
    sin(2.3 * p.y + 1.5 * p.x - t),
    cos(2.7 * p.x - 1.9 * p.y + t));
  p += 0.16 * swell + 0.065 * sin(5.2 * p.yx + 2.0 * t + swell);
  vec3 h = 0.68 * wave(p, vec2(0.80, 0.60), 6.4, -2.0 * t)
         + 0.63 * wave(p, vec2(-0.28, 0.96), 8.6, t)
         + 0.47 * wave(p, vec2(0.96, -0.28), 10.3, -3.0 * t)
         + 0.31 * wave(p, vec2(0.60, 0.80), 13.0, 2.0 * t);

  // Light concentrates where the refracted surface contracts.
  float area = abs((1.0 + h.x) * (1.0 + h.z) - h.y * h.y);
  float glint = 0.52 * exp(-11.0 * area) + 0.48 * exp(-2.4 * area);
  float depth = clamp(0.46 + 0.23 * swell.y + 0.13 * swell.x + 0.12 * h.z, 0.0, 1.0);
  vec3 water = mix(vec3(0.55, 0.90, 0.88), vec3(0.26, 0.66, 0.87), depth);
  vec3 light = mix(vec3(1.0), vec3(0.54, 0.90, 0.98), uDark);
  vec3 tint = mix(water, light, glint);
  float opacity = mix(0.23 + 0.18 * depth, 0.84, glint);
  opacity *= mix(1.0, 0.33, uDark);
  fragColor = vec4(tint * opacity, opacity);
}
