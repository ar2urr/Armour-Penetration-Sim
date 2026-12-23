# makes everything that sits on the armour of a tank: hatches, boxes, exhausts, guards over the tracks...
# only for looks, a shell doesn't notice any of it. tank_looks.gd says what every tank has
# the result is a list of simple shapes, so 3D and fast mode can use the same ones. All lengths in mm
extends RefCounted

const Looks = preload("res://ui/tank_looks.gd")

# a shape is {"mesh", "place", "color", "where"} or, for flat sheets, {"points", "thick", "color", "where"}
var shapes = []
var tank
var look
var where = "hull"

# the size of the tank, x is forward and z is to the right
var front = 0.0
var rear = 0.0
var bottom = 0.0
var top = 0.0
# the hull gets wider above the tracks at this height
var step = 0.0
var low = 0.0
var high = 0.0
var step_front = 0.0
var step_rear = 0.0
var track_in = 0.0
var track_out = 0.0
var track_top = 0.0
var track_front = 0.0
var track_rear = 0.0
# the turret, or the cab of a tank without one
var on = "turret"
var turret_x = 0.0
var turret_z = 0.0
var turret_front = 0.0
var turret_rear = 0.0
var turret_half = 0.0
var turret_low = 0.0
var turret_top = 0.0

# colours without paint have alpha 0
static func bare(color):
	return Color(color.r, color.g, color.b, 0.0)

static var DARK = bare(Color("17191b"))
static var RUBBER = bare(Color("26282a"))
static var STEEL = bare(Color("3d4145"))
static var RUST = bare(Color("4d392d"))
static var WOOD = bare(Color("6e5a3e"))
static var CLOTH = bare(Color("35382d"))
static var GLASS = bare(Color("1d3340"))
static var LAMP = bare(Color("b9b8aa"))
static var WHITE = bare(Color("b4b2a8"))
static var RED = bare(Color("a02a22"))
# paint with a bit of shadow, so things stand out from the armour
const PAINT = Color(0.93, 0.93, 0.93)
const SHADE = Color(0.78, 0.78, 0.78)
const DEEP = Color(0.5, 0.5, 0.5)

static func make(new_tank):
	var maker = new()
	maker.tank = new_tank
	maker.look = Looks.get_look(new_tank)
	# the simple dummies stay as they are
	if new_tank["parts"].is_empty():
		return []
	maker.measure()
	maker.add_all()
	return maker.shapes

# --- simple shapes ---

func add(mesh, place, color):
	shapes.append({"mesh": mesh, "place": place, "color": color, "where": where})

func box(center, size, color = PAINT, spin = Basis.IDENTITY):
	add("box", Transform3D(spin * Basis.from_scale(size), center), color)

func ball(center, size, color = PAINT, spin = Basis.IDENTITY):
	add("ball", Transform3D(spin * Basis.from_scale(size), center), color)

# top is how wide the end is compared to the start
func tube(from, to, radius, color = PAINT, top_share = 1.0):
	var way = to - from
	if way.length() < 0.1:
		return
	var spin = stand(way.normalized())
	add("tube:%.2f" % top_share, Transform3D(spin * Basis.from_scale(Vector3(radius, way.length(), radius)), (from + to) / 2), color)

# a flat plate from a few corners
func sheet(points, thick, color = PAINT):
	shapes.append({"points": PackedVector3Array(points), "thick": thick, "color": color, "where": where})

# a bent pipe or rope
func rope(points, radius, color):
	for i in range(1, points.size()):
		tube(points[i - 1], points[i], radius, color)

# y goes along this direction
static func stand(up):
	var side = up.cross(Vector3.UP if abs(up.y) < 0.9 else Vector3.RIGHT).normalized()
	return Basis(side, up, side.cross(up))

# --- finding the armour ---

# distance in mm from this place to the edge of the plate, below 0 is outside
static func edge_distance(plate, p):
	var flat = PackedVector2Array()
	var near = INF
	var points = plate["points"]
	for i in range(points.size()):
		flat.append(Vector2(points[i][plate["a"]], points[i][plate["b"]]))
		near = min(near, p.distance_to(Geometry3D.get_closest_point_to_segment(p, points[i - 1], points[i])))
	return near if Geometry2D.is_point_in_polygon(Vector2(p[plate["a"]], p[plate["b"]]), flat) else -near

func belongs(plate):
	return (plate["where"] == "turret") == (where == "turret") and not "skirt" in plate["name"] and plate["name"] != "Engine room wall"

# the outermost plate on the line through p along this direction, seen from outside:
# a transform that stands on it with y outwards and x forward, or null
func surface(p, out, slope = 0.25):
	var best = null
	var found = null
	for plate in tank["plates"]:
		var facing = plate["normal"].dot(out)
		if facing < slope or not belongs(plate) or plate["name"] == "Gun shield":
			continue
		var place = p + out * plate["normal"].dot(plate["points"][0] - p) / facing
		if (best != null and place.dot(out) <= best) or edge_distance(plate, place) < 0:
			continue
		if plate["hole"] != null and Vector2(place.x - plate["hole"][0], place.z - plate["hole"][1]).length() < plate["hole"][2]:
			continue
		best = place.dot(out)
		found = [plate, place]
	if found == null:
		return null
	return lay(found[1], found[0]["normal"])

static func lay(place, n):
	var x = Vector3.RIGHT if abs(n.x) < 0.95 else Vector3.UP
	x = (x - n * n.dot(x)).normalized()
	return Transform3D(Basis(x, n, x.cross(n)), place)

func roof(x, z):
	return surface(Vector3(x, 0, z), Vector3.UP)

# the flat part of the roof that is closest to this person, on the way to the middle
func flat_roof(from):
	var middle = Vector3(turret_x, 0, turret_z) if where == on else Vector3(from.x - 500, 0, 0)
	for i in range(11):
		var p = from.lerp(middle, i * 0.08)
		var spot = roof(p.x, p.z)
		if spot != null and spot.basis.y.y > (0.85 if where == on else 0.35):
			return spot
	return null

func wall(x, y, side, slope = 0.25):
	return surface(Vector3(x, y, 0), Vector3(0, 0, side), slope)

func nose(y, z, way = 1):
	return surface(Vector3(0, y, z), Vector3(way, 0, 0))

# things that stand on a surface: place is x, how far out, z on that surface
# is there room for something this big, or is something else already there
func is_free(p, half_x, half_y):
	for shape in shapes:
		if shape["where"] != where or not shape.has("mesh"):
			continue
		var place = shape["place"]
		var size = place.basis.x.abs() + place.basis.y.abs() + place.basis.z.abs()
		if shape["mesh"] == "box" or shape["mesh"].begins_with("tube"):
			size *= 0.5 if shape["mesh"] == "box" else 0.8
			var away = (place.origin - p).abs()
			if place.origin.z * p.z > 0 and away.x < size.x + half_x and away.y < size.y + half_y and away.z < size.z + 250:
				return false
	return true

func box_on(spot, place, size, color = PAINT):
	add("box", spot * Transform3D(Basis.from_scale(size), place), color)

func tube_on(spot, from, to, radius, color = PAINT, top_share = 1.0):
	tube(spot * from, spot * to, radius, color, top_share)

# --- how big the tank is ---

func measure():
	front = -INF
	rear = INF
	low = INF
	for plate in tank["plates"]:
		var name = plate["name"]
		for p in plate["points"]:
			if name.begins_with("Hull"):
				front = max(front, p.x)
				rear = min(rear, p.x)
			if name == "Hull roof":
				top = p.y
			elif name == "Hull floor":
				bottom = p.y
			elif name == "Hull left side, low":
				low = abs(p.z)
			elif name == "Hull floor over the track":
				step = p.y
				step_front = max(step_front, p.x)
				step_rear = min(step_rear, p.x)
				high = max(high, abs(p.z))
	low = min(low, 5000.0)
	high = max(high, low)
	if step == 0.0:
		step = top
		step_front = front
		step_rear = rear
	for belt in tank["belts"]:
		track_in = abs(belt["z"]) - belt["width"] / 2
		track_out = abs(belt["z"]) + belt["width"] / 2
		track_front = -INF
		track_rear = INF
		for p in belt["outline"]:
			track_front = max(track_front, p[0])
			track_rear = min(track_rear, p[0])
			track_top = max(track_top, p[1] + 60)
	var plates = tank["plates"].filter(func(plate): return plate["where"] == "turret")
	if plates.is_empty():
		on = "hull"
		plates = tank["plates"].filter(func(plate): return plate["name"].begins_with("Cab"))
	turret_front = -INF
	turret_rear = INF
	turret_low = INF
	for plate in plates:
		if plate["name"] == "Gun shield":
			continue
		for p in plate["points"]:
			turret_front = max(turret_front, p.x)
			turret_rear = min(turret_rear, p.x)
			turret_low = min(turret_low, p.y)
			turret_top = max(turret_top, p.y)
	if plates.is_empty():
		turret_front = 0.0
		turret_rear = 0.0
		turret_low = top
		turret_top = top
	turret_x = (turret_front + turret_rear) / 2
	for gun in tank["guns"]:
		if gun["where"] == "turret":
			turret_z = gun["z"]
			break
	for plate in plates:
		for p in plate["points"]:
			turret_half = max(turret_half, abs(p.z - turret_z))

func has(name):
	return name in look["extra"]

func around():
	# the track goes over the whole hull
	return track_top > top

# --- everything ---

func add_all():
	add_guards()
	add_skirts()
	add_springs()
	add_roof()
	add_deck()
	add_front()
	add_rear()
	add_walls()
	add_rivets()
	add_mantlets()
	for name in look["extra"]:
		if has_method("extra_" + name):
			call("extra_" + name)
	if look["tools"]:
		add_tools()
	add_mark()

