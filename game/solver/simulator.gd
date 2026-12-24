# one shot from the gun to behind the armour, same as ml/armoursim/simulator.py
extends RefCounted

const Aftermath = preload("res://solver/aftermath.gd")
const ApLimit = preload("res://solver/ap_limit.gd")
const Flight = preload("res://solver/flight.gd")
const Heat = preload("res://solver/heat.gd")
const Impact = preload("res://solver/impact.gd")
const LongRod = preload("res://solver/long_rod.gd")
const Materials = preload("res://solver/materials.gd")
const Ricochet = preload("res://solver/ricochet.gd")
const RodErosion = preload("res://solver/rod_erosion.gd")

# random spread between shots (the HEAT one is a guess)
const ROD_SCATTER = {"tungsten": 0.033, "du": 0.035, "steel": 0.028}
const HEAT_SCATTER = 0.10
# what the rods are called in materials.json
const ROD_NAMES = {"tungsten": "tungsten_alloy", "du": "depleted_uranium", "steel": "armour_steel"}

# length_mm is the working length, bhn is only needed for steel rods
static func make_rod(length_mm, diameter_mm, density = 17500.0, material = "tungsten", bhn = null):
	return {"type": "rod", "length_mm": length_mm, "diameter_mm": diameter_mm,
			"density": density, "material": material, "bhn": bhn}

static func make_warhead(jet, standoff_mm):
	return {"type": "heat", "jet": jet, "standoff_mm": standoff_mm}

# calibre and mass of the whole thing that flies
# penetrator comes from ApLimit.get_shell, ApLimit.make_shell, make_rod or make_warhead
static func make_ammo(muzzle_velocity, calibre_mm, mass_kg, penetrator, form_factor = 1.0, drag_table = "G1"):
	return {"muzzle_velocity": muzzle_velocity, "calibre_mm": calibre_mm, "mass_kg": mass_kg,
			"penetrator": penetrator, "form_factor": form_factor, "drag_table": drag_table}

# steel plate, quality below 1 is for bad or brittle steel
# ce_mm is the thickness a HEAT jet sees, for steel it is just the thickness
static func make_plate(thickness_mm, bhn = 260.0, cast = false, quality = 1.0, gap_behind_mm = 0.0):
	return {"thickness_mm": thickness_mm, "ce_mm": thickness_mm, "bhn": bhn, "cast": cast,
			"quality": quality, "gap_behind_mm": gap_behind_mm, "material": "armour_steel"}

# plate of any material from data/materials.json, like make_layer("concrete", 500)
static func make_layer(material, thickness_mm, gap_behind_mm = 0.0):
	var plate = make_plate(thickness_mm, 260.0, false, 1.0, gap_behind_mm)
	if Materials.materials.has(material):
		plate["material"] = material
	else:
		push_error("unknown material: " + material + ", using armour steel")
	return plate

# composite or reactive armour, as mm of normal steel against shells/rods (ke) and HEAT (ce)
# note: these numbers are up to you, the model doesn't predict them
static func make_special(ke_mm, ce_mm, gap_behind_mm = 0.0):
	var plate = make_plate(ke_mm, 260.0, false, 1.0, gap_behind_mm)
	plate["ce_mm"] = ce_mm
	plate["material"] = null
	return plate

# average mass (g) of the fragments from a layer
static func fragment_mass(material, velocity, diameter_mm):
	if material == null or material == "armour_steel":
		return 5.0
	var m = Materials.materials[material]
	var size = Impact.fragment_size(m, velocity, diameter_mm) / 1000
	return max(1.0, min(200.0, m["density"] * pow(size, 3) * 1000))

static func get_density(material):
	return 7850.0 if material == null else Materials.materials[material]["density"]

# how much more speed is needed because the material has to be pushed out of the way (Poncelet)
static func push_factor(shell, thickness_mm, density):
	var area = PI / 4 * pow(shell["diameter_mm"] / 1000.0, 2)
	# 0.2 is for a pointed shell, a flat one would be 1
	var x = 0.2 * density * area * thickness_mm / 1000.0 / shell["mass_kg"]
	if x < 1e-9:
		return 1.0
	# the limit stops the numbers getting too big, nothing gets through that anyway
	return sqrt((exp(min(x, 50.0)) - 1) / x)

# warn when a material is hit in a way nobody tested
static func material_warning(material, penetrator, velocity, thickness_mm):
	var m = Materials.materials[material]
	var name = material.replace("_", " ")
	if penetrator["type"] == "rod":
		if thickness_mm > 5 * penetrator["length_mm"]:
			return name + ": a real rod would probably tumble in something this thick"
	elif m["group"] == "ceramic" and m["strength_gpa"] >= 5:
		return name + ": shells against hard ceramics are a guess"
	elif m["group"] == "ground" and (velocity > 1220 or thickness_mm < 3 * penetrator["diameter_mm"]):
		return name + ": outside the tested range"
	return null

