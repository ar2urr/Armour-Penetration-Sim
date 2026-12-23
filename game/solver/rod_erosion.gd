# Alekseevskii-Tate model, same as ml/armoursim/rod_erosion.py
# the rod gets shorter and slower as it goes through the plate
# Lanz-Odermatt decides how deep it goes, this gives the length and speed that are left
extends RefCounted

const ROD_STRENGTH = 1.3e9  # Pa, tungsten, from Lanz & Odermatt (1992)

# speed of the bottom of the hole, from the pressure balance
# 0.5*rho_p*(v-u)^2 + strength = 0.5*rho_t*u^2 + resistance
static func hole_velocity(v, rod_density, target_density, rod_strength, resistance):
	if 0.5 * rod_density * v * v + rod_strength <= resistance:
		return 0.0  # rod can't push into the plate any more
	if 0.5 * target_density * v * v + resistance <= rod_strength:
		return v  # rod doesn't erode
	# solve the quadratic a*u^2 + b*u + c = 0
	var a = 0.5 * (rod_density - target_density)
	var b = -rod_density * v
	var c = 0.5 * rod_density * v * v + rod_strength - resistance
	if abs(a) < 1e-9:
		return -c / b
	return (-b - sqrt(b * b - 4 * a * c)) / (2 * a)

# step through the plate until the rod stops, is used up or comes out of the back
static func erode(length_mm, velocity, resistance, rod_density = 17500.0, target_density = 7850.0,
		rod_strength = ROD_STRENGTH, thickness_mm = INF, steps = 400):
	var length = length_mm / 1000.0
	var v = float(velocity)
	var depth = 0.0
	var time = 0.0
	var thickness = thickness_mm / 1000.0
	var dt = length / v / steps * 2
	var path = [{"depth_mm": 0.0, "length_mm": length_mm, "velocity": velocity, "time_us": 0.0}]
	for i in range(50 * steps - 1):
		# stop when the rod is used up or it reached the back of the plate
		if length <= 1e-3 * length_mm / 1000 or thickness - depth < 1e-9:
			break
		var u = hole_velocity(v, rod_density, target_density, rod_strength, resistance)
		if u <= 0:
			break
		var slowdown = rod_strength / (rod_density * length)
		if u >= v:
			slowdown = (0.5 * target_density * v * v + resistance) / (rod_density * length)
		# make the last step shorter so it ends exactly at the back of the plate
		var step = dt
		if depth + u * step > thickness:
			step = (thickness - depth) / u
		depth += u * step
		length = max(length - (v - u) * step, 0.0)
		v = max(v - slowdown * step, 0.0)
		time += step
		path.append({"depth_mm": depth * 1000, "length_mm": length * 1000, "velocity": v, "time_us": time * 1e6})
		if v == 0 or length == 0:
			break
	return path

# find the plate resistance (Pa) where the rod goes exactly depth_mm deep
# deeper than wanted -> needs more resistance, so keep halving the range
static func resistance_for_depth(depth_mm, length_mm, velocity, rod_density = 17500.0,
		target_density = 7850.0, rod_strength = ROD_STRENGTH):
	var low = 0.0
	var high = 0.5 * rod_density * velocity * velocity + rod_strength
	for i in range(20):
		var mid = (low + high) / 2
		var path = erode(length_mm, velocity, mid, rod_density, target_density, rod_strength)
		if path[-1]["depth_mm"] > depth_mm:
			low = mid
		else:
			high = mid
	return (low + high) / 2
