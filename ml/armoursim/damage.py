# fires at a whole tank and finds out what happens to everything inside
import math

from .aftermath import debris
from .heat import heat_penetration
from .simulator import make_ammo, make_layer, make_plate, make_rod, make_special, simulate
from .ap_limit import make_shell
from .rays import add, cross, dot, hit_shape, normalized, trace

# mm of steel a fragment has to get through to break something, how much steel the thing is worth
# when the shell goes through it, and how much of it one fragment breaks
# note: these are guesses
part_strength = {
    "engine": [6, 60, 0.05], "gears": [10, 80, 0.05], "fuel": [2, 15, 0.3], "ammo": [2, 40, 0.1],
    "electronics": [1, 5, 0.4], "gun": [20, 120, 0.1], "drive": [4, 30, 0.25], "track": [12, 25, 0.1],
    "wheel": [15, 25, 0.1], "safety": [2, 5, 0.4],
}
# chance that it starts burning or explodes when the shell itself or one fragment goes through it
# note: also guesses, real ones depend on the shell and on luck
ammo_chance = {"shell": 0.6, "rod": 0.7, "heat": 0.85, "fragment": 0.04}
petrol_chance = {"shell": 0.6, "rod": 0.55, "heat": 0.8, "fragment": 0.05}
diesel_chance = {"shell": 0.2, "rod": 0.2, "heat": 0.35, "fragment": 0.01}
extinguisher_chance = 0.7
# slower fragments don't get through skin (m/s)
skin_velocity = 65.0
max_fragments = 120

# --- fragments ---

# mm of steel a fragment gets through
# note: this fits the usual test fragments (1.1 g and 13.4 g) within about 10 %
def fragment_depth(mass_kg, velocity):
    return 0.0063 * (mass_kg * 1000) ** (1 / 3) * velocity

# how far (mm) it goes in the body until it has lost 63 % of its speed
# from the drag of a steel ball in ballistic gelatin
def body_range(mass_kg):
    return 160.0 * (mass_kg * 1000) ** (1 / 3)

# fragment goes through a person, returns the speed that is left
def wound(person, hurt, mass_kg, velocity, o, d, start):
    hits = []
    for i, shape in enumerate(person["shapes"]):
        hit = hit_shape(shape, o, d)
        if hit and hit[1] > start:
            hits.append([max(hit[0], start), hit[1], i])
    hits.sort(key=lambda h: h[0])
    slow_length = body_range(mass_kg)
    inside_until = start
    last = start
    for t1, t2, i in hits:
        shape = person["shapes"][i]
        # slow down in the part of the body between the last thing and this one
        path = max(0.0, min(t1, inside_until) - last)
        velocity *= math.exp(-path / slow_length)
        last = max(last, t1)
        if velocity < skin_velocity:
            return 0.0
        hurt[i] = True
        if shape["bone"]:
            velocity *= 0.6
        if not shape["organ"]:
            inside_until = max(inside_until, t2)
    velocity *= math.exp(-max(0.0, inside_until - last) / slow_length)
    return velocity if velocity >= skin_velocity else 0.0

# --- the shell inside the tank ---

def plate_layer(plate, d, bhn):
    layer = make_special(plate["ke"], plate["ce"]) if plate["composite"] else make_plate(plate["mm"], bhn, plate["cast"])
    layer["angle"] = math.degrees(math.acos(min(1.0, abs(dot(plate["normal"], d)))))
    return layer

# the same plate as layers for simulate(), more than one if we know what it is made of
def plate_layers(plate, d, bhn):
    whole = plate_layer(plate, d, bhn)
    if not plate["layers"]:
        return [whole]
    layers = []
    for material, mm in plate["layers"]:
        layer = make_plate(mm, bhn) if material == "armour_steel" else make_layer(material, mm)
        layer["angle"] = whole["angle"]
        layers.append(layer)
    # from the inside it is the other way around
    return layers if dot(plate["normal"], d) < 0 else layers[::-1]

def part_layer(part, path):
    # less if only a corner was hit
    steel = part_strength[part["kind"]][1] * min(1.0, path / min(part["size"]))
    layer = make_plate(max(1.0, steel))
    layer["angle"] = 0.0
    return layer