# plates over the tracks, with boxes on them
func add_guards():
	if around() or not look["guards"]:
		return
	var y = track_top + 25
	var open = track_out - high > 120
	for side in [-1, 1]:
		var a = side * (high if open else low)
		var b = side * (track_out + 10)
		var x1 = track_front - 60
		var x2 = track_rear + 60
		if open:
			sheet([Vector3(x1, y, a), Vector3(x1, y, b), Vector3(x2, y, b), Vector3(x2, y, a)], Vector3(0, -14, 0))
			sheet([Vector3(x1, y, b), Vector3(x2, y, b), Vector3(x2, y - 45, b), Vector3(x1, y - 45, b)], Vector3(0, 0, -side * 12), SHADE)
		else:
			# only in front of and behind the wide part of the hull
			y = max(y, step - 5)
			if x1 - step_front > 80:
				sheet([Vector3(step_front - 20, y, a), Vector3(step_front - 20, y, b), Vector3(x1, y, b), Vector3(x1, y, a)], Vector3(0, -14, 0))
			else:
				x1 = step_front
			if step_rear - x2 > 80:
				sheet([Vector3(step_rear + 20, y, a), Vector3(step_rear + 20, y, b), Vector3(x2, y, b), Vector3(x2, y, a)], Vector3(0, -14, 0))
			else:
				x2 = step_rear
		# the ends go down in front of the track
		sheet([Vector3(x1, y, a), Vector3(x1, y, b), Vector3(max(x1, track_front) + 90, y - 170, b), Vector3(max(x1, track_front) + 90, y - 170, a)], Vector3(-6, -12, 0), SHADE)
		sheet([Vector3(x2, y, a), Vector3(x2, y, b), Vector3(min(x2, track_rear) - 70, y - 200, b), Vector3(min(x2, track_rear) - 70, y - 200, a)], Vector3(6, -12, 0), SHADE)
		if open:
			add_boxes(side, y, x1 - 350, x2 + 250)

func add_boxes(side, y, x1, x2):
	var room = track_out - high
	var count = look["boxes"][0 if side < 0 else 1]
	# the diesel tanks and boxes that can be hit are already there
	var taken = []
	for part in tank["parts"]:
		if part["outside"] and part["where"] == "hull" and part["center"].z * side > 0 and not part["kind"] in ["wheel", "track", "gun"]:
			taken.append([part["center"].x - part["size"].x / 2 - 40, part["center"].x + part["size"].x / 2 + 40])
	var length = (x1 - x2) / max(count, 1)
	for i in range(count):
		var size = Vector3(min(length * 0.8, 1150.0), min(top - y + 60, 260.0) * (1.0 if i % 2 == 0 else 0.85), room * 0.78)
		if size.y < 90:
			size.y = 170
		var x = x1 - length * (i + 0.5)
		if taken.any(func(t): return x + size.x / 2 > t[0] and x - size.x / 2 < t[1]):
			continue
		var center = Vector3(x, y + size.y / 2, side * (high + room * 0.48))
		box(center, size)
		# the lid and its locks
		box(center + Vector3(0, size.y / 2, 0), Vector3(size.x + 16, 22, size.z + 16), SHADE)
		for share in [-0.3, 0.3]:
			box(center + Vector3(size.x * share, size.y * 0.28, side * size.z / 2), Vector3(45, 70, 22), DEEP)

func add_skirts():
	for plate in tank["plates"]:
		if not "skirt" in plate["name"]:
			continue
		var a = plate["points"][0]
		var b = plate["points"][2]
		var side = sign(a.z)
		var z = a.z + side * 6
		var long = abs(a.x - b.x)
		var count = int(round(long / 900))
		for i in range(count + 1):
			box(Vector3(b.x + long * i / count, (a.y + b.y) / 2, z), Vector3(16, abs(a.y - b.y), 6), DEEP)
			if i < count:
				# hinges, and rubber at the bottom
				for share in [0.25, 0.75]:
					box(Vector3(b.x + long * (i + share) / count, a.y - 30, z), Vector3(110, 60, 26), SHADE)
		box(Vector3((a.x + b.x) / 2, b.y - 55, a.z), Vector3(long, 130, 12), RUBBER)
		if has("heavy_skirts"):
			# much thicker in front of the crew
			for i in range(3):
				var x = max(a.x, b.x) - long / count * (i + 0.5)
				box(Vector3(x, (a.y + b.y) / 2 + 10, z + side * 28), Vector3(long / count - 30, abs(a.y - b.y) - 20, 56))
				for share in [-0.3, 0.3]:
					box(Vector3(x + long / count * share, (a.y + b.y) / 2, z + side * 60), Vector3(60, 60, 16), DEEP)

func wheels(name):
	var found = tank["parts"].filter(func(part): return part["kind"] == "wheel" and part["name"].ends_with(name))
	found.sort_custom(func(a, b): return a["center"].x > b["center"].x)
	return found

func add_springs():
	for side in [-1, 1]:
		var row = wheels(" wheel").filter(func(part): return not "drive" in part["name"] and not "guide" in part["name"] and part["center"].z * side > 0)
		if row.size() < 2:
			continue
		var z = row[0]["center"].z
		var r = row[0]["radius"]
		var width = row[0]["size"].z
		var y = row[0]["center"].y
		var belt_top = track_top - 85
		if look["springs"] == "vvss":
			# two wheels in every bogie with a small wheel on top
			for i in range(0, row.size() - 1, 2):
				var x = (row[i]["center"].x + row[i + 1]["center"].x) / 2
				var out = z + side * width * 0.32
				sheet([Vector3(x - 150, y + 20, out), Vector3(x + 150, y + 20, out), Vector3(x + 210, belt_top - 190, out), Vector3(x - 210, belt_top - 190, out)], Vector3(0, 0, -side * width * 0.7))
				for way in [-1, 1]:
					tube(Vector3(x + way * 60, y + 10, out), Vector3(row[i if way > 0 else i + 1]["center"].x, y, out), 48, SHADE)
					tube(Vector3(x + way * 95, y + 60, out + side * 14), Vector3(x + way * 95, belt_top - 200, out + side * 14), 55, DEEP)
				tube(Vector3(x - 190, belt_top - 85, z - width * 0.45), Vector3(x - 190, belt_top - 85, z + width * 0.45), 75, STEEL)
				box(Vector3(x - 110, belt_top - 150, z), Vector3(220, 60, 60), SHADE)
		elif look["springs"] in ["leaf", "arms"]:
			var inside = z - side * width * 0.2
			for i in range(0, row.size() - 1, 2):
				var a = row[i]["center"]
				var b = row[i + 1]["center"]
				var middle = (a + b) / 2
				if look["springs"] == "leaf":
					var out = z + side * width * 0.42
					var h = min(y + max(r * 0.75, 170), belt_top - 160)
					# a pack of springs that gets shorter at the bottom
					for j in range(4):
						box(Vector3(middle.x, h - j * 24, out), Vector3(abs(a.x - b.x) * (1.0 - j * 0.2), 18, 70), DEEP if j % 2 else SHADE)
					box(Vector3(middle.x, h - 40, out), Vector3(110, 150, 90))
					for p in [a, b]:
						tube(Vector3(middle.x, h - 60, out), Vector3(p.x, y, out), 34, SHADE)
				else:
					for p in [a, b]:
						tube(Vector3(p.x + 200, y + 190, inside), Vector3(p.x, y, inside), 50, SHADE)
		for i in range(look["rollers"]):
			# the track lies on these
			var x = lerp(row[0]["center"].x - 100, row[-1]["center"].x + 100, (i + 0.5) / look["rollers"])
			var h = belt_top - 100
			tube(Vector3(x, h, z - width * 0.45), Vector3(x, h, z + width * 0.45), 95, RUBBER)
			tube(Vector3(x, h, z - width * 0.48), Vector3(x, h, z + width * 0.48), 66)

# --- roof ---

func hatch(spot, wide, kind):
	if kind == "square":
		box_on(spot, Vector3(0, 18, 0), Vector3(wide * 1.9, 36, wide * 1.8), SHADE)
		for side in [-1, 1]:
			box_on(spot, Vector3(0, 42, side * wide * 0.45), Vector3(wide * 1.7, 26, wide * 0.8))
			box_on(spot, Vector3(wide * 0.3, 65, side * wide * 0.45), Vector3(120, 22, 26), DEEP)
		return
	tube_on(spot, Vector3.ZERO, Vector3(0, 34, 0), wide, SHADE)
	tube_on(spot, Vector3(0, 34, 0), Vector3(0, 62, 0), wide * 0.86, PAINT, 0.88)
	box_on(spot, Vector3(-wide * 0.9, 40, 0), Vector3(90, 60, wide * 0.8), DEEP)
	box_on(spot, Vector3(wide * 0.25, 74, 0), Vector3(26, 22, 130), DEEP)

# a small tower with windows all around
func cupola(spot, wide, kind):
	if kind == "none":
		return
	if kind == "wide":
		hatch(spot, wide * 1.25, "round")
		return
	var high_one = {"drum": 210, "low": 110, "dome": 190, "gun": 300}[kind]
	tube_on(spot, Vector3(0, -40, 0), Vector3(0, high_one, 0), wide, PAINT, 0.92)
	var count = 7
	for i in range(count):
		var way = Vector3(cos(TAU * i / count), 0, sin(TAU * i / count))
		var place = spot * Transform3D(Basis(way, Vector3.UP, way.cross(Vector3.UP)), way * wide * 0.93 + Vector3(0, high_one * 0.62, 0))
		add("box", place * Transform3D(Basis.from_scale(Vector3(60, high_one * 0.42, wide * 0.5)), Vector3.ZERO), SHADE)
		add("box", place * Transform3D(Basis.from_scale(Vector3(14, high_one * 0.2, wide * 0.36)), Vector3(28, 0, 0)), GLASS)
	if kind == "dome":
		ball(spot * Vector3(0, high_one, 0), Vector3(wide * 0.88, 130, wide * 0.88))
		return
	tube_on(spot, Vector3(0, high_one, 0), Vector3(0, high_one + 34, 0), wide * 0.88, SHADE, 0.9)
	box_on(spot, Vector3(-wide * 0.8, high_one + 20, 0), Vector3(100, 50, wide * 0.7), DEEP)
	if kind == "gun":
		tube_on(spot, Vector3(wide * 0.7, high_one * 0.6, 0), Vector3(wide + 850, high_one * 0.6, 0), 24, STEEL)

