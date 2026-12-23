# 2D picture of a whole tank with everything inside, for fast mode
# it can be seen from four sides. Drag to move it, scroll to zoom, click to aim
extends "res://ui/view.gd"

const TankView = preload("res://ui/tank_view.gd")

# where the shot starts and its direction, in mm
signal aimed(start, direction)

# what is drawn first is behind the rest
enum {BEHIND, INSIDE, CREW, IN_FRONT}

# the tank only has to be drawn again when it changes, the shot moves all the time
var shot_picture = Control.new()
# everything in the picture as flat shapes, from the back to the front
var shapes = []
var box = Rect2()
var shown = {}

var tank = null
var result = null
var opacity = 0.25
var slow = 1.0
var time = 0.0

# directions in the picture, back points at the player
var right = Vector3.RIGHT
var up = Vector3.UP
var back = Vector3.BACK
# middle of the picture in mm, and how many pixels one mm is
var focus = Vector2.ZERO
var zoom = 0.1
# show the whole tank, also when the window changes
var fitted = true
var close_up = false
var pressed_at = null
var aim_start = null
var aim_direction = null

func _init():
	super()
	picture.add_child(shot_picture)
	shot_picture.draw.connect(func():
		pen = shot_picture
		draw_shot())
	set_fast(true)

func _ready():
	set_process(false)

func redraw():
	super()
	redraw_shot()

func redraw_shot():
	shot_picture.queue_redraw()
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

# --- looking around ---

# same angles as in 3D, but only straight from the front, side, rear or above
func look_from(x, y):
	var spin = Basis.from_euler(Vector3(snapped(x, PI / 2), snapped(y, PI / 2), 0))
	right = spin.x.round()
	up = spin.y.round()
	back = spin.z.round()
	make_shapes()
	redraw()

func look_at_all():
	close_up = false
	fitted = true
	redraw()

func look_at_person(number):
	close_up = true
	fitted = false
	focus = flat(tank["crew"][number]["center"])
	zoom = min(size.x, size.y) / 1700
	redraw()

func fit():
	if box.size.x > 0 and box.size.y > 0:
		focus = box.get_center()
		zoom = min(size.x / box.size.x, size.y / box.size.y) * 0.88

# from the tank to the picture, both in mm
func flat(p):
	return Vector2(p.dot(right), -p.dot(up))

func to_screen(p):
	return size / 2 + (flat(p) - focus) * zoom

func _gui_input(event):
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		if pressed_at != null and event.position.distance_to(pressed_at) > 5:
			pressed_at = null
		if pressed_at == null:
			fitted = false
			focus -= event.relative / zoom
			redraw()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			pressed_at = event.position
		elif pressed_at != null:
			aim_at(event.position)
			pressed_at = null
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_WHEEL_UP:
		change_zoom(1.07)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		change_zoom(0.93)
	elif event is InputEventPanGesture:
		change_zoom(1 - event.delta.y * 0.03)
	elif event is InputEventMagnifyGesture:
		change_zoom(event.factor)

func change_zoom(factor):
	fitted = false
	zoom = clamp(zoom * factor, 0.02, 1.5)
	redraw()

# the shot comes from where you look
func aim_at(place):
	var p = (place - size / 2) / zoom + focus
	aimed.emit(right * p.x - up * p.y + back * 12000, -back)

func show_aim(start, direction):
	aim_start = start
	aim_direction = direction
	result = null
	set_process(false)
	redraw()

# --- making the shapes ---

func show_tank(new_tank):
	tank = new_tank
	result = null
	aim_start = null
	set_process(false)
	make_shapes()
	look_at_all()

func make_shapes():
	shapes = []
	box = Rect2()
	if tank == null:
		return
	for plate in tank["plates"]:
		add_plate(plate)
	for i in range(tank["parts"].size()):
		add_part(i)
	for belt in tank["belts"]:
		add_track(belt)
	for gun in tank["guns"]:
		add_gun_extras(gun)
	for i in range(tank["crew"].size()):
		add_person(i)
	for i in range(shapes.size()):
		shapes[i]["number"] = i
	# with the same depth keep the order
	shapes.sort_custom(func(a, b):
		for key in ["layer", "depth", "number"]:
			if a[key] != b[key]:
				return a[key] < b[key]
		return false)
	for shape in shapes:
		for p in shape["points"]:
			box = Rect2(p, Vector2.ZERO) if box.size == Vector2.ZERO and box.position == Vector2.ZERO else box.expand(p)

