# fires at a whole tank and finds out what happens to everything inside
import copy
import math

from .aftermath import debris
from .blast import blast_depth, blast_wound, break_reach, room_volume, shell_pieces, squash_depth
from .fillers import fill_why, heat_ammo, stored_c
from .flight import impact_at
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
# a base fuse makes the shell explode this long (s) after the armour, between these distances (mm)
# note: guesses, real ones were set to explode about 1 m behind the armour
fuse_time = 0.003
fuse_distance = [300.0, 1500.0]
# armour has to be this thick (in calibres) to start the fuse, also a guess
fuse_needs = 0.2
# share of an explosion on the outside that gets in through the hole, a guess
blast_inside = 0.3
# a used block of reactive armour leaves the armour bare this far (mm) around the hit
# note: a guess, about the size of one block
block_reach = 200.0
# bullets and shells up to this calibre (mm) don't set reactive armour off
small_shell = 30.0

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

# --- reactive armour ---

# a plate with reactive armour has "era": {"ke", "ce"}, what it is worth when the block is gone
def bare_plate(plate):
    return {**plate, **plate["era"]} if "era" in plate else plate

# was the block at this place used by an older shot
def is_block_used(blocks, number, place):
    for block in blocks:
        away = add(place, block["place"], -1)
        if block["plate"] == number and math.sqrt(dot(away, away)) < block_reach:
            return True
    return False

# the plate like this shell meets it, and what the reactive armour did:
# "worked", "blown" (by HE), "tandem", "used" (by an older shot), "small" (shell too small) or None if there isn't any
def facing_plate(ammo, plate, number, place, d, blocks, first_charge=True):
    # the blocks are only on the outside
    if "era" not in plate or dot(plate["normal"], d) >= 0:
        return bare_plate(plate), None
    if is_block_used(blocks, number, place):
        return bare_plate(plate), "used"
    kind = ammo["penetrator"]["type"]
    if kind in ["HE", "HESH"]:
        return bare_plate(plate), "blown"
    if kind != "heat" and ammo.get("gun_mm", ammo["calibre_mm"]) <= small_shell:
        return bare_plate(plate), "small"
    # the small charge of a tandem shell sets the block off, then the big one meets the bare armour
    if ammo.get("tandem", False) and first_charge:
        return bare_plate(plate), "tandem"
    return plate, "worked"

# all plates on the way like the shell meets them, also worn by older shots. Parts are None
def meet_plates(ammo, tank, outside, lefts, o, d, blocks):
    faces = []
    states = []
    for (t1, t2, kind, number), left in zip(outside, lefts):
        if kind != "plate":
            faces.append(None)
            states.append(None)
            continue
        plate, state = facing_plate(ammo, tank["plates"][number], number, add(o, d, t1), d, blocks, "tandem" not in states)
        faces.append(worn_plate(plate, left))
        states.append(state)
    return faces, states

# the shell got to this plate, so its block is gone now
def use_block(result, f, state, o, d):
    if state is not None:
        result["block"] = state
    if state in ["worked", "blown", "tandem"]:
        result["blocks"].append({"plate": f[3], "place": add(o, d, f[0])})

# the same plate as layers for simulate(), more than one if we know what it is made of
def plate_layers(plate, d, bhn):
    whole = plate_layer(plate, d, bhn)
    if not plate["layers"]:
        return [whole]
    layers = []
    for material, mm, *hardness in plate["layers"]:
        # the steel in there can be harder than the rest of the tank: [material, mm, bhn]
        layer = make_plate(mm, hardness[0] if hardness else bhn) if material == "armour_steel" else make_layer(material, mm)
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

# what stays broken after a shot. Give it to the next shoot_tank() to fire at the same tank again
def tank_state(result):
    return copy.deepcopy({key: result[key] for key in ["parts", "hurt", "crew", "exploded", "ammo_burned", "fire", "can_move", "can_fire", "holes", "used", "blocks", "ammo_c"]})

