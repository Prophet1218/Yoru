shader_type spatial;
render_mode world_vertex_coords, cull_back;

// Tree canopy swaying in the wind.
global uniform vec3 wind; // x,y = direction on the ground (x,z), z = strength 0..1
global uniform float cloud_shadow;
global uniform vec2 cloud_offset;

uniform vec3 color : source_color = vec3(0.06, 0.18, 0.1);

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

varying float shade;

void vertex() {
	float h = clamp((VERTEX.y - 2.0) / 4.0, 0.0, 1.0);
	float sway = sin(TIME * (1.4 + wind.z * 3.0) + VERTEX.x * 0.4 + VERTEX.z * 0.3) * (0.05 + wind.z * 0.35);
	VERTEX.xz += wind.xy * (wind.z * 0.6 + sway) * h;
	shade = 0.8 + 0.4 * hash12(floor(VERTEX.xz * 0.5));
}

void fragment() {
	ALBEDO = color * shade;
	ROUGHNESS = 0.9;
}