func machine_gun(place, kind, spin = Basis.IDENTITY):
	var spot = Transform3D(spin, place)
	var big = kind != "light"
	var long = 1500.0 if big else 1000.0
	tube_on(spot, Vector3(0, -160, 0), Vector3(0, 60, 0), 30, STEEL)
	if kind == "remote":
		box_on(spot, Vector3(-40, 60, 0), Vector3(420, 200, 260))
		box_on(spot, Vector3(60, 130, 210), Vector3(240, 180, 150), SHADE)
		box_on(spot, Vector3(184, 130, 210), Vector3(10, 110, 100), GLASS)
	box_on(spot, Vector3(0, 90, 0), Vector3(long * 0.34, 90, 75), STEEL)
	tube_on(spot, Vector3(long * 0.15, 100, 0), Vector3(long * 0.4, 100, 0), 34 if big else 24, STEEL)
	tube_on(spot, Vector3(long * 0.4, 100, 0), Vector3(long * 0.78, 100, 0), 17 if big else 12, STEEL)
	tube_on(spot, Vector3(long * 0.76, 100, 0), Vector3(long * 0.82, 100, 0), 26 if big else 17, STEEL)
	box_on(spot, Vector3(10, 90, -120), Vector3(190, 160, 120), CLOTH)

func add_roof():
	var taken = []
	var gun_done = look["gun_on_top"] == "none"
	for person in tank["crew"]:
		where = "turret" if person["where"] == "turret" else "hull"
		var in_turret = person["where"] == on or (on == "hull" and person["where"] == "hull")
		var spot = flat_roof(person["center"])
		if spot == null:
			continue
		var role = person["role"].to_lower()
		var boss = "commander" in role
		var wide = 270.0
		# as much room as this plate has
		for plate in tank["plates"]:
			if belongs(plate) and abs(plate["normal"].dot(spot.origin - plate["points"][0])) < 1 and plate["normal"].dot(spot.basis.y) > 0.99:
				var room = edge_distance(plate, spot.origin)
				if room < wide + 20:
					# a bit closer to the middle
					var middle = Vector3.ZERO
					for p in plate["points"]:
						middle += p / plate["points"].size()
					spot.origin += (middle - spot.origin).limit_length(wide + 20 - max(room, 0.0))
				wide = clamp(edge_distance(plate, spot.origin) - 20, 0.0, wide)
				break
		if in_turret:
			# the hatches are level, also on a round roof
			spot.basis = Basis.IDENTITY
		if in_turret and boss and look["cupola"] == "dome" and on == "turret" and wide < 230:
			# a small round tower in the middle of the roof
			spot.origin = Vector3(spot.origin.x, turret_top, turret_z)
			cupola(spot, 250, "dome")
			taken.append(spot.origin)
			continue
		if wide < 140 or taken.any(func(p): return p.distance_to(spot.origin) < 560):
			continue
		if in_turret and boss:
			if look["cupola"] == "none":
				if look["loader"] == "none":
					continue
				hatch(spot, wide, "round")
			else:
				cupola(spot, wide, look["cupola"])
			taken.append(spot.origin)
			if not gun_done and look["gun_on_top"] in ["heavy", "remote"]:
				gun_done = true
				machine_gun(spot * Vector3(wide * 0.8, 260 if look["cupola"] != "none" else 200, 0), look["gun_on_top"])
		elif in_turret and look["loader"] != "none":
			taken.append(spot.origin)
			if look["loader"] == "big" and on == "turret":
				# one hatch for everybody
				hatch(Transform3D(spot.basis, Vector3(spot.origin.x, spot.origin.y, turret_z)), min(wide * 1.5, 380.0), "square")
			else:
				hatch(spot, wide, "square" if look["loader"] == "square" else "round")
			if not gun_done and look["gun_on_top"] in ["light", "shield"]:
				gun_done = true
				machine_gun(spot * Vector3(wide, 240, 0), look["gun_on_top"])
				if look["gun_on_top"] == "shield":
					box(spot * Vector3(wide + 220, 230, 0), Vector3(16, 330, 480))
		elif not in_turret and look["loader"] != "none":
			taken.append(spot.origin)
			hatch(spot, min(wide, 250.0), "round")
			# periscopes to look out
			for z in [-110, 0, 110]:
				box_on(spot, Vector3(wide + 60, 40, z), Vector3(70, 80, 95), SHADE)
				box_on(spot, Vector3(wide + 96, 50, z), Vector3(8, 40, 75), GLASS)
	if on == "turret":
		where = "turret"
		var half = turret_half * 0.42
		# periscope, a fan and hooks
		for z in [-half, half]:
			var spot = roof(turret_x + (turret_front - turret_x) * 0.42, turret_z + z)
			if spot != null and spot.basis.y.y > 0.8 and not taken.any(func(p): return p.distance_to(spot.origin) < 420):
				box_on(spot, Vector3(0, 45, 0), Vector3(130, 90, 190), SHADE)
				box_on(spot, Vector3(66, 52, 0), Vector3(8, 45, 150), GLASS)
		var spot = roof(turret_x + (turret_rear - turret_x) * 0.55, turret_z)
		if spot != null and spot.basis.y.y > 0.8 and not taken.any(func(p): return p.distance_to(spot.origin) < 420):
			tube_on(spot, Vector3.ZERO, Vector3(0, 45, 0), 120, SHADE)
			ball(spot * Vector3(0, 45, 0), Vector3(150, 45, 150))
		add_antennas()

func add_antennas():
	for i in range(look["antennas"]):
		var side = -1 if i == 0 else 1
		var spot = roof(turret_x + (turret_rear - turret_x) * 0.78, turret_z + side * turret_half * 0.5)
		if spot == null:
			continue
		tube(spot.origin, spot.origin + Vector3(0, 130, 0), 42, SHADE, 0.7)
		tube(spot.origin + Vector3(0, 130, 0), spot.origin + Vector3(-140, 1500, 0), 9, DARK, 0.5)

# --- engine, front and rear ---

func add_deck():
	where = "hull"
	if look["deck"] == "none":
		return
	for part in tank["parts"]:
		if part["name"] != "Engine":
			continue
		var x = part["center"].x
		if on == "turret" and x < turret_x and turret_rear - 300 < x:
			# a long turret would hide it
			x = (turret_rear + rear) / 2 - 120
		var spot = roof(x, part["center"].z)
		if spot == null:
			return
		var room = 0.0
		for plate in tank["plates"]:
			if belongs(plate) and plate["normal"].dot(spot.basis.y) > 0.99 and abs(plate["normal"].dot(spot.origin - plate["points"][0])) < 1:
				room = max(room, edge_distance(plate, spot.origin))
		if room < 220:
			return
		var wide = min(high * 0.85, 1150.0)
		var long = clamp(room * 0.8, 200.0, 850.0)
		if look["deck"] == "front":
			wide = min(room * 0.8, 500.0)
		var kind = look["deck"]
		if kind in ["fans", "big_fans"]:
			# round fans on both sides
			var big = kind == "big_fans"
			var r = min(wide * (0.46 if big else 0.27), long * 0.9, 480.0)
			for side in [-1, 1]:
				var place = Vector3(0, 0, side * (wide - r) if big else side * wide * 0.62)
				tube_on(spot, place, place + Vector3(0, 40, 0), r, SHADE)
				tube_on(spot, place + Vector3(0, 40, 0), place + Vector3(0, 44, 0), r * 0.88, DARK)
				for i in range(6):
					var way = Vector3(cos(TAU * i / 6), 0, sin(TAU * i / 6))
					tube_on(spot, place + Vector3(0, 48, 0), place + Vector3(0, 48, 0) + way * r * 0.9, 13, SHADE)
				tube_on(spot, place + Vector3(0, 44, 0), place + Vector3(0, 58, 0), r * 0.3)
				if not big:
					for way in [-1, 1]:
						grille(spot * Transform3D(Basis.IDENTITY, Vector3(way * (long * 0.5 + r * 0.4), 0, side * wide * 0.62)), Vector2(long * 0.4, r * 1.7), 4, true)
			if not big:
				box_on(spot, Vector3(0, 18, 0), Vector3(long * 1.3, 36, wide * 0.5), SHADE)
		elif kind == "mesh":
			grille(spot * Transform3D(Basis.IDENTITY, Vector3(-long * 0.45, 0, 0)), Vector2(long * 0.75, wide * 1.8), 9, true)
			box_on(spot, Vector3(long * 0.45, 16, 0), Vector3(long * 0.75, 32, wide * 1.2), SHADE)
			for side in [-1, 1]:
				box_on(spot, Vector3(long * 0.45, 22, side * wide * 0.8), Vector3(long * 0.7, 44, wide * 0.22), SHADE)
		else:
			for side in [-1, 1]:
				grille(spot * Transform3D(Basis.IDENTITY, Vector3(0, 0, side * wide * 0.5)), Vector2(long * 1.5, wide * 0.8), 9, false)
		return

# dark opening with bars, size is along x and z
func grille(spot, size, count, across):
	box_on(spot, Vector3(0, 8, 0), Vector3(size.x, 28, size.y), DARK)
	for i in range(count):
		var share = (i + 0.5) / count - 0.5
		if across:
			box_on(spot, Vector3(size.x * share, 20, 0), Vector3(size.x / count * 0.45, 34, size.y), SHADE)
		else:
			box_on(spot, Vector3(size.x * share, 20, 0), Vector3(size.x / count * 0.55, 34, size.y * 0.97), SHADE)
	for side in [-1, 1]:
		box_on(spot, Vector3(0, 20, side * size.y / 2), Vector3(size.x, 44, 26), PAINT)
		box_on(spot, Vector3(side * size.x / 2, 20, 0), Vector3(26, 44, size.y), PAINT)

func lamp(place, guarded):
	tube(place + Vector3(-90, 0, 0), place, 55, SHADE, 1.45)
	tube(place, place + Vector3(8, 0, 0), 72, LAMP)
	tube(place + Vector3(-60, -130, 0), place + Vector3(-60, 0, 0), 20, SHADE)
	if guarded:
		# bars in front of it
		for z in [-95, 95]:
			rope([place + Vector3(-150, -110, z), place + Vector3(60, -80, z), place + Vector3(60, 90, z), place + Vector3(-150, 100, z)], 11, SHADE)
		tube(place + Vector3(60, 90, -95), place + Vector3(60, 90, 95), 11, SHADE)

