# features for the shell model, same as ml/armoursim/features.py
# the model is linear: ln(V50 * sqrt(m / d^3)) = sum of feature * coefficient
extends RefCounted

const SHELL_TYPES = ["AP", "APC", "HVAP"]

# thickest plate (in calibres) that was tested at 45 degrees or more
# past this the slope * thickness feature is kept constant, or steep plates would get weaker
const MAX_STEEP_TD = {"AP": 1.46, "APC": 1.42, "HVAP": 3.2}

# td = plate thickness / diameter, broken = 0 for a whole shell and 1 for a shattered one
static func limit_features(shell_type, td, obliquity, bhn, cast, broken):
	var ln_td = log(td)
	var steep_ln_td = min(ln_td, log(MAX_STEEP_TD[shell_type]))
	var angle = deg_to_rad(obliquity)
	var slope = -log(cos(angle))
	# slope squared up to 60 degrees, then a straight line so V50 keeps going up
	var slope_60 = log(2.0)
	var slope2 = slope * slope
	if slope > slope_60:
		slope2 = slope_60 * (2 * slope - slope_60)

	var row = []
	for t in SHELL_TYPES:
		if t == shell_type:
			row += [1.0, ln_td, slope, slope2, slope * steep_ln_td]
		else:
			row += [0.0, 0.0, 0.0, 0.0, 0.0]
	var hard = (bhn - 260.0) / 100
	var is_cast = 1.0 if cast else 0.0
	# shattering costs less on a slope and nothing from 45 degrees
	var broken_cost = broken * max(0.0, cos(2 * angle))
	row += [hard, hard * hard, hard * ln_td, is_cast, is_cast * slope, broken_cost]
	return row

static func shatter_features(shell_type, velocity, td, obliquity, bhn):
	var slope = -log(cos(deg_to_rad(obliquity)))
	var capped = 1.0 if shell_type == "APC" else 0.0
	var core = 1.0 if shell_type == "HVAP" else 0.0
	return [1.0, (velocity - 700.0) / 100, slope, (bhn - 260.0) / 100, log(td), capped, core]
