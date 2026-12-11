shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// City asphalt with procedural road markings, terrain outside the city,
// wet look, puddles and cloud shadows.
#include "res://shaders/common.gdshaderinc"

global uniform float wetness;
global uniform float cloud_shadow;
global uniform vec2 cloud_offset;

uniform float pitch = 60.0;
uniform float road = 14.0;
uniform float extent = 360.0;

varying vec3 wpos;

float markings(vec2 p) {
	float half_road = road * 0.5;
	vec2 nearest = floor(p / pitch + 0.5) * pitch;
	vec2 d = p - nearest;
	vec2 ad = abs(d);
	float m = 0.0;
	if (ad.x < 0.11 && ad.y > half_road + 4.5 && mod(p.y, 7.0) < 3.0) { m = 1.0; }
	if (ad.y < 0.11 && ad.x > half_road + 4.5 && mod(p.x, 7.0) < 3.0) { m = 1.0; }
	if (abs(ad.x - (half_road - 0.45)) < 0.08 && ad.y > half_road + 3.3) { m = max(m, 0.8); }
	if (abs(ad.y - (half_road - 0.45)) < 0.08 && ad.x > half_road + 3.3) { m = max(m, 0.8); }
	float cw1 = step(half_road + 0.5, ad.y) * step(ad.y, half_road + 3.1) * step(ad.x, half_road - 1.0) * step(0.5, fract(p.x / 1.15));
	float cw2 = step(half_road + 0.5, ad.x) * step(ad.x, half_road + 3.1) * step(ad.y, half_road - 1.0) * step(0.5, fract(p.y / 1.15));
	// stop lines
	float sl1 = step(abs(ad.y - (half_road + 3.6)), 0.2) * step(ad.x, half_road - 0.6) * step(0.0, -d.x * sign(d.y));
	float sl2 = step(abs(ad.x - (half_road + 3.6)), 0.2) * step(ad.y, half_road - 0.6) * step(0.0, d.y * sign(d.x));
	return max(max(m, max(cw1, cw2)), max(sl1, sl2));
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wpos.xz;
	float half_road = road * 0.5;
	bool city = p.x > -half_road && p.y > -half_road && p.x < extent + half_road && p.y < extent + half_road;
	float n = fbm(p * 0.35);
	float n2 = vnoise(p * 3.0);
	float wet = clamp(wetness, 0.0, 1.0);
	vec3 col;
	float rough;
	float spec = 0.45;
	if (city) {
		col = vec3(0.055, 0.055, 0.068) * (0.8 + 0.4 * n) * (0.92 + 0.16 * n2);
		float mk = markings(p) * (0.75 + 0.25 * n2);
		col = mix(col, vec3(0.78, 0.78, 0.74), mk * 0.92);
		float puddle = smoothstep(0.56, 0.66, fbm(p * 0.09 + vec2(3.1, 7.7))) * smoothstep(0.3, 0.85, wet);
		col *= mix(1.0, 0.55, wet);
		col = mix(col, col * 0.35, puddle);
		rough = mix(mix(0.78, 0.6, mk), 0.2, wet);
		rough = mix(rough, 0.03, puddle);
		spec = mix(0.45, 0.9, wet);
	} else {
		// Terrain: grass, soil and leaf litter
		float g = fbm(p * 0.05);
		float d = fbm(p * 0.21 + 5.0);
		vec3 grass = mix(vec3(0.035, 0.07, 0.03), vec3(0.06, 0.1, 0.04), g);
		vec3 soil = vec3(0.07, 0.055, 0.04);
		col = mix(grass, soil, smoothstep(0.55, 0.75, d)) * (0.85 + 0.3 * n2);
		col *= mix(1.0, 0.7, wet);
		rough = mix(0.95, 0.55, wet);
	}
	float cs = smoothstep(0.45, 0.72, fbm((p + cloud_offset) * 0.012));
	col *= 1.0 - cloud_shadow * cs;
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = spec;
}
