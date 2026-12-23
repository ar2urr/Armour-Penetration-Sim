# turns drawn shapes into something the simulator can fire
# a drawing is a list of parts, each part has a material and the corners of its shape in mm
# shell: x goes from the back to the tip, y is the distance from the middle, and it is spun around the middle
# armour: seen from the side, the shot comes from the left
# when two parts overlap, the later one is on top. "empty" cuts a hole
import json
import math
from pathlib import Path

from .ap_limit import make_shell
from .designer import normal_gun, sabot_share, strongest_gun
from .heat import make_jet
from .materials import materials
from .simulator import make_ammo, make_layer, make_rod, make_warhead

# ready made drawings
with open(Path(__file__).resolve().parents[2] / "shared/drawings.json") as f:
    drawings = json.load(f)

# things that are only used inside of shells (kg per m^3)
extra_densities = {"explosive": 1700.0, "empty": 0.0}
# hard enough to go through armour, and what the long rod equation calls them
hard_materials = {"armour_steel": "steel", "tungsten_alloy": "tungsten", "tungsten_carbide": "tungsten",
                  "depleted_uranium": "du"}

def part_density(material):
    if material in extra_densities:
        return extra_densities[material]
    return materials[material]["density"]

# where a line goes in and out of a shape
# cos is for the angle between the line and the straight-on direction of that side
def crossings(points, start, direction):
    hits = []
    for i in range(len(points)):
        a = points[i - 1]
        b = points[i]
        # which side of the line the two corners are on
        side_a = direction[0] * (a[1] - start[1]) - direction[1] * (a[0] - start[0])
        side_b = direction[0] * (b[1] - start[1]) - direction[1] * (b[0] - start[0])
        if (side_a > 0) == (side_b > 0):
            continue
        t = side_a / (side_a - side_b)
        x = a[0] + t * (b[0] - a[0]) - start[0]
        y = a[1] + t * (b[1] - a[1]) - start[1]
        length = math.hypot(b[0] - a[0], b[1] - a[1])
        hits.append({"distance": x * direction[0] + y * direction[1], "cos": min(1.0, abs(side_b - side_a) / length)})
    hits.sort(key=lambda hit: hit["distance"])
    return hits

# every part the line goes through, only the top one where they overlap
def cut_parts(parts, start, direction):
    hits = [crossings(part["points"], start, direction) for part in parts]
    every_hit = [hit for part_hits in hits for hit in part_hits]
    every_hit.sort(key=lambda hit: hit["distance"])
    pieces = []
    for i in range(len(every_hit) - 1):
        a = every_hit[i]["distance"]
        b = every_hit[i + 1]["distance"]
        if b - a < 1e-6:
            continue
        # inside a shape = the line crossed its edge an odd number of times
        top = None
        for j in range(len(parts)):
            if sum(hit["distance"] < (a + b) / 2 for hit in hits[j]) % 2 == 1:
                top = j
        if top is None:
            continue
        if pieces and pieces[-1]["part"] == top and a - pieces[-1]["end"] < 1e-6:
            pieces[-1]["end"] = b
        else:
            pieces.append({"part": top, "start": a, "end": b, "cos": every_hit[i]["cos"]})
    return pieces

# drag compared to the G1 shape, from how long the nose is compared to the width
# the points at 1.12 and 2.3 are real shells (M79 and 88 mm), the flat one is a rough value
def nose_drag(nose):
    if nose < 1.12:
        return 2.3 + (1.05 - 2.3) * nose / 1.12
    if nose < 2.3:
        return 1.05 + (0.56 - 1.05) * (nose - 1.12) / (2.3 - 1.12)
    return 0.56

