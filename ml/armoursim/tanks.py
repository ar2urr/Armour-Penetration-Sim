# builds whole tanks from the short descriptions in shared/tanks.json
# everything is in mm: x is forward, y is up, z is to the right, the ground is y = 0
import json
import math
from pathlib import Path

from .rays import add, cross, dot, hit_plate, normalized

shared = Path(__file__).resolve().parents[2] / "shared"
with open(shared / "tanks.json") as f:
    tanks_file = json.load(f)
tanks = tanks_file["tanks"]
with open(shared / "human.json") as f:
    human = json.load(f)

def tan(degrees):
    return math.tan(math.radians(degrees))

def cos(degrees):
    return math.cos(math.radians(degrees))

def average(points):
    result = [0.0, 0.0, 0.0]
    for p in points:
        result = add(result, p, 1 / len(points))
    return result

# --- armour ---

# armour is [mm], [mm, ke, ce] or [mm, ke, ce, layers], ke and ce are for composite armour:
# how much steel it is worth against shells and against HEAT, measured straight from the front or the side
def make_armour(name, points, armour, middle, where, cast=False, outer=False, hole=None):
    # the normal has to point away from the middle of the tank
    normal = [0.0, 0.0, 0.0]
    for i in range(len(points)):
        normal = add(normal, cross(points[i - 1], points[i]))
    normal = normalized(normal)
    if dot(normal, add(average(points), middle, -1)) < 0:
        normal = add([0.0, 0.0, 0.0], normal, -1)
    plate = {"name": name, "points": points, "normal": normal, "mm": float(armour[0]), "ke": float(armour[0]),
             "ce": float(armour[0]), "composite": len(armour) > 1,
             "layers": armour[3] if len(armour) > 3 else [], "cast": cast, "outer": outer, "hole": hole, "where": where}
    if len(armour) > 1:
        # a tilted plate is thicker when it is measured straight from the front, so change it back
        straight = max(abs(normal[0]), 0.1) if abs(normal[0]) > 0.35 else max(abs(normal[2]), 0.1)
        plate["ke"] = armour[1] * straight
        plate["ce"] = armour[2] * straight
    return plate

# front or rear of the hull from the bottom to the top, every row is [how high, angle from vertical, mm]
# returns points (x, y), the furthest one is at x = 0
def hull_edge(rows, bottom):
    x = 0.0
    y = bottom
    points = [[x, y]]
    for row in rows:
        x -= row[0] * tan(row[1])
        y += row[0]
        points.append([x, y])
    furthest = max(p[0] for p in points)
    return [[p[0] - furthest, p[1]] for p in points]

# x of the edge at some height
def edge_x(edge, y):
    for i in range(1, len(edge)):
        a = edge[i - 1]
        b = edge[i]
        if y <= b[1] and b[1] > a[1]:
            return a[0] + (b[0] - a[0]) * max(0.0, y - a[1]) / (b[1] - a[1])
    return edge[-1][0]

# cut the edge into two at the height where the hull gets wider
def split_edge(edge, rows, y):
    new_edge = [edge[0]]
    new_rows = []
    for i in range(1, len(edge)):
        if edge[i - 1][1] < y - 1 and edge[i][1] > y + 1:
            new_edge.append([edge_x(edge, y), y])
            new_rows.append(rows[i - 1])
        new_edge.append(edge[i])
        new_rows.append(rows[i - 1])
    return new_edge, new_rows

def build_hull(spec, tank):
    h = spec["hull"]
    bottom = float(h["clearance"])
    top = bottom + h["height"]
    # above this height the hull is wider than the space between the tracks
    step = bottom + h["step"]
    half = h["length"] / 2
    front = [[p[0] + half, p[1]] for p in hull_edge(h["front"], bottom)]
    rear = [[-p[0] - half, p[1]] for p in hull_edge(h["rear"], bottom)]
    low = h["width"] / 2 - h["track"] - 20
    high = max(low, h["width"] / 2 - h.get("skirt_gap", 0))
    lean = h["side_high"][1]
    cast = h.get("cast", False)
    middle = [0.0, (bottom + top) / 2, 0.0]
    tank["edges"] = {"front": front, "rear": rear, "bottom": bottom, "top": top, "step": step, "low": low, "high": high, "lean": lean}

    # half of the width at some height
    def width(y, upper):
        return high - (y - step) * tan(lean) if upper else low

    plates = tank["plates"]
    for name, edge, rows in [("front", front, h["front"]), ("rear", rear, h["rear"])]:
        edge, rows = split_edge(edge, rows, step)
        for i in range(len(rows)):
            a = edge[i]
            b = edge[i + 1]
            upper = (a[1] + b[1]) / 2 > step
            points = [[a[0], a[1], -width(a[1], upper)], [a[0], a[1], width(a[1], upper)],
                      [b[0], b[1], width(b[1], upper)], [b[0], b[1], -width(b[1], upper)]]
            plates.append(make_armour("Hull " + name, points, rows[i][2:], middle, "hull", cast))
    # the outline from the side, first the front and then back along the rear
    outline = split_edge(front, h["front"], step)[0] + split_edge(rear, h["rear"], step)[0][::-1]
    for side in [-1, 1]:
        side_name = "left" if side < 0 else "right"
        lower = [[p[0], p[1], side * low] for p in outline if p[1] <= step + 1]
        plates.append(make_armour(f"Hull {side_name} side, low", lower, h["side_low"], middle, "hull", cast))
        if step < top - 1:
            upper = [[p[0], p[1], side * width(p[1], True)] for p in outline if p[1] >= step - 1]
            plates.append(make_armour(f"Hull {side_name} side", upper, h["side_high"][:1] + h["side_high"][2:], middle, "hull", cast))
            x1 = edge_x(front, step)
            x2 = edge_x(rear, step)
            floor = [[x1, step, side * low], [x1, step, side * high], [x2, step, side * high], [x2, step, side * low]]
            if high > low + 5:
                plates.append(make_armour("Hull floor over the track", floor, [h["floor"]], middle, "hull"))
        if "skirt" in h:
            # side skirts hang in front of the tracks: [mm, ke, ce] and how much of the length they cover
            z = side * (h["width"] / 2 + 15)
            x1 = half * 0.86
            x2 = x1 - h["length"] * h.get("skirt_length", 0.86)
            y1 = step + 0.35 * (top - step)
            y2 = bottom + 0.35 * (step - bottom)
            skirt = [[x1, y1, z], [x2, y1, z], [x2, y2, z], [x1, y2, z]]
            plates.append(make_armour(f"{side_name.capitalize()} skirt", skirt, h["skirt"], middle, "hull", outer=True))
    x1 = front[0][0]
    x2 = rear[0][0]
    plates.append(make_armour("Hull floor", [[x1, bottom, -low], [x1, bottom, low], [x2, bottom, low], [x2, bottom, -low]],
                              [h["floor"]], middle, "hull"))
    x1 = front[-1][0]
    x2 = rear[-1][0]
    w = width(top, step < top - 1)
    hole = None
    if spec.get("turret") or spec.get("cab", {}).get("main"):
        t = spec.get("turret", spec.get("cab"))
        # build_turret finds the real size
        hole = [t["x"], t.get("z", 0), t["ring"] / 2]
    plates.append(make_armour("Hull roof", [[x1, top, -w], [x1, top, w], [x2, top, w], [x2, top, -w]],
                              [h["deck"]], middle, "hull", hole=hole))

