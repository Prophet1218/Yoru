shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/common.gdshaderinc"

global uniform vec3 wind;
global uniform float daylight;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wpos.xz;
	float t = TIME * (0.4 + wind.z * 1.2);
	vec2 flow = wind.xy * t * 2.0;
	float h1 = vnoise(p * 0.35 + flow + vec2(t * 0.3, 0.0));
	float h2 = vnoise(p * 0.9 - flow * 1.3 + vec2(0.0, t * 0.5));
	float h3 = vnoise(p * 2.3 + vec2(t, -t) * 0.8);
	float amp = 0.35 + wind.z * 0.8;
	NORMAL_MAP = vec3(0.5 + (h1 - 0.5) * 0.25 * amp + (h3 - 0.5) * 0.15, 0.5 + (h2 - 0.5) * 0.25 * amp, 1.0);
	vec3 deep = mix(vec3(0.005, 0.012, 0.025), vec3(0.03, 0.08, 0.11), daylight);
	ALBEDO = deep;
	ROUGHNESS = 0.04 + wind.z * 0.08;
	METALLIC = 0.0;
	SPECULAR = 0.8;
}
