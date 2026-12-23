// paint of the tank with a hole where the shell went in, all lengths in metres

uniform vec4 paint : source_color = vec4(0.4, 0.4, 0.4, 1.0);
// every hole: where it is and half of its width, and its direction and depth
const int MOST_HOLES = 32;
uniform int hole_count = 0;
uniform vec4 hole_places[MOST_HOLES];
uniform vec4 hole_ways[MOST_HOLES];
uniform float hole_heats[MOST_HOLES];
// black from a fire
uniform float burned = 0.0;

// 0 no camouflage, 1 spots, 2 sprayed spots, 3 stripes, 4 pixels, 5 straight edges
uniform int camo = 0;
uniform vec4 camo_a : source_color = vec4(0.2, 0.3, 0.2, 1.0);
uniform vec4 camo_b : source_color = vec4(0.2, 0.1, 0.1, 1.0);
uniform float camo_size = 1.0;

varying vec3 place;
// x is the distance to the edge of the plate, y is 0 when there is no plate
varying vec2 edge_of;

float chance(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

float noise(vec3 p) {
	vec3 cell = floor(p);
	vec3 f = smoothstep(0.0, 1.0, fract(p));
	vec4 low = vec4(chance(cell), chance(cell + vec3(1, 0, 0)), chance(cell + vec3(0, 1, 0)), chance(cell + vec3(1, 1, 0)));
	vec4 high = vec4(chance(cell + vec3(0, 0, 1)), chance(cell + vec3(1, 0, 1)), chance(cell + vec3(0, 1, 1)), chance(cell + vec3(1, 1, 1)));
	vec4 row = mix(low, high, f.z);
	return mix(mix(row.x, row.y, f.x), mix(row.z, row.w, f.x), f.y);
}

float spots(vec3 p) {
	return noise(p) * 0.68 + noise(p * 2.1 + 7.3) * 0.32;
}

vec3 camouflage(vec3 color) {
	if (camo == 0) {
		return color;
	}
	vec3 p = place * 1.55 / camo_size + vec3(31.0);
	if (camo == 3) {
		// brush strokes across the tank
		float wave = sin(place.x * 4.2 / camo_size + place.y * 1.9 + 3.2 * noise(place * vec3(0.7, 1.3, 1.1) + 11.0));
		return mix(color, camo_a.rgb, smoothstep(0.32, 0.38, wave));
	}
	if (camo == 5) {
		// big areas with straight edges
		vec3 q = vec3(dot(place, vec3(0.9, 0.55, 0.25)), dot(place, vec3(-0.6, 0.75, 0.45)), 0.0) / camo_size;
		float pick = chance(floor(q * vec3(1.15, 0.8, 1.0)) + 41.0);
		return pick < 0.34 ? camo_a.rgb : (pick < 0.62 ? camo_b.rgb : color);
	}
	float soft = camo == 2 ? 0.07 : 0.012;
	if (camo == 4) {
		p = (floor(place / 0.085) + 0.5) * 0.085 * 1.55 / camo_size + vec3(31.0);
	}
	color = mix(color, camo_a.rgb, smoothstep(0.55 - soft, 0.55 + soft, spots(p)));
	return mix(color, camo_b.rgb, smoothstep(0.6 - soft, 0.6 + soft, spots(p * 1.07 + vec3(17.0, 5.0, 23.0))));
}

// paint that was used for a while: uneven, dusty at the bottom, and scratched along the edges
vec3 used_paint(vec3 color) {
	float big = noise(place * 1.7);
	float small = noise(place * 14.0);
	// old paint is a bit grey
	color = mix(vec3(dot(color, vec3(0.3, 0.59, 0.11))), color, 0.82);
	color *= 0.72 + 0.16 * big + 0.08 * small;
	color = mix(color, vec3(0.27, 0.23, 0.17), (1.0 - smoothstep(0.35, 1.25, place.y + 0.35 * big)) * (0.35 + 0.3 * small));
	if (edge_of.y > 0.5) {
		// never thinner than a pixel, or it flickers
		float pixel = fwidth(edge_of.x);
		float seam = 1.0 - smoothstep(0.004, 0.012 + pixel, edge_of.x);
		float scratched = (1.0 - smoothstep(0.01, 0.05 + pixel, edge_of.x)) * smoothstep(0.45, 0.75, noise(place * 3.5) * 0.6 + small * 0.4);
		color = mix(color, color * 1.35 + 0.03, scratched * 0.5);
		color *= 1.0 - 0.3 * seam;
	}
	return color;
}

vec3 hot_paint(float heat) {
	vec3 c = mix(vec3(0.5, 0.03, 0.0), vec3(1.0, 0.25, 0.03), smoothstep(0.15, 0.5, heat));
	return mix(c, vec3(1.0, 0.85, 0.5), smoothstep(0.5, 0.95, heat)) * smoothstep(0.04, 0.4, heat);
}

// returns how much it glows
vec3 paint_with_hole(vec3 color, out vec3 light) {
	light = vec3(0.0);
	color = used_paint(color);
	color = mix(color, vec3(0.025, 0.022, 0.02), burned * clamp(0.72 + 0.32 * noise(place * 2.6) + 0.12 * noise(place * 11.0), 0.0, 1.0));
	for (int i = 0; i < hole_count; i++) {
		float radius = hole_places[i].w;
		vec3 way = hole_ways[i].xyz;
		vec3 from = place - hole_places[i].xyz;
		float along = dot(from, way);
		vec3 away = from - way * along;
		float far = length(away);
		if (far > radius * 9.0 || along < -0.3 || along > hole_ways[i].w + 0.12) {
			continue;
		}
		// the edge is torn, every hole in another way
		vec3 turn = away / max(far, 0.0001);
		float other = float(i) * 1.7;
		float edge = radius * (1.0 + 0.16 * sin(turn.y * 9.0 + turn.z * 5.0 + other) + 0.1 * sin(turn.x * 13.0 - turn.y * 17.0 + other));
		if (far < edge && along < hole_ways[i].w - 0.002) {
			discard;
		}
		float outside = max(far - edge, 0.0) / radius;
		// bare metal around the hole, then soot
		color = mix(color, vec3(0.3, 0.3, 0.32), exp(-outside * 3.5) * 0.8);
		color = mix(color, vec3(0.02), exp(-pow(outside / 2.6, 2.0)) * (1.0 - exp(-outside * 3.0)) * 0.75);
		light += hot_paint(hole_heats[i] * exp(-outside * 0.75)) * 1.6;
	}
	return color;
}
