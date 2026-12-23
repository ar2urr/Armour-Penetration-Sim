# V50 for AP, APC and HVAP shells, same as ml/armoursim/ap_limit.py
# V50 = the speed where half of the shots get through the plate
extends RefCounted

const Features = preload("res://solver/features.gd")

# made by ml/armoursim/calibrate.py
static var model = preload("res://data/ap_model.json").data

# type is "AP", "APC" or "HVAP" (for HVAP use the size and mass of the core)
# offset is a small correction for one exact shell, 0 if we have no data on it
static func make_shell(type, diameter_mm, mass_kg, offset = 0.0):
	return {"type": type, "diameter_mm": diameter_mm, "mass_kg": mass_kg, "offset": offset}

# one of the tested shells: M79, M339, T33 (AP), M61, M62, M82 (APC), M93, M304 (HVAP) ...
static func get_shell(shell_name):
	return model["shells"][shell_name].duplicate()

static func dot(a, b):
	var total = 0.0
	for i in range(a.size()):
		total += a[i] * b[i]
	return total

# godot doesn't have a normal distribution cdf, so use the erfc formula from Numerical Recipes
# (the error is below 0.00002%)
static func normal_cdf(z):
	var x = abs(z) / sqrt(2.0)
	var t = 1 / (1 + 0.5 * x)
	var coefs = [0.17087277, -0.82215223, 1.48851587, -1.13520398, 0.27886807,
			-0.18628806, 0.09678418, 0.37409196, 1.00002368, -1.26551223]
	var total = 0.0
	for c in coefs:
		total = total * t + c
	var tail = 0.5 * t * exp(-x * x + total)
	return tail if z < 0 else 1 - tail

# true if the shot is outside of what was tested, so the answer is more of a guess
static func extrapolated(shell, t_mm, obliquity, bhn):
	var td = t_mm / shell["diameter_mm"]
	var td_range = model["range"]["td"][shell["type"]]
	var bhn_range = model["range"]["bhn"]
	if td < td_range[0] or td > td_range[1]:
		return true
	if bhn < bhn_range[0] or bhn > bhn_range[1]:
		return true
	return obliquity > model["range"]["obliquity"][1]

# V50 in m/s
static func v50(shell, t_mm, obliquity = 0.0, bhn = 260.0, cast = false, broken = 0.0, coef = null):
	if t_mm <= 0:
		return 0.0
	if obliquity < 0 or obliquity >= 90:
		push_error("obliquity must be from 0 to below 90 degrees")
		return INF
	if coef == null:
		coef = model["mean"]
	# keep the hardness and angle inside the range the model can handle
	var bhn_range = model["range"]["bhn"]
	bhn = clamp(bhn, bhn_range[0], bhn_range[1])
	var td = t_mm / float(shell["diameter_mm"])
	var row = Features.limit_features(shell["type"], td, min(obliquity, 80.0), bhn, cast, broken)
	# the model predicts ln(V50 * sqrt(m / d^3)), so turn it back into m/s
	var scale = sqrt(shell["mass_kg"] / pow(shell["diameter_mm"] / 1000.0, 3))
	return exp(dot(row, coef) + shell["offset"]) / scale

# chance that the shell shatters when it hits
static func shatter_probability(shell, velocity, t_mm, obliquity = 0.0, bhn = 260.0):
	var td = max(t_mm, 1e-6) / float(shell["diameter_mm"])
	var row = Features.shatter_features(shell["type"], velocity, td, min(obliquity, 80.0), bhn)
	var z = clamp(dot(row, model["shatter"]), -60.0, 60.0)
	return 1 / (1 + exp(-z))

# chance to get through if we already know how broken the shell is
static func pass_probability(shell, velocity, t_mm, obliquity, bhn, cast, broken):
	var limit = v50(shell, t_mm, obliquity, bhn, cast, broken)
	if limit == 0:
		return 1.0
	return normal_cdf(log(velocity / limit) / model["round_sd"])

# chance that one shot gets through, the shell can be whole or shattered
static func perforation_probability(shell, velocity, t_mm, obliquity = 0.0, bhn = 260.0, cast = false):
	if velocity <= 0:
		return 0.0
	var p_shatter = shatter_probability(shell, velocity, t_mm, obliquity, bhn)
	var p_whole = pass_probability(shell, velocity, t_mm, obliquity, bhn, cast, 0.0)
	var p_broken = pass_probability(shell, velocity, t_mm, obliquity, bhn, cast, 1.0)
	return (1 - p_shatter) * p_whole + p_shatter * p_broken

# plate thickness (mm) where V50 is the same as this velocity
# there is no direct formula, so keep halving the range until it is found
static func penetration(shell, velocity, obliquity = 0.0, bhn = 260.0, cast = false, broken = 0.0, coef = null):
	var low = 1e-3
	var high = 20.0 * shell["diameter_mm"]
	for i in range(60):
		var mid = (low + high) / 2
		if v50(shell, mid, obliquity, bhn, cast, broken, coef) < velocity:
			low = mid
		else:
			high = mid
	return (low + high) / 2

# range that should contain the real 50% thickness, from the uncertainty of the fit
static func penetration_interval(shell, velocity, obliquity = 0.0, bhn = 260.0, cast = false, level = 0.9):
	var results = []
	for coef in model["draws"]:
		results.append(penetration(shell, velocity, obliquity, bhn, cast, 0.0, coef))
	results.sort()
	# cut the same number of results from both ends
	var cut = int(results.size() * (1 - level) / 2)
	return [results[cut], results[-1 - cut]]