# weigh the shell and find out what kind it is
def inspect_shell(drawing, steps=80):
    parts = drawing["parts"]
    info = {"kind": None, "penetrator": None, "mass_kg": 0.0, "calibre_mm": 0.0, "length_mm": 0.0,
            "masses": [0.0] * len(parts), "volumes": [0.0] * len(parts), "drag": 1.0, "problems": [], "warnings": []}
    solid = [part for part in parts if part["material"] != "empty"]
    if not solid:
        info["problems"].append("Draw a shape first")
        return info
    back = min(p[0] for part in solid for p in part["points"])
    front = max(p[0] for part in solid for p in part["points"])
    info["length_mm"] = front - back
    info["calibre_mm"] = 2 * max(p[1] for part in solid for p in part["points"])
    if info["length_mm"] <= 0 or info["calibre_mm"] <= 0:
        info["problems"].append("The shape is flat, move some points")
        return info

    # cut it into thin slices, every piece of a slice is a ring
    step = info["length_mm"] / steps
    nose_start = back
    for i in range(steps):
        x = back + (i + 0.5) * step
        outside = 0.0
        for piece in cut_parts(parts, [x, 0.0], [0.0, 1.0]):
            if parts[piece["part"]]["material"] == "empty":
                continue
            ring = math.pi * (piece["end"]**2 - piece["start"]**2) * step / 1e9
            info["volumes"][piece["part"]] += ring
            outside = piece["end"]
        # the nose starts where the shell stops being (almost) full width
        if outside > 0.475 * info["calibre_mm"]:
            nose_start = x + step / 2
    for i in range(len(parts)):
        info["masses"][i] = info["volumes"][i] * part_density(parts[i]["material"])
    info["mass_kg"] = sum(info["masses"])
    if info["mass_kg"] <= 0:
        info["problems"].append("Nothing is left of the shell, move the empty parts")
        return info
    info["drag"] = nose_drag((front - nose_start) / info["calibre_mm"])

    find_kind(drawing, info, front)
    if not info["problems"]:
        gun_mm = drawing["gun_mm"] if info["kind"] == "rod" else info["calibre_mm"]
        launch_mass = info["mass_kg"] * (1 + sabot_share if info["kind"] == "rod" else 1)
        energy = 0.5 * launch_mass * drawing["velocity"] ** 2
        info["energy_mj"] = energy / 1e6
        info["normal_speed"] = math.sqrt(2 * normal_gun * (gun_mm / 1000) ** 3 / launch_mass)
        if energy > strongest_gun * (gun_mm / 1000) ** 3:
            info["warnings"].append("Faster than any real tank gun this size could fire it")
        if info["kind"] == "rod" and info["width_mm"] > 0.6 * gun_mm:
            info["problems"].append("The rod is too thick for this gun")
    return info

# AP, APC, HVAP, rod or heat, depending on the shape and the materials
def find_kind(drawing, info, front):
    parts = drawing["parts"]
    names = [part["material"] for part in parts]
    explosive = sum(info["volumes"][i] for i in range(len(parts)) if names[i] == "explosive")
    cones = [i for i in range(len(parts)) if names[i] == "copper" and info["volumes"][i] > 0]
    if explosive > 0 and cones:
        # a copper cone in front of explosive makes a HEAT jet
        cone = max(cones, key=lambda i: max(p[1] for p in parts[i]["points"]))
        points = parts[cone]["points"]
        info["kind"] = "heat"
        info["penetrator"] = cone
        info["width_mm"] = 2 * max(p[1] for p in points)
        wide_x = max(p[0] for p in points if p[1] == info["width_mm"] / 2)
        info["standoff_mm"] = max(0.0, front - wide_x)
        if wide_x < (min(p[0] for p in points) + max(p[0] for p in points)) / 2:
            info["problems"].append("The copper cone has to open towards the tip")
        return

    # the densest hard part goes through the armour, but not if it is only a small piece
    best = None
    for i in range(len(parts)):
        if names[i] not in hard_materials or info["masses"][i] < 0.15 * info["mass_kg"]:
            continue
        if best is None or (part_density(names[i]), info["masses"][i]) > (part_density(names[best]), info["masses"][best]):
            best = i
    if best is None:
        info["problems"].append("Nothing here is hard enough to go through armour, use armour steel, tungsten or uranium")
        return
    points = parts[best]["points"]
    info["penetrator"] = best
    info["width_mm"] = 2 * max(p[1] for p in points)
    # length of a cylinder with the same width and volume
    info["working_mm"] = info["volumes"][best] * 1e9 / (math.pi / 4 * info["width_mm"] ** 2)
    slim = info["working_mm"] / info["width_mm"]
    if slim >= 6:
        info["kind"] = "rod"
        if slim > 35:
            info["warnings"].append("A rod this thin would probably bend or break")
        if names[best] == "tungsten_carbide":
            info["warnings"].append("Tungsten carbide is brittle, a real rod would probably break")
        return
    if names[best] != "armour_steel":
        info["kind"] = "HVAP"
        if slim < 2.3 or slim > 3.4 or names[best] != "tungsten_carbide":
            info["warnings"].append("Different from the tested tungsten cores, so this is more of a guess")
    else:
        info["kind"] = "AP"
        # a softer metal part in front of the hard one is a cap
        for i in range(len(parts)):
            if names[i] in hard_materials or names[i] in extra_densities or info["masses"][i] < 0.02 * info["mass_kg"]:
                continue
            if part_density(names[i]) > 5000 and max(p[0] for p in parts[i]["points"]) > max(p[0] for p in points):
                info["kind"] = "APC"
        if slim < 2 or slim > 3.1:
            info["warnings"].append("Longer or shorter than the tested shells, so this is more of a guess")
        if info["masses"][best] < 0.7 * info["mass_kg"] or explosive > 0.1 * info["volumes"][best]:
            info["warnings"].append("A hollow shell breaks more easily, but only its lower weight is counted")

