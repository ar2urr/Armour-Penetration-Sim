# features for the shell model, used by both calibrate.py and ap_limit.py
# the model is linear: ln(V50 * sqrt(m / d^3)) = sum of feature * coefficient
# note: for HVAP the diameter and mass are for the tungsten core, not the whole shell
import math

shell_types = ["AP", "APC", "HVAP"]

# every shell type gets its own 5 coefficients, the other 6 are shared
feature_names = [f"{t}.{name}" for t in shell_types for name in ["const", "ln_td", "slope", "slope2", "slope_ln_td"]]
feature_names += ["hard", "hard2", "hard_ln_td", "cast", "cast_slope", "broken"]
shatter_names = ["const", "velocity", "slope", "hard", "ln_td", "capped", "core"]

# thickest plate (in calibres) that was tested at 45 degrees or more
# past this the slope * thickness feature is kept constant, or steep plates would get weaker
max_steep_td = {"AP": 1.46, "APC": 1.42, "HVAP": 3.2}

# td = plate thickness / diameter, broken = 0 for a whole shell and 1 for a shattered one
def limit_features(shell_type, td, obliquity, bhn, cast, broken):
    ln_td = math.log(td)
    steep_ln_td = min(ln_td, math.log(max_steep_td[shell_type]))
    angle = math.radians(obliquity)
    slope = -math.log(math.cos(angle))
    # slope squared up to 60 degrees, then a straight line so V50 keeps going up
    slope_60 = math.log(2)
    if slope <= slope_60:
        slope2 = slope * slope
    else:
        slope2 = slope_60 * (2*slope - slope_60)

    row = []
    for t in shell_types:
        if t == shell_type:
            row += [1.0, ln_td, slope, slope2, slope * steep_ln_td]
        else:
            row += [0.0, 0.0, 0.0, 0.0, 0.0]
    hard = (bhn - 260) / 100
    cast = 1.0 if cast else 0.0
    # shattering costs less on a slope and nothing from 45 degrees
    broken = broken * max(0.0, math.cos(2 * angle))
    row += [hard, hard**2, hard * ln_td, cast, cast * slope, broken]
    return row

def shatter_features(shell_type, velocity, td, obliquity, bhn):
    slope = -math.log(math.cos(math.radians(obliquity)))
    capped = 1.0 if shell_type == "APC" else 0.0
    core = 1.0 if shell_type == "HVAP" else 0.0
    return [1.0, (velocity - 700) / 100, slope, (bhn - 260) / 100, math.log(td), capped, core]