def new_result(tank, before=None):
    result = {
        "missed": False, "perforated": False, "ricochet": False, "shattered": False, "plate": None, "worth_mm": 0.0,
        "angle": 0.0, "impact_velocity": 0.0, "shot": None,
        "parts": [0.0] * len(tank["parts"]),     # how broken every part is, 1 is completely
        "hurt": [{} for person in tank["crew"]],  # numbers of the organs that were hit
        "crew": [0] * len(tank["crew"]),         # 0 fine, 1 wounded, 2 badly wounded, 3 out of action
        "exploded": False, "ammo_burned": False, "fire": False, "fire_out": False,
        "can_move": True, "can_fire": True, "path": [], "fragments": [], "warnings": [],
        "holes": [],          # {"plate": number, "place", "way", "radius", "share": how deep, 1 is all the way}
        "used": [],           # fire extinguishers that are empty
        "blocks": [],         # reactive armour that is gone: {"plate": number, "place"}
        "block": None,        # what the reactive armour did in this shot, see facing_plate()
        "old_hole": False,    # went in where the armour was already open
        "burst": None,        # where the explosive went off: {"place", "tnt_kg", "inside", "why"}
        "spalled": False,     # nothing went through, but pieces broke off the back
        "pressed": [0] * len(tank["crew"]),  # wounds from the pressure alone, same numbers as crew
        "ammo_c": 20.0,       # temperature of the stored ammo, C
    }
    if before:
        result.update(copy.deepcopy(before))
    return result

# how much of the shell is over an old hole, 0 to 1
def covered(distance, shell, hole):
    if distance >= shell + hole:
        return 0.0
    if distance <= abs(shell - hole):
        return min(1.0, (hole / shell) ** 2)
    a = math.acos((distance ** 2 + shell ** 2 - hole ** 2) / (2 * distance * shell))
    b = math.acos((distance ** 2 + hole ** 2 - shell ** 2) / (2 * distance * hole))
    return (shell ** 2 * (a - math.sin(2 * a) / 2) + hole ** 2 * (b - math.sin(2 * b) / 2)) / (math.pi * shell ** 2)

# how much of the armour is left where the shell hits, 1 is all of it
# note: only the metal that is gone counts, cracks and softer steel around a hole are not included
def armour_left(holes, number, place, d, radius):
    left = 1.0
    for hole in holes:
        if hole["plate"] == number:
            away = add(place, hole["place"], -1)
            along = dot(away, d)
            distance = math.sqrt(max(0.0, dot(away, away) - along * along))
            left = min(left, 1 - covered(distance, radius, hole["radius"]) * hole["share"])
    return left

# the same plate, but thinner
def worn_plate(plate, left):
    if left > 0.999:
        return plate
    worn = {**plate, "mm": max(1.0, plate["mm"] * left), "layers": [[row[0], max(0.5, row[1] * left), *row[2:]] for row in plate["layers"]]}
    if plate["composite"]:
        worn["ke"] = max(1.0, plate["ke"] * left)
        worn["ce"] = max(1.0, plate["ce"] * left)
    return worn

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

# an explosion hurts everyone inside, walls between them are ignored
def press_crew(tank, place, tnt_kg, result):
    for i, person in enumerate(tank["crew"]):
        away = add(person["center"], place, -1)
        result["pressed"][i] = blast_wound(tnt_kg, math.sqrt(dot(away, away)), tank.get("volume_m3", room_volume))
        result["crew"][i] = max(result["crew"][i], result["pressed"][i])

# closest place of the box around a part
def closest(part, place):
    return [min(max(place[i], part["center"][i] - part["size"][i] / 2), part["center"][i] + part["size"][i] / 2) for i in range(3)]

# an explosion on the outside breaks tracks, wheels and everything else that is close
def blast_outside(tank, place, tnt_kg, result, why="fuze"):
    result["burst"] = {"place": place, "tnt_kg": tnt_kg, "inside": False, "why": why}
    for i, part in enumerate(tank["parts"]):
        if not part["outside"] or part["kind"] not in break_reach:
            continue
        away = add(closest(part, place), place, -1)
        far = math.sqrt(dot(away, away)) / (break_reach[part["kind"]] * tnt_kg ** (1 / 3))
        if far < 1:
            result["parts"][i] = 1.0
        elif far < 2:
            result["parts"][i] = min(1.0, result["parts"][i] + 0.4)

