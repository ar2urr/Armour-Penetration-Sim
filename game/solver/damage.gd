# fires at a whole tank and finds out what happens to everything inside
# same as ml/armoursim/damage.py, see there for where the numbers come from
extends RefCounted

const Aftermath = preload("res://solver/aftermath.gd")
const ApLimit = preload("res://solver/ap_limit.gd")
const Blast = preload("res://solver/blast.gd")
const Fillers = preload("res://solver/fillers.gd")
const Flight = preload("res://solver/flight.gd")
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
# a base fuse makes the shell explode this long (s) after the armour, between these distances (mm)
const FUSE_TIME = 0.003
const FUSE_NEAREST = 300.0
const FUSE_FURTHEST = 1500.0
# armour has to be this thick (in calibres) to start the fuse
const FUSE_NEEDS = 0.2
# share of an explosion on the outside that gets in through the hole
const BLAST_INSIDE = 0.3
# a used block of reactive armour leaves the armour bare this far (mm) around the hit
const BLOCK_REACH = 200.0
# bullets and shells up to this calibre (mm) don't set reactive armour off
const SMALL_SHELL = 30.0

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

# --- reactive armour ---

# a plate with reactive armour has "era": {"ke", "ce"}, what it is worth when the block is gone
static func bare_plate(plate):
	return plate.merged(plate["era"], true) if plate.has("era") else plate

# was the block at this place used by an older shot
static func is_block_used(blocks, number, place):
	return blocks.any(func(block): return block["plate"] == number and place.distance_to(block["place"]) < BLOCK_REACH)

# the plate like this shell meets it, and what the reactive armour did:
# "worked", "blown" (by HE), "tandem", "used" (by an older shot), "small" (shell too small) or null if there isn't any
static func facing_plate(ammo, plate, number, place, d, blocks, first_charge = true):
	# the blocks are only on the outside
	if not plate.has("era") or plate["normal"].dot(d) >= 0:
		return [bare_plate(plate), null]
	if is_block_used(blocks, number, place):
		return [bare_plate(plate), "used"]
	var kind = ammo["penetrator"]["type"]
	if kind in ["HE", "HESH"]:
		return [bare_plate(plate), "blown"]
	if kind != "heat" and ammo.get("gun_mm", ammo["calibre_mm"]) <= SMALL_SHELL:
		return [bare_plate(plate), "small"]
	# the small charge of a tandem shell sets the block off, then the big one meets the bare armour
	if ammo.get("tandem", false) and first_charge:
		return [bare_plate(plate), "tandem"]
	return [plate, "worked"]

# all plates on the way like the shell meets them, also worn by older shots. Parts are null
static func meet_plates(ammo, tank, outside, lefts, o, d, blocks):
	var faces = []
	var states = []
	for i in range(outside.size()):
		var f = outside[i]
		if f[2] != "plate":
			faces.append(null)
			states.append(null)
			continue
		var met = facing_plate(ammo, tank["plates"][f[3]], f[3], o + d * f[0], d, blocks, not "tandem" in states)
		faces.append(worn_plate(met[0], lefts[i]))
		states.append(met[1])
	return [faces, states]

# the shell got to this plate, so its block is gone now
static func use_block(result, f, state, o, d):
	if state != null:
		result["block"] = state
	if state in ["worked", "blown", "tandem"]:
		result["blocks"].append({"plate": f[3], "place": o + d * f[0]})

# the same plate as layers for simulate(), more than one if we know what it is made of
static func plate_layers(plate, d, bhn):
	var whole = plate_layer(plate, d, bhn)
	if plate["layers"].is_empty():
		return [whole]
	var layers = []
	for row in plate["layers"]:
		# the steel in there can be harder than the rest of the tank: [material, mm, bhn]
		var layer = Simulator.make_plate(row[1], row[2] if row.size() > 2 else bhn) if row[0] == "armour_steel" else Simulator.make_layer(row[0], row[1])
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

# what stays broken after a shot. Give it to the next shoot_tank() to fire at the same tank again
static func tank_state(result):
	var state = {}
	for key in ["parts", "hurt", "crew", "exploded", "ammo_burned", "fire", "can_move", "can_fire", "holes", "used", "blocks", "breaks", "ammo_c"]:
		state[key] = result[key].duplicate(true) if result[key] is Array else result[key]
	return state

