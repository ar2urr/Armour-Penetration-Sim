# fires at a whole tank and finds out what happens to everything inside
# same as ml/armoursim/damage.py, see there for where the numbers come from
extends RefCounted

const Aftermath = preload("res://solver/aftermath.gd")
const ApLimit = preload("res://solver/ap_limit.gd")
const Heat = preload("res://solver/heat.gd")
const Rays = preload("res://solver/rays.gd")
const Simulator = preload("res://solver/simulator.gd")

# mm of steel a fragment has to get through to break something, how much steel the thing is worth
# when the shell goes through it, and how much of it one fragment breaks
# note: these are guesses
const PART_STRENGTH = {
	"engine": [6, 60, 0.05], "gears": [10, 80, 0.05], "fuel": [2, 15, 0.3], "ammo": [2, 40, 0.1],
	"electronics": [1, 5, 0.4], "gun": [20, 120, 0.1], "drive": [4, 30, 0.25], "track": [12, 25, 0.1],
	"wheel": [15, 25, 0.1], "safety": [2, 5, 0.4],
}
# chance that it starts burning or explodes when the shell itself or one fragment goes through it
const AMMO_CHANCE = {"shell": 0.6, "rod": 0.7, "heat": 0.85, "fragment": 0.04}
const PETROL_CHANCE = {"shell": 0.6, "rod": 0.55, "heat": 0.8, "fragment": 0.05}
const DIESEL_CHANCE = {"shell": 0.2, "rod": 0.2, "heat": 0.35, "fragment": 0.01}
const EXTINGUISHER_CHANCE = 0.7
# slower fragments don't get through skin (m/s)
const SKIN_VELOCITY = 65.0
const MAX_FRAGMENTS = 120

# --- fragments ---

# mm of steel a fragment gets through
static func fragment_depth(mass_kg, velocity):
	return 0.0063 * pow(mass_kg * 1000, 1 / 3.0) * velocity

# how far (mm) it goes in the body until it has lost 63 % of its speed
static func body_range(mass_kg):
	return 160.0 * pow(mass_kg * 1000, 1 / 3.0)

# fragment goes through a person, returns the speed that is left
static func wound(person, hurt, mass_kg, velocity, o, d, start):
	var hits = []
	var shapes = person["shapes"]
	for i in range(shapes.size()):
		var hit = Rays.hit_shape(shapes[i], o, d)
		if hit.y > start:
			hits.append([max(hit.x, start), hit.y, i])
	hits.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[2] < b[2]))
	var slow_length = body_range(mass_kg)
	var inside_until = start
	var last = start
	for hit in hits:
		var shape = shapes[hit[2]]
		# slow down in the part of the body between the last thing and this one
		var path = max(0.0, min(hit[0], inside_until) - last)
		velocity *= exp(-path / slow_length)
		last = max(last, hit[0])
		if velocity < SKIN_VELOCITY:
			return 0.0
		hurt[hit[2]] = true
		if shape["bone"]:
			velocity *= 0.6
		if not shape["organ"]:
			inside_until = max(inside_until, hit[1])
	velocity *= exp(-max(0.0, inside_until - last) / slow_length)
	return velocity if velocity >= SKIN_VELOCITY else 0.0

# --- the shell inside the tank ---

static func plate_layer(plate, d, bhn):
	var layer = Simulator.make_special(plate["ke"], plate["ce"]) if plate["composite"] else Simulator.make_plate(plate["mm"], bhn, plate["cast"])
	layer["angle"] = rad_to_deg(acos(min(1.0, abs(plate["normal"].dot(d)))))
	return layer

# the same plate as layers for simulate(), more than one if we know what it is made of
static func plate_layers(plate, d, bhn):
	var whole = plate_layer(plate, d, bhn)
	if plate["layers"].is_empty():
		return [whole]
	var layers = []
	for row in plate["layers"]:
		var layer = Simulator.make_plate(row[1], bhn) if row[0] == "armour_steel" else Simulator.make_layer(row[0], row[1])
		layer["angle"] = whole["angle"]
		layers.append(layer)
	# from the inside it is the other way around
	if plate["normal"].dot(d) >= 0:
		layers.reverse()
	return layers

static func part_layer(part, path):
	# less if only a corner was hit
	var size = part["size"]
	var steel = PART_STRENGTH[part["kind"]][1] * min(1.0, path / min(size.x, size.y, size.z))
	var layer = Simulator.make_plate(max(1.0, steel))
	layer["angle"] = 0.0
	return layer