# holes and dents in everything outside that the shell reached
def make_holes(outside, reached, layers, ends, lefts, shot, o, d, radius, result):
    for i in range(reached + 1):
        t1, t2, kind, number = outside[i]
        if kind != "plate":
            continue
        whole = 0.0
        done = 0.0
        for j in range(ends[i - 1] if i > 0 else 0, ends[i]):
            mm = layers[j]["thickness_mm"]
            whole += mm
            if j < shot["layers_perforated"]:
                done += mm
            elif j == shot["layers_perforated"] and shot["stopped_share"] is not None:
                done += mm * shot["stopped_share"]
        # an old dent gets deeper
        share = 1 - lefts[i] * (1 - done / max(whole, 0.001))
        if share > 0.02:
            result["holes"].append({"plate": number, "place": add(o, d, t1), "way": d, "radius": radius, "share": share})

# send the biggest fragments through the inside of the tank
def fly_fragments(tank, fragments, start, d, result, rng):
    sideways = normalized(cross(d, [0.0, 1.0, 0.0] if abs(d[1]) < 0.9 else [1.0, 0.0, 0.0]))
    up = cross(sideways, d)
    # the smallest ones do almost nothing, so only the biggest are followed
    for fragment in sorted(fragments, key=lambda f: -f["mass_kg"])[:max_fragments]:
        fly_fragment(tank, fragment, start, d, sideways, up, result, rng)

# HE and HESH shells explode on the first thing they hit
def shoot_explosive(ammo, tank, o, d, range_m, outside, main, lefts, result, rng, before):
    faces, states = meet_plates(ammo, tank, outside, lefts, o, d, result["blocks"])
    p = ammo["penetrator"]
    calibre = p["diameter_mm"]
    tnt = ammo["burst"]["tnt_kg"]
    bhn = tank.get("bhn", 260.0)
    velocity = impact_at(ammo["muzzle_velocity"], range_m, ammo["calibre_mm"], ammo["mass_kg"], ammo["form_factor"], ammo["drag_table"])["velocity"]
    result["impact_velocity"] = velocity
    first = outside[0]
    place = add(o, d, first[0])
    result["path"] = [[add(o, d, first[0] - 1500), place]]
    if first[2] == "part":
        result["parts"][first[3]] = 1.0
        set_fire(tank, tank["parts"][first[3]], "shell", result, rng)
    blast_outside(tank, place, tnt, result, "fuze")
    # how much steel is in the way of the explosion, it doesn't care about the angle
    worth = []
    for (t1, t2, kind, number), face in zip(outside, faces):
        layer = plate_layer(face, d, bhn) if kind == "plate" else part_layer(tank["parts"][number], t2 - t1)
        worth.append(layer["thickness_mm"])
        if kind == "plate":
            result["worth_mm"] += layer["thickness_mm"]
            result["angle"] = layer["angle"]
    if main is None:
        result["missed"] = True
    else:
        result["plate"] = tank["plates"][main[3]]["name"]
        result["old_hole"] = lefts[-1] < 0.3
    # it gets weaker on the way from one plate to the next
    depth = blast_depth(tnt)
    last = first[0]
    for i, (t1, t2, kind, number) in enumerate(outside):
        depth /= 1 + (t1 - last) / calibre
        last = t2
        share = min(1.0, depth / worth[i])
        if kind == "plate":
            use_block(result, outside[i], states[i], o, d)
            # an old dent gets deeper
            result["holes"].append({"plate": number, "place": add(o, d, t1), "way": d, "radius": calibre * (0.6 if share >= 1 else 0.4),
                                    "share": 1 - lefts[i] * (1 - (1.0 if share >= 1 else 0.5 * share))})
        if share < 1:
            break
        depth -= worth[i]
        result["perforated"] = i == len(outside) - 1 and main is not None
    if main is None:
        judge(tank, result, rng, before)
        return result
    plate = tank["plates"][main[3]]
    behind = add(o, d, main[0])
    fragments = []
    if result["perforated"]:
        # note: speed and share of the plate that flies in are guesses
        fragments = debris(rng, 1.2 * calibre, worth[-1], 500.0, 4e6 * tnt * 0.1, mean_mass_g=15.0, cone_deg=35.0)
        press_crew(tank, behind, blast_inside * tnt, result)
    elif first is main and not plate["composite"] and not plate["layers"]:
        # the shock wave goes through one solid plate and breaks pieces off the back
        limit = squash_depth(calibre) if p["type"] == "HESH" and result["angle"] < 70 else 1.5 * blast_depth(tnt)
        if worth[0] < limit:
            result["spalled"] = True
            # note: about a quarter of the plate comes off, the speed is a guess
            speed = 40 + 260 * (1 - worth[0] / limit)
            size = 1.2 if p["type"] == "HESH" else 0.6
            fragments = debris(rng, size * calibre, 0.25 * worth[0], speed, 4e6 * tnt * 0.1, mean_mass_g=30.0, cone_deg=30.0, plate_share=1.0)
    if fragments:
        result["path"].append([behind, add(o, d, main[0] + 1)])
        fly_fragments(tank, fragments, behind, d, result, rng)
    judge(tank, result, rng, before)
    return result