static func new_result(tank, before = null):
	var result = {
		"missed": false, "perforated": false, "ricochet": false, "shattered": false, "plate": null, "worth_mm": 0.0,
		"angle": 0.0, "impact_velocity": 0.0, "shot": null,
		"parts": filled(tank["parts"].size(), 0.0),  # how broken every part is, 1 is completely
		"hurt": filled(tank["crew"].size(), {}),     # numbers of the organs that were hit
		"crew": filled(tank["crew"].size(), 0),      # 0 fine, 1 wounded, 2 badly wounded, 3 out of action
		"exploded": false, "ammo_burned": false, "fire": false, "fire_out": false,
		"can_move": true, "can_fire": true, "path": [], "fragments": [], "warnings": [],
		# only for the picture: thickness of everything outside along the shot, and how deep the shell got into it,
		# and half of the width of the hole
		"armour_mm": 0.0, "depth_mm": 0.0, "hole_mm": 0.0,
		"holes": [],          # {"plate": number, "place", "way", "radius", "share": how deep, 1 is all the way}
		"used": [],           # fire extinguishers that are empty
		"blocks": [],         # reactive armour that is gone: {"plate": number, "place"}
		"block": null,        # what the reactive armour did in this shot, see facing_plate()
		"old_hole": false,    # went in where the armour was already open
		"first_piece": 1000000,  # only for the picture: fragments from this number on are pieces of the exploding shell
		"burst": null,        # where the explosive went off: {"place", "tnt_kg", "inside", "why"}
		"spalled": false,     # nothing went through, but pieces broke off the back
		"pressed": filled(tank["crew"].size(), 0),  # wounds from the pressure alone, same numbers as crew
		"ammo_c": 20.0,       # temperature of the stored ammo, C
		"breaks": [],         # only for the picture: where the tracks were hit, {"part": number, "place"}
		"before": before,     # so the picture can show the old damage first
	}
	if before != null:
		result.merge(tank_state(before), true)
	return result

# how much of the shell is over an old hole, 0 to 1
static func covered(distance, shell, hole):
	if distance >= shell + hole:
		return 0.0
	if distance <= abs(shell - hole):
		return min(1.0, pow(hole / shell, 2))
	var a = acos((distance * distance + shell * shell - hole * hole) / (2 * distance * shell))
	var b = acos((distance * distance + hole * hole - shell * shell) / (2 * distance * hole))
	return (shell * shell * (a - sin(2 * a) / 2) + hole * hole * (b - sin(2 * b) / 2)) / (PI * shell * shell)

# how much of the armour is left where the shell hits, 1 is all of it
# note: only the metal that is gone counts, cracks and softer steel around a hole are not included
static func armour_left(holes, number, place, d, radius):
	var left = 1.0
	for hole in holes:
		if hole["plate"] == number:
			var away = place - hole["place"]
			var distance = (away - d * away.dot(d)).length()
			left = min(left, 1 - covered(distance, radius, hole["radius"]) * hole["share"])
	return left

# the same plate, but thinner
static func worn_plate(plate, left):
	if left > 0.999:
		return plate
	var worn = plate.duplicate()
	worn["mm"] = max(1.0, plate["mm"] * left)
	worn["layers"] = plate["layers"].map(func(row): return [row[0], max(0.5, row[1] * left)] + row.slice(2))
	if plate["composite"]:
		worn["ke"] = max(1.0, plate["ke"] * left)
		worn["ce"] = max(1.0, plate["ce"] * left)
	return worn

# half of the width of the thing that goes through the armour
static func shell_radius(ammo):
	var p = ammo["penetrator"]
	return 5.0 if p["type"] == "heat" else p["diameter_mm"] / 2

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

# an explosion hurts everyone inside, walls between them are ignored
static func press_crew(tank, place, tnt_kg, result):
	for i in range(tank["crew"].size()):
		result["pressed"][i] = Blast.blast_wound(tnt_kg, place.distance_to(tank["crew"][i]["center"]), tank.get("volume_m3", Blast.ROOM_VOLUME))
		result["crew"][i] = max(result["crew"][i], result["pressed"][i])