# the outline of a round turret, and how thick every part of it is
def round_plan(t):
    plan = []
    count = 7
    for i in range(count):
        a = math.pi * (i + 0.5) / count
        next_degrees = 180 * (i + 1) / count
        # front until 40 degrees, side from 70 to 120, rear from 150
        front = min(1.0, max(0.0, (70 - next_degrees) / 30))
        rear = min(1.0, max(0.0, (next_degrees - 120) / 30))
        armour = []
        for j in range(len(t["front"]) - 1):
            values = [t[name][j + 1] if j + 1 < len(t[name]) else t[name][1] for name in ["front", "side", "rear"]]
            armour.append(values[0] * front + values[2] * rear + values[1] * (1 - front - rear))
        lean = t["front"][0] * front + t["rear"][0] * rear + t["side"][0] * (1 - front - rear)
        plan.append([t["length"] / 2 * math.cos(a) + t.get("shift", 0), t["width"] / 2 * math.sin(a), lean] + armour)
    return plan

# move every side of the outline inwards, because the walls lean
def lean_outline(outline, sides, height, extra):
    share = 1.0
    while True:
        top = move_sides(outline, sides, height * share, extra)
        # when the walls lean too much they would go through each other, then every wall gets a bit steeper
        good = True
        for i in range(len(outline)):
            a, b = outline[i - 1], outline[i]
            c, d = top[i - 1], top[i]
            along = (b[0] - a[0]) * (d[0] - c[0]) + (b[1] - a[1]) * (d[1] - c[1])
            good = good and along > 0.02 * ((b[0] - a[0]) ** 2 + (b[1] - a[1]) ** 2)
        if good or share < 0.1:
            return top, share
        share -= 0.03

def move_sides(outline, sides, height, extra):
    moved = []
    count = len(outline)
    for i in range(count):
        a = outline[i]
        b = outline[(i + 1) % count]
        length = math.hypot(b[0] - a[0], b[1] - a[1])
        # above 0 it is the round top of a cast turret, there all sides lean the same
        lean = min(62, 35 + extra) if extra > 0 else sides[i][0] + extra
        shift = height * tan(lean)
        # inwards is to the left of the direction we go
        inward = [-(b[1] - a[1]) / length * shift, (b[0] - a[0]) / length * shift]
        moved.append([[a[0] + inward[0], a[1] + inward[1]], [b[0] + inward[0], b[1] + inward[1]]])
    result = []
    for i in range(count):
        a, b = moved[i - 1]
        c, d = moved[i]
        # the new corner is where the two moved sides meet
        bottom = (b[0] - a[0]) * (d[1] - c[1]) - (b[1] - a[1]) * (d[0] - c[0])
        if abs(bottom) < 1e-6:
            result.append(c)
            continue
        share = ((c[0] - a[0]) * (d[1] - c[1]) - (c[1] - a[1]) * (d[0] - c[0])) / bottom
        result.append([a[0] + (b[0] - a[0]) * share, a[1] + (b[1] - a[1]) * share])
    return result

# the hole between the hull and the turret can't be bigger than the turret
def fit_ring(outline, x, z, ring):
    radius = ring / 2
    for i in range(len(outline)):
        a = outline[i - 1]
        b = outline[i]
        way = [b[0] - a[0], b[1] - a[1]]
        length = way[0] ** 2 + way[1] ** 2
        if length < 1:
            continue
        # closest point of this wall
        share = min(1.0, max(0.0, ((x - a[0]) * way[0] + (z - a[1]) * way[1]) / length))
        radius = min(radius, math.hypot(a[0] + way[0] * share - x, a[1] + way[1] * share - z) - 15)
    return radius

