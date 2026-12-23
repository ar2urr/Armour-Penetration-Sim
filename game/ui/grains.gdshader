// the grains themselves
shader_type canvas_item;

#include "res://ui/grains.gdshaderinc"

varying float hotness;
varying float seen;

void vertex() {
	vec4 custom;
	vec4 color;
	float heat;
	float fade;
	read_grain(INSTANCE_ID, VERTEX_ID, custom, color);
	move_grain(VERTEX, color, custom, heat, fade);
	hotness = heat;
	seen = fade;
	COLOR = vec4(color.rgb, 1.0);
}

void fragment() {
	COLOR = vec4(hot_color(COLOR.rgb, hotness), seen);
}
