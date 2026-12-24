# what an explosion does: pressure, pieces of the shell and pieces of the armour
# same as ml/armoursim/blast.py, see there for where the numbers come from
extends RefCounted

# mm between an explosion and things on the outside that it breaks, for 1 kg of TNT
const BREAK_REACH = {"track": 600.0, "wheel": 500.0, "gun": 300.0, "fuel": 700.0, "electronics": 1200.0}
# free space (m^3) for a target without a "volume_m3", like the test stands
const ROOM_VOLUME = 8.0
# pressure (kPa) that wounds, wounds badly and kills or knocks out
const SHOCK_LIMITS = [100.0, 500.0, 1000.0]
const ROOM_LIMITS = [100.0, 200.0, 400.0]

# steel (mm) that an explosion right on top of it breaks through
static func blast_depth(tnt_kg):
	return 22.0 * pow(tnt_kg, 1 / 3.0)

# steel (mm) where a squashed charge (HESH) still breaks pieces off the back
static func squash_depth(calibre_mm):
	return 1.3 * calibre_mm

# highest pressure (kPa) of the shock wave in open air (Sadovsky's formula)
static func shock_pressure(tnt_kg, distance_mm):
	var z = max(distance_mm / 1000.0, 0.05) / pow(tnt_kg, 1 / 3.0)
	return 84 / z + 270 / (z * z) + 700 / (z * z * z)

# pressure (kPa) of the hot gas that can't get out of a closed room
static func room_pressure(tnt_kg, volume_m3 = ROOM_VOLUME):
	return 2250 * pow(tnt_kg / volume_m3, 0.72)

# 0 fine, 1 wounded, 2 badly wounded, 3 out of action
static func blast_wound(tnt_kg, distance_mm, volume_m3 = ROOM_VOLUME):
	var shock = shock_pressure(tnt_kg, distance_mm)
	var room = room_pressure(tnt_kg, volume_m3)
	return max(SHOCK_LIMITS.filter(func(limit): return shock >= limit).size(), ROOM_LIMITS.filter(func(limit): return room >= limit).size())

# speed (m/s) of the pieces of a shell (Gurney equation for a tube)
static func piece_speed(burst):
	var share = burst["filler_kg"] / burst["case_kg"]
	return burst["gurney"] * sqrt(share / (1 + share / 2))

# average weight (kg) of the pieces: thick walls break into bigger ones (Mott)
static func piece_mass(burst, calibre_mm):
	var hole = burst["filler_kg"] / 1600.0
	var wall = calibre_mm / 2.0 * (1 - sqrt(hole / (hole + burst["case_kg"] / 7850.0)))
	return 3.2e-6 * pow(wall, 5 / 3.0) * pow(calibre_mm, 2 / 3.0)

# pieces of a shell that goes off while it still flies forward, they go everywhere
static func shell_pieces(rng, burst, calibre_mm, velocity, most = 80):
	var average = piece_mass(burst, calibre_mm)
	var speed = piece_speed(burst)
	var pieces = []
	for i in range(int(min(most, max(10, burst["case_kg"] / average)))):
		# Mott distribution, but nothing heavier than a third of the shell
		var mass = min(average / 2 * pow(log(1 - rng.randf()), 2), burst["case_kg"] / 3)
		var forward = rng.randf_range(-1, 1)
		var around = rng.randf_range(0, 360)
		var own = speed * rng.randf_range(0.7, 1.0)
		var along = own * forward + velocity
		var side = own * sqrt(1 - forward * forward)
		pieces.append({"mass_kg": mass, "velocity": sqrt(along * along + side * side),
				"angle_deg": rad_to_deg(atan2(side, along)), "azimuth_deg": around})
	return pieces