# more can have "part" or "person" and "organ", to change the colour after a hit,
# and "gap" for lines that are only drawn when there is enough space between them
func add_shape(group, layer, depth, points, color, more = {}):
	points = PackedVector2Array(points)
	if Geometry2D.triangulate_polygon(points).is_empty():
		# too thin or crossing itself
		points = Geometry2D.convex_hull(points)
		points.resize(max(0, points.size() - 1))
		if Geometry2D.triangulate_polygon(points).is_empty():
			return
	var shape = {"group": group, "layer": layer, "depth": depth, "points": points, "color": color}
	if points.size() == 4:
		# the middle line, for when it is thinner than a pixel
		var first = 0 if points[0].distance_to(points[1]) < points[1].distance_to(points[2]) else 1
		shape["thick"] = points[first].distance_to(points[first + 1])
		shape["line"] = PackedVector2Array([(points[first] + points[first + 1]) / 2, (points[first + 2] + points[(first + 3) % 4]) / 2])
	shape.merge(more)
	shapes.append(shape)

func add_plate(plate):
	var n = plate["normal"]
	var facing = n.dot(back)
	var points = Array(plate["points"])
	var depth = points.map(func(p): return p.dot(back)).max()
	var paint = TankView.get_paint(tank)
	var edge = paint.lerp(Color("c9c4b0"), 0.45) if plate["composite"] else paint.lightened(0.22)
	if abs(facing) < 0.05:
		# only the edge can be seen, so show how thick it is
		var inside = points.map(func(p): return flat(p - n * plate["mm"]))
		var hull = Geometry2D.convex_hull(PackedVector2Array(points.map(flat) + inside))
		add_shape("armour", IN_FRONT, depth, hull.slice(0, -1), edge, {"plate": "edge"})
		if plate["name"] == "Gun shield":
			# fill the space between the shield and the turret
			var shield = Rect2(flat(points[0]), Vector2.ZERO)
			for p in points:
				shield = shield.expand(flat(p)).expand(flat(p - Vector3(400, 0, 0)))
			add_shape("armour", IN_FRONT, depth - 1, corners(shield), paint.darkened(0.15), {"plate": "face"})
		return
	# plates that look up get more light
	var shade = 0.82 + 0.2 * n.y + 0.08 * n.x
	var color = Color(paint.r * shade, paint.g * shade, paint.b * shade)
	add_shape("armour", IN_FRONT if facing > 0 else BEHIND, depth, points.map(flat), color if facing > 0 else paint.darkened(0.42), {"plate": "face" if facing > 0 else "far"})
	if back.z != 0:
		add_cut(plate, edge)

# from the side the tank is cut open in the middle, so sloped turret armour shows its thickness too
func add_cut(plate, color):
	var line = []
	var points = plate["points"]
	for i in range(points.size()):
		var a = points[i - 1]
		var b = points[i]
		if (a.z < 0) != (b.z < 0):
			line.append(flat(a.lerp(b, a.z / (a.z - b.z))))
	if line.size() != 2:
		return
	var n = flat(plate["normal"])
	# it looks thicker when it is cut at an angle
	var inward = -n.normalized() * min(plate["mm"] / n.length(), plate["mm"] * 2)
	add_shape("armour", IN_FRONT, 0, [line[0], line[1], line[1] + inward, line[0] + inward], color, {"plate": "edge"})

func corners(rect):
	return [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]

func flat_box(center, size_mm):
	var half = flat(size_mm).abs() / 2
	return corners(Rect2(flat(center) - half, half * 2))

func circle(center, radius, count = 16):
	return range(count).map(func(i): return center + Vector2.from_angle(TAU * i / count) * radius)

