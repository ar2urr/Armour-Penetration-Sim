# turns your own shell and armour designs into something the simulator can fire
# weight comes from the shape, so a longer shell is also a heavier one
import json
import math
from pathlib import Path

from .ap_limit import make_shell, penetration
from .blast import blast_depth, squash_depth
from .fillers import fillers
from .flight import impact_at
from .heat import heat_penetration, make_jet
from .long_rod import min_velocity, perforation_limit, working_length
from .materials import materials
from .simulator import make_ammo, make_layer, make_rod, make_warhead

# ready made shells and armour
with open(Path(__file__).resolve().parents[2] / "shared/designs.json") as f:
    designs = json.load(f)

rod_densities = {"tungsten": 17500.0, "du": 18600.0, "steel": 7850.0}
steel_density = 7850.0
core_density = 15010.0     # tungsten carbide
carrier_density = 2700.0   # aluminium body around the core
# HEAT shells are mostly explosive and empty space, this gives about 10 kg for a 105 mm one
heat_density = 2800.0
# sabot weight compared to the rod
# note: this is a typical value, it is only used for the gun energy
sabot_share = 0.7
# the strongest real tank guns give about this much energy for their size (J per m^3 of calibre^3)
strongest_gun = 8e9
normal_gun = 6e9

# the values that are missing in a design are taken from here
def full_design(design):
    return {**designs["default_shell"], **design}

# volume (m^3) of a pointed shell, length is in calibres
# the nose is a curve with a radius of 1.5 calibres, like a normal AP shell
def shell_volume(diameter_mm, length_calibres, steps=100):
    nose = math.sqrt(1.5 - 0.25)
    volume = math.pi / 4 * (length_calibres - nose)
    # cut the nose into thin slices and add them up
    for i in range(steps):
        x = (i + 0.5) / steps * nose
        radius = math.sqrt(1.5**2 - (nose - x)**2) - 1
        volume += math.pi * radius**2 * nose / steps
    return volume * (diameter_mm / 1000) ** 3

# weights (kg): the part that goes through the armour, everything that flies, everything in the barrel
def shell_masses(design):
    d = design["calibre_mm"]
    # real shells were weighed, so nothing has to be calculated
    known = design.get("mass_kg")
    if design["type"] == "rod":
        rod = rod_densities[design["rod_material"]] * math.pi / 4 * (design["rod_diameter_mm"] / 1000) ** 2
        rod *= working_length(design["rod_length_mm"], design["rod_diameter_mm"], 2 * design["rod_diameter_mm"]) / 1000
        return rod, rod, rod * (1 + sabot_share)
    if known and design["type"] != "HVAP":
        return known, known, known
    if design["type"] == "heat":
        mass = heat_density * math.pi / 4 * (d / 1000) ** 3 * design["length_calibres"]
        return mass, mass, mass
    whole = shell_volume(d, design["length_calibres"])
    if design["type"] == "HVAP":
        core = shell_volume(design["core_diameter_mm"], design["core_length_calibres"])
        mass = known or core * core_density + max(0.0, whole - core) * carrier_density
        return core * core_density, mass, mass
    return whole * steel_density, whole * steel_density, whole * steel_density

# things that make the design impossible
def design_problems(design):
    problems = []
    d = design["calibre_mm"]
    if design["type"] == "rod":
        if design["rod_diameter_mm"] > 0.6 * d:
            problems.append("The rod is too thick for this gun")
        if design["rod_length_mm"] < 6 * design["rod_diameter_mm"]:
            problems.append("The rod has to be at least 6 times longer than it is thick")
    elif design["type"] == "heat":
        if design["cone_mm"] > 0.95 * d:
            problems.append("The cone doesn't fit inside the shell")
    elif design["type"] == "HVAP":
        if design["core_diameter_mm"] > 0.8 * d:
            problems.append("The core is too thick for this shell")
        if design["core_diameter_mm"] * design["core_length_calibres"] > d * design["length_calibres"]:
            problems.append("The core is longer than the shell")
    return problems

# energy (J) the gun needs
def muzzle_energy(design):
    return 0.5 * shell_masses(design)[2] * design["velocity"] ** 2

# speed (m/s) that a normal tank gun of this size could give
def normal_speed(design):
    return math.sqrt(2 * normal_gun * (design["calibre_mm"] / 1000) ** 3 / shell_masses(design)[2])