# an explosion on the outside breaks tracks, wheels and everything else that is close
static func blast_outside(tank, place, tnt_kg, result, why = "fuze"):
	result["burst"] = {"place": place, "tnt_kg": tnt_kg, "inside": false, "why": why}
	for i in range(tank["parts"].size()):
		var part = tank["parts"][i]
		if not part["outside"] or not Blast.BREAK_REACH.has(part["kind"]):
			continue
		# closest place of the box around it
		var near = place.clamp(part["center"] - part["size"] / 2, part["center"] + part["size"] / 2)
		var far = place.distance_to(near) / (Blast.BREAK_REACH[part["kind"]] * pow(tnt_kg, 1 / 3.0))
		if far < 1:
			if part["kind"] == "track" and result["parts"][i] < 1:
				result["breaks"].append({"part": i, "place": near})
			result["parts"][i] = 1.0
		elif far < 2:
			result["parts"][i] = min(1.0, result["parts"][i] + 0.4)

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

static func set_depth(tank, outside, reached, layers, ends, shot, d, result):
	var f = outside[reached]
	var before = f[0] - outside[0][0]
	var thickness = f[1] - f[0]
	if f[2] == "plate":
		var plate = tank["plates"][f[3]]
		thickness = plate["mm"] / max(0.09, abs(plate["normal"].dot(d)))
	result["armour_mm"] = before + thickness
	result["depth_mm"] = before + thickness
	if shot["perforated"]:
		return
	# this one can be made of more layers
	var whole = 0.0
	var done = 0.0
	for i in range(ends[reached - 1] if reached > 0 else 0, ends[reached]):
		var mm = layers[i]["thickness_mm"]
		whole += mm
		if i < shot["layers_perforated"]:
			done += mm
		elif i == shot["layers_perforated"] and shot["stopped_share"] != null:
			done += mm * shot["stopped_share"]
	result["depth_mm"] = before + thickness * done / max(whole, 0.001)

# holes and dents in everything outside that the shell reached
static func make_holes(outside, reached, layers, ends, lefts, shot, o, d, result):
	for i in range(reached + 1):
		if outside[i][2] != "plate":
			continue
		var whole = 0.0
		var done = 0.0
		for j in range(ends[i - 1] if i > 0 else 0, ends[i]):
			var mm = layers[j]["thickness_mm"]
			whole += mm
			if j < shot["layers_perforated"]:
				done += mm
			elif j == shot["layers_perforated"] and shot["stopped_share"] != null:
				done += mm * shot["stopped_share"]
		# an old dent gets deeper
		var share = 1 - lefts[i] * (1 - done / max(whole, 0.001))
		if share > 0.02:
			result["holes"].append({"plate": outside[i][3], "place": o + d * outside[i][0], "way": d, "radius": result["hole_mm"], "share": share})

# send the biggest fragments through the inside of the tank
static func fly_fragments(tank, fragments, start, d, result, rng):
	var sideways = d.cross(Vector3.UP if abs(d.y) < 0.9 else Vector3.RIGHT).normalized()
	var up = sideways.cross(d)
	# the smallest ones do almost nothing, so only the biggest are followed
	var order = range(fragments.size())
	order.sort_custom(func(a, b):
		var difference = fragments[a]["mass_kg"] - fragments[b]["mass_kg"]
		return difference > 0 or (difference == 0 and a < b))
	for i in order.slice(0, MAX_FRAGMENTS):
		fly_fragment(tank, fragments[i], start, d, sideways, up, result, rng)