func add_front():
	where = "hull"
	var lamps = look["lamps"]
	for side in [-1, 1].slice(0, lamps):
		var z = side * high * 0.72
		var spot = nose(lerp(bottom, top, 0.8), z)
		if spot != null:
			lamp(spot * Vector3(0, 120, 0), look["paint"] == Looks.OLIVE)
	# hooks to pull it
	for side in [-1, 1]:
		for way in [1, -1]:
			var spot = nose(bottom + (step - bottom) * 0.5, side * low * 0.72, way)
			if spot != null:
				box_on(spot, Vector3(0, 45, 0), Vector3(130, 90, 34), SHADE)
				tube(spot * Vector3(0, 80, -45), spot * Vector3(0, 80, 45), 42, STEEL)
	if look["spare"] == "front":
		var spot = nose(lerp(bottom, top, 0.42 if tank["id"] in ["sherman", "firefly"] else 0.35), 0)
		if spot != null:
			links(spot, 7, false)

# spare pieces of the track
func links(spot, count, upright):
	for i in range(count):
		var place = (i - (count - 1) / 2.0) * 160
		var size = Vector3(300, 50, 135)
		var center = Vector3(0, 30, place)
		if upright:
			size = Vector3(135, 50, 330)
			center = Vector3(place, 30, 0)
		box_on(spot, center, size, STEEL)
		box_on(spot, center + Vector3(0, 35, 0), Vector3(70, 40, 60), DARK)

func add_rear():
	where = "hull"
	var middle = lerp(bottom, top, 0.62)
	var spot = nose(middle, 0, -1)
	var kind = look["exhaust"]
	if kind == "side":
		# along the right side
		var y = max(track_top, step) + 150
		var z = high + 110
		var x = lerp(rear, front, 0.25)
		tube(Vector3(x - 550, y, z), Vector3(x + 450, y, z), 95, RUST)
		rope([Vector3(x + 450, y, z), Vector3(x + 600, y, z), Vector3(x + 680, y, high - 20)], 42, RUST)
		tube(Vector3(x - 850, y, z), Vector3(x - 550, y, z), 38, RUST)
		return
	if kind == "left":
		var y = track_top + 25
		var x = rear + 1500
		box(Vector3(x, y + 60, -(high + 60)), Vector3(520, 160, 160), RUST)
		box(Vector3(x - 100, y + 60, -(track_out - 40)), Vector3(380, 140, 90), SHADE)
		box(Vector3(x - 100, y + 60, -(track_out + 10)), Vector3(330, 100, 10), DARK)
	if kind in ["side_grilles", "right_grille"]:
		for side in [-1, 1] if kind == "side_grilles" else [1]:
			var x = rear + 700 if kind == "side_grilles" else front - 2300
			var place = wall(x, lerp(step, top, 0.6), side)
			if place != null:
				grille(place, Vector2(620, (top - step) * 0.55), 7, true)
	if spot == null:
		return
	if kind == "muffler":
		var r = 130.0
		tube(spot * Vector3(0, r, -high * 0.55), spot * Vector3(0, r, high * 0.55), r, RUST)
		for side in [-0.35, 0.35]:
			tube(spot * Vector3(0, r, high * side - 25), spot * Vector3(0, r, high * side + 25), r + 12, SHADE)
		tube(spot * Vector3(0, r, high * 0.5), spot * Vector3(0, r, high * 0.5) + Vector3(-60, -330, 0), 42, RUST)
	elif kind == "pipes":
		for side in [-1, 1]:
			var place = nose(lerp(bottom, top, 0.68), side * low * 0.55, -1)
			if place == null:
				continue
			tube_on(place, Vector3(0, -10, 0), Vector3(0, 60, 0), 130, SHADE)
			var from = place * Vector3(0, 30, 0)
			rope([from, from + Vector3(-170, -30, 0), from + Vector3(-290, -150, 0)], 72, RUST)
			tube(from + Vector3(-288, -148, 0), from + Vector3(-294, -156, 0), 60, DARK)
	elif kind in ["upright", "shields"]:
		for side in [-1, 1]:
			var place = nose(lerp(bottom, top, 0.7), side * high * 0.28, -1)
			if place == null:
				continue
			var from = place.origin + Vector3(-140, -250, 0)
			var wide = 85.0 if kind == "upright" else 120.0
			tube(from, from + Vector3(0, 230, 0), wide + 35, SHADE, 0.85)
			tube(from + Vector3(0, 200, 0), from + Vector3(0, 780, 0), wide, RUST)
			tube(from + Vector3(0, 780, 0), from + Vector3(0, 784, 0), wide * 0.75, DARK)
			if kind == "shields":
				# thin plates around them
				for i in range(5):
					var a = Vector3(0, 0, 1).rotated(Vector3.UP, -PI * i / 5) * 200
					var b = Vector3(0, 0, 1).rotated(Vector3.UP, -PI * (i + 1) / 5) * 200
					sheet([from + a + Vector3(0, 130, 0), from + b + Vector3(0, 130, 0), from + b + Vector3(0, 730, 0), from + a + Vector3(0, 730, 0)], Vector3(8, 0, 0))
	elif kind in ["grille", "turbine"]:
		var size = Vector2((top - bottom) * (0.5 if kind == "grille" else 0.62), high * 1.5)
		var place = nose(lerp(bottom, top, 0.68), 0, -1)
		if place != null:
			grille(place, size, 7, true)
	# rear lights
	for side in [-1, 1]:
		var place = nose(lerp(bottom, top, 0.85), side * high * 0.85, -1)
		if place != null:
			box_on(place, Vector3(0, 30, 0), Vector3(70, 60, 110), SHADE)
			box_on(place, Vector3(0, 62, 0), Vector3(45, 8, 80), RED)
	if look["log"]:
		# to put under the tracks in the mud
		var y = lerp(bottom, top, 0.42)
		var place = nose(y, 0, -1)
		if place != null:
			tube(place.origin + Vector3(-130, 0, -high * 0.95), place.origin + Vector3(-130, 0, high * 0.95), 115, WOOD)
			for side in [-0.5, 0.5]:
				tube(place.origin + Vector3(-130, 0, high * side - 18), place.origin + Vector3(-130, 0, high * side + 18), 124, STEEL)
	# drums have straps around them
	for part in tank["parts"]:
		if part["name"] == "Fuel drum" and part["type"] == "tube":
			for share in [-0.28, 0.28]:
				var center = part["center"] + Vector3(0, 0, part["size"].z * share)
				tube(center - Vector3(0, 0, 22), center + Vector3(0, 0, 22), part["radius"] + 10, SHADE)

# --- sides ---

func add_walls():
	where = "hull"
	if look["cable"] and not around():
		# a rope for towing on the left
		var points = []
		for i in range(9):
			var x = lerp(rear + 700, front - 1900, i / 8.0)
			var spot = wall(x, lerp(max(step, track_top), top, 0.62) + (25 if i % 2 else -25), -1)
			if spot != null:
				points.append(spot * Vector3(0, 26, 0))
		if points.size() > 5:
			rope(points, 17, STEEL)
			for p in [points[0], points[-1]]:
				tube(p - Vector3(0, 0, 12), p + Vector3(0, 0, 12), 60, STEEL)
	if on != "turret":
		return
	where = "turret"
	var y = lerp(turret_low, turret_top, 0.5)
	if look["rails"]:
		for side in [-1, 1]:
			for x in [0.35, -0.25]:
				var a = wall(turret_x + (turret_front - turret_x) * x + 210, y, side)
				var b = wall(turret_x + (turret_front - turret_x) * x - 210, y, side)
				if a != null and b != null:
					rope([a.origin, a * Vector3(0, 85, 0), b * Vector3(0, 85, 0), b.origin], 15, SHADE)
	if look["smoke"] > 0:
		add_smoke()
	if look["spare"] in ["turret", "sides"]:
		where = "turret" if look["spare"] == "turret" else "hull"
		for side in [-1, 1]:
			var spot = wall(turret_x + (turret_rear - turret_x) * 0.35, y, side) if where == "turret" else wall(rear + 1300, lerp(step, top, 0.55), side)
			if spot != null:
				links(spot, 3, true)
	where = "turret"
	add_rack()

func add_tools():
	where = "hull"
	var y = lerp(max(step, track_top), top, 0.35)
	for side in [-1, 1]:
		# a shovel, an axe and a long bar
		var spot = null
		for share in [0.75, 0.6, 0.5, 0.35, 0.22]:
			spot = wall(lerp(rear, front, share if side > 0 else 1 - share), y, side)
			if spot != null and is_free(spot.origin, 620, 60):
				break
			spot = null
		if spot == null or top - max(step, track_top) < 180:
			continue
		var up = -side
		tube_on(spot, Vector3(-420, 30, up * -40), Vector3(330, 30, up * -40), 17, WOOD)
		box_on(spot, Vector3(430, 30, up * -40), Vector3(230, 14, 170), STEEL)
		tube_on(spot, Vector3(-650, 30, up * 60), Vector3(80, 30, up * 60), 16, WOOD)
		box_on(spot, Vector3(90, 30, up * 60), Vector3(80, 30, 180), STEEL)
		for x in [-300, 150]:
			box_on(spot, Vector3(x, 25, 0), Vector3(36, 50, 200), DEEP)

# grenade launchers for smoke
func add_smoke():
	var count = look["smoke"]
	for side in [-1, 1]:
		var y = lerp(turret_low, turret_top, 0.52)
		var x = turret_x + (turret_front - turret_x) * 0.45
		var spot = wall(x, y, side)
		if spot == null:
			continue
		var rows = 2 if count > 3 else 1
		var in_row = ceil(count / float(rows))
		box_on(spot, Vector3(0, 40, 0), Vector3(in_row * 105, 60, 90 * rows), SHADE)
		for i in range(count):
			var place = spot * Vector3((i % int(in_row) - (in_row - 1) / 2) * 105, 70, 0) + Vector3(0, (int(i / in_row) - (rows - 1) / 2.0) * 100, 0)
			var way = Vector3(0.75, 0.42, side * (0.55 + 0.1 * (i % int(in_row)))).normalized()
			tube(place, place + way * 230, 45, SHADE)
			tube(place + way * 230, place + way * 234, 36, DARK)