# fire at a tank along the line that starts at o and goes in the direction d
# before is the tank_state() after the last shot, without it the tank is new
def shoot_tank(ammo, tank, o, d, range_m=0.0, rng=None, before=None):
    d = normalized(d)
    result = new_result(tank, before)
    holes = before["holes"] if before else []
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
    if p["type"] in ["HE", "HESH"]:
        lefts = [armour_left(holes, f[3], add(o, d, f[0]), d, radius) if f[2] == "plate" else 1.0 for f in outside]
        return shoot_explosive(ammo, tank, o, d, range_m, outside, main, lefts, result, rng, before)
    burst = ammo.get("burst")
    bhn = tank.get("bhn", 260.0)
    layers = []
    ends = []  # how many layers there are up to every thing outside
    # how much of every plate is left there
    lefts = [armour_left(holes, f[3], add(o, d, f[0]), d, radius) if f[2] == "plate" else 1.0 for f in outside]
    faces, states = meet_plates(ammo, tank, outside, lefts, o, d, result["blocks"])
    for i, (t1, t2, kind, number) in enumerate(outside):
        new = plate_layers(faces[i], d, bhn) if kind == "plate" else [part_layer(tank["parts"][number], t2 - t1)]
        layer = new[-1]
        if i + 1 < len(outside):
            layer["gap_behind_mm"] = max(0.0, outside[i + 1][0] - t2) * math.cos(math.radians(layer["angle"]))
        layers += new
        ends.append(len(layers))
        if kind == "plate":
            result["worth_mm"] += plate_worth(plate_layer(faces[i], d, bhn), p["type"])
    shot = simulate(ammo, layers, range_m, rng=rng)
    result["shot"] = shot
    result["impact_velocity"] = shot["impact_velocity"]
    result["shattered"] = shot["shattered"]
    result["ricochet"] = shot["ricochet"]
    # what was broken on the outside
    reached = min(sum(1 for n in ends if n <= shot["layers_perforated"]), len(outside) - 1)
    for i, (t1, t2, kind, number) in enumerate(outside[:reached + 1]):
        if kind == "plate":
            use_block(result, outside[i], states[i], o, d)
        if kind == "part":
            result["parts"][number] = 1.0
            set_fire(tank, tank["parts"][number], "shell", result, rng)
    # a rod makes a hole that is wider than itself, a jet makes one that is about 5 times thinner than the cone
    hole_radius = ammo["calibre_mm"] / 10 if p["type"] == "heat" else radius * (1.6 if p["type"] == "rod" else 1.0)
    make_holes(outside, reached, layers, ends, lefts, shot, o, d, hole_radius, result)
    # the charge of a HEAT shell goes off outside. an AP filling goes off there only if this hit is hard or hot enough
    why = None
    if burst and p["type"] != "heat":
        why = fill_why(burst, shot["impact_velocity"], result["worth_mm"], p["diameter_mm"])
    if burst and (p["type"] == "heat" or why):
        blast_outside(tank, add(o, d, outside[0][0]), burst["tnt_kg"], result, why or "fuze")
    if main is None:
        result["missed"] = True
        result["path"] = [[add(o, d, outside[0][0] - 1500), add(o, d, outside[reached][0] + (3000 if shot["perforated"] else 0))]]
        judge(tank, result, rng, before)
        return result
    plate = faces[-1]
    result["old_hole"] = lefts[-1] < 0.3
    result["plate"] = plate["name"]
    result["angle"] = layers[-1]["angle"]
    result["warnings"] = [] if result["old_hole"] else shot["warnings"]
    result["path"] = [[add(o, d, outside[0][0] - 1500), add(o, d, outside[reached][0])]]
    if not shot["perforated"]:
        judge(tank, result, rng, before)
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
    # where the shell goes off inside, None if it doesn't
    fuse = None
    if burst and not why and carry and carry["type"] == "shell" and result["worth_mm"] >= fuse_needs * p["diameter_mm"]:
        fuse = main[0] + min(max(carry["velocity"] * fuse_time, fuse_distance[0]), fuse_distance[1])
    burst_speed = carry["velocity"] if fuse else 0.0
    if carry:
        end = main[0] + 6000 if fuse is None else fuse
        for t1, t2, kind, i in found:
            if t1 <= main[0] and not (kind != "plate" and t2 > main[0] + 1):
                continue
            t1 = max(t1, main[0])
            if fuse and t1 > fuse:
                break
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
                more = plate_layers(worn_plate(bare_plate(tank["plates"][i]), armour_left(holes, i, add(o, d, t1), d, radius)), d, bhn)
            if not all(carry_through(carry, layer, t1 - outside[0][0], rng) for layer in more):
                end = t1
                burst_speed = 0.0
                break
            if fuse:
                burst_speed = carry["velocity"]
            if kind == "plate":
                result["holes"].append({"plate": i, "place": add(o, d, t1), "way": d, "radius": hole_radius, "share": 1.0})
    result["path"].append([add(o, d, main[0]), add(o, d, end)])
    # and the fragments spread out around it
    fly_fragments(tank, fragments, add(o, d, main[0]), d, result, rng)
    if fuse:
        place = add(o, d, end)
        result["burst"] = {"place": place, "tnt_kg": burst["tnt_kg"], "inside": True, "why": "fuze"}
        press_crew(tank, place, burst["tnt_kg"], result)
        fly_fragments(tank, shell_pieces(rng, burst, p["diameter_mm"], burst_speed), place, d, result, rng)
    elif burst and not why and carry is None:
        # a broken shell goes off right behind the armour, but only about half of it (a guess)
        result["burst"] = {"place": add(o, d, main[0]), "tnt_kg": burst["tnt_kg"] / 2, "inside": True, "why": "fuze"}
        press_crew(tank, add(o, d, main[0]), burst["tnt_kg"] / 2, result)
    judge(tank, result, rng, before)
    return result

