# turns your own shell and armour designs into something the simulator can fire
# weight comes from the shape, so a longer shell is also a heavier one
# same as ml/armoursim/designer.py
extends RefCounted

const ApLimit = preload("res://solver/ap_limit.gd")
const Blast = preload("res://solver/blast.gd")
const Flight = preload("res://solver/flight.gd")
const Heat = preload("res://solver/heat.gd")
const LongRod = preload("res://solver/long_rod.gd")
const Materials = preload("res://solver/materials.gd")
const Simulator = preload("res://solver/simulator.gd")

# ready made shells and armour
static var designs = preload("res://data/designs.json").data
# explosives and real rounds, made from the csv files
static var rounds_file = preload("res://data/rounds.json").data

const ROD_DENSITIES = {"tungsten": 17500.0, "du": 18600.0, "steel": 7850.0}
const STEEL_DENSITY = 7850.0
const CORE_DENSITY = 15010.0  # tungsten carbide
const CARRIER_DENSITY = 2700.0  # aluminium body around the core
# HEAT shells are mostly explosive and empty space, this gives about 10 kg for a 105 mm one
const HEAT_DENSITY = 2800.0
# sabot weight compared to the rod
# note: this is a typical value, it is only used for the gun energy
const SABOT_SHARE = 0.7
# the strongest real tank guns give about this much energy for their size (J per m^3 of calibre^3)
const STRONGEST_GUN = 8e9
const NORMAL_GUN = 6e9

# the values that are missing in a design are taken from here
static func full_design(design):
	return designs["default_shell"].merged(design, true)

# volume (m^3) of a pointed shell, length is in calibres
# the nose is a curve with a radius of 1.5 calibres, like a normal AP shell
static func shell_volume(diameter_mm, length_calibres, steps = 100):
	var nose = sqrt(1.5 - 0.25)
	var volume = PI / 4 * (length_calibres - nose)
	# cut the nose into thin slices and add them up
	for i in range(steps):
		var x = (i + 0.5) / steps * nose
		var radius = sqrt(1.5 * 1.5 - (nose - x) * (nose - x)) - 1
		volume += PI * radius * radius * nose / steps
	return volume * pow(diameter_mm / 1000.0, 3)

# weights (kg): the part that goes through the armour, everything that flies, everything in the barrel
static func shell_masses(design):
	var d = design["calibre_mm"]
	# real shells were weighed, so nothing has to be calculated
	var known = design.get("mass_kg")
	if design["type"] == "rod":
		var rod = ROD_DENSITIES[design["rod_material"]] * PI / 4 * pow(design["rod_diameter_mm"] / 1000.0, 2)
		rod *= LongRod.working_length(design["rod_length_mm"], design["rod_diameter_mm"], 2 * design["rod_diameter_mm"]) / 1000.0
		return [rod, rod, rod * (1 + SABOT_SHARE)]
	if known != null and design["type"] != "HVAP":
		return [known, known, known]
	if design["type"] == "heat":
		var heat = HEAT_DENSITY * PI / 4 * pow(d / 1000.0, 3) * design["length_calibres"]
		return [heat, heat, heat]
	var whole = shell_volume(d, design["length_calibres"])
	if design["type"] == "HVAP":
		var core = shell_volume(design["core_diameter_mm"], design["core_length_calibres"])
		var mass = known if known != null else core * CORE_DENSITY + max(0.0, whole - core) * CARRIER_DENSITY
		return [core * CORE_DENSITY, mass, mass]
	return [whole * STEEL_DENSITY, whole * STEEL_DENSITY, whole * STEEL_DENSITY]

# things that make the design impossible
static func design_problems(design):
	var problems = []
	var d = design["calibre_mm"]
	if design["type"] == "rod":
		if design["rod_diameter_mm"] > 0.6 * d:
			problems.append("The rod is too thick for this gun")
		if design["rod_length_mm"] < 6 * design["rod_diameter_mm"]:
			problems.append("The rod has to be at least 6 times longer than it is thick")
	elif design["type"] == "heat":
		if design["cone_mm"] > 0.95 * d:
			problems.append("The cone doesn't fit inside the shell")
	elif design["type"] == "HVAP":
		if design["core_diameter_mm"] > 0.8 * d:
			problems.append("The core is too thick for this shell")
		if design["core_diameter_mm"] * design["core_length_calibres"] > d * design["length_calibres"]:
			problems.append("The core is longer than the shell")
	return problems

# energy (J) the gun needs
static func muzzle_energy(design):
	return 0.5 * shell_masses(design)[2] * design["velocity"] * design["velocity"]

# speed (m/s) that a normal tank gun of this size could give
static func normal_speed(design):
	return sqrt(2 * NORMAL_GUN * pow(design["calibre_mm"] / 1000.0, 3) / shell_masses(design)[2])