func add_part(number):
	var part = tank["parts"][number]
	var kind = part["kind"]
	# the tracks are drawn from their outline, see add_track
	if kind == "track":
		return
	var group = TankView.part_group(part)
	var color = TankView.part_color(tank, part)
	var center = part["center"]
	var depth = center.dot(back)
	var layer = INSIDE
	if part["outside"]:
		layer = IN_FRONT if depth > -1 else BEHIND
	if kind == "fuel" and layer == INSIDE:
		color.a = 0.75
	var more = {"part": number}
	if kind == "wheel":
		more["see_through"] = true
	var way = part["to"] - part["from"] if part["type"] == "tube" else Vector3.ZERO
	if way != Vector3.ZERO and abs(way.normalized().dot(back)) > 0.9:
		add_shape(group, layer, depth, circle(flat(center), part["radius"]), color, more)
		if kind == "wheel":
			# a hub, so it looks more like a wheel
			add_shape(group, layer, depth + 1, circle(flat(center), part["radius"] / 2.8, 10), TankView.get_paint(tank).darkened(0.1), more)
		return
	add_shape(group, layer, depth, flat_box(center, part["size"]), color, more)
	var half = flat(part["size"]).abs() / 2
	if kind == "ammo":
		add_rounds(group, layer, depth, flat(center), half, color, more)
	elif kind == "engine" and part["name"] == "Engine":
		for i in range(6):
			# cylinders
			var middle = flat(center) + Vector2(((i + 0.5) / 3 - 1) * half.x, -half.y * 0.35)
			add_shape(group, layer, depth, corners(Rect2(middle - half * Vector2(0.1, 0.4), half * Vector2(0.2, 0.8))), color.darkened(0.3), more)
	elif kind == "electronics" and not part["outside"]:
		# a small light so it looks like a device
		add_shape(group, layer, depth, corners(Rect2(flat(center) - half * Vector2(0.6, 0.5), half * Vector2(1.2, 0.5))), Color("b8ffe6"), more)

# dark lines between the rounds
func add_rounds(group, layer, depth, middle, half, color, more):
	var along = Vector2.RIGHT if half.x > half.y else Vector2.DOWN
	var across = Vector2(along.y, along.x)
	var width = half.dot(across) * 2
	var count = clamp(int(width / (TankView.main_calibre(tank) * 1250)), 1, 12)
	var gap = more.merged({"gap": width / count})
	for i in range(1, count):
		var p = middle + across * width * (float(i) / count - 0.5)
		var line = along * half.dot(along)
		add_shape(group, layer, depth, [p - line - across * 9, p + line - across * 9, p + line + across * 9, p - line + across * 9], color.darkened(0.45), gap)
	# the tips
	var tip = middle + along * half.dot(along) * 0.75
	var tip_half = along * half.dot(along) * 0.25 + across * width / 2
	add_shape(group, layer, depth, corners(Rect2(tip - tip_half, tip_half * 2)), Color(Color("6f6a5a"), 0.6), more)

func add_track(belt):
	var color = TankView.KIND_COLORS["track"]
	var center = Vector3(0, 0, belt["z"])
	var depth = center.dot(back)
	# both pieces of this track, it is broken when one of them is
	var numbers = range(tank["parts"].size()).filter(func(i): return tank["parts"][i]["kind"] == "track" and tank["parts"][i]["center"].z * belt["z"] > 0)
	var more = {"parts": numbers, "see_through": true}
	var outline = belt["outline"].map(func(p): return Vector3(p[0], p[1] + 25, belt["z"]))
	if back.z != 0:
		var layer = IN_FRONT if depth > 0 else BEHIND
		var link = 150.0
		var left = 0.0
		for i in range(outline.size()):
			var a = flat(outline[i - 1])
			var b = flat(outline[i])
			var length = a.distance_to(b)
			if length < 1:
				continue
			var way = (b - a) / length
			var side = way.orthogonal() * 35
			add_shape("outside", layer, depth, [a - side, b - side, b + side, a + side], color, more)
			# walk around and put a light mark between the links
			while left < length:
				var p = a + way * left
				add_shape("outside", layer, depth + 1, [p - side - way * 18, p + side - way * 18, p + side + way * 18, p - side + way * 18], color.lightened(0.25), more)
				left += link
			left -= length
		return
	var low = outline[0]
	var high = outline[0]
	for p in outline:
		low = low.min(p)
		high = high.max(p)
	var length = high - low + Vector3(50, 50, belt["width"])
	var middle = (low + high) / 2
	var layer = BEHIND if back.y > 0 else IN_FRONT
	add_shape("outside", layer, 0, flat_box(middle, length), color, more)
	# the links go across
	var half = flat(length).abs() / 2
	var way = Vector2.RIGHT if back.y > 0 else Vector2.DOWN
	var across = Vector2(way.y, way.x) * half
	var count = int(half.dot(way) * 2 / 150)
	for i in range(1, count):
		var p = flat(middle) + way * half.dot(way) * (2.0 * i / count - 1)
		add_shape("outside", layer, 1, [p - across - way * 15, p + across - way * 15, p + across + way * 15, p - across + way * 15], color.lightened(0.25), more)