static func layer_cos(layer):
	return max(0.09, cos(deg_to_rad(layer["angle"])))

# what is left of the shell after the armour
static func make_carry(ammo, shot, travelled):
	var p = ammo["penetrator"]
	if p["type"] == "rod":
		return {"type": "rod", "penetrator": p, "velocity": shot["residual_velocity"], "length_mm": shot["residual_length_mm"]}
	if p["type"] == "heat":
		# the share of the jet that still works
		var full = Heat.heat_penetration(p["jet"], p["standoff_mm"] + travelled)
		return {"type": "heat", "penetrator": p, "travelled": travelled, "share": min(1.0, shot["residual_depth_mm"] / max(full, 1e-6))}
	if shot["shattered"]:
		return null
	if p["type"] == "APC":
		p = ApLimit.make_shell("AP", p["diameter_mm"], p["mass_kg"])
	return {"type": "shell", "penetrator": p, "velocity": shot["residual_velocity"]}

# send it through one more thing, returns false when it stops there
static func carry_through(carry, layer, distance, rng):
	var p = carry["penetrator"]
	if carry["type"] == "heat":
		# the jet gets weaker on the way, because it breaks up
		var full = Heat.heat_penetration(p["jet"], p["standoff_mm"] + distance)
		var left = carry["share"] * full - layer["ce_mm"] / layer_cos(layer)
		carry["share"] = max(0.0, left / max(full, 1e-6))
		return left > 0
	if carry["type"] == "rod":
		# a piece this short is not a rod any more, it gets through about as much steel as it is long
		if carry["length_mm"] < 5 * p["diameter_mm"]:
			carry["length_mm"] -= layer["thickness_mm"] / layer_cos(layer)
			return carry["length_mm"] > 0
		p = Simulator.make_rod(carry["length_mm"], p["diameter_mm"], p["density"], p["material"], p["bhn"])
	var ammo = Simulator.make_ammo(carry["velocity"], p["diameter_mm"], 1.0, p)
	var shot = Simulator.simulate(ammo, [layer], 0.0, 0.0, 0.0, rng)
	if not shot["perforated"]:
		return false
	carry["velocity"] = shot["residual_velocity"]
	if carry["type"] == "rod":
		carry["length_mm"] = shot["residual_length_mm"]
	return carry["type"] == "rod" or not shot["shattered"]

# --- the whole shot ---

static func filled(size, value):
	var list = []
	for i in range(size):
		list.append(value.duplicate() if value is Dictionary else value)
	return list

static func new_result(tank):
	return {
		"missed": false, "perforated": false, "ricochet": false, "shattered": false, "plate": null, "worth_mm": 0.0,
		"angle": 0.0, "impact_velocity": 0.0, "shot": null,
		"parts": filled(tank["parts"].size(), 0.0),  # how broken every part is, 1 is completely
		"hurt": filled(tank["crew"].size(), {}),     # numbers of the organs that were hit
		"crew": filled(tank["crew"].size(), 0),      # 0 fine, 1 wounded, 2 badly wounded, 3 out of action
		"exploded": false, "ammo_burned": false, "fire": false, "fire_out": false,
		"can_move": true, "can_fire": true, "path": [], "fragments": [], "warnings": [],
	}

# something went through ammo or fuel
static func set_fire(tank, part, source, result, rng):
	if part["kind"] == "ammo":
		if rng.randf() < AMMO_CHANCE[source]:
			if part["separate"]:
				result["ammo_burned"] = true
			else:
				result["exploded"] = true
	elif part["kind"] == "fuel":
		var chances = DIESEL_CHANCE if "Diesel" in part["name"] or tank.get("diesel", false) else PETROL_CHANCE
		# fuel outside of the armour burns too, but not inside
		if rng.randf() < chances[source] and not part["outside"]:
			result["fire"] = true

static func fly_fragment(tank, fragment, o, axis, sideways, up, result, rng):
	var angle = deg_to_rad(fragment["angle_deg"])
	var around = deg_to_rad(fragment["azimuth_deg"])
	var d = axis * cos(angle) + (sideways * cos(around) + up * sin(around)) * sin(angle)
	var mass = fragment["mass_kg"]
	var v = fragment["velocity"]
	var end = 0.0
	for f in Rays.trace(tank, o, d, 2.0):
		var i = f[3]
		end = f[0]
		var depth = fragment_depth(mass, v)
		if f[2] == "plate":
			break
		if f[2] == "person":
			v = wound(tank["crew"][i], result["hurt"][i], mass, v, o, d, 2.0)
			if v <= 0:
				end = (f[0] + f[1]) / 2
				break
		else:
			var part = tank["parts"][i]
			var strength = PART_STRENGTH[part["kind"]]
			if depth < strength[0]:
				break
			result["parts"][i] = min(1.0, result["parts"][i] + strength[2])
			set_fire(tank, part, "fragment", result, rng)
			if depth <= strength[1]:
				break
			v *= sqrt(1 - strength[1] / depth)
	result["fragments"].append([o, o + d * max(end, 60.0)])