# HE and HESH shells explode on the first thing they hit
static func shoot_explosive(ammo, tank, o, d, range_m, outside, main, lefts, result, rng, before):
	var met = meet_plates(ammo, tank, outside, lefts, o, d, result["blocks"])
	var faces = met[0]
	var states = met[1]
	var p = ammo["penetrator"]
	var calibre = p["diameter_mm"]
	var tnt = ammo["burst"]["tnt_kg"]
	var bhn = tank.get("bhn", 260.0)
	var velocity = Flight.impact_at(ammo["muzzle_velocity"], range_m, ammo["calibre_mm"], ammo["mass_kg"], ammo["form_factor"], ammo["drag_table"])["velocity"]
	result["impact_velocity"] = velocity
	var first = outside[0]
	var place = o + d * first[0]
	result["path"] = [[o + d * (first[0] - 1500), place]]
	if first[2] == "part":
		if tank["parts"][first[3]]["kind"] == "track":
			result["breaks"].append({"part": first[3], "place": place})
		result["parts"][first[3]] = 1.0
		set_fire(tank, tank["parts"][first[3]], "shell", result, rng)
	blast_outside(tank, place, tnt, result, "fuze")
	# how much steel is in the way of the explosion, it doesn't care about the angle
	var worth = []
	for i in range(outside.size()):
		var f = outside[i]
		var layer = plate_layer(faces[i], d, bhn) if f[2] == "plate" else part_layer(tank["parts"][f[3]], f[1] - f[0])
		worth.append(layer["thickness_mm"])
		if f[2] == "plate":
			result["worth_mm"] += layer["thickness_mm"]
			result["angle"] = layer["angle"]
	if main == null:
		result["missed"] = true
	else:
		result["plate"] = tank["plates"][main[3]]["name"]
		result["old_hole"] = lefts[-1] < 0.3
	# it gets weaker on the way from one plate to the next
	var depth = Blast.blast_depth(tnt)
	var last = first[0]
	for i in range(outside.size()):
		var f = outside[i]
		depth /= 1 + (f[0] - last) / calibre
		last = f[1]
		var share = min(1.0, depth / worth[i])
		var deep = 1.0 if share >= 1 else 0.5 * share
		if f[2] == "plate":
			use_block(result, f, states[i], o, d)
			# an old dent gets deeper
			var wide = calibre * (0.6 if share >= 1 else 0.4)
			result["holes"].append({"plate": f[3], "place": o + d * f[0], "way": d, "radius": wide, "share": 1 - lefts[i] * (1 - deep)})
		# only for the picture
		result["hole_mm"] = calibre * (0.6 if share >= 1 else 0.4)
		var thickness = f[1] - f[0]
		if f[2] == "plate":
			var plate = tank["plates"][f[3]]
			thickness = plate["mm"] / max(0.09, abs(plate["normal"].dot(d)))
		result["armour_mm"] = f[0] - first[0] + thickness
		result["depth_mm"] = f[0] - first[0] + thickness * deep
		if share < 1:
			break
		depth -= worth[i]
		result["perforated"] = i == outside.size() - 1 and main != null
	# the pictures expect the same as from Simulator.simulate()
	result["shot"] = {"perforated": result["perforated"], "layers": [], "layers_perforated": 0, "residual_velocity": 0.0,
			"residual_length_mm": null, "impact_velocity": velocity, "fragments": [], "warnings": []}
	if main == null:
		judge(tank, result, rng, before)
		return result
	var plate = tank["plates"][main[3]]
	var behind = o + d * main[0]
	var fragments = []
	if result["perforated"]:
		# note: speed and share of the plate that flies in are guesses
		fragments = Aftermath.debris(rng, 1.2 * calibre, worth[-1], 500.0, 4e6 * tnt * 0.1, 15.0, 35.0)
		press_crew(tank, behind, BLAST_INSIDE * tnt, result)
	elif is_same(first, main) and not plate["composite"] and plate["layers"].is_empty():
		# the shock wave goes through one solid plate and breaks pieces off the back
		var limit = Blast.squash_depth(calibre) if p["type"] == "HESH" and result["angle"] < 70 else 1.5 * Blast.blast_depth(tnt)
		if worth[0] < limit:
			result["spalled"] = true
			# note: about a quarter of the plate comes off, the speed is a guess
			var speed = 40 + 260 * (1 - worth[0] / limit)
			var size = 1.2 if p["type"] == "HESH" else 0.6
			fragments = Aftermath.debris(rng, size * calibre, 0.25 * worth[0], speed, 4e6 * tnt * 0.1, 30.0, 30.0, 1.0)
	if not fragments.is_empty():
		result["path"].append([behind, behind + d])
		fly_fragments(tank, fragments, behind, d, result, rng)
	judge(tank, result, rng, before)
	return result