# plan is the right half of the turret from above, from the front to the rear
# every row is [x, z, lean, mm] for the wall that starts at that point
def build_turret(t, base, tank, where):
    if "plan" in t:
        plan = t["plan"]
        sides = [row[2:] for row in plan[:-1]]
    else:
        plan = round_plan(t)
        sides = [row[2:] for row in plan[:-1]]
    right = [[row[0] + t["x"], row[1] + t.get("z", 0)] for row in plan]
    left = [[row[0] + t["x"], -row[1] + t.get("z", 0)] for row in plan][::-1]
    outline = right + left
    sides = sides + [t["rear"]] + sides[::-1] + [t["front"]]
    names = []
    for i in range(len(sides)):
        a = outline[i]
        b = outline[(i + 1) % len(outline)]
        # which way does it look
        angle = math.degrees(math.atan2(-(b[0] - a[0]), b[1] - a[1]))
        names.append("front" if abs(angle) < 50 else "rear" if abs(angle) > 140 else "right side" if angle > 0 else "left side")
    label = {"turret": "Turret", "cab": "Cab", "small": "Small turret"}[where]
    y = base
    middle = [t["x"], base + t["height"] * 0.4, t.get("z", 0)]
    first = outline
    # cast turrets get flatter near the top
    for share, extra in t.get("tiers", [[0.6, 0], [0.4, 28]] if "plan" not in t else [[1.0, 0]]):
        height = t["height"] * share
        top, share = lean_outline(outline, sides, height, extra)
        tank["steeper"] = min(tank.get("steeper", 1.0), share)
        for i in range(len(outline)):
            j = (i + 1) % len(outline)
            points = [[outline[i][0], y, outline[i][1]], [outline[j][0], y, outline[j][1]],
                      [top[j][0], y + height, top[j][1]], [top[i][0], y + height, top[i][1]]]
            tank["plates"].append(make_armour(f"{label} {names[i]}", points, sides[i][1:], middle, where, t.get("cast", "plan" not in t)))
        outline = top
        y += height
    tank["plates"].append(make_armour(f"{label} roof", [[p[0], y, p[1]] for p in outline], [t["roof"]], middle, where))
    ring = [t["x"], t.get("z", 0), fit_ring(first, t["x"], t.get("z", 0), t["ring"])]
    if where == "turret" or t.get("main"):
        for plate in tank["plates"]:
            if plate["name"] == "Hull roof":
                plate["hole"] = ring
    tank["plates"].append(make_armour(f"{label} underside", [[p[0], base + 1, p[1]] for p in first], [t["roof"]], middle, where, hole=ring))
    if "mantlet" in t:
        # the shield around the gun: [width, height, mm]
        w, high = t["mantlet"][0] / 2, t["mantlet"][1] / 2
        x = max(p[0] for p in first) - t["height"] * 0.45 * tan(t["front"][0]) + 90
        gun = base + t.get("gun_y", 0.45) * t["height"]
        points = [[x, gun - high, -w], [x, gun - high, w], [x, gun + high, w], [x, gun + high, -w]]
        points = [[p[0], p[1], p[2] + t.get("z", 0)] for p in points]
        tank["plates"].append(make_armour("Gun shield", points, t["mantlet"][2:], middle, where, t.get("cast", "plan" not in t), outer=True))
    return y

# the numbers in tanks.json count reactive armour in, so save what is left of a plate when its block is gone
# only for the front and the skirts, and only for composite plates
def add_reactive(tank):
    shares = tanks_file["reactive"]["tanks"].get(tank["id"])
    if shares is None:
        return
    for plate in tank["plates"]:
        covered = "skirt" in plate["name"] or plate["name"] in ["Hull front", "Turret front", "Turret left side", "Turret right side"]
        if covered and plate["composite"]:
            plate["era"] = {"ke": plate["ke"] * shares[0], "ce": plate["ce"] * shares[1]}

# free space (m^3) for the crew, the pressure of an explosion depends on it
# note: an estimate, the shape of the armour is only roughly right and small things inside are missing
def free_volume(tank, room):
    volume = 0.0
    for plate in tank["plates"]:
        if plate["outer"] or plate["name"] == "Engine room wall":
            continue
        # every plate and the middle of the tank make a pyramid, all of them together are the whole inside
        # the armour itself is taken away again
        area = plate_area(plate) * 1e6
        volume += area * dot(plate["points"][0], plate["normal"]) / 3 - area * plate["mm"]
    # the engine has its own room behind a wall
    engine_room = [0.0, 0.0]
    for plate in tank["plates"]:
        if plate["name"] == "Engine room wall":
            wall = plate["points"][0][0]
            engine_room = [wall, 1e5] if wall > room["x"] else [-1e5, wall]
            tall = room["step"] - room["floor"]
            volume -= room["bay"] * 2 * (room["low"] * tall + room["high"] * (room["top"] - room["step"]))
    for part in tank["parts"]:
        x, y, z = part["size"]
        if not part["outside"] and not engine_room[0] < part["center"][0] < engine_room[1]:
            volume -= x * y * z * (math.pi / 4 if part["type"] == "tube" else 1.0)
    # a person takes about 0.08 m^3
    return volume / 1e9 - 0.08 * len(tank["crew"])

# m^2 of one side of the plate, without the hole
def plate_area(plate):
    normal = [0.0, 0.0, 0.0]
    for i in range(len(plate["points"])):
        normal = add(normal, cross(plate["points"][i - 1], plate["points"][i]))
    return math.sqrt(dot(normal, normal)) / 2 / 1e6

# weight of all the armour in tonnes, composite armour is lighter than steel
def steel_weight(tank):
    total = 0.0
    for plate in tank["plates"]:
        area = plate_area(plate)
        if plate["hole"]:
            area = max(0.0, area - math.pi * (plate["hole"][2] / 1000) ** 2)
        total += area * plate["mm"] * (4.5 if plate["composite"] else 7.85) / 1000
    return total

# --- things inside and outside ---

def make_part(name, kind, shape, center, size, where, outside=False, axis="z"):
    return {"name": name, "kind": kind, "type": shape, "center": [float(v) for v in center], "size": [float(v) for v in size],
            "where": where, "outside": outside, "axis": axis, "separate": False}

def box(name, kind, center, size, where, outside=False):
    return make_part(name, kind, "box", center, size, where, outside)