# fire at a tank along the line that starts at o and goes in the direction d
static func shoot_tank(ammo, tank, o, d, range_m = 0.0, rng = null):
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	d = d.normalized()
	var result = new_result(tank)
	var p = ammo["penetrator"]
	var radius = 5.0 if p["type"] == "heat" else p["diameter_mm"] / 2
	var found = Rays.trace(tank, o, d, 0.0, radius)
	# everything outside and then the first real plate
	var outside = []
	var main = null
	for f in found:
		# things that stick out of the armour a little are still inside
		if f[2] == "person" or (f[2] == "part" and not tank["parts"][f[3]]["outside"]):
			continue
		outside.append(f)
		if f[2] == "plate" and not tank["plates"][f[3]]["outer"]:
			main = f
			break
	if outside.is_empty():
		result["missed"] = true
		return result
	var bhn = tank.get("bhn", 260.0)
	var layers = []
	var ends = []  # how many layers there are up to every thing outside
	for i in range(outside.size()):
		var f = outside[i]
		var new = plate_layers(tank["plates"][f[3]], d, bhn) if f[2] == "plate" else [part_layer(tank["parts"][f[3]], f[1] - f[0])]
		var layer = new[-1]
		if i + 1 < outside.size():
			layer["gap_behind_mm"] = max(0.0, outside[i + 1][0] - f[1]) * cos(deg_to_rad(layer["angle"]))
		layers += new
		ends.append(layers.size())
		if f[2] == "plate":
			result["worth_mm"] += plate_worth(plate_layer(tank["plates"][f[3]], d, bhn), p["type"])
	var shot = Simulator.simulate(ammo, layers, range_m, 0.0, 0.0, rng)
	result["shot"] = shot
	result["impact_velocity"] = shot["impact_velocity"]
	result["shattered"] = shot["shattered"]
	result["ricochet"] = shot["ricochet"]
	# what was broken on the outside
	var reached = min(ends.filter(func(n): return n <= shot["layers_perforated"]).size(), outside.size() - 1)
	for f in outside.slice(0, reached + 1):
		if f[2] == "part":
			result["parts"][f[3]] = 1.0
			set_fire(tank, tank["parts"][f[3]], "shell", result, rng)
	var before = o + d * (outside[0][0] - 1500)
	if main == null:
		result["missed"] = true
		result["path"] = [[before, o + d * (outside[reached][0] + (3000 if shot["perforated"] else 0))]]
		judge(tank, result, rng)
		return result
	var plate = tank["plates"][main[3]]
	result["plate"] = plate["name"]
	result["angle"] = layers[-1]["angle"]
	result["warnings"] = shot["warnings"]
	result["path"] = [[before, o + d * outside[reached][0]]]
	if not shot["perforated"]:
		judge(tank, result, rng)
		return result
	result["perforated"] = true
	result["path"] = [[before, o + d * main[0]]]
	var carry = make_carry(ammo, shot, main[0] - outside[0][0])
	var fragments = shot["fragments"].duplicate()
	if p["type"] == "heat":
		# note: how many fragments the jet makes is a guess
		var thickness = min(150.0, plate["mm"] / max(0.2, abs(plate["normal"].dot(d))))
		fragments += Aftermath.debris(rng, 30.0, thickness, 1300.0, 200000.0)
	elif carry == null:
		# the broken shell goes in as big pieces
		for i in range(15):
			var velocity = shot["residual_velocity"] * rng.randf_range(0.5, 1.0)
			var angle = min(abs(rng.randfn(0, 12.0)), 60.0)
			fragments.append({"mass_kg": p["mass_kg"] * 0.04, "velocity": velocity, "angle_deg": angle, "azimuth_deg": rng.randf_range(0, 360)})
	# the shell goes on inside
	var end = main[0]
	if carry != null:
		end = main[0] + 6000
		for f in found:
			if f[0] <= main[0] and not (f[2] != "plate" and f[1] > main[0] + 1):
				continue
			var i = f[3]
			var t1 = max(f[0], main[0])
			if f[2] == "person":
				var shapes = tank["crew"][i]["shapes"]
				for number in range(shapes.size()):
					var h = Rays.hit_shape(shapes[number], o, d, radius)
					if h.y > main[0]:
						result["hurt"][i][number] = true
						result["crew"][i] = 3
				continue
			var more
			if f[2] == "part":
				var part = tank["parts"][i]
				result["parts"][i] = 1.0
				set_fire(tank, part, carry["type"], result, rng)
				more = [part_layer(part, f[1] - t1)]
			else:
				more = plate_layers(tank["plates"][i], d, bhn)
			if not more.all(func(layer): return carry_through(carry, layer, t1 - outside[0][0], rng)):
				end = t1
				break
	result["path"].append([o + d * main[0], o + d * end])
	# and the fragments spread out around it
	var sideways = d.cross(Vector3.UP if abs(d.y) < 0.9 else Vector3.RIGHT).normalized()
	var up = sideways.cross(d)
	var start = o + d * main[0]
	# the smallest ones do almost nothing, so only the biggest are followed
	var order = range(fragments.size())
	order.sort_custom(func(a, b):
		var difference = fragments[a]["mass_kg"] - fragments[b]["mass_kg"]
		return difference > 0 or (difference == 0 and a < b))
	for i in order.slice(0, MAX_FRAGMENTS):
		fly_fragment(tank, fragments[i], start, d, sideways, up, result, rng)
	judge(tank, result, rng)
	return result