# make the ammo for simulate(), info comes from inspect_shell
def drawn_ammo(drawing, info):
    material = drawing["parts"][info["penetrator"]]["material"]
    v = drawing["velocity"]
    width = info["width_mm"]
    if info["kind"] == "rod":
        name = hard_materials[material]
        rod = make_rod(info["working_mm"], width, part_density(material), name, 500.0 if name == "steel" else None)
        # a rod with fins has about as much drag as a shell 1.6 times wider
        return make_ammo(v, 1.6 * width, info["mass_kg"], rod, 1.0, "G7")
    if info["kind"] == "heat":
        # same as in designer.py
        size = width / 81.3 * drawing["build_quality"] / 100
        jet = make_jet(859.05 * size, 114.1 * size, 1.3 * width)
        return make_ammo(v, info["calibre_mm"], info["mass_kg"], make_warhead(jet, info["standoff_mm"]), info["drag"])
    # only the core of a HVAP shell goes in, the others stay in one piece
    mass = info["masses"][info["penetrator"]] if info["kind"] == "HVAP" else info["mass_kg"]
    return make_ammo(v, info["calibre_mm"], info["mass_kg"], make_shell(info["kind"], width, mass), info["drag"])

# direction of the shot in the drawing, and how much longer the real way is when the target is turned
def shot_direction(up_deg, side_deg):
    x = math.cos(math.radians(up_deg)) * math.cos(math.radians(side_deg))
    y = math.sin(math.radians(up_deg))
    flat = math.hypot(x, y)
    return [x / flat, y / flat], flat

# make the layers for simulate() by following the shot through the drawing
# it goes through the point aim, up_deg is above 0 when it flies upwards
# note: only the middle of the shell is followed, so edges and small holes don't matter
def drawn_layers(drawing, aim, up_deg=0.0, side_deg=0.0):
    direction, flat = shot_direction(up_deg, side_deg)
    layers = []
    last_end = None
    for piece in cut_parts(drawing["parts"], aim, direction):
        part = drawing["parts"][piece["part"]]
        if part["material"] == "empty":
            continue
        angle = min(85.0, math.degrees(math.acos(min(1.0, piece["cos"] * flat))))
        cos = math.cos(math.radians(angle))
        if layers:
            layers[-1]["gap_behind_mm"] = (piece["start"] - last_end) / flat * layers[-1]["cos"]
        layer = make_layer(part["material"], (piece["end"] - piece["start"]) / flat * cos)
        if part["material"] == "armour_steel":
            layer["bhn"] = part.get("bhn", 260.0)
            layer["cast"] = part.get("cast", False)
        # the simulator uses this angle instead of one slope for everything
        layer["angle"] = angle
        layer["cos"] = cos
        # where it is in the drawing
        layer["part"] = piece["part"]
        layer["start_mm"] = piece["start"]
        layer["end_mm"] = piece["end"]
        layers.append(layer)
        last_end = piece["end"]
    return layers
