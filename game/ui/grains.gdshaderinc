// moves and heats every grain of the cut-open tank, see cut_view.gd
// a grain has custom = (x, y, group * 1024 + kind * 64 + size, luck) in mm, and color.a = more about it, depends on the kind
// color.a of steel is how thick the plate is in mm + how deep the grain is in it, from 0 to 1
// the shot starts to touch the armour at (0, 0) and flies along way

// two pixels for every grain, see grains.gd
uniform sampler2D grain_data : filter_nearest;
uniform float clock;
uniform vec2 way = vec2(1.0, 0.0);
// when the shell touches the armour, is through it, and is at its end
uniform vec3 times = vec3(0.5, 1.3, 1.9);
// how deep the shell gets into the armour, and where it stops inside
uniform float depth = 100.0;
uniform float end = 100.0;
uniform float radius = 20.0;
// 0 is cold, 1 melts everything around the hole
uniform float hot = 1.0;
// how far the front and the back of the plate bend, and how much of the back breaks off
uniform vec3 bend = vec3(10.0, 20.0, 1.0);
uniform bool through = false;
// how long the round tip is, compared to its radius
uniform float tip = 1.4;
uniform float shell_length = 200.0;
// how much of the rod is left at the end
uniform float rod_left = 1.0;
// direction after a bounce, zero is no bounce
uniform vec2 bounce = vec2(0.0);
uniform bool shattered = false;
// when the explosive inside of the shell goes off
uniform float burst_at = 1000.0;
// nothing goes through, but pieces break off the back of the plate
uniform bool spalled = false;
// where the ammo explodes and how strong, zero is no explosion
uniform vec3 blast = vec3(0.0);
// the hull after the explosion: left, right, floor and roof
uniform vec4 hull = vec4(0.0);
// the turret flies away in one piece, see move_turret() in cut_view.gd
uniform vec2 turret_middle = vec2(0.0);
uniform vec2 turret_move = vec2(0.0);
uniform float turret_turn = 0.0;
uniform bool burning = false;
// a fire from an earlier shot burns from the beginning
uniform float burn_start = 1.9;
// height of the ground, nothing falls through it
uniform float ground = -1000.0;
// colours of people: fine, wounded, badly wounded, out of action, and organs that were hit
uniform vec3 people[5];

// drawn armour has several layers, then color.a of steel is the number of the layer + how deep inside of it, see grain_shot.gd
uniform int layer_count = 0;
// how far the front and the back bend, how much of the back comes off, and the space behind it
uniform vec4 layer_looks[16];
// where the layer ends, and how much it glows
uniform vec2 layer_more[16];

const int STEEL = 0;
const int PART = 1;
const int CREW = 2;
const int SHELL = 3;
const int AMMO = 4;
const int FUEL = 5;
const int ROD = 6;
const int JET = 7;
const int BODY = 8;
// the groups, see grains.gd
const int LOOSE = 1;
const int TURRET = 2;

void read_grain(int block, int corner, out vec4 custom, out vec4 color) {
	int at = (block * 256 + corner / 4) * 2;
	custom = texelFetch(grain_data, ivec2(at % 1024, at / 1024), 0);
	color = texelFetch(grain_data, ivec2(at % 1024 + 1, at / 1024), 0);
}

vec2 random2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453) * 2.0 - 1.0;
}

vec2 turned(vec2 p, float angle) {
	return mat2(vec2(cos(angle), sin(angle)), vec2(-sin(angle), cos(angle))) * p;
}

// distance flown when the air slows it down
float flown(float t, float brake) {
	return (1.0 - exp(-brake * max(t, 0.0))) / brake;
}

float nose_now() {
	if (clock < times.x) {
		return mix(-1500.0, 0.0, clock / times.x);
	}
	if (clock < times.y) {
		return depth * (clock - times.x) / (times.y - times.x);
	}
	return mix(depth, end, clamp((clock - times.y) / (times.z - times.y), 0.0, 1.0));
}

// when the tip got to this place
float time_at(float a) {
	if (a < depth) {
		return mix(times.x, times.y, clamp(a / max(depth, 1.0), 0.0, 1.0));
	}
	return mix(times.y, times.z, clamp((a - depth) / max(end - depth, 1.0), 0.0, 1.0));
}

// the pieces that things break into
vec2 piece_of(vec2 p, float size) {
	vec2 wave = vec2(sin(p.y / size * 2.3 + p.x / size), sin(p.x / size * 1.9 - p.y / size)) * 0.35;
	return floor(p / size + wave);
}

