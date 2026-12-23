# shell flight with gravity and drag that depends on the mach number, same as ml/armoursim/flight.py
extends RefCounted

const GRAVITY = 9.80665

static var drag_tables = preload("res://data/drag_tables.json").data

# look up the drag in the G1 or G7 table, straight line between the points
static func drag_coefficient(mach, table = "G1"):
	var machs = drag_tables[table]["mach"]
	var cds = drag_tables[table]["cd"]
	if mach >= machs[-1]:
		return cds[-1]
	var i = 1
	while machs[i] <= mach:
		i += 1
	var part = (mach - machs[i - 1]) / (machs[i] - machs[i - 1])
	return cds[i - 1] + part * (cds[i] - cds[i - 1])

# how height, vx, vy and time change for each metre forward
static func flight_change(state, k, table, sound_speed):
	var vx = state[1]
	var vy = state[2]
	var v = sqrt(vx * vx + vy * vy)
	var drag = k * drag_coefficient(v / sound_speed, table) * v
	return [vy / vx, -drag, -drag * vy / vx - GRAVITY / vx, 1 / vx]

static func add_step(state, change, step):
	var new_state = []
	for i in range(4):
		new_state.append(state[i] + step * change[i])
	return new_state

# fly the shell to range_m in steps of about 25 m (runge-kutta 4)
static func fly(velocity, elevation, range_m, k, table, sound_speed):
	var state = [0.0, velocity * cos(elevation), velocity * sin(elevation), 0.0]
	var n_steps = max(1, ceil(range_m / 25.0))
	var step = range_m / float(n_steps)
	for i in range(n_steps):
		var k1 = flight_change(state, k, table, sound_speed)
		var k2 = flight_change(add_step(state, k1, step / 2), k, table, sound_speed)
		var k3 = flight_change(add_step(state, k2, step / 2), k, table, sound_speed)
		var k4 = flight_change(add_step(state, k3, step), k, table, sound_speed)
		# weighted average of the 4 slopes
		var change = []
		for j in range(4):
			change.append((k1[j] + 2 * k2[j] + 2 * k3[j] + k4[j]) / 6)
		state = add_step(state, change, step)
	return state

# aim at a target on the same level as the gun and return how the shell arrives
# note: this is for direct fire, not for artillery
static func impact_at(muzzle_velocity, range_m, diameter_mm, mass_kg, form_factor = 1.0, table = "G1",
		air_density = 1.225, sound_speed = 340.3):
	if range_m <= 0:
		return {"velocity": muzzle_velocity, "fall_angle_deg": 0.0, "time_s": 0.0, "elevation_deg": 0.0}
	var k = air_density * form_factor * PI * pow(diameter_mm / 1000.0, 2) / 8 / mass_kg
	# aim, see how much it misses by and correct the elevation
	var elevation = 0.0
	for i in range(8):
		var miss = fly(muzzle_velocity, elevation, range_m, k, table, sound_speed)[0]
		if abs(miss) < 1e-4:
			break
		elevation -= miss / range_m
	var end = fly(muzzle_velocity, elevation, range_m, k, table, sound_speed)
	var vx = end[1]
	var vy = end[2]
	return {
		"velocity": sqrt(vx * vx + vy * vy),
		"fall_angle_deg": rad_to_deg(atan2(-vy, vx)),
		"time_s": end[3],
		"elevation_deg": rad_to_deg(elevation),
	}

# angle between the shell and the plate normal
# plate_slope_deg = how far the plate leans back, side_angle_deg = how far the target is turned
static func impact_obliquity(plate_slope_deg, side_angle_deg = 0.0, fall_angle_deg = 0.0):
	var slope = deg_to_rad(plate_slope_deg)
	var side = deg_to_rad(side_angle_deg)
	var fall = deg_to_rad(fall_angle_deg)
	var c = cos(fall) * cos(slope) * cos(side) + sin(fall) * sin(slope)
	return rad_to_deg(acos(clamp(c, -1.0, 1.0)))