# a shell this many times wider than the plate is thick breaks it instead of bouncing off
# note: this is War Thunder's rule, like the ricochet angles
const OVERMATCH = 7.0

# chance that a shell bounces off a plate that it is fast enough to get through
# the firing tests go up to 70 degrees, and shells that bounced off there are already counted as stopped.
# so this is only used for steeper hits, or every bounce would be counted twice
static func bounce_chance(shell, plate, angle):
	if angle <= ApLimit.model["range"]["obliquity"][1] or shell["diameter_mm"] >= OVERMATCH * plate["thickness_mm"]:
		return 0.0
	return Ricochet.ricochet_probability(angle)

# speed the shell needs to get through a layer, without the luck
static func shell_limit(shell, plate, angle, broken):
	var t = plate["thickness_mm"]
	var material = plate["material"]
	if material == null:
		material = "armour_steel"
	var m = Materials.materials[material]
	if m["group"] == "ground":
		# the shell travels further through a sloped wall
		t = t / cos(deg_to_rad(min(angle, 85)))
		if m.has("concrete_mpa"):
			var depth = Materials.wall_depth(t, shell["diameter_mm"])
			return Materials.concrete_velocity(depth, shell["diameter_mm"], shell["mass_kg"], m["concrete_mpa"], m["density"])
		return Materials.ground_velocity(t, shell["diameter_mm"], shell["mass_kg"], material)
	# everything else is changed to the same amount of armour steel
	var steel = t * Materials.shell_factor(material)
	var limit = ApLimit.v50(shell, steel, angle, plate["bhn"], plate["cast"], broken)
	# soft and heavy materials also stop the shell with their weight, because it has to push them away
	# for light armour metals this is about the same as for steel, so nothing changes
	var heavier = push_factor(shell, t, m["density"]) / push_factor(shell, steel, 7850.0)
	return limit * max(1.0, heavier)

static func shoot_shell(shell, layers, result, rng):
	var material = null
	var v = result["impact_velocity"]
	var angle = result["obliquity"]
	var broken = 0.0
	var last_thickness = 0.0
	var energy_lost = 0.0
	# some shots are a bit better or worse than average
	var luck = exp(rng.randfn(0.0, ApLimit.model["round_sd"]))
	for plate in layers:
		var t = plate["thickness_mm"]
		if t <= 0:
			result["layers_perforated"] += 1
			continue
		# drawn armour has its own angle for every layer
		angle = plate.get("angle", result["obliquity"])
		material = plate["material"]
		var is_steel = material == null or material == "armour_steel"
		if is_steel and ApLimit.extrapolated(shell, t, angle, plate["bhn"]):
			# write 80 and not 80.0
			result["warnings"].append(str(snapped(t, 0.1)).trim_suffix(".0") + " mm plate is outside the tested range")
		# check if the shell shatters on this plate
		if is_steel and broken == 0 and rng.randf() < ApLimit.shatter_probability(shell, v, t, angle, plate["bhn"]):
			broken = 1.0
		# hard ceramics always break it, softer materials never do
		if not is_steel:
			var m = Materials.materials[material]
			if m["group"] == "ceramic" and m["strength_gpa"] >= 5:
				broken = 1.0
		result["shattered"] = broken > 0
		var limit = luck * plate["quality"] * shell_limit(shell, plate, angle, broken)
		if material != null:
			var warning = material_warning(material, shell, v, t)
			if warning != null:
				result["warnings"].append(warning)
			var shell_material = "tungsten_carbide" if shell["type"] == "HVAP" else "armour_steel"
			var v_straight = v * cos(deg_to_rad(angle))
			result["layers"].append(Impact.impact_response(
					material, shell_material, v_straight, v_straight, t, shell["diameter_mm"]))
		if v <= limit:
			# note: 1.2 is about what the thickness part of the V50 model gives
			result["stopped_share"] = pow(v / limit, 1.2)
			# stopped, it can only bounce off the first plate
			if result["layers_perforated"] == 0:
				result["ricochet"] = rng.randf() < Ricochet.ricochet_probability(angle)
			return
		var chance = bounce_chance(shell, plate, angle) if is_steel else 0.0
		if chance > 0 and rng.randf() < chance:
			# fast enough, but it slides off and only leaves a scratch
			# note: the depth is a guess, only the part of the speed that goes into the plate counts
			result["stopped_share"] = cos(deg_to_rad(angle))
			result["ricochet"] = true
			return
		# a shattered shell pushes out a disc of steel, a whole one just makes a hole
		var plug = 0.0
		if broken > 0:
			plug = Aftermath.plug_mass(shell["diameter_mm"], t, get_density(material))
		var v_after = Aftermath.residual_velocity(v, limit, shell["mass_kg"], plug)
		energy_lost = 0.5 * shell["mass_kg"] * (v * v - v_after * v_after)
		v = v_after
		last_thickness = t
		result["layers_perforated"] += 1
		# the first hard plate takes the cap off
		if shell["type"] == "APC" and (is_steel or Materials.hole_resistance(material) > 1):
			shell = ApLimit.make_shell("AP", shell["diameter_mm"], shell["mass_kg"])
	result["perforated"] = true
	result["residual_velocity"] = v
	if last_thickness > 0:
		result["fragments"] = Aftermath.debris(rng, shell["diameter_mm"], last_thickness, v, 0.1 * energy_lost,
				fragment_mass(material, v, shell["diameter_mm"]), 25.0, 0.3, 400, get_density(material))

