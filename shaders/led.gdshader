shader_type spatial;
render_mode unshaded, cull_disabled;

// Animated LED screens and chase-light strips. Per instance: COLOR = main colour,
// INSTANCE_CUSTOM = (seed, second colour r, g, b).
#include "res://shaders/common.gdshaderinc"

global uniform float daylight;

uniform int mode = 0; // 0 = video screen, 1 = chase lights, 2 = scrolling text board
uniform float energy = 3.0;
uniform vec2 res = vec2(48.0, 27.0);

varying vec4 tint;
varying vec4 custom;

void vertex() {
	tint = COLOR;
	custom = INSTANCE_CUSTOM;
}

void fragment() {
	float seed = custom.x * 97.0;
	vec3 ca = tint.rgb;
	vec3 cb = custom.yzw;
	vec2 uv = UV;
	vec3 col = vec3(0.0);
	float mask = 1.0;
	if (mode == 1) {
		float cnt = res.x;
		float u = uv.x * cnt;
		float dot_on = step(fract(u - TIME * 6.0 + seed), 0.5);
		vec2 f = fract(vec2(u, uv.y * 2.0)) - 0.5;
		mask = smoothstep(0.5, 0.25, length(f));
		col = mix(cb, ca, dot_on) * (0.3 + 0.7 * dot_on);
	} else {
		vec2 cell = floor(uv * res);
		vec2 f = fract(uv * res) - 0.5;
		mask = smoothstep(0.55, 0.3, length(f));
		float pattern = floor(mod(seed + floor(TIME / 6.0), 4.0));
		vec2 q = cell / res;
		if (mode == 2) {
			pattern = 3.0;
		}
		if (pattern < 0.5) {
			float w = sin((q.x * 6.0 + q.y * 3.0) - TIME * 2.0 + seed);
			col = mix(ca, cb, w * 0.5 + 0.5);
		} else if (pattern < 1.5) {
			float r = length(q - 0.5 + 0.15 * vec2(sin(TIME + seed), cos(TIME * 0.7)));
			col = mix(ca, cb, step(0.5, fract(r * 6.0 - TIME * 0.8)));
		} else if (pattern < 2.5) {
			float b = hash12(floor(q * vec2(6.0, 4.0)) + floor(TIME * 2.0) + seed);
			col = mix(ca * 0.3, cb, step(0.55, b));
		} else {
			// Scrolling "text": blocky glyphs moving left
			float sx = cell.x + floor(TIME * 10.0 + seed * 10.0);
			vec2 glyph = vec2(floor(sx / 6.0), floor(cell.y / 7.0));
			vec2 gp = vec2(mod(sx, 6.0), mod(cell.y, 7.0));
			float on = step(0.45, hash12(glyph * 13.1 + gp * 1.7 + seed));
			on *= step(gp.x, 4.5) * step(gp.y, 5.5);
			col = mix(cb * 0.08, ca, on);
		}
	}
	float k = energy * mix(1.0, 0.45, daylight);
	ALBEDO = col * mask * 0.15;
	EMISSION = col * mask * k;
}