# size of a tube is [length, width, width]
def tube(name, kind, center, length, radius, axis, where, outside=False):
    size = {"x": [length, 2 * radius, 2 * radius], "y": [2 * radius, length, 2 * radius], "z": [2 * radius, 2 * radius, length]}[axis]
    return make_part(name, kind, "tube", center, size, where, outside, axis)

def build_drive(spec, tank, room):
    h = spec["hull"]
    parts = tank["parts"]
    if h.get("engine", "rear") != "middle":
        # a thin wall between the crew and the engine
        front = h.get("engine", "rear") == "front"
        x = room["front"] - room["bay"] if front else room["rear"] + room["bay"]
        w = room["low"] - 5
        points = [[x, room["floor"], -w], [x, room["floor"], w], [x, room["top"] - 5, w], [x, room["top"] - 5, -w]]
        tank["plates"].append(make_armour("Engine room wall", points, [8], [0.0 if front else -20000.0, 0.0, 0.0], "hull"))
    height = min(room["height"] * 0.72, 950)
    y = room["floor"] + height / 2
    bay = room["bay"]
    engine = h.get("engine", "rear")
    if engine == "front":
        # the engine is next to the driver and helps to protect the crew
        x = room["front"] - bay / 2
        parts.append(box("Engine", "engine", [x, y, room["low"] * 0.28], [bay * 0.62, height, room["low"] * 1.3], "hull"))
        parts.append(box("Gearbox", "gears", [x + bay * 0.42, y - height * 0.1, 0], [bay * 0.2, height * 0.6, room["low"] * 1.5], "hull"))
    elif engine == "middle":
        # ww1 tanks have the engine in the middle of the room
        x = h.get("engine_x", 0)
        parts.append(box("Engine", "engine", [x, y, 0], [1500, height * 0.8, 620], "hull"))
        parts.append(box("Gearbox", "gears", [x - 1350, y - height * 0.15, 0], [600, height * 0.5, 800], "hull"))
    else:
        rear = room["rear"]
        across = h.get("across", False)
        length = bay * (0.4 if across else 0.58)
        width = room["low"] * (1.6 if across else 1.05)
        x = rear + bay * (0.62 if across else 0.6)
        parts.append(box("Engine", "engine", [x, y, 0], [length, height, width], "hull"))
        for side in [-1, 1]:
            if not across:
                parts.append(box("Radiator", "engine", [rear + bay * 0.18, y + height * 0.2, side * room["low"] * 0.5],
                                 [bay * 0.2, height * 0.5, room["low"] * 0.7], "hull"))
        if h.get("drive", "rear") == "front":
            parts.append(box("Gearbox", "gears", [room["front"] - 420, room["floor"] + 280, 0], [620, 480, room["low"] * 1.2], "hull"))
            start = rear + bay + 30
            parts.append(tube("Drive shaft", "gears", [(start + room["front"] - 730) / 2, room["floor"] + 90, 0],
                              room["front"] - 730 - start, 55, "x", "hull"))
        else:
            parts.append(box("Gearbox", "gears", [rear + bay * 0.16, room["floor"] + height * 0.32, 0],
                             [bay * 0.26, height * 0.6, room["low"] * 1.1], "hull"))

# standard places for fuel and ammo, every one is a list of [center, size, where, outside]
def find_place(place, spec, room):
    low = room["low"]
    floor = room["floor"]
    height = room["height"]
    x = room["x"]
    ring = room["ring"]
    driver = room["driver_x"]
    both = [-1, 1]
    if place == "engine_sides":
        size = [room["bay"] * 0.75, height * 0.55, low * 0.32]
        return [[[room["rear"] + room["bay"] * 0.5, floor + height * 0.35, s * low * 0.8], size, "hull", False] for s in both]
    if place == "sponson_rear":
        size = [room["bay"] * 0.75, max(180, room["top"] - room["step"] - 90), room["high"] - low - 40]
        return [[[room["rear"] + room["bay"] * 0.55, (room["step"] + room["top"]) / 2, s * (low + size[2] / 2 + 10)], size, "hull", False] for s in both]
    if place == "sponsons":
        size = [ring * 0.8, max(160, (room["top"] - room["step"]) * 0.7), max(150, room["high"] - low - 60)]
        return [[[x, (room["step"] + room["top"]) / 2, s * (low + size[2] / 2 + 10)], size, "hull", False] for s in both]
    if place == "walls":
        size = [ring * 0.8, height * 0.36, 170]
        return [[[x - ring * 0.1, floor + height * 0.22, s * (low - 95)], size, "hull", False] for s in both]
    if place in ["front_left", "front_right"]:
        s = -1 if place == "front_left" else 1
        return [[[driver + 250, floor + height * 0.36, s * low * 0.55], [750, height * 0.6, low * 0.72], "hull", False]]
    if place == "front_both":
        return [[[driver + 250, floor + height * 0.36, s * low * 0.68], [900, height * 0.6, low * 0.5], "hull", False] for s in both]
    if place == "floor":
        return [[[x, floor + 110, 0], [ring * 0.75, 200, low * 1.1], "hull", False]]
    if place == "behind":
        # against the wall of the engine room
        return [[[room["rear"] + room["bay"] + 130, floor + height * 0.36, 0], [230, height * 0.62, low * 1.6], "hull", False]]
    if place == "rear":
        return [[[room["rear"] + 170, floor + height * 0.4, 0], [240, height * 0.5, low * 1.5], "hull", False]]
    if place == "hull_rear":
        return [[[room["rear"] + 520, floor + height * 0.38, s * low * 0.62], [800, height * 0.62, low * 0.5], "hull", False] for s in both]
    if place == "carousel":
        return [[[x, floor + 170, 0], [min(ring, 2 * low) * 0.92, 300, min(ring, 2 * low) * 0.92], "hull", False]]
    if place == "bustle":
        t = spec["turret"]
        rear = room["turret_rear"]
        length = max(300, (x - ring / 2) - rear - 40)
        return [[[rear + 90 + length / 2, room["roof"] - t["height"] * 0.5, 0], [length, t["height"] * 0.62, room["turret_width"] * 0.62], "turret", False]]
    if place == "turret_wall":
        t = spec["turret"]
        return [[[x - ring * 0.2, room["roof"] - t["height"] * 0.6, -room["turret_width"] * 0.33], [ring * 0.4, t["height"] * 0.4, 170], "turret", False]]
    if place == "fenders":
        z = spec["hull"]["width"] / 2 - spec["hull"]["track"] / 2
        return [[[x - ring * 0.6, room["top"] - 20, s * z], [1300, 230, spec["hull"]["track"] * 0.8], "hull", True] for s in both]
    if place == "drums":
        return [[[-spec["hull"]["length"] / 2 - 190, room["top"] - 130, s * 480], [540, 540, 860], "hull", True] for s in both]
    # a place just for this tank: [x, y, z, length, height, width]
    return [[[place[0], place[1], place[2]], [place[3], place[4], place[5]], "hull", False]]

