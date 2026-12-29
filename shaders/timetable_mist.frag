#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uPhase;
uniform float uDark;
out vec4 fragColor;

float ridge(vec2 p, float base, float offset) {
  float x = p.x * 13.0 + offset;
  float edge = base + 0.091 * sin(x) + 0.043 * sin(1.75 * x + offset)
             + 0.016 * sin(3.7 * x) + 0.006 * sin(7.3 * x);
  float depth = p.y - edge;
  return smoothstep(-0.014, 0.012, depth) * (1.0 - smoothstep(0.0, 0.42, depth));
}

float cloud(vec2 p, vec2 span) {
  vec2 q = p / span;
  return exp(-dot(q, q));
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec3 sky = mix(vec3(0.89, 0.97, 0.95), vec3(0.17, 0.26, 0.28), uDark);
  vec3 amber = mix(vec3(1.0, 0.93, 0.79), vec3(0.41, 0.34, 0.27), uDark);
  vec3 jade = mix(vec3(0.27, 0.56, 0.53), vec3(0.33, 0.61, 0.55), uDark);
  vec3 fog = mix(vec3(1.0), vec3(0.56, 0.70, 0.71), uDark);
  vec2 sun = uv - vec2(0.60, 0.25);
  vec3 c = mix(sky, amber, cloud(sun, vec2(0.25, 0.46)));
  float disk = 1.0 - smoothstep(0.061, 0.075, length(sun * uSize) / uSize.y);
  c = mix(c, mix(vec3(1.0, 1.0, 0.92), vec3(0.74, 0.65, 0.42), uDark), disk);

  float drift = 0.23 * sin(uPhase - 0.8);
  c = mix(c, jade, 0.35 * ridge(uv, 0.42, 2.85));
  c = mix(c, jade, 0.36 * ridge(uv, 0.55, 0.35));
  c = mix(c, fog, 0.57 * cloud(uv - vec2(0.53 + drift, 0.54), vec2(0.42, 0.091)));
  c = mix(c, jade, 0.31 * ridge(uv, 0.70, 5.65));
  c = mix(c, fog, 0.52 * cloud(uv - vec2(0.39 - drift, 0.76), vec2(0.54, 0.103)));
  c = mix(c, jade, 0.27 * ridge(uv, 0.87, 0.9));
  float alpha = mix(0.83, 0.61, uDark);
  fragColor = vec4(c * alpha, alpha);
}
