# one shot from the gun to behind the armour
import math
import random

from . import ap_limit, long_rod
from .aftermath import debris, plug_mass, residual_velocity
from .flight import impact_at, impact_obliquity
from .full_calibre import ricochet_probability
from .heat import heat_penetration
from .impact import fragment_size, impact_response
from .materials import concrete_velocity, ground_velocity, hole_resistance, materials, rod_factor, shell_factor, wall_depth
from .rod_erosion import ROD_STRENGTH, erode, hole_velocity, resistance_for_depth

# random spread between shots (the HEAT one is a guess)
rod_scatter = {"tungsten": 0.033, "du": 0.035, "steel": 0.028}
heat_scatter = 0.10
# what the rods are called in materials.json
rod_names = {"tungsten": "tungsten_alloy", "du": "depleted_uranium", "steel": "armour_steel"}

# length_mm is the working length, bhn is only needed for steel rods
def make_rod(length_mm, diameter_mm, density=17500.0, material="tungsten", bhn=None):
    return {"type": "rod", "length_mm": length_mm, "diameter_mm": diameter_mm,
            "density": density, "material": material, "bhn": bhn}

def make_warhead(jet, standoff_mm):
    return {"type": "heat", "jet": jet, "standoff_mm": standoff_mm}

# calibre and mass of the whole thing that flies
# penetrator comes from get_shell, make_shell, make_rod or make_warhead
def make_ammo(muzzle_velocity, calibre_mm, mass_kg, penetrator, form_factor=1.0, drag_table="G1"):
    return {"muzzle_velocity": muzzle_velocity, "calibre_mm": calibre_mm, "mass_kg": mass_kg,
            "penetrator": penetrator, "form_factor": form_factor, "drag_table": drag_table}

# steel plate, quality below 1 is for bad or brittle steel
# ce_mm is the thickness a HEAT jet sees, for steel it is just the thickness
def make_plate(thickness_mm, bhn=260.0, cast=False, quality=1.0, gap_behind_mm=0.0):
    return {"thickness_mm": thickness_mm, "ce_mm": thickness_mm, "bhn": bhn, "cast": cast,
            "quality": quality, "gap_behind_mm": gap_behind_mm, "material": "armour_steel"}

# plate of any material from shared/materials.json, like make_layer("concrete", 500)
def make_layer(material, thickness_mm, gap_behind_mm=0.0):
    if material not in materials:
        raise ValueError(f"unknown material: {material}")
    plate = make_plate(thickness_mm, gap_behind_mm=gap_behind_mm)
    plate["material"] = material
    return plate

# composite or reactive armour, as mm of normal steel against shells/rods (ke) and HEAT (ce)
# note: these numbers are up to you, the model doesn't predict them
def make_special(ke_mm, ce_mm, gap_behind_mm=0.0):
    plate = make_plate(ke_mm, gap_behind_mm=gap_behind_mm)
    plate["ce_mm"] = ce_mm
    plate["material"] = None
    return plate

# average mass (g) of the fragments from a layer
def fragment_mass(material, velocity, diameter_mm):
    if material in [None, "armour_steel"]:
        return 5.0
    m = materials[material]
    size = fragment_size(m, velocity, diameter_mm) / 1000
    return max(1.0, min(200.0, m["density"] * size**3 * 1000))

def get_density(material):
    return 7850.0 if material is None else materials[material]["density"]

# how much more speed is needed because the material has to be pushed out of the way (Poncelet)
def push_factor(shell, thickness_mm, density):
    area = math.pi / 4 * (shell["diameter_mm"] / 1000) ** 2
    # 0.2 is for a pointed shell, a flat one would be 1
    x = 0.2 * density * area * thickness_mm / 1000 / shell["mass_kg"]
    if x < 1e-9:
        return 1.0
    # the limit stops the numbers getting too big, nothing gets through that anyway
    return math.sqrt((math.exp(min(x, 50.0)) - 1) / x)

# warn when a material is hit in a way nobody tested
def material_warning(material, penetrator, velocity, thickness_mm):
    m = materials[material]
    name = material.replace("_", " ")
    if penetrator["type"] == "rod":
        if thickness_mm > 5 * penetrator["length_mm"]:
            return f"{name}: a real rod would probably tumble in something this thick"
    elif m["group"] == "ceramic" and m["strength_gpa"] >= 5:
        return f"{name}: shells against hard ceramics are a guess"
    elif m["group"] == "ground" and (velocity > 1220 or thickness_mm < 3 * penetrator["diameter_mm"]):
        return f"{name}: outside the tested range"
    return None

