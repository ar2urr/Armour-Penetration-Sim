# Lanz-Odermatt equation for long rods (APFSDS)
# numbers and valid range from https://www.longrods.ch/perfeq.php
# units: mm, kg/m^3, m/s, degrees from the plate normal, Brinell hardness (bhn)
import math

rod_materials = {
    "tungsten": {"a": 0.994, "c0": 134.5, "c1": -0.148},
    "du": {"a": 0.825, "c0": 90.0, "c1": -0.0849},
    "steel": {"a": 1.104, "c0": 9874.0, "k": 0.3598, "n": -0.2342},
}

# swap the cone shaped nose for a cylinder with the same volume
def working_length(length, diameter, frustum_length=0.0, frustum_tip_diameter=0.0):
    r = frustum_tip_diameter / diameter
    return length - frustum_length * (1 - (1 + r + r*r) / 3)

# the s^2 part of the equation, in (km/s)^2
def s_squared(material, rod_density, target_bhn, rod_bhn=None):
    c = rod_materials[material]
    if material == "steel":
        # for steel rods the hardness of the rod matters too
        if rod_bhn is None or rod_bhn < 200 or rod_bhn > 750:
            raise ValueError("steel rods need rod_bhn between 200 and 750")
        return c["c0"] * target_bhn**c["k"] * rod_bhn**c["n"] / rod_density
    return (c["c0"] + c["c1"] * target_bhn) * target_bhn / rod_density

# slowest impact (m/s) where the equation still works
def min_velocity(material, rod_density, target_bhn, rod_bhn=None):
    return 1000 * math.sqrt(s_squared(material, rod_density, target_bhn, rod_bhn) / 1.5)

# line of sight thickness (mm) the rod can just get through
# note: multiply by cos(obliquity) to get the actual plate thickness
def perforation_limit(material, working_length, diameter, rod_density, velocity, target_bhn,
                      obliquity=0.0, target_density=7850.0, rod_bhn=None):
    # stop if we are outside the range the equation was made for
    if diameter <= 0 or working_length / diameter < 4:
        raise ValueError("working length / diameter must be at least 4")
    if obliquity < 0 or obliquity > 75:
        raise ValueError("obliquity must be 0-75 degrees")
    if target_bhn < 150 or target_bhn > 500:
        raise ValueError("target hardness must be 150-500 BHN")
    v_min = min_velocity(material, rod_density, target_bhn, rod_bhn)
    if velocity < v_min:
        raise ValueError(f"velocity {velocity:.0f} m/s is below the {v_min:.0f} m/s minimum")

    s2 = s_squared(material, rod_density, target_bhn, rod_bhn)
    length_part = rod_materials[material]["a"] * working_length / math.tanh(0.283 + 0.0656 * working_length / diameter)
    slope_part = math.cos(math.radians(obliquity)) ** -0.224
    density_part = math.sqrt(rod_density / target_density)
    speed_part = math.exp(-s2 / (velocity / 1000) ** 2)
    return length_part * slope_part * density_part * speed_part
