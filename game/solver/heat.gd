# how deep a HEAT jet goes at different standoffs, same as ml/armoursim/heat.py
# equations and example from Harrison et al. (1981), DTIC ADA106198
extends RefCounted

# tip_travel = tip speed * break-up time, cutoff_travel = slowest useful speed * break-up time
# virtual_origin = how far behind the cone base the jet seems to start (all in mm)
# the default density is copper
static func make_jet(tip_travel, cutoff_travel, virtual_origin = 0.0, density = 8900.0):
	return {"tip_travel": tip_travel, "cutoff_travel": cutoff_travel,
			"virtual_origin": virtual_origin, "density": density}

# depth (mm) in steel along the jet
static func heat_penetration(jet, standoff_mm, target_density = 7850.0):
	if standoff_mm < 0:
		push_error("standoff can't be negative")
		return 0.0
	var x = float(jet["tip_travel"])
	var y = float(jet["cutoff_travel"])
	var z = jet["virtual_origin"] + standoff_mm
	var g = sqrt(target_density / jet["density"])
	var c = (1 + g) * y
	var depth = 0.0
	if z <= c * pow(c / x, 1 / g):
		# close: done before the jet breaks up
		depth = z * (pow(x / c, 1 / g) - 1)
	elif z <= x:
		# the jet breaks up while it is going in
		var a = pow(x, 1 / (1 + g)) * pow(z, g / (1 + g))
		depth = ((1 + g) * a - sqrt(c * a)) / g - z
	else:
		# far: the jet is already broken up when it arrives
		depth = (x - sqrt(y * (x + g * z))) / g
	return max(0.0, depth)