# a shell this many times wider than the plate is thick breaks it instead of bouncing off
# note: this is War Thunder's rule, like the ricochet angles
overmatch = 7.0

# chance that a shell bounces off a plate that it is fast enough to get through
# the firing tests go up to 70 degrees, and shells that bounced off there are already counted as stopped.
# so this is only used for steeper hits, or every bounce would be counted twice
def bounce_chance(shell, plate, angle):
    if angle <= ap_limit.model["range"]["obliquity"][1] or shell["diameter_mm"] >= overmatch * plate["thickness_mm"]:
        return 0.0
    return ricochet_probability(angle)

# speed the shell needs to get through a layer, without the luck
def shell_limit(shell, plate, angle, broken):
    t = plate["thickness_mm"]
    material = plate["material"]
    if material is None:
        material = "armour_steel"
    m = materials[material]
    if m["group"] == "ground":
        # the shell travels further through a sloped wall
        t = t / math.cos(math.radians(min(angle, 85)))
        if "concrete_mpa" in m:
            depth = wall_depth(t, shell["diameter_mm"])
            return concrete_velocity(depth, shell["diameter_mm"], shell["mass_kg"], m["concrete_mpa"], m["density"])
        return ground_velocity(t, shell["diameter_mm"], shell["mass_kg"], material)
    # everything else is changed to the same amount of armour steel
    steel = t * shell_factor(material)
    limit = ap_limit.v50(shell, steel, angle, plate["bhn"], plate["cast"], broken)
    # soft and heavy materials also stop the shell with their weight, because it has to push them away
    # for light armour metals this is about the same as for steel, so nothing changes
    heavier = push_factor(shell, t, m["density"]) / push_factor(shell, steel, 7850.0)
    return limit * max(1.0, heavier)

def shoot_shell(shell, layers, result, rng):
    v = result["impact_velocity"]
    angle = result["obliquity"]
    broken = 0.0
    last_thickness = 0.0
    # some shots are a bit better or worse than average
    luck = math.exp(rng.gauss(0, ap_limit.model["round_sd"]))
    for plate in layers:
        t = plate["thickness_mm"]
        if t <= 0:
            result["layers_perforated"] += 1
            continue
        # drawn armour has its own angle for every layer
        angle = plate.get("angle", result["obliquity"])
        material = plate["material"]
        is_steel = material in [None, "armour_steel"]
        if is_steel and ap_limit.extrapolated(shell, t, angle, plate["bhn"]):
            result["warnings"].append(f"{round(t, 1):g} mm plate is outside the tested range")
        # check if the shell shatters on this plate
        if is_steel and not broken and rng.random() < ap_limit.shatter_probability(shell, v, t, angle, plate["bhn"]):
            broken = 1.0
        # hard ceramics always break it, softer materials never do
        if not is_steel and materials[material]["group"] == "ceramic" and materials[material]["strength_gpa"] >= 5:
            broken = 1.0
        result["shattered"] = broken > 0
        limit = luck * plate["quality"] * shell_limit(shell, plate, angle, broken)
        if material is not None:
            warning = material_warning(material, shell, v, t)
            if warning:
                result["warnings"].append(warning)
            shell_material = "tungsten_carbide" if shell["type"] == "HVAP" else "armour_steel"
            v_straight = v * math.cos(math.radians(angle))
            result["layers"].append(impact_response(material, shell_material, v_straight, v_straight, t, shell["diameter_mm"]))
        if v <= limit:
            # note: 1.2 is about what the thickness part of the V50 model gives
            result["stopped_share"] = (v / limit) ** 1.2
            # stopped, it can only bounce off the first plate
            if result["layers_perforated"] == 0:
                result["ricochet"] = rng.random() < ricochet_probability(angle)
            return
        chance = bounce_chance(shell, plate, angle) if is_steel else 0.0
        if chance > 0 and rng.random() < chance:
            # fast enough, but it slides off and only leaves a scratch
            # note: the depth is a guess, only the part of the speed that goes into the plate counts
            result["stopped_share"] = math.cos(math.radians(angle))
            result["ricochet"] = True
            return
        # a shattered shell pushes out a disc of steel, a whole one just makes a hole
        plug = plug_mass(shell["diameter_mm"], t, get_density(material)) if broken else 0.0
        v_after = residual_velocity(v, limit, shell["mass_kg"], plug)
        energy_lost = 0.5 * shell["mass_kg"] * (v*v - v_after*v_after)
        v = v_after
        last_thickness = t
        result["layers_perforated"] += 1
        # the first hard plate takes the cap off
        if shell["type"] == "APC" and (is_steel or hole_resistance(material) > 1):
            shell = ap_limit.make_shell("AP", shell["diameter_mm"], shell["mass_kg"])
    result["perforated"] = True
    result["residual_velocity"] = v
    if last_thickness > 0:
        result["fragments"] = debris(rng, shell["diameter_mm"], last_thickness, v, 0.1 * energy_lost,
                                     fragment_mass(material, v, shell["diameter_mm"]), density=get_density(material))