def build_stores(spec, tank, room):
    diesel = spec.get("diesel", False)
    for kind, name in [("fuel", "Fuel tank" if not diesel else "Diesel tank"), ("ammo", "Ammo")]:
        for place in spec[kind]:
            separate = isinstance(place, str) and place.endswith("*")
            if separate:
                place = place[:-1]
            for center, size, where, outside in find_place(place, spec, room):
                if place == "carousel":
                    part = tube("Ammo carousel", kind, center, size[1], size[0] / 2, "y", where)
                elif place == "drums":
                    part = tube("Fuel drum", kind, center, size[2], size[0] / 2, "z", where, True)
                else:
                    part = box(name, kind, center, size, where, outside)
                part["separate"] = separate
                tank["parts"].append(part)

# --- electronics ---

def build_electronics(spec, tank, room):
    codes = list(tanks_file["electronics"][spec["tech"]]) + spec.get("extra", [])
    x = room["x"]
    ring = room["ring"]
    roof = room["roof"]
    wide = room["turret_width"]
    has_turret = "turret" in spec
    where = "turret" if has_turret else "hull"
    gun = room["gun"]
    front = room["turret_front"]
    # the gunner sits on one side of the gun
    side = 1
    for role, spot, *_ in spec["crew"]:
        if "gunner" in role and isinstance(spot, str) and "L" in spot[1:]:
            side = -1
    places = {
        "magneto": ["Ignition magneto", [room["engine_x"] + 500, room["floor"] + 500, 260], [180, 180, 180], "hull", False],
        "radio": ["Radio", [room["turret_rear"] + 300, roof - 330, 0], [260, 260, 520], where, False],
        "radio_hull": ["Radio", [room["driver_x"] + 350, room["top"] - 260, room["low"] * 0.55], [260, 240, 440], "hull", False],
        "intercom": ["Intercom", [x - ring * 0.25, roof - 260, -side * ring * 0.36], [90, 120, 90], where, False],
        "battery": ["Batteries", [room["driver_x"] - 250, room["floor"] + 130, -room["low"] * 0.75], [420, 220, 220], "hull", False],
        "turret_drive": ["Turret drive", [x + ring * 0.36, room["top"] - 120, side * ring * 0.3], [220, 220, 220], where, False],
        "stabilizer": ["Gun stabilizer", [front - 700, gun[1] - 330, 0], [260, 160, 220], where, False],
        "sight": ["Gun sight", [front - 380, gun[1] + 90, side * 290], [560, 110, 110], where, False],
        "ir_light": ["Infrared searchlight", [front - 60, gun[1] + 260, side * 430], [220, 280, 280], where, True],
        "night_sight": ["Night sight", [front - 520, roof - 90, side * 420], [260, 190, 160], where, False],
        "rangefinder": ["Laser rangefinder", [front - 480, roof - 130, side * 270], [280, 130, 130], where, False],
        "computer": ["Fire control computer", [front - 760, gun[1] - 60, side * min(ring * 0.44, wide * 0.4)], [260, 300, 180], where, False],
        "wind": ["Wind sensor", [room["turret_rear"] + 250, roof + 200, 0], [60, 380, 60], where, True],
        "thermal": ["Thermal sight", [front - 700, roof + 130, side * wide * 0.24], [380, 260, 330], where, True],
        "panorama": ["Commander's sight", [x + ring * 0.05, roof + 230, side * wide * 0.2], [240, 420, 240], where, True],
        "screen": ["Battle computer", [x + ring * 0.12, roof - 330, side * ring * 0.42], [90, 230, 300], where, False],
        "gps": ["Navigation unit", [room["turret_rear"] + 420, roof - 160, -wide * 0.2], [180, 130, 220], where, False],
        "driver_screen": ["Driver's display", [room["driver_x"] + 560, room["top"] - 330, room["driver_z"]], [70, 180, 260], "hull", False],
        "warning": ["Laser warning sensor", [front - 260, roof + 60, -side * wide * 0.3], [110, 120, 110], where, True],
        "camera": ["Rear camera", [room["rear_end"] - 40, room["top"] - 120, 0], [70, 80, 120], "hull", True],
        "autoloader": ["Autoloader", [x - ring * 0.42, room["top"] + 40, 0], [220, 480, 420], where, False],
        "extinguisher": ["Fire extinguishers", [room["rear"] + room["bay"] + 330, room["floor"] + 300, room["low"] * 0.7], [180, 420, 180], "hull", False],
    }
    for code in codes:
        if code == "aps":
            for sx, sz in [(1, -1), (1, 1), (-1, -1), (-1, 1)]:
                px = (front if sx > 0 else room["turret_rear"]) - sx * 420
                tank["parts"].append(box("Protection radar", "electronics", [px, roof - 60, sz * wide * 0.44], [200, 240, 90], where, True))
            for sz in [-1, 1]:
                tank["parts"].append(box("Protection launcher", "electronics", [x - ring * 0.1, roof + 120, sz * wide * 0.36], [420, 240, 260], where, True))
            continue
        name, center, size, place, outside = places[code]
        kind = "drive" if code in ["turret_drive", "autoloader"] else "safety" if code == "extinguisher" else "electronics"
        tank["parts"].append(box(name, kind, center, size, place, outside))

