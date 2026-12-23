# what happens to the material when it gets hit, same as ml/armoursim/impact.py
# pressure, compression, heat, melting and breaking
extends RefCounted

const Materials = preload("res://solver/materials.gd")

# pressure (Pa) behind a shock wave that moves the material at speed u
static func shock_pressure(m, u):
	return m["density"] * (m["c0"] + m["s"] * u) * u

# speed of the material right after the hit
# the pressure has to be the same on both sides, so keep halving the range until it is
static func contact_velocity(target, projectile, velocity):
	var low = 0.0
	var high = float(velocity)
	for i in range(30):
		var mid = (low + high) / 2
		if shock_pressure(target, mid) < shock_pressure(projectile, velocity - mid):
			low = mid
		else:
			high = mid
	return (low + high) / 2

# temperature (K) while it is compressed and after the pressure is gone
static func shock_temperatures(m, u, steps = 50):
	var compression = u / (m["c0"] + m["s"] * u)
	# everything starts at 20 C, except ice and frozen soil
	var temperature = m.get("start_c", 20) + 273.15
	var step = compression / steps
	var last_p = 0.0
	for i in range(steps):
		# go up the shock curve in small steps, pressure is divided by the density here
		var c = (i + 1) * step
		var p = m["c0"] * m["c0"] * c / pow(1 - m["s"] * c, 2)
		var middle = c - step / 2
		temperature += temperature * m["gamma"] * step
		temperature += (middle * (p - last_p) - (p + last_p) / 2 * step) / (2 * m["heat_capacity"])
		last_p = p
	return [temperature, temperature * exp(-m["gamma"] * compression)]

# melting takes extra heat, so the temperature stops at the melting point until it is all melted
static func melt(m, temperature):
	var melt_temperature = m["melt_c"] + 273.15
	if temperature <= melt_temperature:
		return [temperature, 0.0]
	var extra = (temperature - melt_temperature) * m["heat_capacity"] / (m["melt_heat_kj"] * 1000)
	if extra < 1:
		return [melt_temperature, extra]
	return [melt_temperature + (extra - 1) * m["melt_heat_kj"] * 1000 / m["heat_capacity"], 1.0]

# how it breaks, from toughness / strength (a big number means cracks can't spread easily)
# note: the limits 0.02 and 0.06 are my choice, they are not from a test
static func breakage_type(m):
	if m.has("breakage"):
		return m["breakage"]
	if m["toughness"] == 0:
		return "crumbles"
	var ratio = m["toughness"] / 1000.0 / m["strength_gpa"]
	if m["group"] in ["ceramic", "ground"] or ratio < 0.02:
		return "shatters"
	if m["group"] == "composite":
		return "splits into layers"
	if ratio < 0.06:
		return "cracks"
	return "bends and tears"

# average size (mm) of the broken pieces (Grady 1988)
static func fragment_size(m, velocity, diameter_mm):
	var stretch_rate = velocity / (diameter_mm / 1000.0)
	if m["toughness"] == 0 or stretch_rate <= 0:
		return 0.0
	var size
	if breakage_type(m) == "bends and tears":
		size = sqrt(8 * m["strength_gpa"] * 1e9 * 0.15 / (m["density"] * stretch_rate * stretch_rate))
	else:
		size = pow(sqrt(24.0) * m["toughness"] * 1e6 / (m["density"] * m["c0"] * stretch_rate), 2 / 3.0)
	return size * 1000

# everything that happens to one layer
# velocity is the speed straight into the plate, hole_speed is how fast the hole gets deeper
static func impact_response(material, projectile, velocity, hole_speed, thickness_mm, diameter_mm):
	var m = Materials.materials[material]
	var u = contact_velocity(m, Materials.materials[projectile], velocity)
	var pressure = shock_pressure(m, u) / 1e9
	var temperatures = shock_temperatures(m, u)
	# making the hole heats the material around it, about 90% of the work turns into heat
	var resistance = Materials.rod_factor(material) * Materials.hole_resistance("armour_steel")
	var hole = temperatures[1] + 0.9 * resistance * 1e9 / (m["density"] * m["heat_capacity"])
	var melted = melt(m, hole)
	# highest pressure where it still springs back
	var poisson = m["poisson"]
	var elastic_limit = m["strength_gpa"]
	if m["group"] != "ceramic":
		# for ceramics the strength is already measured in a shock test
		elastic_limit *= (1 - poisson) / (1 - 2 * poisson)
	# the shock gets weaker as it spreads out through the plate
	var back_pressure = pressure * min(1.0, diameter_mm / 2.0 / thickness_mm)
	var breakage = breakage_type(m)
	var broken_radius = diameter_mm / 2.0
	if breakage == "shatters":
		# brittle materials break in a wide cone
		broken_radius += thickness_mm * tan(deg_to_rad(65))
	return {
		"material": material,
		"shock_pressure_gpa": pressure,
		"hole_pressure_gpa": 0.5 * m["density"] * hole_speed * hole_speed / 1e9 + resistance,
		"compression_percent": 100 * u / (m["c0"] + m["s"] * u),
		"shock_temperature_c": temperatures[0] - 273.15,
		"after_shock_temperature_c": temperatures[1] - 273.15,
		"hole_temperature_c": melted[0] - 273.15,
		"melted_percent": 100 * melted[1],
		"heat_effect": m["heat_effect"] if melted[1] > 0 else "none",
		"stiffness_gpa": m["stiffness_gpa"],
		"elastic_stretch_percent": 100 * m["strength_gpa"] / m["stiffness_gpa"],
		"elastic_limit_gpa": elastic_limit,
		"springs_back": pressure < elastic_limit,
		"breakage": breakage,
		"fragment_size_mm": fragment_size(m, velocity, diameter_mm),
		"broken_radius_mm": broken_radius,
		"back_breaks_off": back_pressure > m["spall_gpa"],
	}