def shoot_rod(rod, layers, result, rng):
    v_impact = result["impact_velocity"]
    angle = result["obliquity"]
    if angle > 75:
        result["warnings"].append("over 75 degrees: outside the long-rod equation, 75 used")
        angle = 75.0
    luck = max(0.5, rng.gauss(1, rod_scatter[rod["material"]]))
    area = math.pi * (rod["diameter_mm"] / 1000) ** 2 / 4
    length = rod["length_mm"]
    v = v_impact
    last_thickness = 0.0
    for plate in layers:
        if plate["thickness_mm"] <= 0:
            result["layers_perforated"] += 1
            continue
        if "angle" in plate:
            angle = min(plate["angle"], 75.0)
        # the equation only knows steel between 150 and 500 BHN, and rods that are at least 4 times longer than wide
        bhn = min(max(plate["bhn"], 150.0), 500.0)
        if bhn != plate["bhn"]:
            result["warnings"].append(f"{round(plate['bhn'])} BHN steel: outside the long-rod equation, {round(bhn)} used")
        if rod["length_mm"] < 4 * rod["diameter_mm"]:
            result["warnings"].append("rod too short for the long-rod equation: counted as stopped")
            result["stopped_share"] = 0.0
            return
        if v_impact < long_rod.min_velocity(rod["material"], rod["density"], bhn, rod["bhn"]):
            result["warnings"].append("rod too slow for the long-rod equation: counted as stopped")
            result["stopped_share"] = 0.0
            return
        # how much steel like this the full rod could get through
        max_depth = luck / plate["quality"] * long_rod.perforation_limit(
            rod["material"], rod["length_mm"], rod["diameter_mm"], rod["density"], v_impact,
            bhn, angle, rod_bhn=rod["bhn"])
        resistance = resistance_for_depth(max_depth, rod["length_mm"], v_impact, rod["density"])
        material = plate["material"]
        density = get_density(material)
        if material is not None:
            warning = material_warning(material, rod, v, plate["thickness_mm"])
            if warning:
                result["warnings"].append(warning)
            resistance *= rod_factor(material)
            hole_speed = hole_velocity(v, rod["density"], density, ROD_STRENGTH, resistance)
            cos = math.cos(math.radians(angle))
            result["layers"].append(impact_response(material, rod_names[rod["material"]], v * cos, hole_speed,
                                                    plate["thickness_mm"], rod["diameter_mm"]))
        # now send what is left of the rod through this plate
        t = plate["thickness_mm"] / math.cos(math.radians(angle))
        end = erode(length, v, resistance, rod["density"], density, thickness_mm=t)[-1]
        if end["depth_mm"] < t - 1e-3 or end["length_mm"] <= 0:
            result["stopped_share"] = min(1.0, end["depth_mm"] / t)
            return
        energy_before = 0.5 * rod["density"] * area * length / 1000 * v*v
        length = end["length_mm"]
        v = end["velocity"]
        energy_lost = energy_before - 0.5 * rod["density"] * area * length / 1000 * v*v
        last_thickness = t
        result["layers_perforated"] += 1
    result["perforated"] = True
    result["residual_velocity"] = v
    result["residual_length_mm"] = length
    if last_thickness > 0:
        result["fragments"] = debris(rng, rod["diameter_mm"], last_thickness, v, 0.1 * energy_lost,
                                     fragment_mass(material, v, rod["diameter_mm"]), density=density)

