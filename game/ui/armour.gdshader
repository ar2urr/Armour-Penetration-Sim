// solid armour
shader_type spatial;
render_mode cull_disabled;

#include "res://ui/armour.gdshaderinc"

// the armour between the camera and the shot is open: half of the width in metres, and both ends of the shot
uniform float window = 0.0;
uniform vec3 window_from;
uniform vec3 window_to;
uniform vec3 eye;

// how far this place is from the edge of the opening, below 0 is inside. Far behind the shot it is always closed
float window_edge(vec3 p) {
	vec3 look = p - eye;
	float far = length(look);
	look /= far;
	vec3 shot = window_to - window_from;
	vec3 from = eye - window_from;
	float turned = dot(look, shot);
	float room = dot(shot, shot) - turned * turned;
	// the place on the shot that is closest to where we look
	float share = room < 0.0001 ? 0.5 : clamp((dot(shot, from) - turned * dot(look, from)) / room, 0.0, 1.0);
	vec3 way = window_from + shot * share - eye;
	float depth = dot(way, look);
	if (far > depth + 0.05) {
		return 10.0;
	}
	// a piece with the hole in it stays
	return max(length(way - look * depth) - window, 0.21 - distance(p, window_from));
}

void vertex() {
	place = VERTEX;
	edge_of = UV2;
}

void fragment() {
	vec3 light;
	float edge = window > 0.0 ? window_edge(place) : 10.0;
	if (edge < 0.0) {
		discard;
	}
	ALBEDO = paint_with_hole(mix(COLOR.rgb, camouflage(paint.rgb) * COLOR.rgb, COLOR.a), light);
	if (edge < 0.022) {
		// bare metal where it is cut
		ALBEDO = vec3(0.55, 0.52, 0.48);
	}
	EMISSION = light;
	ROUGHNESS = 0.85;
	SPECULAR = 0.2;
}
