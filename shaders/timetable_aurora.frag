#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uPhase;
uniform float uDark;
out vec4 fragColor;

// A soft fold has a bright lip, a broad lit side and a shaded underside.
vec3 foldLight(vec3 c, float d, vec3 tint) {
  float side = smoothstep(-0.04, 0.055, d);
  float spread = exp(-abs(d) * 4.8);
  vec3 shade = mix(vec3(0.47, 0.48, 0.83), tint, side);
  c = mix(c, shade, 0.41 * spread);
  return mix(c, vec3(1.0), mix(0.66, 0.23, uDark) * exp(-abs(d) * 21.0));
}

void main() {
  vec2 p = FlutterFragCoord().xy / uSize;
  vec3 lavender = mix(vec3(0.91, 0.85, 0.99), vec3(0.29, 0.21, 0.39), uDark);
  vec3 ice = mix(vec3(0.75, 0.89, 1.0), vec3(0.16, 0.24, 0.38), uDark);
  vec3 mint = mix(vec3(0.71, 0.97, 0.91), vec3(0.16, 0.46, 0.46), uDark);
  vec3 c = mix(lavender, ice, p.x);
  c = mix(c, mint, 0.55 * p.x * (1.0 - p.y));
  float crest = 0.29 + 0.30 * cos(p.x * 4.65 - 1.4 + 0.53 * sin(uPhase));
  float dip = 0.57 + 0.34 * sin(p.x * 4.4 + 1.2 + 0.74 * cos(uPhase));
  float veil = 0.72 + 0.26 * cos(p.x * 5.5 - 0.7 + 0.95 * sin(uPhase + 2.1));
  c = foldLight(c, crest - p.y, lavender);
  c = foldLight(c, p.y - dip, mint);
  c = foldLight(c, p.y - veil, ice);
  float alpha = mix(0.81, 0.65, uDark);
  fragColor = vec4(c * alpha, alpha);
}