// the explosion itself: ammo and fuel fly around, glow and burn up. What happens to the tank is in wreck()
void explode(vec2 home, float luck, inout vec2 p, inout float heat, inout float fade) {
	vec2 from = home - blast.xy;
	float distance_mm = length(from);
	float t = clock - times.z - distance_mm / 14000.0;
	if (blast.z <= 0.0 || t <= 0.0) {
		return;
	}
	vec2 piece = piece_of(home, 40.0);
	vec2 chance = random2(piece);
	float speed = blast.z * 4200.0 * (0.2 + 1.1 * luck) / (1.0 + pow(distance_mm / 1100.0, 1.6));
	vec2 middle = (piece + 0.5) * 40.0;
	vec2 out_way = normalize(middle - blast.xy + chance * 90.0 + vec2(0.0, 60.0));
	out_way = normalize(out_way + random2(home) * 0.7);
	float far = speed * flown(t, 1.5);
	vec2 to = middle + out_way * far - vec2(0.0, 60.0 * t * t * min(1.0, far / 200.0));
	if (middle.y > ground) {
		to.y = max(to.y, ground + 5.0);
	}
	p = to + turned(p - middle, chance.y * far / 900.0);
	heat = max(heat, 1.7 * exp(-distance_mm / 4000.0) * exp(-t * 0.42) * (0.75 + 0.25 * luck));
	// burned up, only some of it stays
	fade = 1.0 - smoothstep(1.2, 4.0, t + luck) * step(luck, 0.85);
}

// welded plates hold together, but thin ones bend outwards
vec2 bulge(vec2 home, float mm, float t) {
	vec2 from = home - blast.xy;
	float distance_mm = length(from);
	return from / max(distance_mm, 1.0) * min(6000.0 / mm, 250.0) * exp(-distance_mm / 1400.0) * (1.0 - exp(-max(t, 0.0) * 6.0));
}

// things lie on the bent floor of the hull (about 20 mm thick) or on the ground
float floor_at(float x, float t) {
	return x > hull.x && x < hull.y ? max(hull.z + bulge(vec2(x, hull.z), 20.0, t).y, ground) : ground;
}

// a piece that is thrown up, turns over and lands in the hull or next to it
void throw_piece(bool roof, vec2 home, float t, inout vec2 p) {
	float size = roof ? 900.0 : 160.0;
	// the roof only breaks from left to right, so it keeps its thickness
	vec2 piece = roof ? vec2(floor(home.x / size), 0.0) : piece_of(home, size);
	vec2 chance = random2(piece + 5.0);
	vec2 middle = (piece + 0.5) * size;
	if (roof) {
		middle.y = hull.w;
	}
	float gravity = 5000.0;
	float up = (roof ? 4500.0 : 1500.0) * (0.75 + 0.25 * chance.y) * blast.z;
	float air_time = 2.0 * up / gravity;
	float land_x = middle.x + ((middle.x - blast.x) * 0.9 + chance.x * 900.0) * air_time;
	if (!roof) {
		// the walls keep small things inside
		land_x = clamp(land_x, hull.x + 250.0, hull.y - 250.0);
	}
	// they also lie on each other
	float rest = floor_at(land_x, 1.0) + 60.0 + 80.0 * abs(chance.y);
	air_time = (up + sqrt(up * up + 2.0 * gravity * max(middle.y - rest, 0.0))) / gravity;
	float now = min(t, air_time);
	vec2 to = vec2(mix(middle.x, land_x, now / air_time), middle.y + up * now - gravity / 2.0 * now * now);
	float turn = roof ? sign(chance.x) * 3.1416 + chance.y * 0.12 : chance.x * 3.0;
	p = to + turned(p - middle, turn * now / air_time);
}

// what is left of the tank after the ammo exploded. Only for looks, all sizes and speeds are guesses
void wreck(int group, int kind, vec2 home, float mm, float luck, inout vec2 p, inout vec3 color, inout float heat) {
	float since = clock - times.z;
	if (blast.z <= 0.0 || since <= 0.0) {
		return;
	}
	float distance_mm = length(home - blast.xy);
	float t = max(since - distance_mm / 14000.0, 0.0);
	if (group == TURRET) {
		p = turret_middle + turret_move + turned(p - turret_middle, turret_turn);
	} else if (group == LOOSE) {
		throw_piece(kind == STEEL, home, t, p);
	} else if (mm > 0.0) {
		p += bulge(home, mm, t);
	}
	// soot, with some rust where the paint burned off
	vec2 spot = random2(piece_of(home, 120.0));
	vec3 burned = mix(vec3(0.22, 0.2, 0.19), vec3(0.36, 0.25, 0.19), 0.5 + 0.5 * spot.x) * (0.85 + 0.3 * luck);
	color = mix(color, burned, (0.6 + 0.35 * exp(-distance_mm / 2000.0)) * smoothstep(0.0, 1.2, t));
	heat = max(heat, 1.1 * exp(-distance_mm / 900.0) * exp(-t * 0.55) * smoothstep(0.0, 0.1, t) * (0.7 + 0.3 * luck));
}

