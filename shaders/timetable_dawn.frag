#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uPhase;
uniform float uDark;
out vec4 fragColor;

float beam(float x, float centre, float width) {
  float d = (x - centre) / width;
  return exp(-d * d);
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  float sweep = sin(uPhase - 0.55);
  vec3 peach = mix(vec3(1.0, 0.83, 0.69), vec3(0.47, 0.27, 0.22), uDark);
  vec3 cream = mix(vec3(1.0, 0.94, 0.77), vec3(0.39, 0.28, 0.19), uDark);
  vec3 sky = mix(vec3(0.70, 0.84, 0.95), vec3(0.19, 0.27, 0.37), uDark);
  vec3 c = mix(peach, cream, smoothstep(-0.14, 0.52, uv.x - 0.18 * uv.y));
  c = mix(c, sky, smoothstep(0.37, 1.15, uv.x + 0.22 * uv.y));

  // Oblique light on the glass, with a narrower, dispersive inner edge.
  float x = uv.x + (uv.y - 0.5) * (0.22 + 0.025 * sweep) - 0.18 * sweep;
  float light = 0.43 * beam(x, 0.18, 0.055) + 0.56 * beam(x, 0.39, 0.11)
              + 0.34 * beam(x, 0.65, 0.052);
  c = mix(c, vec3(1.0, 0.99, 0.96), light * mix(1.0, 0.32, uDark));
  c = mix(c, vec3(1.0, 0.65, 0.38), 0.27 * beam(x, 0.46, 0.034));
  c = mix(c, vec3(0.98, 1.0, 0.97), mix(0.80, 0.24, uDark) * beam(x, 0.490, 0.018));
  c = mix(c, vec3(0.40, 0.94, 0.87), 0.25 * beam(x, 0.511, 0.027));
  c = mix(c, vec3(0.54, 0.54, 1.0), 0.22 * beam(x, 0.549, 0.040));
  float alpha = mix(0.78, 0.68, uDark);
  fragColor = vec4(c * alpha, alpha);
}