# fire at a tank along the line that starts at o and goes in the direction d
# before is the tank_state() after the last shot, without it the tank is new
static func shoot_tank(ammo, tank, o, d, range_m = 0.0, rng = null, before = null):
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	d = d.normalized()
	var result = new_result(tank, before)
	var holes = before["holes"] if before != null else []
	var p = ammo["penetrator"]
	var radius = shell_radius(ammo)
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
	if p["type"] in ["HE", "HESH"]:
		var how_worn = outside.map(func(f): return armour_left(holes, f[3], o + d * f[0], d, radius) if f[2] == "plate" else 1.0)
		return shoot_explosive(ammo, tank, o, d, range_m, outside, main, how_worn, result, rng, before)
	var burst = ammo.get("burst")
	var bhn = tank.get("bhn", 260.0)
	var layers = []
	var ends = []  # how many layers there are up to every thing outside
	# how much of every plate is left there
	var lefts = outside.map(func(f): return armour_left(holes, f[3], o + d * f[0], d, radius) if f[2] == "plate" else 1.0)
	var met = meet_plates(ammo, tank, outside, lefts, o, d, result["blocks"])
	var faces = met[0]
	var states = met[1]
	for i in range(outside.size()):
		var f = outside[i]
		var new = plate_layers(faces[i], d, bhn) if f[2] == "plate" else [part_layer(tank["parts"][f[3]], f[1] - f[0])]
		var layer = new[-1]
		if i + 1 < outside.size():
			layer["gap_behind_mm"] = max(0.0, outside[i + 1][0] - f[1]) * cos(deg_to_rad(layer["angle"]))
		layers += new
		ends.append(layers.size())
		if f[2] == "plate":
			result["worth_mm"] += plate_worth(plate_layer(faces[i], d, bhn), p["type"])
	var shot = Simulator.simulate(ammo, layers, range_m, 0.0, 0.0, rng)
	result["shot"] = shot
	result["impact_velocity"] = shot["impact_velocity"]
	result["shattered"] = shot["shattered"]
	result["ricochet"] = shot["ricochet"]
	# what was broken on the outside
	var reached = min(ends.filter(func(n): return n <= shot["layers_perforated"]).size(), outside.size() - 1)
	for i in range(reached + 1):
		var f = outside[i]
		if f[2] == "plate":
			use_block(result, f, states[i], o, d)
		if f[2] == "part":
			result["parts"][f[3]] = 1.0
			if tank["parts"][f[3]]["kind"] == "track":
				result["breaks"].append({"part": f[3], "place": o + d * f[0]})
			set_fire(tank, tank["parts"][f[3]], "shell", result, rng)
	# a rod makes a hole that is wider than itself, a jet makes one that is about 5 times thinner than the cone
	result["hole_mm"] = ammo["calibre_mm"] / 10 if p["type"] == "heat" else radius * (1.6 if p["type"] == "rod" else 1.0)
	set_depth(tank, outside, reached, layers, ends, shot, d, result)
	make_holes(outside, reached, layers, ends, lefts, shot, o, d, result)
	# the charge of a HEAT shell goes off outside. an AP filling goes off there only if this hit is hard or hot enough
	var why = null
	if burst != null and p["type"] != "heat":
		why = Fillers.fill_why(burst, shot["impact_velocity"], result["worth_mm"], p["diameter_mm"])
	if burst != null and (p["type"] == "heat" or why != null):
		blast_outside(tank, o + d * outside[0][0], burst["tnt_kg"], result, why if why != null else "fuze")
	var from = o + d * (outside[0][0] - 1500)
	if main == null:
		result["missed"] = true
		result["path"] = [[from, o + d * (outside[reached][0] + (3000 if shot["perforated"] else 0))]]
		judge(tank, result, rng, before)
		return result
	var plate = faces[-1]
	result["old_hole"] = lefts[-1] < 0.3
	result["plate"] = plate["name"]
	result["angle"] = layers[-1]["angle"]
	result["warnings"] = [] if result["old_hole"] else shot["warnings"]
	result["path"] = [[from, o + d * outside[reached][0]]]
	if not shot["perforated"]:
		judge(tank, result, rng, before)
		return result
	result["perforated"] = true
	result["path"] = [[from, o + d * main[0]]]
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
	# where the shell goes off inside, null if it doesn't
	var fuse = null
	var burst_speed = 0.0
	if burst != null and why == null and carry != null and carry["type"] == "shell" and result["worth_mm"] >= FUSE_NEEDS * p["diameter_mm"]:
		fuse = main[0] + clamp(carry["velocity"] * FUSE_TIME, FUSE_NEAREST, FUSE_FURTHEST)
		burst_speed = carry["velocity"]
	# the shell goes on inside
	var end = main[0]
	if carry != null:
		end = main[0] + 6000 if fuse == null else fuse
		for f in found:
			if f[0] <= main[0] and not (f[2] != "plate" and f[1] > main[0] + 1):
				continue
			var i = f[3]
			var t1 = max(f[0], main[0])
			if fuse != null and t1 > fuse:
				break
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
				more = plate_layers(worn_plate(bare_plate(tank["plates"][i]), armour_left(holes, i, o + d * t1, d, radius)), d, bhn)
			if not more.all(func(layer): return carry_through(carry, layer, t1 - outside[0][0], rng)):
				end = t1
				burst_speed = 0.0
				break
			if fuse != null:
				burst_speed = carry["velocity"]
			if f[2] == "plate":
				result["holes"].append({"plate": i, "place": o + d * t1, "way": d, "radius": result["hole_mm"], "share": 1.0})
	result["path"].append([o + d * main[0], o + d * end])
	# and the fragments spread out around it
	fly_fragments(tank, fragments, o + d * main[0], d, result, rng)
	if fuse != null:
		var place = o + d * end
		result["burst"] = {"place": place, "tnt_kg": burst["tnt_kg"], "inside": true, "why": "fuze"}
		press_crew(tank, place, burst["tnt_kg"], result)
		result["first_piece"] = result["fragments"].size()
		fly_fragments(tank, Blast.shell_pieces(rng, burst, p["diameter_mm"], burst_speed), place, d, result, rng)
	elif burst != null and why == null and carry == null:
		# a broken shell goes off right behind the armour, but only about half of it
		result["burst"] = {"place": o + d * main[0], "tnt_kg": burst["tnt_kg"] / 2, "inside": true, "why": "fuze"}
		press_crew(tank, o + d * main[0], burst["tnt_kg"] / 2, result)
	judge(tank, result, rng, before)
	return result