void move_grain(inout vec2 vertex, inout vec4 color, vec4 custom, out float heat, out float fade) {
	int group = int(floor(custom.z / 1024.0));
	float number_z = custom.z - float(group) * 1024.0;
	int kind = int(floor(number_z / 64.0));
	float size = number_z - float(kind) * 64.0;
	float luck = custom.w;
	vec2 p = custom.xy;
	vec2 home = p;
	vec2 side = vec2(-way.y, way.x);
	float nose = nose_now();
	heat = 0.0;
	fade = 1.0;

	float after = clock - times.z;
	if (kind == SHELL || kind == ROD || kind == BODY) {
		// x is the distance behind the tip
		float a = nose - p.x;
		float b = p.y;
		float since = clock - times.x;
		p = way * a + side * b;
		if (kind == ROD) {
			// the tip is used up on the way
			float used = shell_length * (1.0 - rod_left) * clamp(nose / max(depth, 1.0), 0.0, 1.0);
			a += used;
			p = way * a + side * b;
			if (home.x < used) {
				fade = 0.0;
			}
			heat = 0.9 * hot * smoothstep(-0.1, 0.4, since) * exp(-max(home.x - used, 0.0) / (radius * 3.0));
		} else if (kind == BODY) {
			// can't go in: the case of a HEAT shell blows up, a soft body gets crushed
			// what is in front of the core gets there first
			float t = clock - times.x * (1.0 + min(home.x, 0.0) / 1500.0);
			if (t > 0.0) {
				vec2 chance = random2(piece_of(home, radius * 1.2) + 7.0);
				vec2 start = way * (-max(home.x, 0.0)) + side * b;
				p = start + (-way * (0.5 + chance.x * 0.4) + side * (sign(b) * 0.7 + chance.y * 0.6)) * (1400.0 * hot + 200.0) * flown(t, 2.2);
				heat = 1.2 * hot * exp(-t * 1.6);
				fade = 1.0 - smoothstep(1.0, 2.4, t);
			}
		} else if (nose > 0.0) {
			heat = 0.85 * hot * exp(-home.x / (radius * 2.2)) * smoothstep(0.0, radius * 2.0, nose) * exp(-max(clock - times.y, 0.0) * 0.6);
			if (shattered) {
				vec2 piece = piece_of(home, radius * 0.6);
				vec2 chance = random2(piece + 3.0);
				float t = max(clock - time_at(depth * 0.6), 0.0);
				float far = flown(t, 2.0);
				if (through) {
					// nothing stops the pieces inside
					float extra = 1100.0 * (0.7 + 0.3 * chance.y) * flown(clock - times.y, 1.3);
					a += extra;
					p += way * extra;
				}
				// a broken shell stays in the hole until it is through
				float free = through ? smoothstep(depth, depth + radius * 3.0, a) : 0.0;
				p += side * chance.x * mix(radius * 0.35, 700.0, free) * far;
				p += way * chance.y * (through ? 420.0 * free : radius * 0.8) * far;
				heat = max(heat, 0.7 * hot * smoothstep(0.0, 0.25, t) * exp(-t * 0.8) * (0.6 + 0.4 * luck));
			}
		}
		if (kind == SHELL && clock > burst_at) {
			// it flies apart in all directions
			vec2 chance = random2(piece_of(home, radius * 0.55) + 11.0);
			float t = clock - burst_at;
			p += (side * chance.x + way * (chance.y + 0.25)) * 1500.0 * flown(t, 2.4);
			heat = max(heat, exp(-t * 1.1) * (0.7 + 0.3 * luck));
			fade = 1.0 - smoothstep(1.2, 2.6, t);
		}
		if (dot(bounce, bounce) > 0.0 && since > 0.0) {
			// the back swings around and it flies away
			float turn = atan(way.x * bounce.y - way.y * bounce.x, dot(way, bounce));
			vec2 middle = vec2(-shell_length * 0.5, 0.0);
			vec2 local = turned(way * (middle.x - (home.x + middle.x)) + side * b, turn * min(since * 3.0, 1.0) + since * 1.5);
			p = way * (-shell_length * 0.5) * (1.0 - min(since * 3.0, 1.0)) + bounce * (2600.0 * flown(since, 0.4) + shell_length * 0.5 * min(since * 3.0, 1.0)) + local;
		}
		if (blast.z > 0.0 && after > 0.0) {
			// what is left of the shell falls down
			p.y = max(floor_at(p.x, after) + 20.0 + 60.0 * luck * luck, p.y - 2500.0 * after * after);
		}
		vertex = vertex * size + p;
		return;
	}
	if (kind == JET) {
		float a = mix(-300.0, nose, p.x);
		// it wobbles and breaks up at the end
		p = way * a + side * p.y * (0.7 + 0.5 * sin(a / 37.0));
		heat = 1.3;
		fade = step(times.x, clock) * (1.0 - smoothstep(times.z - 0.1, times.z + 0.35, clock)) * step(fract(luck * 7.0), 1.35 - smoothstep(times.y, times.z, clock) * 0.6);
		vertex = vertex * size + p;
		return;
	}

	float a = dot(p, way);
	float b = dot(p, side);
	float s = abs(b);
	float where = b < 0.0 ? -1.0 : 1.0;
	float wide = radius;
	// dust and pieces that the shell made, they are not part of the tank any more
	bool free = false;
	if (kind != STEEL) {
		wide *= kind == CREW ? 0.6 : 0.9;
	}
	if (a > -radius * 6.0 && (spalled || a < end + radius * 4.0) && nose > -radius && !(dot(bounce, bounce) > 0.0 && kind != STEEL)) {
		// the hole gets as wide as the tip of the shell at this place
		float behind = clamp((nose - a + 0.1 * radius) / (tip * radius), 0.0, 1.0);
		float open = behind * (2.0 - behind);
		float since = max(clock - time_at(a), 0.0);
		float q = color.a;
		vec4 look = vec4(bend, 1e6);
		float exit_at = depth;
		float glow = 1.0;
		bool open_back = through;
		int number = 0;
		if (layer_count > 0 && kind == STEEL) {
			number = int(q);
			look = layer_looks[number];
			exit_at = layer_more[number].x;
			glow = layer_more[number].y;
			open_back = look.z > 0.0;
		}
		if (kind == STEEL) {
			q = fract(q);
		}
		float share = kind == STEEL ? smoothstep(0.45, 1.0, q) : 0.0;
		vec2 piece = piece_of(p, radius * 0.75);
		vec2 chance = random2(piece);
		float gone = clock - time_at(exit_at);
		float cool = exp(-since * 0.55);
		bool plate = kind == STEEL;
		// the back of the plate breaks off in a cone
		bool chip = plate && open_back && look.z > 0.0 && share > 0.0 && (spalled || a < exit_at + radius) && s < wide * (0.9 + 1.5 * share * look.z * (0.7 + 0.5 * chance.x));
		bool core = s < wide * (0.62 + 0.25 * luck) && kind != CREW;
		free = (chip && gone > 0.0) || (core && open > 0.0);
		if (chip && gone > 0.0) {
			vec2 middle = (piece + 0.5) * radius * 0.75;
			float speed = (900.0 + 1500.0 * hot) * (0.55 + 0.45 * chance.y) * (1.0 - 0.45 * s / (wide * 2.5));
			vec2 fly = normalize(way + side * (dot(middle, side) / wide * 0.5 + chance.x * 0.35));
			// the next layer stops it
			float far = min(speed * flown(gone, 1.1), look.w * (0.4 + 0.6 * luck));
			p = middle + turned(p - middle, chance.x * far / 160.0) + fly * far - vec2(0.0, 220.0 * gone * gone);
			heat = hot * (0.95 - 0.35 * s / wide + 0.2 * luck) * exp(-gone * 0.45);
		} else if (core && open > 0.0) {
			if (plate && !chip && number > 0 && (q < 0.35 || !open_back)) {
				// there is no way out, so it turns to dust
				fade = 1.0 - smoothstep(0.0, 0.4, since);
			} else if (plate && !chip && (q < 0.35 || !open_back)) {
				// thrown out at the front
				vec2 fly = normalize(-way + side * (b / wide * 1.3 + (luck - 0.5) * 1.6));
				p += fly * (700.0 + 1300.0 * hot) * (0.3 + luck) * flown(since, 1.8) - vec2(0.0, 200.0 * since * since);
				fade = 1.0 - smoothstep(1.2, 2.6, since + luck * 0.6);
			} else {
				// pushed in front of the shell, then it flies on inside
				float push = min(nose, a + radius * 2.0) - a;
				float out_since = max(clock - max(time_at(exit_at), time_at(a)), 0.0);
				vec2 fly = normalize(way + side * (b / wide * 0.45 + (luck - 0.5) * 0.9));
				p += way * push * 0.6 * (1.0 - luck) + side * where * wide * 0.5 * open;
				p += (plate ? 1.0 : 0.35) * fly * min((1200.0 + 1200.0 * hot) * (0.25 + luck) * flown(out_since, 1.6), look.w * (0.4 + 0.6 * luck)) - vec2(0.0, 200.0 * out_since * out_since);
				if (!plate) {
					fade = 1.0 - smoothstep(0.8, 2.4, out_since + luck);
				}
			}
			heat = (plate ? 1.25 : 0.7) * hot * exp(-since * 0.5) * (0.7 + 0.3 * luck) * open;
		} else {
			// everything else is squeezed to the side and bends
			float to = pow(pow(s, 1.9) + pow(wide * (0.93 + 0.14 * chance.x), 1.9) * open, 1.0 / 1.9);
			float from_wall = max(to - wide, 0.0);
			float pull = exp(-from_wall / (wide * 1.25));
			p += side * where * (to - s);
			if (plate) {
				float rough = 0.75 + 0.4 * chance.y;
				p += way * open * pull * rough * (smoothstep(0.35, 1.0, q) * look.y - (1.0 - smoothstep(0.0, 0.45, q)) * look.x);
			}
			heat = (plate ? 1.35 : 0.65) * hot * open * exp(-from_wall / (wide * (0.55 + 0.35 * hot))) * cool * (0.85 + 0.25 * luck);
			if (kind == CREW) {
				heat = 0.0;
			}
		}
		heat *= glow;
	}
	if (kind == PART || kind == AMMO || kind == FUEL) {
		// it was hit: scorched and still warm
		float done = smoothstep(times.y, times.z, clock) * color.a;
		color.rgb = mix(color.rgb, vec3(0.13, 0.11, 0.1), 0.6 * done * step(luck, 0.75));
		heat = max(heat, 0.42 * done * step(0.6, luck) * exp(-max(clock - times.z, 0.0) * 0.35));
	}
	if (kind == CREW) {
		// everyone looks fine until the fragments arrive
		int state = int(color.a + 0.5);
		float arrived = smoothstep(times.y + 0.1, times.z, clock);
		if (state > 0) {
			color.rgb = mix(color.rgb, people[min(state, 4)] * (0.92 + 0.12 * luck), arrived);
		}
		if (blast.z > 0.0) {
			fade = 1.0 - smoothstep(times.z, times.z + 0.35, clock);
		}
	}
	if (kind == AMMO || kind == FUEL) {
		explode(home, luck, p, heat, fade);
	} else if (kind != CREW && !free) {
		wreck(group, kind, home, kind == STEEL ? floor(color.a) : 0.0, luck, p, color.rgb, heat);
	}
	if (p.y < ground && home.y > ground) {
		// a small heap
		p.y = ground + luck * luck * 70.0;
	}
	if (burning && kind == FUEL && clock > burn_start) {
		// every third grain is a flame that goes up again and again
		float t = clock - burn_start;
		if (luck < 0.4) {
			float up = fract(luck * 37.0 + t * (0.6 + luck));
			float big = smoothstep(0.0, 0.8, t);
			p += vec2(sin(luck * 90.0 + t * 5.0) * 90.0 * up, up * (900.0 + 1500.0 * luck) * big);
			heat = (1.15 - up) * big;
			fade = 1.0 - smoothstep(0.6, 1.0, up);
			size *= 1.0 + 1.6 * (1.0 - up);
		} else {
			heat = max(heat, 0.4 + 0.2 * sin(t * 6.0 + luck * 40.0));
		}
	}
	vertex = vertex * size + p;
}

// colour of hot metal, from grey to dark red, orange, yellow and white
vec3 hot_color(vec3 cold, float h) {
	vec3 c = mix(vec3(0.42, 0.06, 0.03), vec3(0.93, 0.33, 0.1), smoothstep(0.2, 0.45, h));
	c = mix(c, vec3(1.0, 0.68, 0.22), smoothstep(0.42, 0.65, h));
	c = mix(c, vec3(1.0, 0.97, 0.86), smoothstep(0.62, 0.9, h));
	return mix(cold, c, smoothstep(0.05, 0.3, h));
}
