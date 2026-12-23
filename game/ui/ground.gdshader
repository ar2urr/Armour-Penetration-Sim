// the floor under the tank, it fades away into the background
shader_type spatial;
// nothing is visible under it
render_mode depth_draw_always;

uniform float burned = 0.0;
varying vec3 place;

float chance(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = smoothstep(0.0, 1.0, fract(p));
	return mix(mix(chance(cell), chance(cell + vec2(1.0, 0.0)), f.x), mix(chance(cell + vec2(0.0, 1.0)), chance(cell + vec2(1.0)), f.x), f.y);
}

void vertex() {
	place = VERTEX;
}

void fragment() {
	float rough = noise(place.xz * 1.3) * 0.5 + noise(place.xz * 5.0) * 0.3 + noise(place.xz * 21.0) * 0.2;
	vec3 color = mix(vec3(0.085, 0.095, 0.105), vec3(0.19, 0.19, 0.185), rough);
	// black where the ammo or fuel burned
	float far = length(place.xz * vec2(0.8, 1.0));
	color *= 1.0 - 0.8 * burned * (1.0 - smoothstep(1.5, 4.5, far + rough * 1.5));
	ALBEDO = color;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	ALPHA = 1.0 - smoothstep(4.0, 11.0, length(place.xz));
}