# things that work in the simulator but are not very realistic
def design_warnings(design):
    warnings = []
    if muzzle_energy(design) > strongest_gun * (design["calibre_mm"] / 1000) ** 3:
        warnings.append("Faster than any real tank gun this size could fire it")
    if design["type"] == "rod":
        if design["rod_length_mm"] > 35 * design["rod_diameter_mm"]:
            warnings.append("A rod this thin would probably bend or break")
    elif design["type"] in ["AP", "APC"]:
        if design["length_calibres"] < 2.5 or design["length_calibres"] > 3.6:
            warnings.append("The tested shells were about 3 calibres long, so this is more of a guess")
    elif design["type"] == "HVAP":
        if design["core_length_calibres"] < 2.7 or design["core_length_calibres"] > 3.8:
            warnings.append("The tested cores were about 3.3 calibres long, so this is more of a guess")
    return warnings

# the explosive inside, None if there isn't any
def make_burst(design):
    filler_kg = design.get("filler_kg", 0)
    if filler_kg <= 0:
        return None
    filler = fillers[design.get("filler", "tnt")]
    # whether it goes off on the armour is decided at the hit, from the speed and the plate
    waxed = bool(design.get("waxed", False))
    return {"filler_kg": filler_kg, "tnt_kg": filler_kg * filler["tnt"], "gurney": filler["gurney"],
            "case_kg": max(shell_masses(design)[1] - filler_kg, 0.3 * filler_kg), "early": False,
            "waxed": waxed, "impact_speed": filler["impact_speed"], "explosion_c": filler["explosion_c"],
            "filler": design.get("filler", "tnt")}

# make the ammo for simulate()
def design_ammo(design):
    ammo = shell_ammo(design)
    burst = make_burst(design)
    if burst:
        ammo["burst"] = burst
    # reactive armour looks at these two: the size of the gun, and if there is a small charge in front of the main one
    ammo["gun_mm"] = design["calibre_mm"]
    ammo["tandem"] = design.get("tandem", False)
    return ammo

def shell_ammo(design):
    d = design["calibre_mm"]
    penetrator_mass, mass, _ = shell_masses(design)
    # measured: 88 mm shell with a windshield and the M79 without one
    form_factor = 0.56 if design["windshield"] else 1.05
    if design["type"] == "rod":
        # a rod with fins has about as much drag as a shell 1.6 times wider
        rod = design["rod_diameter_mm"]
        length = working_length(design["rod_length_mm"], rod, 2 * rod)
        bhn = 500.0 if design["rod_material"] == "steel" else None
        penetrator = make_rod(length, rod, rod_densities[design["rod_material"]], design["rod_material"], bhn)
        return make_ammo(design["velocity"], 1.6 * rod, mass, penetrator, 1.0, "G7")
    if design["type"] == "heat":
        # bigger cone -> everything about the jet gets bigger by the same amount
        # the tested one was 81.3 mm wide and made very carefully
        size = design["cone_mm"] / 81.3 * design["build_quality"] / 100
        jet = make_jet(859.05 * size, 114.1 * size, 1.3 * design["cone_mm"])
        return make_ammo(design["velocity"], d, mass, make_warhead(jet, design["standoff_mm"]), 1.05)
    if design["type"] == "HVAP":
        penetrator = make_shell("HVAP", design["core_diameter_mm"], penetrator_mass, design.get("offset", 0.0))
    elif design["type"] in ["HE", "HESH"]:
        penetrator = {"type": design["type"], "diameter_mm": d, "mass_kg": mass}
    else:
        penetrator = make_shell(design["type"], d, mass, design.get("offset", 0.0))
    # shells that lose a sabot are smaller when they fly
    return make_ammo(design["velocity"], design.get("flight_mm", d), mass, penetrator, form_factor)

# mm of armour steel an average shot gets through when it hits straight on
def steel_penetration(ammo, range_m=0.0):
    p = ammo["penetrator"]
    if p["type"] == "heat":
        return heat_penetration(p["jet"], p["standoff_mm"])
    if p["type"] == "HE":
        return blast_depth(ammo["burst"]["tnt_kg"])
    if p["type"] == "HESH":
        return squash_depth(p["diameter_mm"])
    v = impact_at(ammo["muzzle_velocity"], range_m, ammo["calibre_mm"], ammo["mass_kg"],
                  ammo["form_factor"], ammo["drag_table"])["velocity"]
    if p["type"] == "rod":
        if v < min_velocity(p["material"], p["density"], 260.0, p["bhn"]):
            return 0.0
        return perforation_limit(p["material"], p["length_mm"], p["diameter_mm"], p["density"], v, 260.0, rod_bhn=p["bhn"])
    return penetration(p, v)

# make the layers for simulate()
def design_layers(armour):
    layers = []
    for row in armour["layers"]:
        layer = make_layer(row["material"], row["thickness_mm"], row["gap_mm"])
        if row["material"] == "armour_steel":
            layer["bhn"] = row["bhn"]
            layer["cast"] = row["cast"]
        layers.append(layer)
    return layers

# weight (kg) of one square metre of the armour
def armour_weight(armour):
    return sum(materials[row["material"]]["density"] * row["thickness_mm"] / 1000 for row in armour["layers"])