# mm of steel the shell has to go through, measured along its way
def plate_worth(layer, kind):
    if kind in ["HE", "HESH"]:
        # explosions don't care about the angle
        return layer["thickness_mm"]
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
def judge(tank, result, rng, before=None):
    for i, person in enumerate(tank["crew"]):
        result["crew"][i] = max(result["crew"][i], person_state(person, result["hurt"][i]))
    # a fire that they couldn't stop the first time goes on, and every extinguisher works only once
    if result["fire"] and not (before and before["fire"]):
        for i, part in enumerate(tank["parts"]):
            if part["kind"] == "safety" and result["parts"][i] < 1 and i not in result["used"]:
                result["used"].append(i)
                if rng.random() < extinguisher_chance:
                    result["fire"] = False
                    result["fire_out"] = True
    # a fire heats the stored ammo. the filling of the tank is not known, so TNT is used
    if result["fire"]:
        result["ammo_c"] = heat_ammo(result["ammo_c"])
        if result["ammo_c"] >= stored_c:
            result["exploded"] = True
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
    if not result["perforated"] and not result["spalled"]:
        if result["burst"]:
            return "Exploded outside, but it can't move" if not result["can_move"] else "Exploded outside on the armour"
        return "Bounced off" if result["ricochet"] else "Stopped by the armour"
    start = "Went through" if result["perforated"] else "Broke pieces off the inside"
    if result["fire"]:
        return "On fire, the crew has to leave"
    if crew > 0 and out == crew:
        return "Nobody inside can fight any more"
    if not tank["parts"]:
        return start if result["spalled"] else "Went through the plate"
    if not result["can_move"] and not result["can_fire"]:
        return start + ", it can't move or fire"
    if not result["can_fire"]:
        return start + ", it can't fire"
    if not result["can_move"]:
        return start + ", it can't move"
    if out or max(result["crew"], default=0) or max(result["parts"], default=0) > 0:
        return start + ", but it can still fight"
    return start + " without hitting anything important"
