# all the materials a plate can be made of, and how hard they are to get through
# numbers are in shared/materials.json, see docs/physics-models.md for where they come from
import json
import math
from pathlib import Path

with open(Path(__file__).resolve().parents[2] / "shared/materials.json") as f:
    materials = json.load(f)

# pressure (GPa) needed to push a hole open, from the strength and stiffness (Tate 1986)
def hole_resistance(material):
    m = materials[material]
    return m["strength_gpa"] * (2/3 + math.log(0.57 * m["stiffness_gpa"] / m["strength_gpa"]))

# mm of armour steel that stop a shell as well as 1 mm of this material
def shell_factor(material):
    if "shell_factor" in materials[material]:
        # glass is from tests, for ceramics it is a guess
        return materials[material]["shell_factor"]
    return hole_resistance(material) / hole_resistance("armour_steel")

# same but only for the resistance against long rods
def rod_factor(material):
    if "rod_resistance_gpa" in materials[material]:
        return materials[material]["rod_resistance_gpa"] / hole_resistance("armour_steel")
    return hole_resistance(material) / hole_resistance("armour_steel")

# speed (m/s) a shell needs to go depth_mm deep into thick concrete
# Forrestal et al. (1993), tested with real 76 mm AP shells
def concrete_velocity(depth_mm, diameter_mm, mass_kg, concrete_mpa, density=2300.0, nose=1.5):
    a = diameter_mm / 2000
    depth = depth_mm / 1000
    # nose = radius of the nose curve in calibres, 1.5 is a normal AP shell
    n = (8 * nose - 1) / (24 * nose**2)
    # strength is higher than in a normal compression test
    strength = 82.6 * concrete_mpa**-0.544 * concrete_mpa * 1e6
    v2_crater = 4 * math.pi * a**3 * strength / mass_kg
    if depth <= 4 * a:
        # still inside the crater at the front
        return math.sqrt(v2_crater) * depth / (4 * a)
    v2_tunnel = strength / (n * density) * (math.exp(2 * math.pi * a**2 * density * n * (depth - 4*a) / mass_kg) - 1)
    return math.sqrt(v2_tunnel * (1 + 4 * math.pi * a**3 * n * density / mass_kg) + v2_crater)

# a wall breaks out at the back, so the shell needs less depth than the full thickness (NDRC formulas)
def wall_depth(thickness_mm, diameter_mm):
    t = thickness_mm / diameter_mm
    if t < 3:
        return diameter_mm * (3.19 - math.sqrt(3.19**2 - 4 * 0.718 * t)) / (2 * 0.718)
    return diameter_mm * (t - 1.32) / 1.24

# speed (m/s) a shell needs to go depth_mm deep into soil, rock, ice or wood
# Young's equations from Sandia (SAND97-2426), they use pounds, inches and feet
def ground_velocity(depth_mm, diameter_mm, mass_kg, material):
    m = materials[material]
    weight = mass_kg / 0.45359
    area = math.pi / 4 * (diameter_mm / 25.4) ** 2
    depth = depth_mm / 304.8
    nose = 0.76  # normal AP shell
    if m.get("ice"):
        k = 0.000234 * (weight / area) ** 0.6 * math.log(50 + 0.06 * weight**2)
        k_slow = k * 0.04 / 0.000234
    else:
        # light shells don't go as deep
        light = min(1.0, 0.4 * weight**0.15) if m["hard"] else min(1.0, 0.2 * weight**0.4)
        k = 0.00178 * (weight / area) ** 0.7 * light
        k_slow = k * 0.3 / 0.00178
    v = 100 + depth / (k * m["s_number"] * nose)
    if v < 200:
        # there is a different equation for slow shells
        v = math.sqrt((math.exp(depth / (k_slow * m["s_number"] * nose)) - 1) / 2e-5)
    return v * 0.3048
