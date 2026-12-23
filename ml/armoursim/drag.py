# simple speed loss over range: flat shot with a constant drag coefficient
import math

# decay constant k in v(x) = v0 * exp(-k * x), in 1/m
def drag_decay_per_m(cd, diameter_mm, mass_kg, air_density=1.225):
    if diameter_mm <= 0 or mass_kg <= 0 or cd < 0 or air_density < 0:
        raise ValueError("diameter and mass must be positive, cd and density can't be negative")
    area = math.pi * (diameter_mm / 1000) ** 2 / 4
    return air_density * cd * area / (2 * mass_kg)

def velocity_at_range(muzzle_velocity, range_m, decay_per_m):
    if range_m < 0:
        raise ValueError("range can't be negative")
    return muzzle_velocity * math.exp(-decay_per_m * range_m)
