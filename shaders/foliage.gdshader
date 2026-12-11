shader_type spatial;
render_mode world_vertex_coords, cull_back;

// Tree canopies (MultiMesh, colour per instance) swaying in the wind.
#include "res://shaders/common.gdshaderinc"

global uniform vec3 wind; // x,y = ground direction (x,z), z = strength 0..1
global uniform float cloud_shadow;
global uniform vec2 cloud_offset;

varying vec3 tint;
varying vec3 wpos;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float h = clamp((VERTEX.y - origin.y + 0.5), 0.0, 1.5);
	float sway = sin(TIME * (1.4 + wind.z * 3.0) + origin.x * 0.4 + origin.z * 0.3) * (0.05 + wind.z * 0.35);
	VERTEX.xz += wind.xy * (wind.z * 0.6 + sway) * h;
	tint = COLOR.rgb * (0.85 + 0.3 * hash12(origin.xz));
	wpos = VERTEX;
}

void fragment() {
	float spots = 0.85 + 0.3 * vnoise(wpos.xz * 1.5 + wpos.y);
	vec3 col = tint * spots;
	float cs = smoothstep(0.45, 0.72, fbm((wpos.xz + cloud_offset) * 0.012));
	col *= 1.0 - cloud_shadow * cs;
	ALBEDO = col;
	ROUGHNESS = 0.9;
}
