shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// Ribbon roads (touge, expressway, connectors). UV.x = 0..1 across, UV.y = metres along.
#include "res://shaders/common.gdshaderinc"

global uniform float wetness;
global uniform float cloud_shadow;
global uniform vec2 cloud_offset;
global uniform float daylight;

uniform int mode = 0; // 0 touge, 1 expressway, 2 city street, 3 plain (crossings)
uniform float width = 9.0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float line_at(float x, float pos, float half_w) {
	return step(abs(x - pos), half_w);
}

void fragment() {
	vec2 p = wpos.xz;
	float x = UV.x * width; // metres from left edge
	float s = UV.y;
	float n = fbm(p * 0.35);
	float n2 = vnoise(p * 3.0);
	// Asphalt: aggregate grain, slow colour variation, repair patches, cracks
	float grain = vnoise(p * 11.0);
	vec3 col = vec3(0.085, 0.085, 0.095) * (0.82 + 0.36 * n) * (0.9 + 0.2 * n2) * (0.9 + 0.2 * grain);
	vec2 pc = p / vec2(6.0, 3.5);
	float ph = hash12(floor(pc));
	if (ph > 0.94) {
		vec2 f = fract(pc);
		float inside = step(0.08, f.x) * step(f.x, 0.92) * step(0.1, f.y) * step(f.y, 0.9);
		col = mix(col, col * (ph > 0.97 ? 1.35 : 0.72), inside);
	}
	float crack = 1.0 - smoothstep(0.0, 0.012, abs(vnoise(p * 0.55 + 4.0) - 0.5));
	crack *= smoothstep(0.55, 0.75, vnoise(p * 0.13));
	col *= 1.0 - crack * 0.55;
	// Darker worn tyre tracks along the lanes
	if (mode == 2) {
		float lane = width * 0.25;
		float tr = 0.0;
		for (int k = 0; k < 4; k++) {
			float c0 = lane * (float(k) + 0.5);
			tr += exp(-pow((x - c0 + (mod(float(k), 2.0) - 0.5) * 1.3) / 0.45, 2.0));
		}
		col *= 1.0 - 0.1 * clamp(tr, 0.0, 1.0);
	} else if (mode == 1) {
		float lane = width / 6.0;
		float lx = mod(x, lane);
		col *= 1.0 - 0.09 * (exp(-pow((lx - lane * 0.3) / 0.4, 2.0)) + exp(-pow((lx - lane * 0.7) / 0.4, 2.0)));
	}
	float mk = 0.0;
	vec3 mcol = vec3(0.92, 0.92, 0.88);
	float dash = step(fract(s / 8.0), 0.45);
	if (mode == 0) {
		mk = max(line_at(x, 0.4, 0.1), line_at(x, width - 0.4, 0.1));
		float c = max(line_at(x, width * 0.5 - 0.14, 0.07), line_at(x, width * 0.5 + 0.14, 0.07));
		if (c > 0.0) { mk = 1.0; mcol = vec3(0.95, 0.62, 0.1); }
	} else if (mode == 1) {
		float lane = width / 6.0;
		// hard shoulders in a lighter, rougher concrete-like shade
		float sh = 1.0 - step(1.5, x) * step(x, width - 1.5);
		col = mix(col, col * 1.35 + vec3(0.01), sh);
		mk = max(line_at(x, 1.5, 0.11), line_at(x, width - 1.5, 0.11));
		mk = max(mk, (line_at(x, lane, 0.08) + line_at(x, lane * 2.0, 0.08) + line_at(x, lane * 4.0, 0.08) + line_at(x, lane * 5.0, 0.08)) * dash);
		float c = max(line_at(x, width * 0.5 - 0.2, 0.08), line_at(x, width * 0.5 + 0.2, 0.08));
		if (c > 0.0) { mk = 1.0; mcol = vec3(0.95, 0.75, 0.15); }
	} else if (mode == 2) {
		mk = max(line_at(x, 0.4, 0.075), line_at(x, width - 0.4, 0.075));
		mk = max(mk, line_at(x, width * 0.5, 0.075) * step(fract(s / 8.0), 0.6));
	}
	mk *= (0.7 + 0.3 * n2) * (0.8 + 0.2 * grain);
	col = mix(col, mcol, mk * 0.92);

	float wet = clamp(wetness, 0.0, 1.0);
	float puddle = smoothstep(0.56, 0.66, fbm(p * 0.09 + vec2(3.1, 7.7))) * smoothstep(0.3, 0.85, wet);
	col *= mix(1.0, 0.55, wet);
	col = mix(col, col * 0.35, puddle);
	float rough = mix(mix(0.78, 0.6, mk), 0.2, wet);
	rough = mix(rough, 0.03, puddle);
	float cs = smoothstep(0.45, 0.72, fbm((p + cloud_offset) * 0.012));
	col *= 1.0 - cloud_shadow * cs;
	ALBEDO = col;
	// retroreflective paint: markings glow faintly at night
	EMISSION = mcol * mk * 0.22 * (1.0 - clamp(daylight, 0.0, 1.0));
	ROUGHNESS = rough;
	SPECULAR = mix(0.45, 0.9, wet);
}