# mm of steel the shell has to go through, measured along its way
static func plate_worth(layer, kind):
	return (layer["ce_mm"] if kind == "heat" else layer["thickness_mm"]) / layer_cos(layer)

# wounds of one person: 0 fine, 1 wounded, 2 badly wounded, 3 out of action
static func person_state(person, hurt):
	var worst = 0
	var bad = 0
	for i in hurt:
		var danger = int(person["shapes"][i]["danger"])
		worst = max(worst, danger)
		if danger == 2:
			bad += 1
	return 3 if bad >= 4 else worst

# can the tank still move and fire
static func judge(tank, result, rng):
	var crew = tank["crew"]
	var parts = tank["parts"]
	for i in range(crew.size()):
		result["crew"][i] = max(result["crew"][i], person_state(crew[i], result["hurt"][i]))
	if result["fire"]:
		for i in range(parts.size()):
			if parts[i]["kind"] == "safety" and result["parts"][i] < 1 and rng.randf() < EXTINGUISHER_CHANCE:
				result["fire"] = false
				result["fire_out"] = true
	if result["exploded"]:
		result["fire"] = false
		result["crew"].fill(3)
		result["can_move"] = false
		result["can_fire"] = false
		return
	var drivers = false
	var gunners = false
	for i in range(crew.size()):
		# someone who is badly wounded can't do the job either
		if result["crew"][i] < 2:
			var role = crew[i]["role"].to_lower()
			drivers = drivers or "driver" in role
			gunners = gunners or "gunner" in role or "commander" in role
	result["can_move"] = drivers and not result["fire"]
	result["can_fire"] = gunners and not result["fire"] and not result["ammo_burned"]
	for i in range(parts.size()):
		if result["parts"][i] >= 1:
			if parts[i]["kind"] in ["engine", "gears", "track"]:
				result["can_move"] = false
			elif parts[i]["kind"] == "gun":
				result["can_fire"] = false

# one sentence about the shot
static func verdict(tank, result):
	var crew = tank["crew"].size()
	var out = result["crew"].count(3)
	if result["exploded"]:
		return "The ammo exploded, the tank is destroyed"
	if result["missed"]:
		return "Only hit something outside" if not result["path"].is_empty() else "Missed"
	if not result["perforated"]:
		return "Bounced off" if result["ricochet"] else "Stopped by the armour"
	if result["fire"]:
		return "On fire, the crew has to leave"
	if crew > 0 and out == crew:
		return "Nobody inside can fight any more"
	if tank["parts"].is_empty():
		return "Went through the plate"
	if not result["can_move"] and not result["can_fire"]:
		return "Went through, it can't move or fire"
	if not result["can_fire"]:
		return "Went through, it can't fire"
	if not result["can_move"]:
		return "Went through, it can't move"
	if (crew > 0 and result["crew"].max() > 0) or result["parts"].max() > 0:
		return "Went through, but it can still fight"
	return "Went through without hitting anything important"
