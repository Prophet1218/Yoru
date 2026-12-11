shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// Ribbon roads (touge, expressway, connectors). UV.x = 0..1 across, UV.y = metres along.
#include "res://shaders/common.gdshaderinc"

global uniform float wetness;
global uniform float cloud_shadow;
global uniform vec2 cloud_offset;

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
	vec3 col = vec3(0.058, 0.058, 0.07) * (0.8 + 0.4 * n) * (0.92 + 0.16 * n2);
	float mk = 0.0;
	vec3 mcol = vec3(0.8, 0.8, 0.76);
	float dash = step(fract(s / 8.0), 0.45);
	if (mode == 0) {
		mk = max(line_at(x, 0.45, 0.08), line_at(x, width - 0.45, 0.08));
		float c = max(line_at(x, width * 0.5 - 0.14, 0.07), line_at(x, width * 0.5 + 0.14, 0.07));
		if (c > 0.0) { mk = 1.0; mcol = vec3(0.95, 0.62, 0.1); }
	} else if (mode == 1) {
		float lane = width / 6.0;
		mk = max(line_at(x, 0.6, 0.1), line_at(x, width - 0.6, 0.1));
		mk = max(mk, (line_at(x, lane, 0.08) + line_at(x, lane * 2.0, 0.08) + line_at(x, lane * 4.0, 0.08) + line_at(x, lane * 5.0, 0.08)) * dash);
		float c = max(line_at(x, width * 0.5 - 0.2, 0.08), line_at(x, width * 0.5 + 0.2, 0.08));
		if (c > 0.0) { mk = 1.0; mcol = vec3(0.95, 0.75, 0.15); }
	} else if (mode == 2) {
		mk = max(line_at(x, 0.45, 0.08), line_at(x, width - 0.45, 0.08));
		mk = max(mk, line_at(x, width * 0.5, 0.11) * step(fract(s / 7.0), 0.43));
	}
	mk *= 0.75 + 0.25 * n2;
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
	ROUGHNESS = rough;
	SPECULAR = mix(0.45, 0.9, wet);
}