# what is left of the shell after the armour
def make_carry(ammo, shot, travelled):
    p = ammo["penetrator"]
    if p["type"] == "rod":
        return {"type": "rod", "penetrator": p, "velocity": shot["residual_velocity"], "length_mm": shot["residual_length_mm"]}
    if p["type"] == "heat":
        # the share of the jet that still works
        full = heat_penetration(p["jet"], p["standoff_mm"] + travelled)
        return {"type": "heat", "penetrator": p, "travelled": travelled, "share": min(1.0, shot["residual_depth_mm"] / max(full, 1e-6))}
    if shot["shattered"]:
        return None
    if p["type"] == "APC":
        p = make_shell("AP", p["diameter_mm"], p["mass_kg"])
    return {"type": "shell", "penetrator": p, "velocity": shot["residual_velocity"]}

# send it through one more thing, returns False when it stops there
def carry_through(carry, layer, distance, rng):
    p = carry["penetrator"]
    if carry["type"] == "heat":
        # the jet gets weaker on the way, because it breaks up
        full = heat_penetration(p["jet"], p["standoff_mm"] + distance)
        left = carry["share"] * full - layer["ce_mm"] / max(0.09, math.cos(math.radians(layer["angle"])))
        carry["share"] = max(0.0, left / max(full, 1e-6))
        return left > 0
    if carry["type"] == "rod":
        # a piece this short is not a rod any more, it gets through about as much steel as it is long
        if carry["length_mm"] < 5 * p["diameter_mm"]:
            carry["length_mm"] -= layer["thickness_mm"] / max(0.09, math.cos(math.radians(layer["angle"])))
            return carry["length_mm"] > 0
        p = make_rod(carry["length_mm"], p["diameter_mm"], p["density"], p["material"], p["bhn"])
    ammo = make_ammo(carry["velocity"], p["diameter_mm"], 1.0, p)
    shot = simulate(ammo, [layer], rng=rng)
    if not shot["perforated"]:
        return False
    carry["velocity"] = shot["residual_velocity"]
    if carry["type"] == "rod":
        carry["length_mm"] = shot["residual_length_mm"]
    return carry["type"] == "rod" or not shot["shattered"]

# --- the whole shot ---

def new_result(tank):
    return {
        "missed": False, "perforated": False, "ricochet": False, "shattered": False, "plate": None, "worth_mm": 0.0,
        "angle": 0.0, "impact_velocity": 0.0, "shot": None,
        "parts": [0.0] * len(tank["parts"]),     # how broken every part is, 1 is completely
        "hurt": [{} for person in tank["crew"]],  # numbers of the organs that were hit
        "crew": [0] * len(tank["crew"]),         # 0 fine, 1 wounded, 2 badly wounded, 3 out of action
        "exploded": False, "ammo_burned": False, "fire": False, "fire_out": False,
        "can_move": True, "can_fire": True, "path": [], "fragments": [], "warnings": [],
    }

# something went through ammo or fuel
def set_fire(tank, part, source, result, rng):
    if part["kind"] == "ammo":
        if rng.random() < ammo_chance[source]:
            if part["separate"]:
                result["ammo_burned"] = True
            else:
                result["exploded"] = True
    elif part["kind"] == "fuel":
        chances = diesel_chance if "Diesel" in part["name"] or tank.get("diesel", False) else petrol_chance
        # fuel outside of the armour burns too, but not inside
        if rng.random() < chances[source] and not part["outside"]:
            result["fire"] = True

def fly_fragment(tank, fragment, o, axis, sideways, up, result, rng):
    angle = math.radians(fragment["angle_deg"])
    around = math.radians(fragment["azimuth_deg"])
    d = [axis[i] * math.cos(angle) + (sideways[i] * math.cos(around) + up[i] * math.sin(around)) * math.sin(angle) for i in range(3)]
    mass = fragment["mass_kg"]
    v = fragment["velocity"]
    end = 0.0
    for t1, t2, kind, i in trace(tank, o, d, 2.0):
        end = t1
        depth = fragment_depth(mass, v)
        if kind == "plate":
            break
        if kind == "person":
            v = wound(tank["crew"][i], result["hurt"][i], mass, v, o, d, 2.0)
            end = t1 if v > 0 else (t1 + t2) / 2
            if v <= 0:
                break
        else:
            part = tank["parts"][i]
            need, stop, broken = part_strength[part["kind"]]
            if depth < need:
                break
            result["parts"][i] = min(1.0, result["parts"][i] + broken)
            set_fire(tank, part, "fragment", result, rng)
            if depth <= stop:
                break
            v *= math.sqrt(1 - stop / depth)
    result["fragments"].append([o, add(o, d, max(end, 60.0))])