# --- guns, tracks and wheels ---

def build_gun(gun, x, y, z, tank, where):
    d = gun["calibre"]
    length = gun["length"]
    tank["parts"].append(tube(gun.get("name", "Gun") + " barrel", "gun", [x + length / 2, y, z], abs(length), max(d * 0.85, 14), "x", where, True))
    # a gun that looks backwards has a negative length
    back = -1 if length > 0 else 1
    size = [min(max(300, d * 8), 1100), max(110, d * 2.6), max(100, d * 2.4)]
    tank["parts"].append(box(gun.get("name", "Gun") + " breech", "gun", [x + back * (150 + size[0] / 2), y, z], size, where))
    tank["guns"].append({"x": x, "y": y, "z": z, "length": length, "calibre": d, "brake": gun.get("brake", False),
                         "evacuator": gun.get("evacuator", 0), "where": where})

def build_tracks(spec, tank):
    h = spec["hull"]
    half = h["length"] / 2
    z = h["width"] / 2 - h["track"] / 2
    edges = tank["edges"]
    around = h.get("around", False)
    if around:
        # ww1: the track goes around the whole hull
        outline = [[p[0] * 1.012, p[1]] for p in edges["front"] + edges["rear"][::-1]]
        middle_y = (edges["bottom"] + edges["top"]) / 2
        outline = [[p[0], p[1] + (70 if p[1] > middle_y else -edges["bottom"] + 30)] for p in outline]
        wheel = 260
        top = edges["top"]
    else:
        wheel = h["wheels"][1]
        # the big wheels at both ends are higher up
        end = h.get("end_wheel", 620) / 2
        top = min(edges["step"] - 20, h.get("track_top", 5000))
        front_y = max(end + 60, top - end - 40)
        rear_y = front_y
        outline = []
        for i in range(7):
            a = math.radians(-60 + 25 * i)
            outline.append([half - end - 60 + (end + 50) * math.cos(a), front_y + (end + 50) * math.sin(a)])
        for i in range(7):
            a = math.radians(90 + 25 * i)
            outline.append([-half + end + 60 + (end + 50) * math.cos(a), rear_y + (end + 50) * math.sin(a)])
        ground = half * 0.72
        outline += [[-ground, 0.0], [ground - 60, 0.0]]
    count = h["wheels"][0]
    first = half * 0.66
    for side in [-1, 1]:
        name = "Left" if side < 0 else "Right"
        tank["belts"].append({"outline": outline, "z": side * z, "width": h["track"]})
        parts = tank["parts"]
        long = h["length"]
        parts.append(box(name + " track", "track", [0, 45, side * z], [long * 0.72, 90, h["track"]], "hull", True))
        parts.append(box(name + " track", "track", [0, top + (45 if around else -40), side * z], [long * 0.8, 70, h["track"]], "hull", True))
        for x in [half + 40, -half - 40] if around else [half - 60, -half + 60]:
            parts.append(box(name + " track", "track", [x, (top + 90) / 2 + 60, side * z], [90, (top - 90) * 0.6, h["track"]], "hull", True))
        for i in range(count):
            x = first - 2 * first * i / (count - 1)
            parts.append(tube(name + " wheel", "wheel", [x, wheel / 2 + 60, side * z], h["track"] * 0.6, wheel / 2, "z", "hull", True))
        if not around:
            for x, label in [(half - end - 60, "front"), (-half + end + 60, "rear")]:
                name2 = f"{name} drive wheel" if h.get("drive", "rear") == label else f"{name} guide wheel"
                parts.append(tube(name2, "wheel", [x, front_y, side * z], h["track"] * 0.6, end, "z", "hull", True))

# --- people ---

# hip is where the person sits, lean is how far they lean back in degrees
def make_person(role, hip, pose, lean, where):
    turn = math.radians(lean)

    def place(p, upper):
        x, y = p[0], p[1]
        if upper:
            x, y = x * math.cos(turn) - y * math.sin(turn), x * math.sin(turn) + y * math.cos(turn)
        return [hip[0] + x, hip[1] + y, hip[2] + p[2]]

    shapes = []
    lists = [(human["body"], False), (human["legs"][pose], None), (human["organs"], True)]
    for shape_list, is_organ in lists:
        for s in shape_list:
            upper = is_organ is not None
            shape = {"name": s["name"], "type": s["type"], "danger": s["danger"], "bone": s.get("bone", False),
                     "organ": s.get("organ", False) if is_organ is None else is_organ, "tilt": lean if upper else 0.0}
            if s["type"] == "round":
                shape["center"] = place(s["center"], upper)
                shape["size"] = [float(v) for v in s["size"]]
            else:
                shape["a"] = place(s["a"], upper)
                shape["b"] = place(s["b"], upper)
                shape["radius"] = float(s["radius"])
            shapes.append(shape)
    center = place([150, 330, 0], True) if pose == "sitting" else place([0, 50, 0], False)
    return {"role": role, "hip": hip, "pose": pose, "lean": lean, "where": where, "shapes": shapes,
            "center": center, "radius": 800.0 if pose == "sitting" else 960.0}

