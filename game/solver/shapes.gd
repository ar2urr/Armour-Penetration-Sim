# turns drawn shapes into something the simulator can fire, same as ml/armoursim/shapes.py
# a drawing is a list of parts, each part has a material and the corners of its shape in mm
# shell: x goes from the back to the tip, y is the distance from the middle, and it is spun around the middle
# armour: seen from the side, the shot comes from the left
# when two parts overlap, the later one is on top. "empty" cuts a hole
extends RefCounted

const ApLimit = preload("res://solver/ap_limit.gd")
const Designer = preload("res://solver/designer.gd")
const Heat = preload("res://solver/heat.gd")
const Materials = preload("res://solver/materials.gd")
const Simulator = preload("res://solver/simulator.gd")

# ready made drawings
static var drawings = preload("res://data/drawings.json").data

# things that are only used inside of shells (kg per m^3)
const EXTRA_DENSITIES = {"explosive": 1700.0, "empty": 0.0}
# hard enough to go through armour, and what the long rod equation calls them
const HARD_MATERIALS = {"armour_steel": "steel", "tungsten_alloy": "tungsten", "tungsten_carbide": "tungsten",
		"depleted_uranium": "du"}

static func part_density(material):
	if EXTRA_DENSITIES.has(material):
		return EXTRA_DENSITIES[material]
	return Materials.materials[material]["density"]

static func biggest(points, i):
	var result = -INF
	for p in points:
		result = max(result, p[i])
	return result

static func smallest(points, i):
	var result = INF
	for p in points:
		result = min(result, p[i])
	return result

# where a line goes in and out of a shape
# cos is for the angle between the line and the straight-on direction of that side
static func crossings(points, start, direction):
	var hits = []
	for i in range(points.size()):
		var a = points[i - 1]
		var b = points[i]
		# which side of the line the two corners are on
		var side_a = direction[0] * (a[1] - start[1]) - direction[1] * (a[0] - start[0])
		var side_b = direction[0] * (b[1] - start[1]) - direction[1] * (b[0] - start[0])
		if (side_a > 0) == (side_b > 0):
			continue
		var t = side_a / (side_a - side_b)
		var x = a[0] + t * (b[0] - a[0]) - start[0]
		var y = a[1] + t * (b[1] - a[1]) - start[1]
		var length = sqrt(pow(b[0] - a[0], 2) + pow(b[1] - a[1], 2))
		hits.append({"distance": x * direction[0] + y * direction[1], "cos": min(1.0, abs(side_b - side_a) / length)})
	hits.sort_custom(func(a, b): return a["distance"] < b["distance"])
	return hits

# every part the line goes through, only the top one where they overlap
static func cut_parts(parts, start, direction):
	var hits = []
	var every_hit = []
	for part in parts:
		var part_hits = crossings(part["points"], start, direction)
		hits.append(part_hits)
		every_hit.append_array(part_hits)
	every_hit.sort_custom(func(a, b): return a["distance"] < b["distance"])
	var pieces = []
	for i in range(every_hit.size() - 1):
		var a = every_hit[i]["distance"]
		var b = every_hit[i + 1]["distance"]
		if b - a < 1e-6:
			continue
		# inside a shape = the line crossed its edge an odd number of times
		var top = null
		for j in range(parts.size()):
			var count = 0
			for hit in hits[j]:
				if hit["distance"] < (a + b) / 2:
					count += 1
			if count % 2 == 1:
				top = j
		if top == null:
			continue
		if not pieces.is_empty() and pieces[-1]["part"] == top and a - pieces[-1]["end"] < 1e-6:
			pieces[-1]["end"] = b
		else:
			pieces.append({"part": top, "start": a, "end": b, "cos": every_hit[i]["cos"]})
	return pieces

# drag compared to the G1 shape, from how long the nose is compared to the width
# the points at 1.12 and 2.3 are real shells (M79 and 88 mm), the flat one is a rough value
static func nose_drag(nose):
	if nose < 1.12:
		return 2.3 + (1.05 - 2.3) * nose / 1.12
	if nose < 2.3:
		return 1.05 + (0.56 - 1.05) * (nose - 1.12) / (2.3 - 1.12)
	return 0.56