# mm of steel the shell has to go through, measured along its way
static func plate_worth(layer, kind):
	if kind in ["HE", "HESH"]:
		# explosions don't care about the angle
		return layer["thickness_mm"]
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
static func judge(tank, result, rng, before = null):
	var crew = tank["crew"]
	var parts = tank["parts"]
	for i in range(crew.size()):
		result["crew"][i] = max(result["crew"][i], person_state(crew[i], result["hurt"][i]))
	# a fire that they couldn't stop the first time goes on, and every extinguisher works only once
	if result["fire"] and not (before != null and before["fire"]):
		for i in range(parts.size()):
			if parts[i]["kind"] == "safety" and result["parts"][i] < 1 and not i in result["used"]:
				result["used"].append(i)
				if rng.randf() < EXTINGUISHER_CHANCE:
					result["fire"] = false
					result["fire_out"] = true
	# a fire heats the stored ammo. the filling of the tank is not known, so TNT is used
	if result["fire"]:
		result["ammo_c"] = Fillers.heat_ammo(result["ammo_c"])
		if result["ammo_c"] >= Fillers.STORED_C:
			result["exploded"] = true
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
	if not result["perforated"] and not result["spalled"]:
		if result["burst"] != null:
			return "Exploded outside, but it can't move" if not result["can_move"] else "Exploded outside on the armour"
		return "Bounced off" if result["ricochet"] else "Stopped by the armour"
	var begin = "Went through" if result["perforated"] else "Broke pieces off the inside"
	if result["fire"]:
		return "On fire, the crew has to leave"
	if crew > 0 and out == crew:
		return "Nobody inside can fight any more"
	if tank["parts"].is_empty():
		return begin if result["spalled"] else "Went through the plate"
	if not result["can_move"] and not result["can_fire"]:
		return begin + ", it can't move or fire"
	if not result["can_fire"]:
		return begin + ", it can't fire"
	if not result["can_move"]:
		return begin + ", it can't move"
	if (crew > 0 and result["crew"].max() > 0) or result["parts"].max() > 0:
		return begin + ", but it can still fight"
	return begin + " without hitting anything important"
