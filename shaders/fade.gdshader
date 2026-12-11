shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Plain surface that dithers away where it hides the player's car (viaduct, trains).
#include "res://shaders/common.gdshaderinc"

global uniform vec3 car_pos;

uniform vec3 color : source_color = vec3(0.4);
uniform vec3 emission_color : source_color = vec3(0.0);
uniform float emission_energy = 0.0;
uniform float roughness = 0.7;
uniform float metallic = 0.0;
uniform float fade_radius = 6.0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 to_cam = normalize(CAMERA_POSITION_WORLD - car_pos);
	vec3 v = wpos - car_pos;
	float t = dot(v, to_cam);
	if (t > 0.5) {
		float d = length(v - to_cam * t);
		float k = (1.0 - smoothstep(fade_radius * 0.55, fade_radius, d)) * 0.85;
		if (bayer4(FRAGCOORD.xy) < k) {
			discard;
		}
	}
	ALBEDO = color;
	ROUGHNESS = roughness;
	METALLIC = metallic;
	EMISSION = emission_color * emission_energy;
}
