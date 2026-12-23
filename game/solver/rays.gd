# straight lines through a tank: which plates, parts and people are on the way
# same as ml/armoursim/rays.py, but with Vector3 because it is a lot faster here
extends RefCounted

# hits are Vector2(where it goes in, where it comes out), this one means it didn't hit
const MISS = Vector2(INF, -INF)

static var loaded = {}

static func vector(p):
	return Vector3(p[0], p[1], p[2])

# tanks are built by python (make_game_tanks.py), here they only get ready for the calculations
static func load_tank(id):
	if loaded.has(id):
		return loaded[id]
	var tank = JSON.parse_string(FileAccess.get_file_as_string("res://data/tanks/%s.json" % id))
	for plate in tank["plates"]:
		plate["normal"] = vector(plate["normal"])
		var points = PackedVector3Array()
		for p in plate["points"]:
			points.append(vector(p))
		plate["points"] = points
		# look at the plate from the side where it is the biggest, then it is a flat 2d shape
		var n = plate["normal"].abs()
		var skip = 0
		for axis in [1, 2]:
			if n[axis] > n[skip]:
				skip = axis
		plate["a"] = 1 if skip == 0 else 0
		plate["b"] = 1 if skip == 2 else 2
	for part in tank["parts"]:
		part["center"] = vector(part["center"])
		part["size"] = vector(part["size"])
		if part["type"] == "tube":
			var axis = "xyz".find(part["axis"])
			part["from"] = part["center"]
			part["to"] = part["center"]
			part["from"][axis] -= part["size"][axis] / 2
			part["to"][axis] += part["size"][axis] / 2
			part["radius"] = part["size"][(axis + 1) % 3] / 2
	for person in tank["crew"]:
		person["center"] = vector(person["center"])
		person["hip"] = vector(person["hip"])
		for shape in person["shapes"]:
			for key in ["center", "size", "a", "b"]:
				if shape.has(key):
					shape[key] = vector(shape[key])
	loaded[id] = tank
	return tank

# distance to the plate or INF
static func hit_plate(plate, o, d):
	var n = plate["normal"]
	var slope = n.dot(d)
	if abs(slope) < 1e-6:
		return INF
	var points = plate["points"]
	var t = n.dot(points[0] - o) / slope
	var p = o + d * t
	var a = plate["a"]
	var b = plate["b"]
	var pa = p[a]
	var pb = p[b]
	var inside = false
	var p1 = points[-1]
	for p2 in points:
		if (p1[b] > pb) != (p2[b] > pb):
			if pa < p1[a] + (p2[a] - p1[a]) * (pb - p1[b]) / (p2[b] - p1[b]):
				inside = not inside
		p1 = p2
	if not inside:
		return INF
	var hole = plate["hole"]
	if hole != null and Vector2(p.x - hole[0], p.z - hole[1]).length() < hole[2]:
		return INF
	return t

static func hit_box(center, size, o, d):
	var t1 = -1e9
	var t2 = 1e9
	for i in range(3):
		if abs(d[i]) < 1e-9:
			if abs(o[i] - center[i]) > size[i] / 2:
				return MISS
			continue
		var a = (center[i] - size[i] / 2 - o[i]) / d[i]
		var b = (center[i] + size[i] / 2 - o[i]) / d[i]
		t1 = max(t1, min(a, b))
		t2 = min(t2, max(a, b))
	return Vector2(t1, t2) if t1 < t2 else MISS

static func hit_ball(center, radius, o, d):
	var to = o - center
	var b = to.dot(d)
	var under = b * b - to.dot(to) + radius * radius
	if under <= 0:
		return MISS
	return Vector2(-b - sqrt(under), -b + sqrt(under))

# tube from a to b
static func hit_tube(a, b, radius, o, d):
	var line = b - a
	var length = line.length()
	line /= length
	var to = o - a
	var d_along = d.dot(line)
	var o_along = to.dot(line)
	# only the part that goes across the tube
	var d2 = d - line * d_along
	var o2 = to - line * o_along
	var qa = d2.dot(d2)
	var qb = o2.dot(d2)
	var qc = o2.dot(o2) - radius * radius
	var t1 = -1e9
	var t2 = 1e9
	if qa < 1e-9:
		if qc > 0:
			return MISS
	else:
		var under = qb * qb - qa * qc
		if under <= 0:
			return MISS
		t1 = (-qb - sqrt(under)) / qa
		t2 = (-qb + sqrt(under)) / qa
	if abs(d_along) < 1e-9:
		return Vector2(t1, t2) if o_along >= 0 and o_along <= length else MISS
	var c1 = -o_along / d_along
	var c2 = (length - o_along) / d_along
	t1 = max(t1, min(c1, c2))
	t2 = min(t2, max(c1, c2))
	return Vector2(t1, t2) if t1 < t2 else MISS

# organs and limbs, extra makes them bigger because a shell is much wider than a line
static func hit_shape(shape, o, d, extra = 0.0):
	if shape["type"] == "limb":
		var radius = shape["radius"] + extra
		var hit = MISS
		for h in [hit_tube(shape["a"], shape["b"], radius, o, d), hit_ball(shape["a"], radius, o, d), hit_ball(shape["b"], radius, o, d)]:
			hit = Vector2(min(hit.x, h.x), max(hit.y, h.y))
		return hit
	# turn and squash everything so the organ becomes a ball with radius 1
	var turn = deg_to_rad(shape["tilt"])
	var c = cos(turn)
	var s = sin(turn)
	var to = o - shape["center"]
	var size = shape["size"] + Vector3(extra, extra, extra)
	var o2 = Vector3(to.x * c + to.y * s, to.y * c - to.x * s, to.z) / size
	var d2 = Vector3(d.x * c + d.y * s, d.y * c - d.x * s, d.z) / size
	var qa = d2.dot(d2)
	var qb = o2.dot(d2)
	var under = qb * qb - qa * (o2.dot(o2) - 1)
	if under <= 0:
		return MISS
	return Vector2((-qb - sqrt(under)) / qa, (-qb + sqrt(under)) / qa)

static func hit_part(part, o, d):
	if part["type"] == "box":
		return hit_box(part["center"], part["size"], o, d)
	return hit_tube(part["from"], part["to"], part["radius"], o, d)

# everything on the line after `start`, sorted: [distance, distance out, "plate"/"part"/"person", number]
static func trace(tank, o, d, start = 0.0, extra = 0.0):
	var found = []
	var plates = tank["plates"]
	for i in range(plates.size()):
		var t = hit_plate(plates[i], o, d)
		if t != INF and t > start:
			found.append([t, t, "plate", i, found.size()])
	var parts = tank["parts"]
	for i in range(parts.size()):
		var hit = hit_part(parts[i], o, d)
		if hit.y > start:
			found.append([max(hit.x, start), hit.y, "part", i, found.size()])
	var crew = tank["crew"]
	for i in range(crew.size()):
		var hit = hit_ball(crew[i]["center"], crew[i]["radius"] + extra, o, d)
		if hit.y > start:
			found.append([max(hit.x, start), hit.y, "person", i, found.size()])
	# when two are at the same distance keep the order, like python does
	found.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[4] < b[4]))
	return found