def build_crew(spec, tank, room):
    for role, spot, *more in spec["crew"]:
        standing = "stand" in more
        where = "hull"
        if isinstance(spot, str) and spot[0] == "T":
            # turret: left or right of the gun, front or rear
            where = "turret"
            ring = room["ring"]
            z = max(min(ring * 0.29, room["turret_width"] * 0.3), 210)
            z = -z if "L" in spot[1:] else z if "R" in spot[1:] else 0
            x = room["x"] - 160 + (ring * 0.17 if "F" in spot else -ring * 0.2 if "B" in spot else 0)
            z += spec["turret"].get("z", 0)
            roof = room["roof"]
        elif isinstance(spot, str):
            x = room["driver_x"]
            z = {"L": -0.52, "R": 0.52, "C": 0.0}[spot[1]] * room["low"]
            roof = room["top"]
        else:
            x, z = spot[0], spot[1]
            roof = spot[2] if len(spot) > 2 else room["top"]
        floor = room["floor"]
        # a person is about 950 mm from the seat to the top of the head
        if standing and roof - floor > 1790:
            tank["crew"].append(make_person(role, [x, floor + 860, z], "standing", 0.0, where))
            continue
        hip = max(floor + 150, roof - 1010)
        if where == "hull":
            hip = min(hip, floor + 330)
        space = roof - 40 - hip
        lean = 0.0
        if space < 950:
            # lean back until the head fits
            lean = min(62.0, math.degrees(math.acos(max(0.3, space / 950))))
        tank["crew"].append(make_person(role, [x, hip, z], "sitting", lean, where))

# --- make everything fit inside the armour ---

# does the armour cross the straight way from a to b
def is_crossed(tank, a, b):
    way = add(b, a, -1)
    length = math.sqrt(dot(way, way))
    if length < 1:
        return False
    d = normalized(way)
    for plate in tank["plates"]:
        if plate["outer"] or plate["name"] == "Engine room wall":
            continue
        t = hit_plate(plate, a, d)
        if t is not None and 0 < t < length:
            return True
    return False

# move and shrink the inner parts until they don't stick out
def fit_parts(tank, room):
    for part in tank["parts"]:
        # the gun has to go through the front
        if part["outside"] or part["kind"] == "gun":
            continue
        if part["where"] == "turret":
            middle = [room["x"], room["roof"] - 250, 0.0]
        else:
            # straight to the middle of the hull
            middle = [part["center"][0] * 0.5, (room["floor"] + room["top"]) / 2, 0.0]
        for i in range(60):
            c = part["center"]
            corners = [[c[0] + part["size"][0] / 2 * x, c[1] + part["size"][1] / 2 * y, c[2] + part["size"][2] / 2 * z]
                       for x in [-1, 1] for y in [-1, 1] for z in [-1, 1]]
            outside = is_crossed(tank, middle, c)
            if not outside and not any(is_crossed(tank, c, corner) for corner in corners):
                break
            part["center"] = add([v * 0.95 for v in c], middle, 0.05)
            # it only gets smaller when it is already inside
            if not outside:
                part["size"] = [v * 0.97 for v in part["size"]]

# is some part of this person outside of the armour
def is_stuck(tank, person):
    chest = add(person["hip"], [0.0, 60.0, 0.0])
    for shape in person["shapes"]:
        if shape["name"] == "Head":
            for x, y, z in [(0, 110, 0), (0, 0, 70), (0, 0, -70), (-90, 0, 0)]:
                if is_crossed(tank, chest, add(shape["center"], [x, y, z])):
                    return True
        elif shape["type"] == "limb" and not shape["organ"]:
            # the arms and legs are round, so check a bit further than the middle
            r = shape["radius"]
            for x, y, z in [(0, 0, 0), (r, 0, 0), (0, -r, 0), (0, 0, r), (0, 0, -r)]:
                if is_crossed(tank, chest, add(shape["b"], [x, y, z])):
                    return True
    return False

# the same for people, but they lean back or move instead of getting smaller
def fit_crew(tank, room):
    ways = [[move, lean] for move in range(16) for lean in ([0, 10, 20, 30, 40] if move % 3 == 0 else [0, 20])]
    ways.sort(key=lambda way: way[0] + way[1] / 6)
    for number, person in enumerate(tank["crew"]):
        if not is_stuck(tank, person):
            continue
        x = room["x"] - 100 if person["where"] == "turret" else person["hip"][0] - 1000
        for move, lean in ways:
            hip = person["hip"]
            share = move * 0.05
            hip = [hip[0] * (1 - share) + x * share, hip[1], hip[2] * (1 - share * 0.8)]
            if person["pose"] == "standing" and lean:
                continue
            moved = make_person(person["role"], hip, person["pose"], min(65.0, person["lean"] + lean), person["where"])
            if not is_stuck(tank, moved):
                tank["crew"][number] = moved
                break

# --- the whole tank ---

