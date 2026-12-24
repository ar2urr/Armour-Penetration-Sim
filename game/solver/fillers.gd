# the explosives from game/data/fillers.csv
# same as ml/armoursim/fillers.py
extends RefCounted

# explosives and real rounds, made from the csv files
static var fillers = preload("res://data/rounds.json").data["fillers"]

# filling starts at the same 20 C as the armour in impact.py
const START_C = 20.0
# steel of the shell, J/kg/K, handbook value
const STEEL_HEAT = 450.0
# share of the stop that ends up as heat in the filling, through the steel
# note: a guess. the hole temperature in impact.py is the armour skin, not the filling
const FILL_SHARE = 0.20
# stored ammo is treated as TNT when the tank's own filling is not known
# note: a guess
const STORED_C = 475.0
# a fuel fire is about this hot, and the ammo only gets part of the way there each shot
# note: both numbers are guesses
const FIRE_C = 800.0
const FIRE_SHARE = 0.25

# how hard the hit is: faster is harder, and a thicker plate stops the shell harder
# note: the 0.55 and 0.45 are guesses
static func hit_hardness(velocity, worth_mm, calibre_mm):
	var share = min(1.0, worth_mm / max(calibre_mm, 1.0))
	return velocity * (0.55 + 0.45 * share)

# temperature (C) of the filling after the hit
# the filling is inside the steel, so it only gets a share of the heat from the stop
static func filling_temperature(velocity):
	return START_C + FILL_SHARE * velocity * velocity / (2 * STEEL_HEAT)

# stored ammo while a fire is burning
static func heat_ammo(ammo_c):
	return ammo_c + FIRE_SHARE * (FIRE_C - ammo_c)

# why a filling in an AP shell goes off on the armour, or null if it stays in one piece
# wax keeps a sensitive filling from going off on the hit, the same way real shells did
static func fill_why(burst, velocity, worth_mm, calibre_mm):
	if not burst.get("waxed", false) and hit_hardness(velocity, worth_mm, calibre_mm) >= burst["impact_speed"]:
		return "impact"
	if burst["explosion_c"] != null and filling_temperature(velocity) >= burst["explosion_c"]:
		return "heat"
	return null
