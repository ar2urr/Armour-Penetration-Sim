# straight lines through a tank: which plates, parts and people are on the way
import math

def add(a, b, times=1.0):
    return [a[0] + b[0] * times, a[1] + b[1] * times, a[2] + b[2] * times]

def dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]

def cross(a, b):
    return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]

def normalized(a):
    length = math.sqrt(dot(a, a))
    return [a[0] / length, a[1] / length, a[2] / length]

# --- where does a straight line meet things ---
# the line starts at o and goes in the direction d, distances are in mm

def hit_plate(plate, o, d):
    n = plate["normal"]
    slope = dot(n, d)
    if abs(slope) < 1e-6:
        return None
    points = plate["points"]
    t = dot(n, add(points[0], o, -1)) / slope
    p = add(o, d, t)
    # look at the plate from the side where it is the biggest, then it is a flat 2d shape
    skip = 0
    for axis in [1, 2]:
        if abs(n[axis]) > abs(n[skip]):
            skip = axis
    a = 1 if skip == 0 else 0
    b = 1 if skip == 2 else 2
    inside = False
    for i in range(len(points)):
        p1 = points[i - 1]
        p2 = points[i]
        if (p1[b] > p[b]) != (p2[b] > p[b]):
            if p[a] < p1[a] + (p2[a] - p1[a]) * (p[b] - p1[b]) / (p2[b] - p1[b]):
                inside = not inside
    if not inside:
        return None
    hole = plate["hole"]
    if hole and math.hypot(p[0] - hole[0], p[2] - hole[1]) < hole[2]:
        return None
    return t

# these return [where it goes in, where it comes out] or None
def hit_box(center, size, o, d):
    t1 = -1e9
    t2 = 1e9
    for i in range(3):
        if abs(d[i]) < 1e-9:
            if abs(o[i] - center[i]) > size[i] / 2:
                return None
            continue
        a = (center[i] - size[i] / 2 - o[i]) / d[i]
        b = (center[i] + size[i] / 2 - o[i]) / d[i]
        t1 = max(t1, min(a, b))
        t2 = min(t2, max(a, b))
    return [t1, t2] if t1 < t2 else None

def hit_ball(center, radius, o, d):
    to = add(o, center, -1)
    b = dot(to, d)
    under = b * b - dot(to, to) + radius * radius
    if under <= 0:
        return None
    return [-b - math.sqrt(under), -b + math.sqrt(under)]

# tube from a to b
def hit_tube(a, b, radius, o, d):
    line = add(b, a, -1)
    length = math.sqrt(dot(line, line))
    line = [line[0] / length, line[1] / length, line[2] / length]
    to = add(o, a, -1)
    d_along = dot(d, line)
    o_along = dot(to, line)
    # only the part that goes across the tube
    d2 = add(d, line, -d_along)
    o2 = add(to, line, -o_along)
    qa = dot(d2, d2)
    qb = dot(o2, d2)
    qc = dot(o2, o2) - radius * radius
    t1 = -1e9
    t2 = 1e9
    if qa < 1e-9:
        if qc > 0:
            return None
    else:
        under = qb * qb - qa * qc
        if under <= 0:
            return None
        t1 = (-qb - math.sqrt(under)) / qa
        t2 = (-qb + math.sqrt(under)) / qa
    if abs(d_along) < 1e-9:
        return [t1, t2] if 0 <= o_along <= length else None
    c1 = -o_along / d_along
    c2 = (length - o_along) / d_along
    t1 = max(t1, min(c1, c2))
    t2 = min(t2, max(c1, c2))
    return [t1, t2] if t1 < t2 else None

# organs and limbs, extra makes them bigger because a shell is much wider than a line
def hit_shape(shape, o, d, extra=0.0):
    if shape["type"] == "limb":
        hits = [hit_tube(shape["a"], shape["b"], shape["radius"] + extra, o, d),
                hit_ball(shape["a"], shape["radius"] + extra, o, d), hit_ball(shape["b"], shape["radius"] + extra, o, d)]
        hits = [h for h in hits if h]
        return [min(h[0] for h in hits), max(h[1] for h in hits)] if hits else None
    # turn and squash everything so the organ becomes a ball with radius 1
    turn = math.radians(shape["tilt"])
    c, s = math.cos(turn), math.sin(turn)
    to = add(o, shape["center"], -1)
    size = [v + extra for v in shape["size"]]
    o2 = [(to[0] * c + to[1] * s) / size[0], (to[1] * c - to[0] * s) / size[1], to[2] / size[2]]
    d2 = [(d[0] * c + d[1] * s) / size[0], (d[1] * c - d[0] * s) / size[1], d[2] / size[2]]
    qa = dot(d2, d2)
    qb = dot(o2, d2)
    under = qb * qb - qa * (dot(o2, o2) - 1)
    if under <= 0:
        return None
    return [(-qb - math.sqrt(under)) / qa, (-qb + math.sqrt(under)) / qa]

def hit_part(part, o, d):
    if part["type"] == "box":
        return hit_box(part["center"], part["size"], o, d)
    i = "xyz".index(part["axis"])
    a = list(part["center"])
    b = list(part["center"])
    a[i] -= part["size"][i] / 2
    b[i] += part["size"][i] / 2
    return hit_tube(a, b, part["size"][(i + 1) % 3] / 2, o, d)

# everything on the line after `start`, sorted: [distance, distance out, "plate"/"part"/"person", number]
def trace(tank, o, d, start=0.0, extra=0.0):
    found = []
    for i, plate in enumerate(tank["plates"]):
        t = hit_plate(plate, o, d)
        if t is not None and t > start:
            found.append([t, t, "plate", i])
    for i, part in enumerate(tank["parts"]):
        hit = hit_part(part, o, d)
        if hit and hit[1] > start:
            found.append([max(hit[0], start), hit[1], "part", i])
    for i, person in enumerate(tank["crew"]):
        hit = hit_ball(person["center"], person["radius"] + extra, o, d)
        if hit and hit[1] > start:
            found.append([max(hit[0], start), hit[1], "person", i])
    found.sort(key=lambda f: f[0])
    return found
