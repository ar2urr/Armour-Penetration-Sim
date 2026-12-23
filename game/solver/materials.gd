# all the materials a plate can be made of, same as ml/armoursim/materials.py
extends RefCounted

static var materials = preload("res://data/materials.json").data

# pressure (GPa) needed to push a hole open, from the strength and stiffness (Tate 1986)
static func hole_resistance(material):
	var m = materials[material]
	return m["strength_gpa"] * (2 / 3.0 + log(0.57 * m["stiffness_gpa"] / m["strength_gpa"]))

# mm of armour steel that stop a shell as well as 1 mm of this material
static func shell_factor(material):
	if materials[material].has("shell_factor"):
		# glass is from tests, for ceramics it is a guess
		return materials[material]["shell_factor"]
	return hole_resistance(material) / hole_resistance("armour_steel")

# same but only for the resistance against long rods
static func rod_factor(material):
	if materials[material].has("rod_resistance_gpa"):
		return materials[material]["rod_resistance_gpa"] / hole_resistance("armour_steel")
	return hole_resistance(material) / hole_resistance("armour_steel")

# speed (m/s) a shell needs to go depth_mm deep into thick concrete
# Forrestal et al. (1993), tested with real 76 mm AP shells
static func concrete_velocity(depth_mm, diameter_mm, mass_kg, concrete_mpa, density = 2300.0, nose = 1.5):
	var a = diameter_mm / 2000.0
	var depth = depth_mm / 1000.0
	# nose = radius of the nose curve in calibres, 1.5 is a normal AP shell
	var n = (8 * nose - 1) / (24 * nose * nose)
	# strength is higher than in a normal compression test
	var strength = 82.6 * pow(concrete_mpa, -0.544) * concrete_mpa * 1e6
	var v2_crater = 4 * PI * pow(a, 3) * strength / mass_kg
	if depth <= 4 * a:
		# still inside the crater at the front
		return sqrt(v2_crater) * depth / (4 * a)
	var v2_tunnel = strength / (n * density) * (exp(2 * PI * a * a * density * n * (depth - 4 * a) / mass_kg) - 1)
	return sqrt(v2_tunnel * (1 + 4 * PI * pow(a, 3) * n * density / mass_kg) + v2_crater)

# a wall breaks out at the back, so the shell needs less depth than the full thickness (NDRC formulas)
static func wall_depth(thickness_mm, diameter_mm):
	var t = thickness_mm / float(diameter_mm)
	if t < 3:
		return diameter_mm * (3.19 - sqrt(3.19 * 3.19 - 4 * 0.718 * t)) / (2 * 0.718)
	return diameter_mm * (t - 1.32) / 1.24

# speed (m/s) a shell needs to go depth_mm deep into soil, rock, ice or wood
# Young's equations from Sandia (SAND97-2426), they use pounds, inches and feet
static func ground_velocity(depth_mm, diameter_mm, mass_kg, material):
	var m = materials[material]
	var weight = mass_kg / 0.45359
	var area = PI / 4 * pow(diameter_mm / 25.4, 2)
	var depth = depth_mm / 304.8
	var nose = 0.76  # normal AP shell
	var k
	var k_slow
	if m.get("ice", false):
		k = 0.000234 * pow(weight / area, 0.6) * log(50 + 0.06 * weight * weight)
		k_slow = k * 0.04 / 0.000234
	else:
		# light shells don't go as deep
		var light = min(1.0, 0.2 * pow(weight, 0.4))
		if m["hard"]:
			light = min(1.0, 0.4 * pow(weight, 0.15))
		k = 0.00178 * pow(weight / area, 0.7) * light
		k_slow = k * 0.3 / 0.00178
	var v = 100 + depth / (k * m["s_number"] * nose)
	if v < 200:
		# there is a different equation for slow shells
		v = sqrt((exp(depth / (k_slow * m["s_number"] * nose)) - 1) / 2e-5)
	return v * 0.3048