# weigh the shell and find out what kind it is
static func inspect_shell(drawing, steps = 80):
	var parts = drawing["parts"]
	var masses = []
	var volumes = []
	masses.resize(parts.size())
	masses.fill(0.0)
	volumes.resize(parts.size())
	volumes.fill(0.0)
	var info = {"kind": null, "penetrator": null, "mass_kg": 0.0, "calibre_mm": 0.0, "length_mm": 0.0,
			"masses": masses, "volumes": volumes, "drag": 1.0, "problems": [], "warnings": []}
	var back = INF
	var front = -INF
	for part in parts:
		if part["material"] != "empty":
			back = min(back, smallest(part["points"], 0))
			front = max(front, biggest(part["points"], 0))
			info["calibre_mm"] = max(info["calibre_mm"], 2.0 * biggest(part["points"], 1))
	if back == INF:
		info["problems"].append("Draw a shape first")
		return info
	info["length_mm"] = front - back
	if info["length_mm"] <= 0 or info["calibre_mm"] <= 0:
		info["problems"].append("The shape is flat, move some points")
		return info

	# cut it into thin slices, every piece of a slice is a ring
	var step = info["length_mm"] / steps
	var nose_start = back
	for i in range(steps):
		var x = back + (i + 0.5) * step
		var outside = 0.0
		for piece in cut_parts(parts, [x, 0.0], [0.0, 1.0]):
			if parts[piece["part"]]["material"] == "empty":
				continue
			volumes[piece["part"]] += PI * (piece["end"] * piece["end"] - piece["start"] * piece["start"]) * step / 1e9
			outside = piece["end"]
		# the nose starts where the shell stops being (almost) full width
		if outside > 0.475 * info["calibre_mm"]:
			nose_start = x + step / 2
	for i in range(parts.size()):
		masses[i] = volumes[i] * part_density(parts[i]["material"])
		info["mass_kg"] += masses[i]
	if info["mass_kg"] <= 0:
		info["problems"].append("Nothing is left of the shell, move the empty parts")
		return info
	info["drag"] = nose_drag((front - nose_start) / info["calibre_mm"])

	find_kind(drawing, info, front)
	if info["problems"].is_empty():
		var is_rod = info["kind"] == "rod"
		var gun_mm = drawing["gun_mm"] if is_rod else info["calibre_mm"]
		var launch_mass = info["mass_kg"] * (1 + Designer.SABOT_SHARE if is_rod else 1.0)
		var energy = 0.5 * launch_mass * drawing["velocity"] * drawing["velocity"]
		info["energy_mj"] = energy / 1e6
		info["normal_speed"] = sqrt(2 * Designer.NORMAL_GUN * pow(gun_mm / 1000.0, 3) / launch_mass)
		if energy > Designer.STRONGEST_GUN * pow(gun_mm / 1000.0, 3):
			info["warnings"].append("Faster than any real tank gun this size could fire it")
		if is_rod and info["width_mm"] > 0.6 * gun_mm:
			info["problems"].append("The rod is too thick for this gun")
	return info

# AP, APC, HVAP, rod or heat, depending on the shape and the materials
static func find_kind(drawing, info, front):
	var parts = drawing["parts"]
	var explosive = 0.0
	var cone = null
	for i in range(parts.size()):
		if parts[i]["material"] == "explosive":
			explosive += info["volumes"][i]
		elif parts[i]["material"] == "copper" and info["volumes"][i] > 0:
			if cone == null or biggest(parts[i]["points"], 1) > biggest(parts[cone]["points"], 1):
				cone = i
	if explosive > 0 and cone != null:
		# a copper cone in front of explosive makes a HEAT jet
		var cone_points = parts[cone]["points"]
		info["kind"] = "heat"
		info["penetrator"] = cone
		var radius = biggest(cone_points, 1)
		info["width_mm"] = 2 * radius
		var wide_x = -INF
		for p in cone_points:
			if p[1] == radius:
				wide_x = max(wide_x, p[0])
		info["standoff_mm"] = max(0.0, front - wide_x)
		if wide_x < (smallest(cone_points, 0) + biggest(cone_points, 0)) / 2:
			info["problems"].append("The copper cone has to open towards the tip")
		return

	# the densest hard part goes through the armour, but not if it is only a small piece
	var best = null
	for i in range(parts.size()):
		if not HARD_MATERIALS.has(parts[i]["material"]) or info["masses"][i] < 0.15 * info["mass_kg"]:
			continue
		if best == null:
			best = i
			continue
		var density = part_density(parts[i]["material"])
		var best_density = part_density(parts[best]["material"])
		if density > best_density or (density == best_density and info["masses"][i] > info["masses"][best]):
			best = i
	if best == null:
		info["problems"].append("Nothing here is hard enough to go through armour, use armour steel, tungsten or uranium")
		return
	var points = parts[best]["points"]
	var material = parts[best]["material"]
	info["penetrator"] = best
	info["width_mm"] = 2.0 * biggest(points, 1)
	# length of a cylinder with the same width and volume
	info["working_mm"] = info["volumes"][best] * 1e9 / (PI / 4 * info["width_mm"] * info["width_mm"])
	var slim = info["working_mm"] / info["width_mm"]
	if slim >= 6:
		info["kind"] = "rod"
		if slim > 35:
			info["warnings"].append("A rod this thin would probably bend or break")
		if material == "tungsten_carbide":
			info["warnings"].append("Tungsten carbide is brittle, a real rod would probably break")
		return
	if material != "armour_steel":
		info["kind"] = "HVAP"
		if slim < 2.3 or slim > 3.4 or material != "tungsten_carbide":
			info["warnings"].append("Different from the tested tungsten cores, so this is more of a guess")
	else:
		info["kind"] = "AP"
		# a softer metal part in front of the hard one is a cap
		for i in range(parts.size()):
			var other = parts[i]["material"]
			if HARD_MATERIALS.has(other) or EXTRA_DENSITIES.has(other) or info["masses"][i] < 0.02 * info["mass_kg"]:
				continue
			if part_density(other) > 5000 and biggest(parts[i]["points"], 0) > biggest(points, 0):
				info["kind"] = "APC"
		if slim < 2 or slim > 3.1:
			info["warnings"].append("Longer or shorter than the tested shells, so this is more of a guess")
		if info["masses"][best] < 0.7 * info["mass_kg"] or explosive > 0.1 * info["volumes"][best]:
			info["warnings"].append("A hollow shell breaks more easily, but only its lower weight is counted")

