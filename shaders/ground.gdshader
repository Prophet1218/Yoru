shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Island terrain: paved city ground, grass/soil around the city, beaches,
// rice paddies in the lowlands, forest floor, rock on steep slopes and snow
// on the volcano. Wet look, puddles and cloud shadows.
#include "res://shaders/common.gdshaderinc"

global uniform float wetness;
global uniform float cloud_shadow;
global uniform vec2 cloud_offset;
global uniform vec3 car_pos;

uniform float extent = 360.0;
uniform vec4 zone = vec4(-300.0, -170.0, 820.0, 470.0); // flat city/loop area

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 p = wpos.xz;
	float y = wpos.y;
	// Hillsides between the camera and the car get a dithered see-through hole
	if (y > car_pos.y + 2.5) {
		vec3 to_cam = normalize(CAMERA_POSITION_WORLD - car_pos);
		vec3 v = wpos - car_pos;
		float t = dot(v, to_cam);
		if (t > 3.0) {
			float d = length(v - to_cam * t);
			if (bayer4(FRAGCOORD.xy) < (1.0 - smoothstep(6.0, 11.0, d)) * 0.85) {
				discard;
			}
		}
	}
	bool city = p.x > -24.0 && p.y > -24.0 && p.x < extent + 24.0 && p.y < extent + 24.0;
	bool in_zone = p.x > zone.x && p.y > zone.y && p.x < zone.z && p.y < zone.w;
	float n = fbm(p * 0.35);
	float n2 = vnoise(p * 3.0);
	float wet = clamp(wetness, 0.0, 1.0);
	float slope = 1.0 - clamp(wnrm.y, 0.0, 1.0);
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
		rough = 0.95;
		if (!in_zone) {
			float big = fbm(p * 0.004 + 3.0);
			// Rice paddies on flat lowland
			float paddy = smoothstep(0.52, 0.58, big) * (1.0 - smoothstep(18.0, 30.0, y)) * (1.0 - smoothstep(0.04, 0.09, slope)) * step(2.6, y);
			if (paddy > 0.0) {
				vec2 cell = p / vec2(22.0, 14.0);
				vec2 f = fract(cell);
				float levee = max(step(f.x, 0.06), step(f.y, 0.08));
				float h = hash12(floor(cell));
				vec3 rice = mix(vec3(0.07, 0.13, 0.04), vec3(0.11, 0.15, 0.05), h);
				vec3 water = vec3(0.035, 0.05, 0.06);
				vec3 field = mix(rice, water, step(0.72, h));
				field = mix(field, vec3(0.08, 0.07, 0.05), levee);
				col = mix(col, field, paddy);
			}
			// Forest floor on the hills
			col = mix(col, vec3(0.03, 0.05, 0.025) * (0.8 + 0.4 * n2), smoothstep(20.0, 45.0, y) * 0.8);
			// Beaches
			float sand = smoothstep(0.25, 0.6, COLOR.r + (n - 0.5) * 0.3);
			col = mix(col, vec3(0.42, 0.37, 0.27) * (0.85 + 0.25 * n2), sand);
			// Rock on steep slopes and high up
			float rock = smoothstep(0.32, 0.5, slope + (n - 0.5) * 0.15) + smoothstep(150.0, 185.0, y + n * 25.0);
			vec3 stone = mix(vec3(0.11, 0.1, 0.09), vec3(0.17, 0.15, 0.13), fbm(p * 0.08)) * (0.8 + 0.4 * n2);
			col = mix(col, stone, clamp(rock, 0.0, 1.0));
			// Snow cap on the volcano
			float snow = smoothstep(222.0, 236.0, y + (n - 0.5) * 30.0) * (1.0 - smoothstep(0.45, 0.65, slope));
			col = mix(col, vec3(0.78, 0.8, 0.85), snow);
			rough = mix(0.95, 0.6, snow);
		}
		col *= mix(1.0, 0.7, wet);
		rough = mix(rough, 0.55, wet);
	}
	float cs = smoothstep(0.45, 0.72, fbm((p + cloud_offset) * 0.012));
	col *= 1.0 - cloud_shadow * cs;
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = spec;
}