func add_gun_extras(gun):
	var start = Vector3(gun["x"], gun["y"], gun["z"])
	var d = gun["calibre"]
	var rows = []
	if gun["brake"]:
		rows.append([1.0, d * 2.8, d * 1.25])
	if gun["evacuator"]:
		rows.append([gun["evacuator"], d * 5, d * 1.3])
	for row in rows:
		var center = start + Vector3(gun["length"] * row[0], 0, 0)
		var points = flat_box(center, Vector3(row[1], row[2] * 2, row[2] * 2))
		if back.x != 0:
			points = circle(flat(center), row[2])
		var depth = center.dot(back)
		add_shape("gun", IN_FRONT if depth > -1 else BEHIND, depth, points, TankView.get_paint(tank).darkened(0.2))

func add_person(number):
	var person = tank["crew"][number]
	var place = person["center"].dot(back) * 10
	for i in range(person["shapes"].size()):
		var shape = person["shapes"][i]
		var points
		if shape["type"] == "round":
			points = flat_ball(shape)
		else:
			var a = flat(shape["a"])
			var b = flat(shape["b"])
			points = circle(a, shape["radius"], 12)
			if a.distance_to(b) > 1:
				points = Geometry2D.convex_hull(PackedVector2Array(points + circle(b, shape["radius"], 12))).slice(0, -1)
		var middle = shape["center"] if shape["type"] == "round" else (shape["a"] + shape["b"]) / 2
		# organs in front of the body, and everyone separate from the person behind them
		var depth = place + (middle - person["center"]).dot(back) / 1000 + (5 if shape["organ"] else 0)
		add_shape("crew", CREW, depth, points, TankView.organ_color(shape), {"person": number, "organ": i if shape["organ"] else -1})

# outline of a stretched and tilted ball
func flat_ball(shape):
	var spin = Basis(Vector3(0, 0, 1), deg_to_rad(shape["tilt"]))
	var xx = 0.0
	var xy = 0.0
	var yy = 0.0
	for i in range(3):
		var p = flat(spin[i] * shape["size"][i])
		xx += p.x * p.x
		xy += p.x * p.y
		yy += p.y * p.y
	var a = sqrt(xx)
	var b = xy / a
	var c = sqrt(max(yy - b * b, 0.0))
	var center = flat(shape["center"])
	return range(14).map(func(i):
		var p = Vector2.from_angle(TAU * i / 14)
		return center + Vector2(a * p.x, b * p.x + c * p.y))

# --- showing and hiding ---

func set_shown(group, on):
	shown[group] = on
	close_up = false
	redraw()

# 1 is normal armour, 0 is invisible
func set_opacity(value):
	opacity = value
	redraw()

func is_shown(group):
	# close up only the people, or everything else is in the way
	return shown.get(group, true) and (group == "crew" or not close_up)

# --- the shot ---

func set_slow(times):
	slow = float(times)
	if result != null:
		show_shot(result)

func show_shot(new_result):
	result = new_result
	time = 0.0
	set_process(true)
	redraw()

func _process(delta):
	var before = time
	time += delta / slow
	if before < TankView.INSIDE_END and time >= TankView.INSIDE_END:
		# now the parts and people change colour
		redraw()
	if time >= (7.0 if result["fire"] or result["exploded"] else TankView.SHOT_END):
		set_process(false)
	redraw_shot()

# go to the end right away
func finish_shot():
	time = 7.0
	set_process(false)
	redraw()

