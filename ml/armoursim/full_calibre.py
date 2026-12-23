# DeMarre formula for normal AP shells: (t/d)^1.4 is proportional to (m/d^3) * v^2
# it scales from a shot that was really measured, so no extra constant is needed
import math

# ref is a measured shot at 0 degrees:
# {"calibre_mm": ..., "mass_kg": ..., "velocity": ..., "penetration_mm": ...}
# the default slope exponent means only the speed straight into the plate counts
def demarre_penetration(ref, calibre_mm, mass_kg, velocity, obliquity=0.0, slope_exponent=2/1.4):
    if calibre_mm <= 0 or mass_kg <= 0 or velocity < 0:
        raise ValueError("calibre and mass must be positive, velocity can't be negative")
    if obliquity < 0 or obliquity >= 90:
        raise ValueError("obliquity must be from 0 to below 90 degrees")
    energy = mass_kg * velocity**2 / calibre_mm**3
    ref_energy = ref["mass_kg"] * ref["velocity"]**2 / ref["calibre_mm"]**3
    # penetration at 0 degrees, then reduce it for the slope
    flat = ref["penetration_mm"] * calibre_mm / ref["calibre_mm"] * (energy / ref_energy) ** (1/1.4)
    return flat * math.cos(math.radians(obliquity)) ** slope_exponent

# angles are where the ricochet chance is 0%, 50% and 100%
# note: the defaults are War Thunder's values, so this is game data and not test data
def ricochet_probability(obliquity, angles=(48.0, 63.0, 71.0)):
    a0, a50, a100 = angles
    if not a0 < a50 < a100:
        raise ValueError("angles must increase")
    if obliquity <= a0:
        return 0.0
    if obliquity >= a100:
        return 1.0
    if obliquity <= a50:
        return 0.5 * (obliquity - a0) / (a50 - a0)
    return 0.5 + 0.5 * (obliquity - a50) / (a100 - a50)