func add_rack():
	var kind = look["rack"]
	if kind == "none":
		return
	var y = lerp(turret_low, turret_top, 0.5)
	var spot = surface(Vector3(0, y, turret_z), Vector3(-1, 0, 0))
	if spot == null:
		return
	var x = spot.origin.x
	# how wide the turret is at the rear
	var half = 350.0
	for z in range(350, int(turret_half), 50):
		var place = surface(Vector3(0, y, turret_z + z), Vector3(-1, 0, 0))
		if place == null or place.origin.x > x + 450:
			break
		half = z
	var tall = (turret_top - turret_low) * 0.55
	if kind in ["bin", "armour_box"]:
		var deep = 420.0
		var center = Vector3(x - deep / 2 + 30, y + tall * 0.1, turret_z)
		box(center, Vector3(deep, tall, half * 1.7))
		box(center + Vector3(0, tall / 2, 0), Vector3(deep + 20, 26, half * 1.7 + 20), SHADE)
		for side in [-0.5, 0.5]:
			box(center + Vector3(-deep / 2, tall * 0.3, half * side), Vector3(20, 80, 50), DEEP)
		return
	# a basket made of pipes, with bags in it
	var deep = 480.0
	for level in [0.0, 0.5, 1.0]:
		var h = y - tall / 2 + tall * level
		rope([Vector3(x + 60, h, turret_z - half), Vector3(x - deep, h, turret_z - half), Vector3(x - deep, h, turret_z + half), Vector3(x + 60, h, turret_z + half)], 14, SHADE)
	for i in range(7):
		var z = turret_z + half * (i / 3.0 - 1)
		tube(Vector3(x - deep, y - tall / 2, z), Vector3(x - deep, y + tall / 2, z), 11, SHADE)
	sheet([Vector3(x, y - tall / 2, turret_z - half), Vector3(x - deep, y - tall / 2, turret_z - half), Vector3(x - deep, y - tall / 2, turret_z + half), Vector3(x, y - tall / 2, turret_z + half)], Vector3(0, -8, 0), DEEP)
	for row in [[-0.62, 0.42, CLOTH], [0.02, 0.34, bare(Color("5a5543"))], [0.6, 0.45, CLOTH]]:
		var r = tall * row[1] * 0.8
		var z = turret_z + half * row[0]
		tube(Vector3(x - deep * 0.5, y - tall / 2 + r, z - half * 0.27), Vector3(x - deep * 0.5, y - tall / 2 + r, z + half * 0.27), r, row[2])

func add_rivets():
	if not look["rivets"]:
		return
	for plate in tank["plates"]:
		if plate["cast"] or plate["outer"] or plate["normal"].y < -0.3 or not plate["name"].split(" ")[0] in ["Hull", "Turret", "Cab", "Small", "Side"]:
			continue
		if "low" in plate["name"] or "over the track" in plate["name"]:
			continue
		where = "turret" if plate["where"] == "turret" else "hull"
		var points = plate["points"]
		var middle = Vector3.ZERO
		for p in points:
			middle += p / points.size()
		var spin = stand(plate["normal"])
		for i in range(points.size()):
			var a = points[i - 1]
			var b = points[i]
			var long = a.distance_to(b)
			if long < 260:
				continue
			var inward = plate["normal"].cross(b - a).normalized()
			if inward.dot(middle - a) < 0:
				inward = -inward
			var count = max(2, int(long / 210))
			for j in range(count):
				var place = a.lerp(b, (j + 0.5) / count) + inward * 48
				if edge_distance(plate, place) < 25 or (plate["hole"] != null and Vector2(place.x - plate["hole"][0], place.z - plate["hole"][1]).length() < plate["hole"][2] + 80):
					continue
				add("rivet", Transform3D(spin * Basis.from_scale(Vector3(19, 13, 19)), place), PAINT)

# --- around the gun ---

# the shield as a box in mm, or null
func shield_box(plate):
	var area = AABB(plate["points"][0], Vector3.ZERO)
	for p in plate["points"]:
		area = area.expand(p)
	return area

# in these tanks the flat shield is replaced by a better shape
static func shield_hidden(new_look):
	return new_look["mantlet"] in ["round", "bell"]

func add_mantlets():
	var shielded = []
	for plate in tank["plates"]:
		if plate["name"] != "Gun shield":
			continue
		where = "turret" if plate["where"] == "turret" else "hull"
		var area = shield_box(plate)
		var center = area.get_center()
		var x = area.end.x
		var gun = null
		for one in tank["guns"]:
			if gun == null or Vector2(one["y"] - center.y, one["z"] - center.z).length() < Vector2(gun["y"] - center.y, gun["z"] - center.z).length():
				gun = one
		shielded.append(gun)
		var d = clamp(gun["calibre"], 25.0, 130.0) if gun != null else 40.0
		var place = Vector3(x, gun["y"], gun["z"]) if gun != null else center
		var kind = look["mantlet"]
		if kind == "round":
			# a part of a tube that lies across
			var r = area.size.y / 2
			var spin = Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0))
			add("tube:1.00", Transform3D(spin * Basis.from_scale(Vector3(r * 0.62, area.size.z, r)), Vector3(x - r * 0.4, center.y, center.z)), PAINT)
			box(Vector3(x - r * 0.4 - 170, center.y, center.z), Vector3(340, area.size.y * 0.92, area.size.z * 0.9), SHADE)
			tube(place + Vector3(-60, 0, 0), place + Vector3(150 + d, 0, 0), max(d * 2.0, 75), PAINT, 0.72)
			# sight and machine gun next to the gun
			for side in [-1, 1]:
				var hole = place + Vector3(-r * 0.03, d * 0.4, side * min(area.size.z * 0.33, d * 2 + 130))
				tube(hole + Vector3(-60, 0, 0), hole + Vector3(35, 0, 0), 34, SHADE)
				tube(hole + Vector3(35, 0, 0), hole + Vector3(39 if side < 0 else 190, 0, 0), 22 if side < 0 else 12, DARK if side < 0 else STEEL)
		elif kind == "bell":
			var r = max(area.size.y, area.size.z) / 2
			var squash = Vector3(1, area.size.y / 2 / r, area.size.z / 2 / r)
			var last = Vector2(-260, r)
			for row in [Vector2(-30, r * 0.97), Vector2(70, r * 0.82), Vector2(160, r * 0.6), Vector2(300, max(r * 0.42, d * 1.6)), Vector2(420, d * 1.25)]:
				var spin = Basis(Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, -1))
				add("tube:%.2f" % (row.y / last.y), Transform3D(spin * Basis.from_scale(Vector3(last.y * squash.y, row.x - last.x, last.y * squash.z)), Vector3(x + (row.x + last.x) / 2, center.y, center.z)), PAINT)
				last = row
		else:
			tube(place, place + Vector3(170 + d, 0, 0), max(d * 1.9, 70), PAINT, 0.75)
			for y in [-0.4, 0.4]:
				for z in [-0.42, 0.42]:
					tube(center + Vector3(area.size.x / 2, area.size.y * y, area.size.z * z), center + Vector3(area.size.x / 2 + 18, area.size.y * y, area.size.z * z), 26, SHADE)
			for z in [-0.3]:
				tube(place + Vector3(0, d * 0.3, area.size.z * z), place + Vector3(60, d * 0.3, area.size.z * z), 34, DARK)
	for gun in tank["guns"]:
		if gun in shielded:
			continue
		where = "turret" if gun["where"] == "turret" else "hull"
		var d = gun["calibre"]
		var way = Vector3(sign(gun["length"]), 0, 0)
		var place = Vector3(gun["x"], gun["y"], gun["z"])
		if d < 20:
			# machine guns sit in a ball
			ball(place, Vector3.ONE * 120, SHADE)
			tube(place, place + way * 260, 30, STEEL)
		elif look["mantlet"] in ["boot", "box"]:
			# cloth keeps the rain out
			tube(place - way * 160, place + way * (120 + d), d * 2.0, CLOTH, 0.8)
			tube(place + way * (120 + d), place + way * (240 + d * 2), d * 1.6, CLOTH, 0.75)
			tube(place + way * (110 + d), place + way * (135 + d), d * 1.75, STEEL)
		else:
			tube(place - way * 100, place + way * (160 + d), d * 2.2, PAINT, 0.65)

# --- signs ---

func add_mark():
	var kind = look["mark"]
	if kind == "":
		return
	var best = null
	for plate in tank["plates"]:
		if not "right side" in plate["name"] or "low" in plate["name"] or plate["cast"] or abs(plate["normal"].z) < 0.7:
			continue
		if kind == "sun" and plate["where"] != on and on == "turret":
			continue
		var area = AABB(plate["points"][0], Vector3.ZERO)
		for p in plate["points"]:
			area = area.expand(p)
		var tall = area.size.y
		if kind != "sun" and plate["where"] != "turret" and tall > 330 and not has("heavy_skirts"):
			# there is more room on the hull
			tall *= 3
		if best == null or tall > best[0]:
			best = [tall, plate, area]
	if best == null or best[0] < 260:
		return
	where = "turret" if best[1]["where"] == "turret" else "hull"
	var r = clamp(best[2].size.y * 0.32, 90.0, 230.0)
	for side in [-1, 1]:
		var spot = null
		for share in [0.0, -0.18, 0.18, -0.32, 0.32, -0.42]:
			var p = best[2].get_center() + Vector3(best[2].size.x * share, 0, 0)
			spot = wall(p.x, p.y, side, 0.6)
			if spot != null and is_free(spot.origin, r, r) and wall(p.x + r * 1.1, p.y, side, 0.6) != null and wall(p.x - r * 1.1, p.y, side, 0.6) != null:
				break
			spot = null
		if spot == null:
			continue
		var draw = func(points, out, color):
			sheet(points.map(func(q): return spot * Vector3(q.x * r, out, q.y * r)), spot.basis.y * 3, color)
		if kind == "star":
			# the tip has to point up
			var up = -PI / 2 if (spot.basis.z.y < 0) else PI / 2
			draw.call(range(10).map(func(i): return Vector2.from_angle(up + TAU * i / 10) * (1.0 if i % 2 == 0 else 0.382)), 3, WHITE)
		elif kind == "cross":
			for row in [[1.0, 0.36, 3, WHITE], [0.88, 0.22, 6, DARK]]:
				for turned in [false, true]:
					var a = Vector2(row[0], row[1]) if not turned else Vector2(row[1], row[0])
					draw.call([Vector2(-a.x, -a.y), Vector2(a.x, -a.y), Vector2(a.x, a.y), Vector2(-a.x, a.y)], row[2] + (1 if turned else 0), row[3])
		elif kind == "sun":
			draw.call(range(16).map(func(i): return Vector2.from_angle(TAU * i / 16) * 0.8), 3, RED)

# --- things that only some tanks have ---