# --- drawing ---

func shape_color(shape):
	var done = result != null and time >= TankView.INSIDE_END
	var color = shape["color"]
	if shape.has("plate"):
		color.a = {"edge": min(opacity * 3.2, 1.0), "face": opacity, "far": min(opacity * 3.2, 1.0)}[shape["plate"]]
	elif shape.has("person"):
		if shape["organ"] < 0:
			return Color(TankView.STATE_COLORS[result["crew"][shape["person"]] if done else 0], 0.5)
		if done and result["hurt"][shape["person"]].has(shape["organ"]):
			return TankView.HIT_COLOR
	elif done:
		var broken = 0.0
		for i in shape.get("parts", [shape["part"]] if shape.has("part") else []):
			broken = max(broken, result["parts"][i])
		color = TankView.hit_color(color, broken)
	if shape.has("see_through"):
		# or they hide what is behind them
		color.a = clamp(opacity * 1.6, 0.12, 1.0)
	return color

func draw_picture():
	if fitted:
		fit()
	var place = Transform2D(0, Vector2(zoom, zoom), 0, size / 2 - focus * zoom)
	for shape in shapes:
		if not is_shown(shape["group"]):
			continue
		var color = shape_color(shape)
		if color.a < 0.01:
			continue
		if shape.has("gap") and shape["gap"] * zoom < thin() * 2.5:
			# these lines would cover everything
			continue
		if shape.has("line") and shape["thick"] * zoom < thin():
			var line = place * shape["line"]
			pen.draw_line(line[0], line[1], color, thin())
			continue
		var points = place * shape["points"]
		pen.draw_colored_polygon(points, color)
		if shape.get("plate") == "face":
			# so you can see where one plate ends
			points.append(points[0])
			pen.draw_polyline(points, Color(color.darkened(0.35), min(opacity * 1.6, 1.0)), thin())

func draw_shot():
	if tank == null:
		return
	if result != null and not result["path"].is_empty():
		var path = result["path"]
		var a = to_screen(path[0][0])
		pen.draw_line(a, a.lerp(to_screen(path[0][1]), clamp(time / TankView.FLY_END, 0.0, 1.0)), Color("ffd27a"), thin() * 1.5)
		if time > TankView.FLY_END:
			var inside = clamp((time - TankView.FLY_END) / (TankView.INSIDE_END - TankView.FLY_END), 0.0, 1.0)
			# with big pixels they would cover everything, so show fewer
			for i in range(0, result["fragments"].size(), 3):
				var f = result["fragments"][i]
				var from = to_screen(f[0])
				pen.draw_line(from, from.lerp(to_screen(f[1]), inside), Color("ff9b4a"), thin())
			if path.size() > 1:
				var from = to_screen(path[1][0])
				pen.draw_line(from, from.lerp(to_screen(path[1][1]), inside), Color("fff0c0"), thin() * 1.5)
		if time > TankView.INSIDE_END:
			draw_fire()
	elif result == null and aim_start != null:
		var place = TankView.aim_point(tank, aim_start, aim_direction)
		var p = to_screen(place)
		pen.draw_line(to_screen(place - aim_direction * 1600), p, Look.ACCENT, thin())
		for arm in [Vector2(16, 0), Vector2(0, 16)]:
			pen.draw_line(p - arm, p + arm, Color.WHITE, thin())

func draw_fire():
	var place = TankView.fire_place(tank, result)
	if place == null or time >= 7.0:
		return
	var p = to_screen(place)
	for i in range(14):
		# every flame goes up, gets smaller and turns into smoke
		var share = fposmod(time * 0.8 + i / 14.0, 1.0)
		var pos = p + Vector2(sin(i * 2.4) * 280 * (0.6 + share), -share * 1700) * zoom
		pen.draw_circle(pos, (260 - 130 * share) * zoom, Color("ff8a2b").lerp(Color("3a3a3d"), share) * Color(1, 1, 1, 0.8 - 0.6 * share))
	var share = (time - TankView.INSIDE_END) / 0.7
	if result["exploded"] and share < 1:
		pen.draw_circle(p, (250 + 3500 * sqrt(share)) * zoom, Color(Color("ffb347"), 0.85 * (1 - share)))
