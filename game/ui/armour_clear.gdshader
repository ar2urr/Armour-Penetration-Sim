// see-through armour for the X-ray mode
shader_type spatial;
render_mode cull_disabled;

#include "res://ui/armour.gdshaderinc"

void vertex() {
	place = VERTEX;
	edge_of = UV2;
}

void fragment() {
	vec3 light;
	ALBEDO = paint_with_hole(paint.rgb * COLOR.rgb, light);
	EMISSION = light;
	ROUGHNESS = 0.85;
	SPECULAR = 0.2;
	ALPHA = paint.a;
}