# rails on top to carry a beam over the hull
func extra_beam_rails():
	where = "hull"
	for side in [-1, 1]:
		var z = side * low * 0.85
		tube(Vector3(rear * 0.75, top + 330, z), Vector3(front * 0.72, top + 330, z), 26, STEEL)
		for i in range(6):
			var x = lerp(rear * 0.75, front * 0.72, i / 5.0)
			tube(Vector3(x, top - 20, z), Vector3(x, top + 330, z), 18, STEEL)
	box(Vector3(rear * 0.55, top + 420, 0), Vector3(260, 170, track_out * 2), WOOD)
	# the exhaust lies on the roof
	tube(Vector3(-2600, top + 90, 0), Vector3(-500, top + 90, 0), 75, RUST)
	for side in [-1, 1]:
		# the sponson has a window and bolts
		var spot = wall(500, 1250, side)
		if spot != null:
			box_on(spot, Vector3(0, 15, 0), Vector3(200, 30, 60), DARK)

# holes in the side so mud falls out of the track
func extra_mud_chutes():
	for side in [-1, 1]:
		for i in range(5):
			var spot = wall(lerp(rear, front, 0.18 + 0.16 * i), lerp(bottom, step, 0.6), side)
			if spot != null:
				box_on(spot, Vector3(0, 6, 0), Vector3(420, 14, 260), DARK)

func extra_mud_chutes_skirt():
	for side in [-1, 1]:
		for i in range(5):
			var place = Vector3(lerp(track_rear, track_front, 0.2 + 0.15 * i), 0, side * (track_out + 22))
			place.y = bottom + 330
			box(place, Vector3(430, 210, 14), DARK)
			box(place + Vector3(0, 120, 0), Vector3(470, 40, 26), SHADE)

# so it doesn't fall back into a trench
func extra_tail():
	where = "hull"
	for side in [-1, 1]:
		var z = side * low * 0.6
		sheet([Vector3(rear + 80, top - 250, z), Vector3(rear + 80, bottom + 150, z), Vector3(rear - 700, bottom + 120, z), Vector3(rear - 780, bottom + 260, z)], Vector3(0, 0, 14))
	box(Vector3(rear - 430, bottom + 170, 0), Vector3(700, 20, low * 1.25), SHADE)

func extra_visor_box():
	where = "hull"
	for person in tank["crew"]:
		if "driver" in person["role"].to_lower() or tank["crew"].size() < 3 and person["where"] == "hull":
			var y = lerp(step, top, 0.72)
			var spot = nose(y, person["center"].z)
			if spot != null:
				box_on(spot, Vector3(0, 40, 0), Vector3(340, 110, 480))
				box_on(spot, Vector3(60, 98, 0), Vector3(45, 14, 300), DARK)
				box_on(spot, Vector3(-60, 98, 0), Vector3(20, 14, 380), DEEP)
			return

# the driver looks through a slit, the radio operator has a machine gun
func extra_visor_plate():
	where = "hull"
	for person in tank["crew"]:
		if person["role"] == "Driver":
			var spot = nose(top - 170, person["center"].z)
			if spot != null:
				box_on(spot, Vector3(0, 30, 0), Vector3(190, 80, 420), SHADE)
				box_on(spot, Vector3(10, 72, 0), Vector3(34, 12, 260), DARK)

func extra_bow_gun():
	where = "hull"
	for person in tank["crew"]:
		var role = person["role"].to_lower()
		if person["where"] == "hull" and ("radio" in role or "bow" in role or "hull gunner" in role):
			var spot = nose(lerp(step, top, 0.6), person["center"].z)
			if spot == null:
				return
			tube_on(spot, Vector3(0, -30, 0), Vector3(0, 40, 0), 190, SHADE, 0.85)
			ball(spot * Vector3(0, 30, 0), Vector3.ONE * 125)
			var from = spot * Vector3(0, 80, 0)
			tube(from, from + Vector3(380, 0, 0), 24, STEEL)
			tube(from + Vector3(380, 0, 0), from + Vector3(480, 0, 0), 12, STEEL)
			return

# round doors for the driver and the one next to them
func extra_hull_hatches():
	where = "hull"
	for person in tank["crew"]:
		if person["where"] == "hull" and roof(person["center"].x, person["center"].z) == null:
			var spot = roof(step_front - 700, person["center"].z)
			if spot != null:
				hatch(spot, 230, "round")

# a sharp nose like a ship, it cuts barbed wire
func extra_prow():
	where = "hull"
	var y = lerp(bottom, top, 0.55)
	for side in [-1, 1]:
		sheet([Vector3(front + 850, y + 250, 0), Vector3(front - 250, y + 420, side * low * 1.1), Vector3(front - 250, y - 350, side * low * 1.1)], Vector3(-14, 0, 0))
	box(Vector3(front + 450, y + 60, 0), Vector3(1000, 160, 45), SHADE)

func extra_roof_box():
	where = "hull"
	var x = lerp(rear, front, 0.42)
	box(Vector3(x, top + 80, 0), Vector3(2200, 160, 700))
	for side in [-1, 1]:
		for i in range(5):
			box(Vector3(x + (i - 2) * 420, top + 85, side * 352), Vector3(260, 70, 10), DARK)

# two round towers to look out at the front
func extra_round_cabs():
	where = "hull"
	for side in [-1, 1]:
		var x = step_front - 700
		tube(Vector3(x, top - 30, side * 700), Vector3(x, top + 260, side * 700), 330 if side < 0 else 250)
		tube(Vector3(x, top + 260, side * 700), Vector3(x, top + 290, side * 700), 345 if side < 0 else 265, SHADE)
		box(Vector3(x + 300, top + 160, side * 700), Vector3(80, 45, 260), DARK)

func extra_ball_guns():
	where = "hull"
	for side in [-1, 1]:
		for share in [0.25, 0.75]:
			var spot = wall(lerp(rear, front, share), lerp(step, top, 0.6), side)
			if spot != null:
				box_on(spot, Vector3(0, 25, 0), Vector3(420, 50, 480), SHADE)
				ball(spot * Vector3(0, 40, 0), Vector3.ONE * 130)
				tube_on(spot, Vector3(0, 100, 0), Vector3(0, 620, 0), 42, STEEL)

func extra_side_doors():
	where = "hull"
	for side in [-1, 1]:
		var spot = null
		for share in [0.5, 0.58, 0.42, 0.66]:
			spot = wall(lerp(rear, front, share), lerp(max(step, track_top) if not around() else step + 150, top, 0.5), side, 0.7)
			if spot != null:
				break
		if spot == null:
			return
		var tall = min((top - step) * 0.75, 900.0)
		box_on(spot, Vector3(0, 20, 0), Vector3(620, 40, tall), SHADE)
		box_on(spot, Vector3(0, 34, 0), Vector3(540, 30, tall - 80))
		for share in [-0.3, 0.3]:
			box_on(spot, Vector3(-290, 50, tall * share), Vector3(130, 24, 55), DEEP)
		box_on(spot, Vector3(190, 60, 0), Vector3(30, 30, 140), DEEP)

# radio antenna like a fence around the turret
func extra_frame_antenna():
	where = "turret"
	var points = []
	for i in range(15):
		var a = lerp(-2.5, 2.5, i / 14.0) + PI
		points.append(Vector3(turret_x + cos(a) * turret_half * 1.2, turret_top - 40, turret_z + sin(a) * turret_half * 1.2))
	rope(points, 16, STEEL)
	for i in [1, 4, 7, 10, 13]:
		var p = points[i]
		var inside = Vector3(lerp(p.x, turret_x, 0.3), turret_top - 170, lerp(p.z, turret_z, 0.3))
		tube(inside, p, 12, STEEL)

func extra_ring_antenna():
	where = "turret"
	var points = []
	for i in range(19):
		var a = lerp(-2.6, 2.6, i / 18.0) + PI
		points.append(Vector3(turret_x + cos(a) * turret_half * 0.92, turret_top + 170, turret_z + sin(a) * turret_half * 0.92))
	rope(points, 18, STEEL)
	for i in [2, 6, 12, 16]:
		tube(points[i], Vector3(lerp(points[i].x, turret_x, 0.12), turret_top - 60, lerp(points[i].z, turret_z, 0.12)), 13, STEEL)

func extra_rear_bin():
	where = "hull"
	for side in [-1, 1]:
		tube(Vector3(rear + 250, top + 40, side * high * 0.9), Vector3(rear + 1300, top + 40, side * high * 0.9), 130)

# long plates in front of the wheels
func extra_side_guard():
	where = "hull"
	for side in [-1, 1]:
		var y1 = track_top - 110
		var y2 = bottom - 40
		var x1 = track_front * 0.68
		var x2 = track_rear * 0.72
		sheet([Vector3(x1, y1, side * track_out), Vector3(x2, y1, side * track_out), Vector3(x2 + 150, y2, side * track_out), Vector3(x1 - 150, y2, side * track_out)], Vector3(0, 0, side * 14))
		for i in range(5):
			box(Vector3(lerp(x2, x1, (i + 0.5) / 5), (y1 + y2) / 2, side * (track_out + 18)), Vector3(330, 170, 12), DARK if i % 2 else SHADE)

func extra_chain():
	where = "hull"
	var points = []
	for i in range(9):
		var z = lerp(-low * 0.8, low * 0.8, i / 8.0)
		var spot = nose(lerp(bottom, top, 0.42) - 130 * (1 - pow(i / 4.0 - 1, 2)), z)
		if spot != null:
			points.append(spot * Vector3(0, 40, 0))
	rope(points, 34, STEEL)

func extra_rear_boxes():
	where = "hull"
	for side in [-1, 1]:
		var spot = nose(lerp(bottom, top, 0.62), side * high * 0.72, -1)
		if spot != null:
			box(spot.origin + Vector3(-130, -30, 0), Vector3(280, 620, 520))
			for z in [-120, 120]:
				box(spot.origin + Vector3(-272, -30, z), Vector3(14, 600, 30), SHADE)

# the big hatch in the front of the T-34
func extra_driver_hatch():
	where = "hull"
	var spot = nose(lerp(step, top, 0.6), tank["crew"][2]["center"].z if tank["crew"].size() > 2 else -400)
	for person in tank["crew"]:
		if person["role"] == "Driver":
			spot = nose(lerp(step, top, 0.58), person["center"].z)
	if spot == null:
		return
	box_on(spot, Vector3(0, 25, 0), Vector3(660, 50, 620), SHADE)
	box_on(spot, Vector3(0, 40, 0), Vector3(580, 50, 540))
	for z in [-150, 150]:
		box_on(spot, Vector3(150, 80, z), Vector3(190, 60, 160), SHADE)
		box_on(spot, Vector3(240, 84, z), Vector3(10, 34, 120), GLASS)