def build_tank(name):
    spec = tanks[name]
    h = spec["hull"]
    tank = {"id": name, "name": spec["name"], "plates": [], "parts": [], "crew": [], "belts": [], "guns": []}
    build_hull(spec, tank)
    edges = tank["edges"]
    top = edges["top"]
    floor = edges["bottom"] + h["floor"] + 15
    # sizes that are used to find a place for everything
    room = {"floor": floor, "top": top - h["deck"], "height": top - h["deck"] - floor, "low": edges["low"] - h["side_low"][0],
            "high": edges["high"] - h["side_high"][0], "step": edges["step"],
            "front": edge_x(edges["front"], floor + 250) - 120, "rear": edge_x(edges["rear"], floor + 250) + 100,
            "rear_end": -h["length"] / 2, "bay": h.get("bay", 0.27) * h["length"]}
    room["driver_x"] = h.get("driver_x", min(room["front"] - 850, edge_x(edges["front"], top - 400) - 300))
    room["driver_z"] = 0.0
    for role, spot, *_ in spec["crew"]:
        if "driver" in role and isinstance(spot, str) and room["driver_z"] == 0:
            room["driver_z"] = {"L": -0.52, "R": 0.52, "C": 0.0}.get(spot[1], 0.0) * room["low"]
    room["engine_x"] = h.get("engine_x", 0) if h.get("engine") == "middle" else room["rear"] + room["bay"] * 0.6
    # without a turret everything goes around the gun in the hull
    room.update({"x": h.get("room_x", 0.0), "ring": 2 * room["low"] * 0.9, "roof": top - h["deck"], "turret_width": 1.7 * room["low"],
                 "turret_front": room["front"], "turret_rear": room["rear"] + room["bay"], "gun": [room["front"], top - 350, 0.0]})
    if "cab" in spec:
        # a fixed box on top of the hull
        c = spec["cab"]
        roof = build_turret(c, top, tank, "cab")
        if c.get("main", False):
            # the crew and the gun are in here, like in the StuG
            room.update({"x": c["x"], "ring": c["ring"], "roof": roof - c["roof"], "turret_width": c["width"],
                         "turret_front": c["x"] + c["length"] / 2 - 100, "turret_rear": c["x"] - c["length"] / 2})
    if "turret" in spec:
        t = spec["turret"]
        roof = build_turret(t, top + t.get("raise", 0), tank, "turret")
        xs = [p[0] for plate in tank["plates"] if plate["where"] == "turret" and not plate["outer"] for p in plate["points"]]
        zs = [p[2] for plate in tank["plates"] if plate["where"] == "turret" and not plate["outer"] for p in plate["points"]]
        gun_y = top + t.get("raise", 0) + t.get("gun_y", 0.45) * t["height"]
        front = max(xs) - t["height"] * 0.45 * tan(t["front"][0])
        room.update({"x": t["x"], "ring": t["ring"], "roof": roof - t["roof"], "turret_width": max(zs) - min(zs),
                     "turret_front": front, "turret_rear": min(xs), "gun": [front, gun_y, t.get("z", 0)]})
        # overall is the length of the tank with the gun forward, so the barrel ends there
        gun = {**spec["gun"], "length": max(300, spec["gun"]["overall"] - h["length"] / 2 - front)}
        build_gun(gun, front, gun_y, t.get("z", 0), tank, "turret")
    for small in spec.get("small_turrets", []):
        build_turret(small, top, tank, "small")
    for gun in spec.get("hull_guns", []):
        build_gun(gun, gun["x"], gun["y"], gun["z"], tank, "hull")
        if "shield" in gun:
            w, high, mm = gun["shield"][0] / 2, gun["shield"][1] / 2, gun["shield"][2]
            x, y, z = gun["x"] + 120, gun["y"], gun["z"]
            points = [[x, y - high, z - w], [x, y - high, z + w], [x, y + high, z + w], [x, y + high, z - w]]
            tank["plates"].append(make_armour("Gun shield", points, [mm], [0.0, y, 0.0], "hull", True, outer=True))
    for s in spec.get("sponsons", []):
        # boxes with a gun on both sides of ww1 tanks: x, bottom, length, height, depth, mm
        for side in [-1, 1]:
            z1 = side * h["width"] / 2
            z2 = side * (h["width"] / 2 + s["depth"])
            x1, x2 = s["x"] + s["length"] / 2, s["x"] - s["length"] / 2
            y1, y2 = s["y"], s["y"] + s["height"]
            middle = [s["x"], (y1 + y2) / 2, side * (h["width"] / 2 - 200)]
            # the front is slanted, so the gun can shoot forward
            faces = [[[x1, y1, z1], [x1 - s["depth"], y1, z2], [x1 - s["depth"], y2, z2], [x1, y2, z1]],
                     [[x1 - s["depth"], y1, z2], [x2, y1, z2], [x2, y2, z2], [x1 - s["depth"], y2, z2]],
                     [[x2, y1, z1], [x2, y1, z2], [x2, y2, z2], [x2, y2, z1]],
                     [[x1, y2, z1], [x1 - s["depth"], y2, z2], [x2, y2, z2], [x2, y2, z1]],
                     [[x1, y1, z1], [x1 - s["depth"], y1, z2], [x2, y1, z2], [x2, y1, z1]]]
            for points in faces:
                tank["plates"].append(make_armour("Side gun box", points, [s["mm"]], middle, "hull"))
            build_gun(s["gun"], x1 - s["depth"] * 0.4, (y1 + y2) / 2, side * (h["width"] / 2 + s["depth"] * 0.45), tank, "hull")
    build_drive(spec, tank, room)
    build_stores(spec, tank, room)
    build_electronics(spec, tank, room)
    build_tracks(spec, tank)
    build_crew(spec, tank, room)
    fit_parts(tank, room)
    fit_crew(tank, room)
    add_reactive(tank)
    tank["volume_m3"] = free_volume(tank, room)
    tank["room"] = room
    tank["bhn"] = float(h.get("bhn", 260))
    return rounded(tank)

# short numbers, so the files for the game stay small
def rounded(value):
    if isinstance(value, float):
        # + 0.0 turns -0.0 into 0.0, which of them comes out depends on the computer
        return (round(value, 4) if abs(value) <= 1 else round(value, 1)) + 0.0
    if isinstance(value, dict):
        return {key: rounded(v) for key, v in value.items()}
    if isinstance(value, (list, tuple)):
        return [rounded(v) for v in value]
    return value

# a person behind a steel plate, to see what fragments do
def build_test_stand(pose, mm=20.0):
    points = [[800.0, 0.0, -1000.0], [800.0, 0.0, 1000.0], [800.0, 2000.0, 1000.0], [800.0, 2000.0, -1000.0]]
    tank = {"id": "stand_" + pose, "name": f"Dummy behind a plate ({pose})", "plates": [], "parts": [], "belts": [], "guns": [], "bhn": 260.0}
    tank["plates"].append(make_armour("Test plate", points, [mm], [0.0, 1000.0, 0.0], "hull"))
    tank["crew"] = [make_person("Dummy", [-300.0, 865.0 if pose == "standing" else 500.0, 0.0], pose, 0.0, "hull")]
    return rounded(tank)
