shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Asphalt with procedural road markings, wet look, puddles and cloud shadows.
global uniform float wetness;
global uniform float cloud_shadow;
global uniform vec2 cloud_offset;

uniform float pitch = 60.0;
uniform float road = 14.0;
uniform float extent = 360.0;

varying vec3 wpos;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x),
			mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	return vnoise(p) * 0.6 + vnoise(p * 2.1) * 0.3 + vnoise(p * 4.3) * 0.1;
}

float markings(vec2 p) {
	float half_road = road * 0.5;
	if (p.x < -half_road || p.y < -half_road || p.x > extent + half_road || p.y > extent + half_road) {
		return 0.0;
	}
	vec2 nearest = floor(p / pitch + 0.5) * pitch;
	vec2 d = p - nearest;
	vec2 ad = abs(d);
	float m = 0.0;
	// Dashed centre lines
	if (ad.x < 0.11 && ad.y > half_road + 4.5 && mod(p.y, 7.0) < 3.0) { m = 1.0; }
	if (ad.y < 0.11 && ad.x > half_road + 4.5 && mod(p.x, 7.0) < 3.0) { m = 1.0; }
	// Edge lines
	if (abs(ad.x - (half_road - 0.45)) < 0.08 && ad.y > half_road + 3.3) { m = max(m, 0.8); }
	if (abs(ad.y - (half_road - 0.45)) < 0.08 && ad.x > half_road + 3.3) { m = max(m, 0.8); }
	// Zebra crossings
	float cw1 = step(half_road + 0.5, ad.y) * step(ad.y, half_road + 3.1) * step(ad.x, half_road - 1.0) * step(0.5, fract(p.x / 1.15));
	float cw2 = step(half_road + 0.5, ad.x) * step(ad.x, half_road + 3.1) * step(ad.y, half_road - 1.0) * step(0.5, fract(p.y / 1.15));
	return max(m, max(cw1, cw2));
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wpos.xz;
	float n = fbm(p * 0.35);
	float n2 = vnoise(p * 3.0);
	vec3 asphalt = vec3(0.055, 0.055, 0.068) * (0.8 + 0.4 * n) * (0.92 + 0.16 * n2);
	float mk = markings(p) * (0.75 + 0.25 * n2);
	vec3 col = mix(asphalt, vec3(0.78, 0.78, 0.74), mk * 0.92);

	float wet = clamp(wetness, 0.0, 1.0);
	float puddle = smoothstep(0.56, 0.66, fbm(p * 0.09 + vec2(3.1, 7.7))) * smoothstep(0.3, 0.85, wet);
	col *= mix(1.0, 0.55, wet);
	col = mix(col, col * 0.35, puddle);
	float rough = mix(mix(0.78, 0.6, mk), 0.2, wet);
	rough = mix(rough, 0.03, puddle);

	float cs = smoothstep(0.45, 0.72, fbm((p + cloud_offset) * 0.012));
	col *= 1.0 - cloud_shadow * cs;

	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = mix(0.45, 0.9, wet);
}
