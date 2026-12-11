shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// City asphalt with procedural road markings, terrain outside the city,
// wet look, puddles and cloud shadows.
#include "res://shaders/common.gdshaderinc"

global uniform float wetness;
global uniform float cloud_shadow;
global uniform vec2 cloud_offset;

uniform float extent = 360.0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wpos.xz;
	bool city = p.x > -24.0 && p.y > -24.0 && p.x < extent + 24.0 && p.y < extent + 24.0;
	float n = fbm(p * 0.35);
	float n2 = vnoise(p * 3.0);
	float wet = clamp(wetness, 0.0, 1.0);
	vec3 col;
	float rough;
	float spec = 0.45;
	if (city) {
		// Paved urban ground with tile joints
		vec2 tile = fract(p / 1.6);
		float joint = step(tile.x, 0.04) + step(tile.y, 0.04);
		col = vec3(0.105, 0.105, 0.115) * (0.85 + 0.3 * n) * (1.0 - 0.25 * min(joint, 1.0));
		float puddle = smoothstep(0.58, 0.68, fbm(p * 0.1 + vec2(1.3, 2.7))) * smoothstep(0.3, 0.85, wet);
		col *= mix(1.0, 0.6, wet);
		col = mix(col, col * 0.4, puddle);
		rough = mix(0.8, 0.25, wet);
		rough = mix(rough, 0.04, puddle);
		spec = mix(0.45, 0.85, wet);
	} else {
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