static func shoot_rod(rod, layers, result, rng):
	var v_impact = result["impact_velocity"]
	var angle = result["obliquity"]
	if angle > 75:
		result["warnings"].append("over 75 degrees: outside the long-rod equation, 75 used")
		angle = 75.0
	var luck = max(0.5, rng.randfn(1.0, ROD_SCATTER[rod["material"]]))
	var area = PI * pow(rod["diameter_mm"] / 1000.0, 2) / 4
	var length = rod["length_mm"]
	var v = v_impact
	var material = null
	var density = 7850.0
	var last_thickness = 0.0
	var energy_lost = 0.0
	for plate in layers:
		if plate["thickness_mm"] <= 0:
			result["layers_perforated"] += 1
			continue
		if plate.has("angle"):
			angle = min(plate["angle"], 75.0)
		# the equation only knows steel between 150 and 500 BHN, and rods that are at least 4 times longer than wide
		var bhn = min(max(plate["bhn"], 150.0), 500.0)
		if bhn != plate["bhn"]:
			result["warnings"].append("%d BHN steel: outside the long-rod equation, %d used" % [round(plate["bhn"]), round(bhn)])
		if rod["length_mm"] < 4 * rod["diameter_mm"]:
			result["warnings"].append("rod too short for the long-rod equation: counted as stopped")
			result["stopped_share"] = 0.0
			return
		if v_impact < LongRod.min_velocity(rod["material"], rod["density"], bhn, rod["bhn"]):
			result["warnings"].append("rod too slow for the long-rod equation: counted as stopped")
			result["stopped_share"] = 0.0
			return
		# how much steel like this the full rod could get through
		var max_depth = luck / plate["quality"] * LongRod.perforation_limit(
				rod["material"], rod["length_mm"], rod["diameter_mm"], rod["density"], v_impact,
				bhn, angle, 7850.0, rod["bhn"])
		var resistance = RodErosion.resistance_for_depth(max_depth, rod["length_mm"], v_impact, rod["density"])
		material = plate["material"]
		density = get_density(material)
		if material != null:
			var warning = material_warning(material, rod, v, plate["thickness_mm"])
			if warning != null:
				result["warnings"].append(warning)
			resistance *= Materials.rod_factor(material)
			var hole_speed = RodErosion.hole_velocity(v, rod["density"], density, RodErosion.ROD_STRENGTH, resistance)
			result["layers"].append(Impact.impact_response(material, ROD_NAMES[rod["material"]],
					v * cos(deg_to_rad(angle)), hole_speed, plate["thickness_mm"], rod["diameter_mm"]))
		# now send what is left of the rod through this plate
		var t = plate["thickness_mm"] / cos(deg_to_rad(angle))
		var end = RodErosion.erode(length, v, resistance, rod["density"], density, RodErosion.ROD_STRENGTH, t)[-1]
		if end["depth_mm"] < t - 1e-3 or end["length_mm"] <= 0:
			result["stopped_share"] = min(1.0, end["depth_mm"] / t)
			return
		var energy_before = 0.5 * rod["density"] * area * length / 1000.0 * v * v
		length = end["length_mm"]
		v = end["velocity"]
		energy_lost = energy_before - 0.5 * rod["density"] * area * length / 1000.0 * v * v
		last_thickness = t
		result["layers_perforated"] += 1
	result["perforated"] = true
	result["residual_velocity"] = v
	result["residual_length_mm"] = length
	if last_thickness > 0:
		result["fragments"] = Aftermath.debris(rng, rod["diameter_mm"], last_thickness, v, 0.1 * energy_lost,
				fragment_mass(material, v, rod["diameter_mm"]), 25.0, 0.3, 400, density)

