shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

global uniform vec3 car_pos;
global uniform float daylight;
global uniform float wetness;
global uniform float cloud_shadow;
global uniform vec2 cloud_offset;

uniform vec3 base_color : source_color = vec3(0.12, 0.12, 0.15);
uniform vec3 warm : source_color = vec3(1.0, 0.72, 0.42);
uniform vec3 cool : source_color = vec3(0.55, 0.8, 1.0);
uniform float window_energy = 1.4;
uniform float seed = 0.0;
uniform float fade_radius = 6.5;

varying vec3 wpos;
varying vec3 wnrm;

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

float bayer2(vec2 a) {
	a = floor(a);
	return fract(a.x * 0.5 + a.y * a.y * 0.75);
}

float bayer4(vec2 a) {
	return bayer2(0.5 * a) * 0.25 + bayer2(a);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	// Dithered see-through hole where the building hides the car.
	vec3 to_cam = normalize(CAMERA_POSITION_WORLD - car_pos);
	vec3 v = wpos - car_pos;
	float t = dot(v, to_cam);
	if (t > 0.5) {
		float d = length(v - to_cam * t);
		float k = (1.0 - smoothstep(fade_radius * 0.55, fade_radius, d)) * 0.8;
		if (bayer4(FRAGCOORD.xy) < k) {
			discard;
		}
	}

	float night = 1.0 - daylight;
	vec3 col = base_color;
	vec3 emi = vec3(0.0);
	float rough = 0.85;
	if (abs(wnrm.y) < 0.5) {
		float h = abs(wnrm.x) > 0.5 ? wpos.z : wpos.x;
		vec2 side = vec2(floor(wnrm.x * 3.0), floor(wnrm.z * 3.0));
		if (wpos.y < 2.5) {
			// Ground-floor shop fronts
			float cellx = floor(h / 5.0);
			float s = hash12(vec2(cellx, seed) + side);
			float fx = fract(h / 5.0);
			if (wpos.y > 0.35 && s > 0.5 && fx > 0.1 && fx < 0.9) {
				vec3 sc = mix(warm, cool, step(0.75, s));
				emi = sc * mix(0.25, 0.9, night);
				col = mix(vec3(0.05, 0.06, 0.08), sc * 0.2, night);
				rough = 0.2;
			} else {
				col *= 0.7;
			}
		} else {
			vec2 g = vec2(h / 2.6, (wpos.y - 0.6) / 3.2);
			vec2 cell = floor(g);
			vec2 f = fract(g);
			bool win = f.x > 0.22 && f.x < 0.78 && f.y > 0.3 && f.y < 0.75;
			if (win) {
				float r = hash12(cell + vec2(seed * 7.1, seed * 3.3) + side * 17.0);
				rough = 0.12;
				if (r > mix(0.58, 0.9, daylight)) {
					vec3 wc = mix(warm, cool, step(0.82, hash12(cell * 1.7 + seed)));
					emi = wc * window_energy * mix(0.25, 1.0, night) * (0.6 + 0.4 * hash12(cell + 11.0));
					col = wc * 0.25;
				} else {
					col = mix(vec3(0.03, 0.04, 0.06), vec3(0.22, 0.27, 0.33), daylight);
				}
			} else if (f.y > 0.92) {
				col *= 1.15;
			}
		}
	} else {
		col *= 0.6;
		rough = mix(0.85, 0.25, wetness);
	}
	float cs = smoothstep(0.45, 0.72, fbm((wpos.xz + cloud_offset) * 0.012));
	col *= 1.0 - cloud_shadow * cs;
	ALBEDO = col;
	EMISSION = emi;
	ROUGHNESS = rough;
}
