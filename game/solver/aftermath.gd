# what comes out of the back of the plate, same as ml/armoursim/aftermath.py
extends RefCounted

# speed left after the plate (Recht-Ipson energy balance)
# plug_mass_kg is for when a disc of the plate gets pushed out with the shell
static func residual_velocity(velocity, limit_velocity, mass_kg = 1.0, plug_mass_kg = 0.0):
	if velocity <= limit_velocity:
		return 0.0
	return mass_kg / (mass_kg + plug_mass_kg) * sqrt(velocity * velocity - limit_velocity * limit_velocity)

# mass (kg) of a disc as wide as the shell, steel if no density is given
static func plug_mass(diameter_mm, thickness_mm, density = 7850.0):
	return density * PI / 4 * pow(diameter_mm / 1000.0, 2) * thickness_mm / 1000.0

static func fragment_energy(fragment):
	return 0.5 * fragment["mass_kg"] * fragment["velocity"] * fragment["velocity"]

# make random fragments behind the plate
# note: the sizes and angles here are realistic guesses, they are not fitted to test data
static func debris(rng, diameter_mm, thickness_mm, residual_v, max_energy_j, mean_mass_g = 5.0,
		cone_deg = 25.0, plate_share = 0.3, max_fragments = 400, density = 7850.0):
	if residual_v <= 0 or max_energy_j <= 0:
		return []
	# part of the material from the hole turns into fragments
	var total_mass = plate_share * plug_mass(diameter_mm, thickness_mm, density)
	var fragments = []
	var used_mass = 0.0
	while used_mass < total_mass and fragments.size() < max_fragments:
		# Mott distribution: many small fragments and a few big ones
		var mass = mean_mass_g / 1000.0 / 2 * pow(log(1 - rng.randf()), 2)
		mass = min(mass, total_mass - used_mass)
		used_mass += mass
		# fragments further from the middle are slower
		var angle = min(abs(rng.randfn(0.0, cone_deg)), 85.0)
		var velocity = residual_v * cos(deg_to_rad(angle)) * rng.randf_range(0.4, 1.0)
		if mass > 0:
			fragments.append({"mass_kg": mass, "velocity": velocity, "angle_deg": angle,
					"azimuth_deg": rng.randf_range(0.0, 360.0)})
	# slow them all down if they have more energy than the shell lost
	var energy = 0.0
	for f in fragments:
		energy += fragment_energy(f)
	if energy > max_energy_j:
		for f in fragments:
			f["velocity"] *= sqrt(max_energy_j / energy)
	return fragments