static func shoot_heat(warhead, layers, result, rng):
	# note: 75 is a guess, real fuses start to fail somewhere there and this one never does
	if result["obliquity"] > 75:
		result["warnings"].append("over 75 degrees: a real fuse could fail, here it always works")
	var cos_angle = cos(deg_to_rad(min(result["obliquity"], 85.0)))
	var luck = max(0.3, rng.randfn(1.0, HEAT_SCATTER))
	var distance = warhead["standoff_mm"]
	var used = 0.0
	var depth = 0.0
	for plate in layers:
		if plate.has("angle"):
			cos_angle = cos(deg_to_rad(plate["angle"]))
		var jet = warhead["jet"]
		depth = luck * Heat.heat_penetration(jet, distance)
		var thickness = plate["ce_mm"]
		var material = plate["material"]
		if material != null and thickness > 0:
			# light materials stop less of the jet, so change it to the same amount of steel
			var density = Materials.materials[material]["density"]
			var light_depth = luck * Heat.heat_penetration(jet, distance, density)
			# the back of the jet is slower than the tip (8000 m/s is a normal tip speed)
			var slowest = 8000.0 * jet["cutoff_travel"] / jet["tip_travel"]
			var v = 8000 - (8000 - slowest) * min(1.0, used / max(depth, 1e-6))
			var hole_speed = v / (1 + sqrt(density / jet["density"]))
			# the jet is about 10 mm wide
			result["layers"].append(Impact.impact_response(material, "copper", v * cos_angle, hole_speed, thickness, 10.0))
			if Materials.materials[material].has("jet_factor"):
				# somebody worked it out for this material, so the density isn't needed
				thickness *= Materials.materials[material]["jet_factor"]
			elif material != "armour_steel" and light_depth > 0:
				thickness *= depth / light_depth
		used += thickness / cos_angle
		if used >= depth:
			result["stopped_share"] = max(0.0, 1 - (used - depth) * cos_angle / max(thickness, 1e-9))
			return
		result["layers_perforated"] += 1
		# a gap behind the plate means more standoff for the next one
		distance += plate["gap_behind_mm"] / cos_angle
	result["perforated"] = true
	result["residual_depth_mm"] = depth - used

# fire one shot, layers go from the outside to the inside and all have the same slope
static func simulate(ammo, layers, range_m = 0.0, slope_deg = 0.0, side_angle_deg = 0.0, rng = null,
		air_density = 1.225, sound_speed = 340.3):
	if rng == null:
		rng = RandomNumberGenerator.new()
	var hit = Flight.impact_at(ammo["muzzle_velocity"], range_m, ammo["calibre_mm"], ammo["mass_kg"],
			ammo["form_factor"], ammo["drag_table"], air_density, sound_speed)
	var result = {
		"perforated": false,
		"layers_perforated": 0,
		"impact_velocity": hit["velocity"],
		"obliquity": Flight.impact_obliquity(slope_deg, side_angle_deg, hit["fall_angle_deg"]),
		"residual_velocity": 0.0,
		"residual_length_mm": null,  # only for rods
		"residual_depth_mm": null,  # only for HEAT, steel it could still go through
		"stopped_share": null,  # how far it got into the layer that stopped it, 0 to 1
		"shattered": false,
		"ricochet": false,
		"fragments": [],
		"layers": [],  # what happened to each material that was hit, see impact.gd
		"warnings": [],
	}
	if not layers.is_empty() and layers[0].has("angle"):
		result["obliquity"] = layers[0]["angle"]
	if result["obliquity"] >= 90:
		result["warnings"].append("the shot never meets this face")
		return result
	var penetrator = ammo["penetrator"]
	if penetrator["type"] == "rod":
		shoot_rod(penetrator, layers, result, rng)
	elif penetrator["type"] == "heat":
		shoot_heat(penetrator, layers, result, rng)
	else:
		shoot_shell(penetrator, layers, result, rng)
	return result

# fire many shots and return the share that got through every layer
static func estimate(ammo, layers, shots = 1000, range_m = 0.0, slope_deg = 0.0, side_angle_deg = 0.0):
	var rng = RandomNumberGenerator.new()
	rng.seed = 0
	var hits = 0
	for i in range(shots):
		if simulate(ammo, layers, range_m, slope_deg, side_angle_deg, rng)["perforated"]:
			hits += 1
	return hits / float(shots)