# fire at a tank along the line that starts at o and goes in the direction d
def shoot_tank(ammo, tank, o, d, range_m=0.0, rng=None):
    d = normalized(d)
    result = new_result(tank)
    p = ammo["penetrator"]
    radius = 5.0 if p["type"] == "heat" else p["diameter_mm"] / 2
    found = trace(tank, o, d, 0.0, radius)
    # everything outside and then the first real plate
    outside = []
    main = None
    for f in found:
        # things that stick out of the armour a little are still inside
        if f[2] == "person" or f[2] == "part" and not tank["parts"][f[3]]["outside"]:
            continue
        outside.append(f)
        if f[2] == "plate" and not tank["plates"][f[3]]["outer"]:
            main = f
            break
    if not outside:
        result["missed"] = True
        return result
    bhn = tank.get("bhn", 260.0)
    layers = []
    ends = []  # how many layers there are up to every thing outside
    for i, (t1, t2, kind, number) in enumerate(outside):
        new = plate_layers(tank["plates"][number], d, bhn) if kind == "plate" else [part_layer(tank["parts"][number], t2 - t1)]
        layer = new[-1]
        if i + 1 < len(outside):
            layer["gap_behind_mm"] = max(0.0, outside[i + 1][0] - t2) * math.cos(math.radians(layer["angle"]))
        layers += new
        ends.append(len(layers))
        if kind == "plate":
            result["worth_mm"] += plate_worth(plate_layer(tank["plates"][number], d, bhn), p["type"])
    shot = simulate(ammo, layers, range_m, rng=rng)
    result["shot"] = shot
    result["impact_velocity"] = shot["impact_velocity"]
    result["shattered"] = shot["shattered"]
    result["ricochet"] = shot["ricochet"]
    # what was broken on the outside
    reached = min(sum(1 for n in ends if n <= shot["layers_perforated"]), len(outside) - 1)
    for t1, t2, kind, number in outside[:reached + 1]:
        if kind == "part":
            result["parts"][number] = 1.0
            set_fire(tank, tank["parts"][number], "shell", result, rng)
    if main is None:
        result["missed"] = True
        result["path"] = [[add(o, d, outside[0][0] - 1500), add(o, d, outside[reached][0] + (3000 if shot["perforated"] else 0))]]
        judge(tank, result, rng)
        return result
    plate = tank["plates"][main[3]]
    result["plate"] = plate["name"]
    result["angle"] = layers[-1]["angle"]
    result["warnings"] = shot["warnings"]
    result["path"] = [[add(o, d, outside[0][0] - 1500), add(o, d, outside[reached][0])]]
    if not shot["perforated"]:
        judge(tank, result, rng)
        return result
    result["perforated"] = True
    result["path"] = [[add(o, d, outside[0][0] - 1500), add(o, d, main[0])]]
    carry = make_carry(ammo, shot, main[0] - outside[0][0])
    fragments = list(shot["fragments"])
    if p["type"] == "heat":
        # note: how many fragments the jet makes is a guess
        thickness = min(150.0, plate["mm"] / max(0.2, abs(dot(plate["normal"], d))))
        fragments += debris(rng, 30.0, thickness, 1300.0, 200000.0)
    elif carry is None:
        # the broken shell goes in as big pieces
        for i in range(15):
            fragments.append({"mass_kg": p["mass_kg"] * 0.04, "velocity": shot["residual_velocity"] * rng.uniform(0.5, 1.0),
                              "angle_deg": min(abs(rng.gauss(0, 12.0)), 60.0), "azimuth_deg": rng.uniform(0, 360)})
    # the shell goes on inside
    end = main[0]
    source = carry["type"] if carry else "shell"
    if carry:
        end = main[0] + 6000
        for t1, t2, kind, i in found:
            if t1 <= main[0] and not (kind != "plate" and t2 > main[0] + 1):
                continue
            t1 = max(t1, main[0])
            if kind == "person":
                hit = False
                for number, shape in enumerate(tank["crew"][i]["shapes"]):
                    h = hit_shape(shape, o, d, radius)
                    if h and h[1] > main[0]:
                        result["hurt"][i][number] = True
                        hit = True
                if hit:
                    result["crew"][i] = 3
                continue
            if kind == "part":
                part = tank["parts"][i]
                result["parts"][i] = 1.0
                set_fire(tank, part, source, result, rng)
                more = [part_layer(part, t2 - t1)]
            else:
                more = plate_layers(tank["plates"][i], d, bhn)
            if not all(carry_through(carry, layer, t1 - outside[0][0], rng) for layer in more):
                end = t1
                break
    result["path"].append([add(o, d, main[0]), add(o, d, end)])
    # and the fragments spread out around it
    sideways = normalized(cross(d, [0.0, 1.0, 0.0] if abs(d[1]) < 0.9 else [1.0, 0.0, 0.0]))
    up = cross(sideways, d)
    start = add(o, d, main[0])
    # the smallest ones do almost nothing, so only the biggest are followed
    fragments = sorted(fragments, key=lambda f: -f["mass_kg"])[:max_fragments]
    for fragment in fragments:
        fly_fragment(tank, fragment, start, d, sideways, up, result, rng)
    judge(tank, result, rng)
    return result

