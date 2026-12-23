// the same grains again, but only the light around the hot ones
shader_type canvas_item;
render_mode blend_add;

#include "res://ui/grains.gdshaderinc"

varying float hotness;
varying float seen;
varying vec2 spot;

void vertex() {
	vec2 corner = VERTEX;
	vec4 custom;
	vec4 color;
	float heat;
	float fade;
	read_grain(INSTANCE_ID, VERTEX_ID, custom, color);
	move_grain(VERTEX, color, custom, heat, fade);
	hotness = heat;
	seen = fade;
	spot = corner * 2.0;
	float size = mod(custom.z, 64.0);
	// cold grains get no size at all, so they cost nothing
	float strong = smoothstep(0.35, 1.0, heat);
	VERTEX += corner * strong * (size * 4.0 + radius * 0.5);
	if (strong <= 0.0) {
		VERTEX = vec2(0.0);
	}
}

void fragment() {
	float light = max(0.0, 1.0 - length(spot));
	COLOR = vec4(hot_color(vec3(0.0), hotness * 0.8) * light * light * 0.09 * seen, 1.0);
}
