#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uPhase;
uniform float uDark;
out vec4 fragColor;

float glow(vec2 v, vec2 radius) {
  vec2 q = v / radius;
  return exp(-dot(q, q));
}

vec3 bead(vec3 c, vec2 uv, vec2 centre, float radius, float stretch) {
  vec2 p = (uv - centre) * uSize / (radius * min(uSize.y, 0.43 * uSize.x));
  p.y /= stretch;
  if (abs(p.y) > 1.6 || abs(p.x) > 1.6) return c;
  p.x *= 1.0 - 0.12 * p.y;
  float d = length(p);
  float shade = glow(p - vec2(0.0, 0.92), vec2(0.93, 0.38));
  c *= 1.0 - 0.18 * shade;
  float inside = 1.0 - smoothstep(0.91, 1.07, d);
  vec3 water = c * (0.92 + 0.16 * p.y);
  float glint = glow(p + vec2(0.37, 0.49), vec2(0.26, 0.19));
  float rim = smoothstep(0.64, 0.92, d) * smoothstep(-0.37, 0.72, p.y);
  float light = glint + 0.83 * rim + 0.45 * glow(p - vec2(0.1, 0.53), vec2(0.62, 0.27));
  water = mix(water, vec3(1.0), min(1.0, light) * mix(1.0, 0.42, uDark));
  return mix(c, water, inside);
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec2 b = uv + 0.044 * vec2(cos(uPhase), sin(uPhase));
  vec3 blue = mix(vec3(0.69, 0.84, 0.92), vec3(0.14, 0.23, 0.32), uDark);
  vec3 pearl = mix(vec3(0.89, 0.95, 0.99), vec3(0.23, 0.31, 0.42), uDark);
  vec3 amber = mix(vec3(1.0, 0.84, 0.71), vec3(0.46, 0.28, 0.27), uDark);
  vec3 c = mix(blue, pearl, smoothstep(0.03, 0.54, uv.x));
  c = mix(c, amber, 0.86 * glow(b - vec2(0.95, 0.92), vec2(0.29, 0.57)));
  c = mix(c, vec3(0.38, 0.56, 0.86), 0.34 * glow(b - vec2(0.50, 0.48), vec2(0.18, 0.42)));
  c = mix(c, vec3(1.0), mix(0.70, 0.15, uDark) * glow(b - vec2(0.64, 0.34), vec2(0.083, 0.23)));
  c = mix(c, amber, 0.57 * glow(b - vec2(0.32, 0.9), vec2(0.085, 0.19)));

  c = bead(c, uv, vec2(0.033, 0.46), 0.022, 1.0);
  c = bead(c, uv, vec2(0.29, 0.12), 0.026, 1.0);
  c = bead(c, uv, vec2(0.36, 0.27), 0.058, 1.07);
  c = bead(c, uv, vec2(0.39, 0.37), 0.018, 1.0);
  c = bead(c, uv, vec2(0.44, 0.73), 0.033, 1.0);
  c = bead(c, uv, vec2(0.48, 0.79), 0.016, 1.0);
  c = bead(c, uv, vec2(0.56, 0.06), 0.023, 1.0);
  c = bead(c, uv, vec2(0.63, 0.66), 0.048, 1.03);
  c = bead(c, uv, vec2(0.66, 0.56), 0.018, 1.0);
  c = bead(c, uv, vec2(0.73, 0.16), 0.035, 1.0);
  c = bead(c, uv, vec2(0.91, 0.93), 0.039, 1.0);
  c = bead(c, uv, vec2(0.97, 0.36), 0.022, 1.0);

  // Pause as the travelling drop clings to the glass, then release it.
  float t = fract(uPhase / 6.2831853 + 0.29);
  float y = -0.22 + 0.46 * smoothstep(0.0, 0.21, t)
                  + 0.37 * smoothstep(0.38, 0.61, t)
                  + 0.65 * smoothstep(0.75, 0.93, t);
  float stretch = 1.08 + 0.65 * smoothstep(0.73, 0.89, t);
  c = bead(c, uv, vec2(0.53 + 0.008 * sin(8.0 * y), y), 0.061, stretch);
  float alpha = mix(0.84, 0.73, uDark);
  fragColor = vec4(c * alpha, alpha);
}