func extra_driver_visor():
	where = "hull"
	var spot = nose(top - 200, 0)
	if spot != null:
		box_on(spot, Vector3(0, 40, 0), Vector3(230, 80, 420), SHADE)
		box_on(spot, Vector3(20, 84, 0), Vector3(40, 10, 280), GLASS)

# round fuel tanks along the sides
func extra_side_tanks():
	where = "hull"
	for side in [-1, 1]:
		for x in [rear + 900, rear + 1950]:
			var r = 150.0
			var y = lerp(max(step, track_top), top, 0.5)
			var spot = wall(x, y, side)
			if spot == null:
				continue
			var center = spot * Vector3(0, r * 0.95, 0)
			tube(center - Vector3(430, 0, 0), center + Vector3(430, 0, 0), r)
			for share in [-280, 280]:
				tube(center + Vector3(share - 20, 0, 0), center + Vector3(share + 20, 0, 0), r + 9, DEEP)

func extra_roof_fans():
	where = "turret"
	for side in [-1, 1]:
		var spot = roof(turret_x + (turret_rear - turret_x) * 0.42, turret_z + side * 190)
		if spot != null:
			tube_on(spot, Vector3.ZERO, Vector3(0, 70, 0), 150, SHADE)
			ball(spot * Vector3(0, 70, 0), Vector3(165, 70, 165))

# the round cast nose with the gears in it
func extra_nose():
	where = "hull"
	var y = bottom + (step - bottom) * 0.42
	var spin = Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0))
	add("tube:1.00", Transform3D(spin * Basis.from_scale(Vector3(300, low * 1.96, 300)), Vector3(front - 235, y, 0)), PAINT)
	for z in [-0.34, 0.34]:
		tube(Vector3(front - 235, y, low * z - 20), Vector3(front - 235, y, low * z + 20), 325, SHADE)

func extra_lifting():
	for row in [["turret", turret_x + (turret_front - turret_x) * 0.55, turret_half * 0.45], ["turret", turret_x + (turret_rear - turret_x) * 0.6, turret_half * 0.45], ["hull", front - 1100, high * 0.8], ["hull", rear + 350, high * 0.8]]:
		where = row[0]
		for side in [-1, 1]:
			var spot = roof(row[1], side * row[2] + (turret_z if where == "turret" else 0.0))
			if spot != null:
				rope([spot * Vector3(-60, 0, 0), spot * Vector3(-45, 70, 0), spot * Vector3(45, 70, 0), spot * Vector3(60, 0, 0)], 17, SHADE)

func extra_nose_boxes():
	where = "hull"
	for side in [-1, 1]:
		var spot = nose(lerp(bottom, top, 0.6), side * low * 0.7)
		if spot != null:
			box_on(spot, Vector3(0, 60, 0), Vector3(520, 140, low * 0.5))
			box_on(spot, Vector3(0, 135, 0), Vector3(540, 14, low * 0.52), SHADE)

# the turret is held together by huge bolts
func extra_big_bolts():
	where = "turret"
	for side in [-1, 1]:
		for x in [-0.75, -0.25, 0.25, 0.7]:
			for y in [0.2, 0.8]:
				var spot = wall(turret_x + (turret_front - turret_x) * x, lerp(turret_low, turret_top, y), side, 0.6)
				if spot != null:
					tube_on(spot, Vector3.ZERO, Vector3(0, 30, 0), 62, SHADE, 0.75)
	for z in [-0.7, 0.7]:
		for y in [0.2, 0.8]:
			var spot = nose(lerp(turret_low, turret_top, y), turret_z + turret_half * z * 0.8)
			if spot != null:
				tube_on(spot, Vector3.ZERO, Vector3(0, 30, 0), 62, SHADE, 0.75)

# air for the engine comes in at the sides
func extra_air_boxes():
	where = "hull"
	for side in [-1, 1]:
		var x = rear + 1900
		box(Vector3(x, top - 300, side * (high + 190)), Vector3(900, 620, 400))
		for i in range(5):
			box(Vector3(x + (i - 2) * 160, top - 300, side * (high + 392)), Vector3(80, 500, 10), DARK)

func extra_round_hull():
	where = "hull"
	for side in [-1, 1]:
		var spin = Basis(Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, -1))
		add("tube:1.00", Transform3D(spin * Basis.from_scale(Vector3((top - step) * 0.44, 1500, 160)), Vector3(turret_x, lerp(step, top, 0.48), side * high)), PAINT)

# keeps water away from the driver
func extra_board():
	where = "hull"
	for side in [-1, 1]:
		var a = nose(lerp(step, top, 0.42), side * 60)
		var b = nose(lerp(step, top, 0.72), side * high * 0.88)
		if a != null and b != null:
			var out = a.basis.y * 90
			sheet([a.origin, b.origin, b.origin + out, a.origin + out], Vector3(-12, 0, 0), SHADE)

func extra_shell_hatch():
	where = "turret"
	var spot = nose(lerp(turret_low, turret_top, 0.62), turret_z, -1)
	if spot != null:
		tube_on(spot, Vector3.ZERO, Vector3(0, 45, 0), 170, SHADE)

# small plates that fold out in front of the wheels
func extra_gills():
	where = "hull"
	for side in [-1, 1]:
		for i in range(3):
			var x = track_front - 900 - i * 1300
			sheet([Vector3(x, track_top + 20, side * track_out), Vector3(x - 520, track_top + 20, side * (track_out + 330)), Vector3(x - 520, track_top - 430, side * (track_out + 330)), Vector3(x, track_top - 430, side * track_out)], Vector3(-10, 0, 0))

# a big pipe for driving under water, behind the turret
func extra_snorkel():
	where = "turret"
	var spot = surface(Vector3(0, lerp(turret_low, turret_top, 0.45), turret_z), Vector3(-1, 0, 0))
	if spot != null:
		var center = spot.origin + Vector3(-140, 0, 0)
		tube(center - Vector3(0, 0, turret_half * 0.62), center + Vector3(0, 0, turret_half * 0.62), 125, SHADE)
		for side in [-0.4, 0.4]:
			tube(center + Vector3(0, 0, turret_half * side - 20), center + Vector3(0, 0, turret_half * side + 20), 136, DEEP)
		box(center + Vector3(-20, -30, turret_half * 0.8), Vector3(330, 320, 260))

func extra_turbine():
	where = "hull"
	var spot = nose(lerp(bottom, top, 0.62), 0, -1)
	if spot != null:
		var center = spot.origin + Vector3(-160, 0, 0)
		box(center, Vector3(380, 420, 900))
		box(center + Vector3(-194, 0, 0), Vector3(12, 330, 780), DARK)
		for i in range(6):
			box(center + Vector3(-200, 0, (i - 2.5) * 130), Vector3(18, 340, 30), SHADE)

func extra_wave_board():
	where = "hull"
	var spot = nose(lerp(step, top, 0.55), 0)
	if spot != null:
		box_on(spot, Vector3(0, 40, 0), Vector3(420, 40, high * 1.6), SHADE)
		for z in [-0.4, 0, 0.4]:
			box_on(spot, Vector3(0, 66, high * z), Vector3(400, 16, 40), DEEP)

func extra_water_jets():
	where = "hull"
	for side in [-1, 1]:
		var spot = nose(lerp(bottom, top, 0.4), side * low * 0.62, -1)
		if spot != null:
			tube_on(spot, Vector3.ZERO, Vector3(0, 70, 0), 250, SHADE)
			tube_on(spot, Vector3(0, 70, 0), Vector3(0, 74, 0), 205, DARK)

# a big lamp next to or above the gun
func extra_searchlight():
	where = "turret"
	for part in tank["parts"]:
		if "searchlight" in part["name"].to_lower():
			return
	for gun in tank["guns"]:
		if gun["where"] == "turret":
			var center = Vector3(gun["x"] + 200, gun["y"] + (420 if gun["calibre"] < 106 and tank.get("nation", "") == "United States" else 60), gun["z"] + (0 if tank.get("nation", "") == "United States" else -560))
			box(center, Vector3(380, 420, 460))
			box(center + Vector3(192, 0, 0), Vector3(10, 350, 390), GLASS)
			box(center + Vector3(-200, -230, 0), Vector3(200, 100, 120), DEEP)
			return

func extra_turret_bins():
	where = "turret"
	for side in [-1, 1]:
		for share in [-0.12, -0.55]:
			var spot = wall(turret_x + (turret_front - turret_x) * share, lerp(turret_low, turret_top, 0.52), side)
			if spot == null:
				continue
			var size = Vector3((turret_front - turret_rear) * 0.19, 190, (turret_top - turret_low) * 0.55)
			box_on(spot, Vector3(0, 90, 0), size)
			box_on(spot, Vector3(0, 188, 0), Vector3(size.x * 0.9, 12, size.z * 0.86), SHADE)
			for x in [-0.3, 0.3]:
				box_on(spot, Vector3(size.x * x, 196, 0), Vector3(40, 16, 90), DEEP)

# the upper half of this turret tilts together with the gun
func extra_swinging():
	where = "turret"
	var y = turret_low + (turret_top - turret_low) * 0.3
	tube(Vector3(turret_x + 250, turret_low - 10, turret_z), Vector3(turret_x + 250, y, turret_z), turret_half * 0.92, SHADE, 0.96)
	for i in range(4):
		tube(Vector3(turret_x + 250, y + i * 26, turret_z), Vector3(turret_x + 250, y + i * 26 + 15, turret_z), turret_half * (0.93 - i * 0.02), CLOTH)

func extra_spare_wheels():
	where = "hull"
	for side in [-1, 1]:
		var spot = nose(lerp(bottom, top, 0.7), side * high * 0.6, -1)
		if spot != null:
			tube_on(spot, Vector3.ZERO, Vector3(0, 110, 0), 300, RUBBER)
			tube_on(spot, Vector3(0, 100, 0), Vector3(0, 118, 0), 230)
			tube_on(spot, Vector3(0, 110, 0), Vector3(0, 145, 0), 80, SHADE)

