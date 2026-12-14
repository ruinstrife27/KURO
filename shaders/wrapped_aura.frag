#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uTime;
uniform float uPhase;
uniform float uEnergy;
uniform vec4 uColorA;
uniform vec4 uColorB;
uniform vec4 uColorC;

out vec4 fragColor;

float hash12(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

// Ordered plateau lookup turns smooth height scalar h in [0, 1] into soft
// topographic contour bands from dark obsidian outer rings to a luminous core.
vec3 sampleContourLut(float h, vec3 ground, vec3 cA, vec3 cB, vec3 cC) {
  vec3 stops[6];
  stops[0] = ground;
  stops[1] = mix(ground, cA, 0.42);
  stops[2] = cA;
  stops[3] = cB;
  stops[4] = mix(cB, cC, 0.55);
  stops[5] = mix(cC, vec3(0.96, 0.98, 1.0), 0.30);

  float scaled = clamp(h, 0.0, 1.0) * 5.0;
  int idx = int(floor(scaled));
  idx = clamp(idx, 0, 4);
  float frac = smoothstep(0.28, 0.72, fract(scaled));

  if (idx == 0) return mix(stops[0], stops[1], frac);
  if (idx == 1) return mix(stops[1], stops[2], frac);
  if (idx == 2) return mix(stops[2], stops[3], frac);
  if (idx == 3) return mix(stops[3], stops[4], frac);
  return mix(stops[4], stops[5], frac);
}

float fingerField(vec2 p, vec2 center, vec2 lenWid, float phase, float t) {
  float ca = 0.9048; // cos(-25 deg)
  float sa = -0.4258; // sin(-25 deg)
  vec2 d = p - center;
  float u = d.x * ca - d.y * sa;
  float w = d.x * sa + d.y * ca + 0.055 * sin(u * 6.4 + phase + t * 0.35);
  return exp(-pow(w / lenWid.y, 2.0) - pow(u / lenWid.x, 2.0));
}

float isoGlow(vec2 p, vec2 center, vec2 radii, float phase, float t) {
  float ca = 0.9659; // cos(15 deg)
  float sa = 0.2588; // sin(15 deg)
  float bob = sin(t * 1.45 + phase);
  float scale = 1.0 + 0.09 * bob;
  vec2 d = p - center + vec2(0.0, 0.06 * bob);
  float u = d.x * ca + d.y * sa;
  float w = -d.x * sa + d.y * ca;
  return exp(-(pow(u / (radii.x * scale), 2.0) + pow(w / (radii.y * scale), 2.0)));
}

float discRipple(vec2 p, vec2 center, float t, float dir) {
  float r = length(vec2(p.x - center.x, (p.y - center.y) * 3.0));
  float line = pow(0.5 + 0.5 * cos(r * 24.0 - t * 1.4 * dir), 3.0);
  float env = smoothstep(0.08, 0.26, r) * (1.0 - smoothstep(0.58, 0.98, r));
  return (0.20 + 0.80 * line) * env;
}

void main() {
  vec2 px = FlutterFragCoord().xy;
  vec2 safeSize = max(uSize, vec2(1.0));
  vec2 uv = px / safeSize;
  float aspect = safeSize.x / safeSize.y;
  vec2 p = uv - 0.5;
  p.x *= aspect;

  float t = uTime * 0.65;
  float breathe = 1.0 + 0.045 * sin(t * 1.8);
  int form = int(mod(floor(uPhase + 0.5), 7.0));
  float h = 0.0;

  if (form == 0) {
    // Arc stacks hugging top & bottom edges, calm obsidian center.
    float r = length(vec2(p.x * 1.28, p.y));
    float ring = 0.5 - 0.5 * cos((r - t * 0.04) * 38.0);
    float lens = exp(-pow(p.x / (0.18 + max(0.0, r - 0.26) * 0.95), 2.0));
    float reach = smoothstep(0.16, 0.34, abs(p.y)) * (1.0 - smoothstep(0.52, 0.96, r));
    h = pow(ring, 0.62) * lens * reach;
  } else if (form == 1) {
    // Diagonal topographic fingers blooming top-left & bottom-right.
    h = fingerField(p, vec2(-0.34, -0.42), vec2(0.54, 0.14), 0.0, t) +
        0.78 * fingerField(p, vec2(-0.18, -0.32), vec2(0.38, 0.09), 1.7, t) +
        fingerField(p, vec2(0.32, 0.42), vec2(0.56, 0.15), 2.2, t) +
        0.74 * fingerField(p, vec2(0.10, 0.34), vec2(0.36, 0.09), 4.0, t);
    h = min(1.0, h) * smoothstep(0.12, 0.32, abs(p.y));
  } else if (form == 2) {
    // Floating elliptical iso-contour islands near top and bottom margins.
    h = isoGlow(p, vec2(-0.22, -0.34), vec2(0.30, 0.18), 0.0, t) +
        0.75 * isoGlow(p, vec2(0.26, -0.40), vec2(0.18, 0.12), 2.1, t) +
        isoGlow(p, vec2(0.24, 0.34), vec2(0.32, 0.19), 3.4, t) +
        0.72 * isoGlow(p, vec2(-0.26, 0.40), vec2(0.19, 0.13), 5.0, t);
    h = min(1.0, h) * smoothstep(0.10, 0.28, abs(p.y));
  } else if (form == 3) {
    // Tilted concentric disc ripples.
    h = discRipple(p, vec2(0.10, 0.36), t, 1.0) +
        0.85 * discRipple(p, vec2(-0.12, -0.38), t, -1.0);
    h = min(1.0, h) * smoothstep(0.14, 0.30, abs(p.y));
  } else if (form == 4) {
    // Tall portal silhouette radiating contours outward along perimeter.
    float d = length(vec2(p.x, max(abs(p.y) - 0.18, 0.0))) - 0.24;
    if (d > 0.0) {
      float crestY = -0.55 + mod(t * 0.42, 1.15);
      float crest = exp(-pow((p.y - crestY) / 0.16, 2.0));
      h = exp(-d / (0.14 + 0.10 * crest)) * (0.74 + 0.26 * crest);
    }
  } else if (form == 5) {
    // Starburst tapered radial velocity streaks.
    float r = length(p);
    if (r > 0.08) {
      float ang = atan(p.y, p.x);
      float ray = pow(0.5 + 0.5 * cos(ang * 14.0 + t * 0.4), 3.0);
      float stretch = exp(-abs(r - (0.34 + 0.12 * sin(t + ang * 3.0))) * 4.5);
      h = clamp(ray * stretch * 1.15, 0.0, 1.0);
    }
  } else {
    // Circular topographic orb with flowing interior ridges.
    float r = length(p);
    if (r < 0.42) {
      float flow = sin(p.x * 8.0 + 1.6 * sin(p.y * 9.0 + t * 0.9) + t * 0.6);
      float swirl = sin(length(p + vec2(0.12, -0.08)) * 18.0 - t * 1.2);
      float edge = 1.0 - smoothstep(0.32, 0.42, r);
      h = (0.20 + 0.80 * (0.5 + 0.25 * flow + 0.25 * swirl)) * edge;
    }
  }

  float energy = clamp(uEnergy, 0.3, 1.2);
  h = clamp(h * energy * breathe, 0.0, 1.0);

  vec3 ground = vec3(0.043, 0.039, 0.047); // Matte film-grain obsidian #0B0A0C
  vec3 col = sampleContourLut(h, ground, uColorA.rgb, uColorB.rgb, uColorC.rgb);

  // Iridescent holographic thermal fringe at contour plateaus.
  float ridge = smoothstep(0.28, 0.54, h) * (1.0 - smoothstep(0.60, 0.90, h));
  vec3 prism = 0.5 + 0.5 * sin(vec3(0.0, 2.09, 4.19) + uTime * 0.9 + uv.y * 5.2 + uv.x * 2.4);
  col += ridge * prism * 0.14;

  // 12-fps stepped monochrome film grain: printed texture over everything.
  float stepFrame = floor(uTime * 12.0);
  vec2 grainCoord = floor(px * 0.55) + vec2(mod(stepFrame * 47.0, 180.0), mod(stepFrame * 71.0, 180.0));
  float grain = hash12(grainCoord);
  float grainAmp = mix(0.044, 0.088, h);
  col += (grain - 0.5) * grainAmp;

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