# make the ammo for Simulator.simulate(), info comes from inspect_shell
static func drawn_ammo(drawing, info):
	var material = drawing["parts"][info["penetrator"]]["material"]
	var v = drawing["velocity"]
	var width = info["width_mm"]
	if info["kind"] == "rod":
		var rod_name = HARD_MATERIALS[material]
		var rod = Simulator.make_rod(info["working_mm"], width, part_density(material), rod_name,
				500.0 if rod_name == "steel" else null)
		# a rod with fins has about as much drag as a shell 1.6 times wider
		return Simulator.make_ammo(v, 1.6 * width, info["mass_kg"], rod, 1.0, "G7")
	if info["kind"] == "heat":
		# same as in designer.gd
		var size = width / 81.3 * drawing["build_quality"] / 100
		var jet = Heat.make_jet(859.05 * size, 114.1 * size, 1.3 * width)
		return Simulator.make_ammo(v, info["calibre_mm"], info["mass_kg"],
				Simulator.make_warhead(jet, info["standoff_mm"]), info["drag"])
	# only the core of a HVAP shell goes in, the others stay in one piece
	var mass = info["masses"][info["penetrator"]] if info["kind"] == "HVAP" else info["mass_kg"]
	return Simulator.make_ammo(v, info["calibre_mm"], info["mass_kg"],
			ApLimit.make_shell(info["kind"], width, mass), info["drag"])

# direction of the shot in the drawing, and how much longer the real way is when the target is turned
static func shot_direction(up_deg, side_deg):
	var x = cos(deg_to_rad(up_deg)) * cos(deg_to_rad(side_deg))
	var y = sin(deg_to_rad(up_deg))
	var flat = sqrt(x * x + y * y)
	return [[x / flat, y / flat], flat]

# make the layers for Simulator.simulate() by following the shot through the drawing
# it goes through the point aim, up_deg is above 0 when it flies upwards
# note: only the middle of the shell is followed, so edges and small holes don't matter
static func drawn_layers(drawing, aim, up_deg = 0.0, side_deg = 0.0):
	var shot = shot_direction(up_deg, side_deg)
	var flat = shot[1]
	var layers = []
	var last_end = 0.0
	for piece in cut_parts(drawing["parts"], aim, shot[0]):
		var part = drawing["parts"][piece["part"]]
		if part["material"] == "empty":
			continue
		var angle = min(85.0, rad_to_deg(acos(min(1.0, piece["cos"] * flat))))
		var cos_angle = cos(deg_to_rad(angle))
		if not layers.is_empty():
			layers[-1]["gap_behind_mm"] = (piece["start"] - last_end) / flat * layers[-1]["cos"]
		var layer = Simulator.make_layer(part["material"], (piece["end"] - piece["start"]) / flat * cos_angle)
		if part["material"] == "armour_steel":
			layer["bhn"] = part.get("bhn", 260.0)
			layer["cast"] = part.get("cast", false)
		# the simulator uses this angle instead of one slope for everything
		layer["angle"] = angle
		layer["cos"] = cos_angle
		# where it is in the drawing
		layer["part"] = piece["part"]
		layer["start_mm"] = piece["start"]
		layer["end_mm"] = piece["end"]
		layers.append(layer)
		last_end = piece["end"]
	return layers