# bars in front that make HEAT shells explode early
func extra_fence():
	where = "hull"
	for i in range(25):
		var z = lerp(-high * 0.95, high * 0.95, i / 24.0)
		tube(Vector3(front + 60, bottom + 520, z), Vector3(front - 60, bottom + 1050, z), 13, SHADE)
	for y in [520, 1050]:
		var x = front + 60 if y == 520 else front - 60
		tube(Vector3(x, bottom + y, -high * 0.95), Vector3(x, bottom + y, high * 0.95), 20, SHADE)

func extra_cans():
	where = "hull"
	for side in [-1, 1]:
		for i in range(9):
			var center = Vector3(1700 - i * 420, track_top - 90, side * (track_out + 95))
			box(center, Vector3(370, 480, 170))
			box(center + Vector3(0, 0, side * 86), Vector3(250, 340, 10), SHADE)
			box(center + Vector3(0, 255, 0), Vector3(150, 40, 40), DEEP)

func extra_gun_box():
	where = "hull"
	var spot = roof(900, -high * 0.78)
	if spot != null:
		box(spot.origin + Vector3(0, 70, 0), Vector3(1200, 260, 340))
		for z in [-60, 60]:
			tube(spot.origin + Vector3(600, 100, z), spot.origin + Vector3(950, 100, z), 22, STEEL)

func extra_blade():
	where = "hull"
	box(Vector3(front - 330, bottom + 20, 0), Vector3(380, 60, low * 2.0), SHADE)
	box(Vector3(front - 130, bottom + 30, 0), Vector3(60, 120, low * 2.0), STEEL)

func extra_rear_drums():
	where = "hull"
	if tank["parts"].any(func(part): return part["name"] == "Fuel drum"):
		return
	for side in [-1, 1]:
		var center = Vector3(rear - 270, lerp(bottom, top, 0.78), side * high * 0.5)
		tube(center - Vector3(0, 0, high * 0.42), center + Vector3(0, 0, high * 0.42), 270)
		for share in [-0.22, 0.22]:
			tube(center + Vector3(0, 0, high * share - 22), center + Vector3(0, 0, high * share + 22), 280, SHADE)

# two red eyes next to the gun, they blind missiles
func extra_shtora():
	where = "turret"
	for gun in tank["guns"]:
		if gun["where"] == "turret":
			for side in [-1, 1]:
				var center = Vector3(gun["x"] + 130, gun["y"] + 60, gun["z"] + side * 640)
				box(center, Vector3(320, 330, 360))
				tube(center + Vector3(160, 0, 0), center + Vector3(172, 0, 0), 130, bare(Color("b8241a")))
				tube(center + Vector3(155, 0, 0), center + Vector3(166, 0, 0), 150, DARK)
			return

# explosive blocks in the shape of a wedge on both sides of the gun
func extra_wedge_blocks():
	where = "turret"
	var y1 = turret_low + 40
	var y2 = lerp(turret_low, turret_top, 0.82)
	for side in [-1, 1]:
		for i in range(4):
			var angle = 0.42 + 0.34 * i
			var way = Vector3(cos(angle), 0, side * sin(angle))
			var spot = surface(Vector3(turret_x, lerp(y1, y2, 0.45), turret_z), way, 0.4)
			if spot == null:
				continue
			var across = Vector3(-way.z, 0, way.x) * 235
			var p = Vector3(spot.origin.x, 0, spot.origin.z)
			var tip = p + way * 330 + Vector3(0, lerp(y1, y2, 0.42), 0)
			for row in [[y2, 1.0], [y1, 0.8]]:
				var back = p - way * 20 + Vector3(0, row[0], 0)
				sheet([back - across, back + across, tip + across, tip - across], Vector3(0, -30 if row[0] == y2 else 30, 0), PAINT if row[0] == y2 else SHADE)

# rows of explosive blocks on the slope at the front
func extra_front_blocks():
	where = "hull"
	for i in range(3):
		for j in range(8):
			var spot = nose(lerp(step + 40, top - 40, (i + 0.5) / 3), lerp(-high * 0.88, high * 0.88, (j + 0.5) / 8))
			if spot != null:
				box_on(spot, Vector3(0, 30, 0), Vector3((top - step) / 3 / max(spot.basis.x.y, 0.25) * 0.8 if spot.basis.x.y > 0 else 300.0, 60, high * 0.2), PAINT if (i + j) % 2 else SHADE)

func extra_skirt_blocks():
	where = "hull"
	for side in [-1, 1]:
		for i in range(3):
			var center = Vector3(front - 1500 - i * 760, track_top - 130, side * (track_out + 75))
			box(center, Vector3(700, 560, 90))
			box(center + Vector3(0, 0, side * 46), Vector3(620, 480, 10), SHADE)

# explosive blocks all around the front of the turret
func extra_turret_blocks():
	where = "turret"
	for side in [-1, 1]:
		for i in range(5):
			for row in [0.3, 0.72]:
				var spot = wall(turret_x + (turret_front - turret_x) * (0.85 - 0.2 * i), lerp(turret_low, turret_top, row), side)
				if spot != null:
					box_on(spot, Vector3(0, 40, 0), Vector3((turret_front - turret_x) * 0.18, 80, (turret_top - turret_low) * 0.36), PAINT if i % 2 else SHADE)

# tubes under the turret that shoot at missiles
func extra_launch_tubes():
	where = "turret"
	for side in [-1, 1]:
		for i in range(5):
			var spot = wall(turret_x + (turret_front - turret_x) * (0.75 - 0.2 * i), turret_low + 170, side)
			if spot != null:
				var way = Vector3(0.75, 0.05, side).normalized()
				tube(spot.origin, spot.origin + way * 330, 75, SHADE)
				tube(spot.origin + way * 330, spot.origin + way * 334, 60, DARK)

func extra_rear_cage():
	where = "hull"
	for side in [-1, 1]:
		for i in range(6):
			var y = lerp(step + 30, top - 30, i / 5.0)
			tube(Vector3(rear + 60, y, side * (track_out + 60)), Vector3(rear + 1700, y, side * (track_out + 60)), 13, SHADE)
		for x in [60, 880, 1700]:
			tube(Vector3(rear + x, step, side * (track_out + 60)), Vector3(rear + x, top, side * (track_out + 60)), 18, SHADE)

# these plates fly off when the ammo burns
func extra_blow_out():
	where = "turret"
	for side in [-1, 1]:
		var spot = roof(turret_x + (turret_rear - turret_x) * 0.72, turret_z + side * turret_half * 0.36)
		if spot != null:
			box_on(spot, Vector3(0, 16, 0), Vector3((turret_front - turret_rear) * 0.17, 34, turret_half * 0.62), SHADE)
			for x in [-0.35, 0.35]:
				box_on(spot, Vector3((turret_front - turret_rear) * 0.17 * x, 36, 0), Vector3(30, 16, turret_half * 0.56), DEEP)

func extra_second_gun():
	where = "turret"
	for person in tank["crew"]:
		if person["role"] == "Loader":
			var spot = roof(person["center"].x + 250, person["center"].z)
			if spot != null:
				machine_gun(spot * Vector3(0, 230, 0), "light")

# the sharp hollow plates in front of the turret
func extra_arrow():
	where = "turret"
	for side in [-1, 1]:
		var y1 = turret_low + 30
		var y2 = turret_top - 40
		var a = surface(Vector3(0, y1 + 200, turret_z + side * turret_half * 0.34), Vector3(1, 0, 0))
		var b = surface(Vector3(0, y1 + 200, turret_z + side * turret_half * 0.82), Vector3(1, 0, 0))
		if a == null or b == null:
			continue
		var p = Vector3(a.origin.x, 0, a.origin.z)
		var q = Vector3(b.origin.x, 0, b.origin.z)
		var out = Vector3(420, 0, side * 90)
		var y = lerp(y1, y2, 0.42)
		var tips = [p + out + Vector3(0, y, 0), q + out * 0.85 + Vector3(0, y, 0)]
		sheet([p + Vector3(-60, y2, 0), q + Vector3(-60, y2, 0), tips[1], tips[0]], Vector3(-10, -24, 0))
		sheet([p + Vector3(-60, y1, 0), q + Vector3(-60, y1, 0), tips[1], tips[0]], Vector3(-10, 24, 0), SHADE)
		# closed at both ends
		for row in [[p, tips[0]], [q, tips[1]]]:
			sheet([row[0] + Vector3(-60, y1, 0), row[1], row[0] + Vector3(-60, y2, 0)], Vector3(0, 0, -side * 12), SHADE)

# balls on chains that catch rockets
func extra_chains():
	where = "turret"
	for i in range(27):
		var a = lerp(-1.25, 1.25, i / 26.0)
		var y = turret_low + 160
		var way = Vector3(-cos(a), 0, sin(a))
		var spot = surface(Vector3(turret_x, y, turret_z), way, 0.2)
		if spot == null:
			continue
		var p = spot.origin + way * 55
		tube(p, p + Vector3(0, -260, 0), 8, STEEL)
		ball(p + Vector3(0, -280, 0), Vector3.ONE * 36, STEEL)

func extra_rear_door():
	where = "hull"
	var spot = nose(lerp(bottom, top, 0.55), 0, -1)
	if spot != null:
		box_on(spot, Vector3(0, 25, 0), Vector3(820, 50, 800), SHADE)
		for side in [-1, 1]:
			box_on(spot, Vector3(0, 45, side * 195), Vector3(740, 40, 365))
			box_on(spot, Vector3(0, 90, side * (high * 0.68)), Vector3(700, 180, 420))

# small radars and launchers against rockets
func extra_trophy():
	where = "turret"
	for side in [-1, 1]:
		var spot = wall(turret_x + 250, lerp(turret_low, turret_top, 0.62), side)
		if spot != null:
			box(spot.origin + Vector3(0, 60, side * 90), Vector3(620, 330, 300))
			for x in [-200, 200]:
				box(spot.origin + Vector3(x, 60, side * 244), Vector3(180, 220, 10), GLASS)

func extra_laser():
	where = "turret"
	var spot = roof(turret_x + (turret_rear - turret_x) * 0.35, turret_z - turret_half * 0.45)
	if spot != null:
		box(spot.origin + Vector3(0, 170, 0), Vector3(320, 260, 300))
		tube(spot.origin + Vector3(160, 190, 0), spot.origin + Vector3(170, 190, 0), 90, GLASS)
