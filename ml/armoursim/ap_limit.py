# V50 for AP, APC and HVAP shells, using the model fitted in calibrate.py
# V50 = the speed where half of the shots get through the plate
import json
import math
from pathlib import Path

from .features import limit_features, shatter_features

with open(Path(__file__).resolve().parents[2] / "shared/ap_model.json") as f:
    model = json.load(f)

# type is "AP", "APC" or "HVAP" (for HVAP use the size and mass of the core)
# offset is a small correction for one exact shell, 0 if we have no data on it
def make_shell(type, diameter_mm, mass_kg, offset=0.0):
    return {"type": type, "diameter_mm": diameter_mm, "mass_kg": mass_kg, "offset": offset}

# one of the tested shells: M79, M339, T33 (AP), M61, M62, M82 (APC), M93, M304 (HVAP) ...
def get_shell(name):
    return make_shell(**model["shells"][name])

def dot(a, b):
    return sum(x * y for x, y in zip(a, b))

# True if the shot is outside of what was tested, so the answer is more of a guess
def extrapolated(shell, t_mm, obliquity, bhn):
    td = t_mm / shell["diameter_mm"]
    td_min, td_max = model["range"]["td"][shell["type"]]
    bhn_min, bhn_max = model["range"]["bhn"]
    return td < td_min or td > td_max or obliquity > model["range"]["obliquity"][1] or bhn < bhn_min or bhn > bhn_max

# V50 in m/s
def v50(shell, t_mm, obliquity=0.0, bhn=260.0, cast=False, broken=0.0, coef=None):
    if t_mm <= 0:
        return 0.0
    if obliquity < 0 or obliquity >= 90:
        raise ValueError("obliquity must be from 0 to below 90 degrees")
    if coef is None:
        coef = model["mean"]
    # keep the hardness and angle inside the range the model can handle
    bhn_min, bhn_max = model["range"]["bhn"]
    bhn = min(max(bhn, bhn_min), bhn_max)
    row = limit_features(shell["type"], t_mm / shell["diameter_mm"], min(obliquity, 80), bhn, cast, broken)
    # the model predicts ln(V50 * sqrt(m / d^3)), so turn it back into m/s
    scale = math.sqrt(shell["mass_kg"] / (shell["diameter_mm"] / 1000) ** 3)
    return math.exp(dot(row, coef) + shell["offset"]) / scale

# chance that the shell shatters when it hits
def shatter_probability(shell, velocity, t_mm, obliquity=0.0, bhn=260.0):
    td = max(t_mm, 1e-6) / shell["diameter_mm"]
    z = dot(shatter_features(shell["type"], velocity, td, min(obliquity, 80), bhn), model["shatter"])
    z = max(-60.0, min(60.0, z))
    return 1 / (1 + math.exp(-z))

# chance to get through if we already know how broken the shell is
def pass_probability(shell, velocity, t_mm, obliquity, bhn, cast, broken):
    limit = v50(shell, t_mm, obliquity, bhn, cast, broken)
    if limit == 0:
        return 1.0
    z = math.log(velocity / limit) / model["round_sd"]
    # normal distribution cdf
    return 0.5 * math.erfc(-z / math.sqrt(2))

# chance that one shot gets through, the shell can be whole or shattered
def perforation_probability(shell, velocity, t_mm, obliquity=0.0, bhn=260.0, cast=False):
    if velocity <= 0:
        return 0.0
    p_shatter = shatter_probability(shell, velocity, t_mm, obliquity, bhn)
    p_whole = pass_probability(shell, velocity, t_mm, obliquity, bhn, cast, 0.0)
    p_broken = pass_probability(shell, velocity, t_mm, obliquity, bhn, cast, 1.0)
    return (1 - p_shatter) * p_whole + p_shatter * p_broken

# plate thickness (mm) where V50 is the same as this velocity
# there is no direct formula, so keep halving the range until it is found
def penetration(shell, velocity, obliquity=0.0, bhn=260.0, cast=False, broken=0.0, coef=None):
    low = 1e-3
    high = 20 * shell["diameter_mm"]
    for i in range(60):
        mid = (low + high) / 2
        if v50(shell, mid, obliquity, bhn, cast, broken, coef) < velocity:
            low = mid
        else:
            high = mid
    return (low + high) / 2

# range that should contain the real 50% thickness, from the uncertainty of the fit
def penetration_interval(shell, velocity, obliquity=0.0, bhn=260.0, cast=False, level=0.9):
    results = []
    for coef in model["draws"]:
        results.append(penetration(shell, velocity, obliquity, bhn, cast, coef=coef))
    results.sort()
    # cut the same number of results from both ends
    cut = int(len(results) * (1 - level) / 2)
    return results[cut], results[-1 - cut]