def shoot_heat(warhead, layers, result, rng):
    # note: 75 is a guess, real fuses start to fail somewhere there and this one never does
    if result["obliquity"] > 75:
        result["warnings"].append("over 75 degrees: a real fuse could fail, here it always works")
    cos = math.cos(math.radians(min(result["obliquity"], 85.0)))
    luck = max(0.3, rng.gauss(1, heat_scatter))
    distance = warhead["standoff_mm"]
    used = 0.0
    depth = 0.0
    for plate in layers:
        if "angle" in plate:
            cos = math.cos(math.radians(plate["angle"]))
        jet = warhead["jet"]
        depth = luck * heat_penetration(jet, distance)
        thickness = plate["ce_mm"]
        material = plate["material"]
        if material is not None and thickness > 0:
            # light materials stop less of the jet, so change it to the same amount of steel
            density = materials[material]["density"]
            light_depth = luck * heat_penetration(jet, distance, density)
            # the back of the jet is slower than the tip (8000 m/s is a normal tip speed)
            slowest = 8000 * jet["cutoff_travel"] / jet["tip_travel"]
            v = 8000 - (8000 - slowest) * min(1.0, used / max(depth, 1e-6))
            hole_speed = v / (1 + math.sqrt(density / jet["density"]))
            # the jet is about 10 mm wide
            result["layers"].append(impact_response(material, "copper", v * cos, hole_speed, thickness, 10.0))
            if "jet_factor" in materials[material]:
                # somebody worked it out for this material, so the density isn't needed
                thickness *= materials[material]["jet_factor"]
            elif material != "armour_steel" and light_depth > 0:
                thickness *= depth / light_depth
        used += thickness / cos
        if used >= depth:
            result["stopped_share"] = max(0.0, 1 - (used - depth) * cos / max(thickness, 1e-9))
            return
        result["layers_perforated"] += 1
        # a gap behind the plate means more standoff for the next one
        distance += plate["gap_behind_mm"] / cos
    result["perforated"] = True
    result["residual_depth_mm"] = depth - used

# fire one shot, layers go from the outside to the inside and all have the same slope
def simulate(ammo, layers, range_m=0.0, slope_deg=0.0, side_angle_deg=0.0, rng=None,
             air_density=1.225, sound_speed=340.3):
    if rng is None:
        rng = random.Random()
    hit = impact_at(ammo["muzzle_velocity"], range_m, ammo["calibre_mm"], ammo["mass_kg"],
                    ammo["form_factor"], ammo["drag_table"], air_density, sound_speed)
    result = {
        "perforated": False,
        "layers_perforated": 0,
        "impact_velocity": hit["velocity"],
        "obliquity": impact_obliquity(slope_deg, side_angle_deg, hit["fall_angle_deg"]),
        "residual_velocity": 0.0,
        "residual_length_mm": None,  # only for rods
        "residual_depth_mm": None,   # only for HEAT, steel it could still go through
        "stopped_share": None,       # how far it got into the layer that stopped it, 0 to 1
        "shattered": False,
        "ricochet": False,
        "fragments": [],
        "layers": [],  # what happened to each material that was hit, see impact.py
        "warnings": [],
    }
    if layers and "angle" in layers[0]:
        result["obliquity"] = layers[0]["angle"]
    if result["obliquity"] >= 90:
        result["warnings"].append("the shot never meets this face")
        return result
    penetrator = ammo["penetrator"]
    if penetrator["type"] == "rod":
        shoot_rod(penetrator, layers, result, rng)
    elif penetrator["type"] == "heat":
        shoot_heat(penetrator, layers, result, rng)
    else:
        shoot_shell(penetrator, layers, result, rng)
    return result

# fire many shots and return the share that got through every layer
def estimate(ammo, layers, shots=1000, seed=0, **kwargs):
    rng = random.Random(seed)
    hits = 0
    for i in range(shots):
        if simulate(ammo, layers, rng=rng, **kwargs)["perforated"]:
            hits += 1
    return hits / shots