# mm of steel the shell has to go through, measured along its way
def plate_worth(layer, kind):
    mm = layer["ce_mm"] if kind == "heat" else layer["thickness_mm"]
    return mm / max(0.09, math.cos(math.radians(layer["angle"])))

# wounds of one person: 0 fine, 1 wounded, 2 badly wounded, 3 out of action
def person_state(person, hurt):
    dangers = [person["shapes"][i]["danger"] for i in hurt]
    if not dangers:
        return 0
    if dangers.count(2) >= 4:
        return 3
    return max(dangers)

# can the tank still move and fire
def judge(tank, result, rng):
    for i, person in enumerate(tank["crew"]):
        result["crew"][i] = max(result["crew"][i], person_state(person, result["hurt"][i]))
    if result["fire"]:
        for i, part in enumerate(tank["parts"]):
            if part["kind"] == "safety" and result["parts"][i] < 1 and rng.random() < extinguisher_chance:
                result["fire"] = False
                result["fire_out"] = True
    if result["exploded"]:
        result["fire"] = False
        result["crew"] = [3] * len(tank["crew"])
        result["can_move"] = False
        result["can_fire"] = False
        return
    drivers = False
    gunners = False
    for i, person in enumerate(tank["crew"]):
        # someone who is badly wounded can't do the job either
        if result["crew"][i] < 2:
            role = person["role"].lower()
            drivers = drivers or "driver" in role
            gunners = gunners or "gunner" in role or "commander" in role
    result["can_move"] = drivers and not result["fire"]
    result["can_fire"] = gunners and not result["fire"] and not result["ammo_burned"]
    for i, part in enumerate(tank["parts"]):
        if result["parts"][i] >= 1:
            if part["kind"] in ["engine", "gears", "track"]:
                result["can_move"] = False
            elif part["kind"] == "gun":
                result["can_fire"] = False

# one sentence about the shot
def verdict(tank, result):
    crew = len(tank["crew"])
    out = result["crew"].count(3)
    if result["exploded"]:
        return "The ammo exploded, the tank is destroyed"
    if result["missed"]:
        return "Only hit something outside" if result["path"] else "Missed"
    if not result["perforated"]:
        return "Bounced off" if result["ricochet"] else "Stopped by the armour"
    if result["fire"]:
        return "On fire, the crew has to leave"
    if crew > 0 and out == crew:
        return "Nobody inside can fight any more"
    if not tank["parts"]:
        return "Went through the plate"
    if not result["can_move"] and not result["can_fire"]:
        return "Went through, it can't move or fire"
    if not result["can_fire"]:
        return "Went through, it can't fire"
    if not result["can_move"]:
        return "Went through, it can't move"
    if out or max(result["crew"], default=0) or max(result["parts"], default=0) > 0:
        return "Went through, but it can still fight"
    return "Went through without hitting anything important"
