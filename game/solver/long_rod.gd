# Lanz-Odermatt equation for long rods (APFSDS), same as ml/armoursim/long_rod.py
# numbers and valid range from https://www.longrods.ch/perfeq.php
# units: mm, kg/m^3, m/s, degrees from the plate normal, Brinell hardness (bhn)
extends RefCounted

const ROD_MATERIALS = {
	"tungsten": {"a": 0.994, "c0": 134.5, "c1": -0.148},
	"du": {"a": 0.825, "c0": 90.0, "c1": -0.0849},
	"steel": {"a": 1.104, "c0": 9874.0, "k": 0.3598, "n": -0.2342},
}

# swap the cone shaped nose for a cylinder with the same volume
static func working_length(length, diameter, frustum_length = 0.0, frustum_tip_diameter = 0.0):
	var r = frustum_tip_diameter / float(diameter)
	return length - frustum_length * (1 - (1 + r + r * r) / 3)

# the s^2 part of the equation, in (km/s)^2
static func s_squared(material, rod_density, target_bhn, rod_bhn = null):
	var c = ROD_MATERIALS[material]
	if material == "steel":
		# for steel rods the hardness of the rod matters too
		if rod_bhn == null or rod_bhn < 200 or rod_bhn > 750:
			push_error("steel rods need rod_bhn between 200 and 750")
			return INF
		return c["c0"] * pow(target_bhn, c["k"]) * pow(rod_bhn, c["n"]) / rod_density
	return (c["c0"] + c["c1"] * target_bhn) * target_bhn / rod_density

# slowest impact (m/s) where the equation still works
static func min_velocity(material, rod_density, target_bhn, rod_bhn = null):
	return 1000 * sqrt(s_squared(material, rod_density, target_bhn, rod_bhn) / 1.5)

# line of sight thickness (mm) the rod can just get through
# note: multiply by cos(obliquity) to get the actual plate thickness
# outside the range the equation was made for it gives an error and returns 0
static func perforation_limit(material, length, diameter, rod_density, velocity, target_bhn,
		obliquity = 0.0, target_density = 7850.0, rod_bhn = null):
	if diameter <= 0 or length / float(diameter) < 4:
		push_error("working length / diameter must be at least 4")
		return 0.0
	if obliquity < 0 or obliquity > 75:
		push_error("obliquity must be 0-75 degrees")
		return 0.0
	if target_bhn < 150 or target_bhn > 500:
		push_error("target hardness must be 150-500 BHN")
		return 0.0
	if velocity < min_velocity(material, rod_density, target_bhn, rod_bhn):
		push_error("velocity is too low for the long-rod equation")
		return 0.0

	var s2 = s_squared(material, rod_density, target_bhn, rod_bhn)
	var length_part = ROD_MATERIALS[material]["a"] * length / tanh(0.283 + 0.0656 * length / diameter)
	var slope_part = pow(cos(deg_to_rad(obliquity)), -0.224)
	var density_part = sqrt(rod_density / target_density)
	var speed_part = exp(-s2 / pow(velocity / 1000.0, 2))
	return length_part * slope_part * density_part * speed_part