# things that work in the simulator but are not very realistic
static func design_warnings(design):
	var warnings = []
	if muzzle_energy(design) > STRONGEST_GUN * pow(design["calibre_mm"] / 1000.0, 3):
		warnings.append("Faster than any real tank gun this size could fire it")
	if design["type"] == "rod":
		if design["rod_length_mm"] > 35 * design["rod_diameter_mm"]:
			warnings.append("A rod this thin would probably bend or break")
	elif design["type"] in ["AP", "APC"]:
		if design["length_calibres"] < 2.5 or design["length_calibres"] > 3.6:
			warnings.append("The tested shells were about 3 calibres long, so this is more of a guess")
	elif design["type"] == "HVAP":
		if design["core_length_calibres"] < 2.7 or design["core_length_calibres"] > 3.8:
			warnings.append("The tested cores were about 3.3 calibres long, so this is more of a guess")
	return warnings

# the explosive inside, null if there isn't any
static func make_burst(design):
	var filler_kg = design.get("filler_kg", 0.0)
	if filler_kg <= 0:
		return null
	var filler = rounds_file["fillers"][design.get("filler", "tnt")]
	# whether it goes off on the armour is decided at the hit, from the speed and the plate
	var waxed = design.get("waxed", false)
	return {"filler_kg": filler_kg, "tnt_kg": filler_kg * filler["tnt"], "gurney": filler["gurney"],
			"case_kg": max(shell_masses(design)[1] - filler_kg, 0.3 * filler_kg), "early": false,
			"waxed": waxed, "impact_speed": filler["impact_speed"], "explosion_c": filler["explosion_c"],
			"filler": design.get("filler", "tnt")}

# make the ammo for Simulator.simulate()
static func design_ammo(design):
	var ammo = shell_ammo(design)
	var burst = make_burst(design)
	if burst != null:
		ammo["burst"] = burst
	# reactive armour looks at these two: the size of the gun, and if there is a small charge in front of the main one
	ammo["gun_mm"] = design["calibre_mm"]
	ammo["tandem"] = design.get("tandem", false)
	return ammo

static func shell_ammo(design):
	var d = design["calibre_mm"]
	var masses = shell_masses(design)
	# measured: 88 mm shell with a windshield and the M79 without one
	var form_factor = 0.56 if design["windshield"] else 1.05
	if design["type"] == "rod":
		# a rod with fins has about as much drag as a shell 1.6 times wider
		var width = design["rod_diameter_mm"]
		var length = LongRod.working_length(design["rod_length_mm"], width, 2 * width)
		var bhn = 500.0 if design["rod_material"] == "steel" else null
		var rod = Simulator.make_rod(length, width, ROD_DENSITIES[design["rod_material"]], design["rod_material"], bhn)
		return Simulator.make_ammo(design["velocity"], 1.6 * width, masses[1], rod, 1.0, "G7")
	if design["type"] == "heat":
		# bigger cone -> everything about the jet gets bigger by the same amount
		# the tested one was 81.3 mm wide and made very carefully
		var size = design["cone_mm"] / 81.3 * design["build_quality"] / 100
		var jet = Heat.make_jet(859.05 * size, 114.1 * size, 1.3 * design["cone_mm"])
		return Simulator.make_ammo(design["velocity"], d, masses[1], Simulator.make_warhead(jet, design["standoff_mm"]), 1.05)
	var offset = design.get("offset", 0.0)
	var shell
	if design["type"] == "HVAP":
		shell = ApLimit.make_shell("HVAP", design["core_diameter_mm"], masses[0], offset)
	elif design["type"] in ["HE", "HESH"]:
		shell = {"type": design["type"], "diameter_mm": d, "mass_kg": masses[1]}
	else:
		shell = ApLimit.make_shell(design["type"], d, masses[1], offset)
	# shells that lose a sabot are smaller when they fly
	return Simulator.make_ammo(design["velocity"], design.get("flight_mm", d), masses[1], shell, form_factor)

# mm of armour steel an average shot gets through when it hits straight on
static func steel_penetration(ammo, range_m = 0.0):
	var p = ammo["penetrator"]
	if p["type"] == "heat":
		return Heat.heat_penetration(p["jet"], p["standoff_mm"])
	if p["type"] == "HE":
		return Blast.blast_depth(ammo["burst"]["tnt_kg"])
	if p["type"] == "HESH":
		return Blast.squash_depth(p["diameter_mm"])
	var v = Flight.impact_at(ammo["muzzle_velocity"], range_m, ammo["calibre_mm"], ammo["mass_kg"],
			ammo["form_factor"], ammo["drag_table"])["velocity"]
	if p["type"] == "rod":
		if v < LongRod.min_velocity(p["material"], p["density"], 260.0, p["bhn"]):
			return 0.0
		return LongRod.perforation_limit(p["material"], p["length_mm"], p["diameter_mm"], p["density"], v,
				260.0, 0.0, 7850.0, p["bhn"])
	return ApLimit.penetration(p, v)

# make the layers for Simulator.simulate()
static func design_layers(armour):
	var layers = []
	for row in armour["layers"]:
		var layer = Simulator.make_layer(row["material"], row["thickness_mm"], row["gap_mm"])
		if row["material"] == "armour_steel":
			layer["bhn"] = row["bhn"]
			layer["cast"] = row["cast"]
		layers.append(layer)
	return layers

# weight (kg) of one square metre of the armour
static func armour_weight(armour):
	var weight = 0.0
	for row in armour["layers"]:
		weight += Materials.materials[row["material"]]["density"] * row["thickness_mm"] / 1000.0
	return weight
