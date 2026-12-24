# the tank cut open along the shot, made of thousands of small grains
# the shot always comes from the left (or from above). Click to make it bigger, drag to move, scroll to zoom
# how deep the shell goes, what breaks and where the fragments fly comes from the simulator,
# how the grains move and glow on the way is only for looks (grains.gdshaderinc)
extends "res://ui/shot_view.gd"

const Deform = preload("res://ui/deform.gd")
const TankView = preload("res://ui/tank_view.gd")
const Grains = preload("res://ui/grains.gd")

signal clicked

const STEEL_COLOR = Color("6a6e7c")
const FULL = 1500.0

var grains = Grains.new()
var streaks = Control.new()

var tank = null
# where the shell touches the tank, the directions of the picture in the tank, and the shot in the picture
var origin = Vector3.ZERO
var right = Vector3.RIGHT
var across = Vector3.BACK
var way = Vector2.RIGHT
var radius = 20.0
# corners of the hull in the picture, and the turret in mm. Only needed when the ammo explodes
var hull_low = Vector2.ZERO
var hull_high = Vector2.ZERO
var turret_box = AABB()
# the roof is thin and wide, so it breaks off first
var loose_roof = "Hull roof"
# middle of the picture in mm and how many pixels one mm is
var focus = Vector2.ZERO
var zoom = 0.5
# the camera follows the shot until the player moves it
var follows = true
var pressed_at = null

func _init():
	super()
	picture.add_child(grains)
	picture.add_child(streaks)
	streaks.draw.connect(func():
		pen = streaks
		draw_streaks())
	tooltip_text = "The tank cut open along the shot. Click to make it bigger or smaller, drag to move, scroll to zoom"

func set_fast(on):
	super(on)
	grains.set_glow(not on)
	if result != null and not result["path"].is_empty():
		# other grains
		var now = time
		var stopped = paused
		show_shot(tank, ammo, direction, result)
		paused = stopped
		set_time(now)

func redraw():
	super()
	place_grains()
	streaks.queue_redraw()

# --- looking around ---

func place_grains():
	grains.position = size / 2 - Vector2(focus.x, -focus.y) * zoom
	grains.scale = Vector2(zoom, -zoom)

func to_screen(p):
	return size / 2 + Vector2(p.x - focus.x, focus.y - p.y) * zoom

# from the tank to the picture
func flat(p):
	p -= origin
	return Vector2(p.dot(right), p.y)

func follow():
	var depth = min(result["depth_mm"], 900.0)
	# first close to the hole, then so far away that you can see what is behind it
	var close = max(depth * 1.7, radius * 16)
	var inside = result["perforated"] or result["spalled"]
	var wide = max(close, 1500.0) if inside else close
	if result["exploded"]:
		# the hull and the place where the turret lands have to fit in, and 5 m of air above the ground
		var span = wreck_span()
		wide = max((span.y - span.x) * 1.15, 5000.0 * min(size.x, size.y * 2.5) / size.y)
	var out = smoothstep(TankView.ARMOUR_END - 0.1, TankView.INSIDE_END + 0.3, time)
	var see = exp(lerp(log(close), log(wide), out))
	zoom = min(size.x, size.y * (1.5 if not result["exploded"] else 2.5)) / see
	var middle = way * depth * 0.5
	if inside:
		middle = middle.lerp(way * (depth + wide * 0.22), out)
	if result["exploded"]:
		# the ground has to be in the picture
		var span = wreck_span()
		middle = middle.lerp(Vector2((span.x + span.y) / 2, size.y / zoom / 2 - origin.y - 250), out)
	focus = middle

func _gui_input(event):
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		if pressed_at != null and event.position.distance_to(pressed_at) > 5:
			pressed_at = null
		if pressed_at == null:
			follows = false
			focus += Vector2(-event.relative.x, event.relative.y) / zoom
			redraw()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			pressed_at = event.position
		elif pressed_at != null:
			pressed_at = null
			clicked.emit()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_WHEEL_UP:
		change_zoom(1.07, event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		change_zoom(0.93, event.position)
	elif event is InputEventPanGesture:
		change_zoom(1 - event.delta.y * 0.03, event.position)
	elif event is InputEventMagnifyGesture:
		change_zoom(event.factor, event.position)
	accept_event()

# the place under the mouse stays where it is
func change_zoom(factor, place):
	follows = false
	var away = (place - size / 2) * Vector2(1, -1)
	var old = zoom
	zoom = clamp(zoom * factor, 0.05, 12.0)
	focus += away / old - away / zoom
	redraw()

# --- the shot ---

var ammo = null
var direction = Vector3.RIGHT

func show_shot(new_tank, new_ammo, new_direction, new_result):
	tank = new_tank
	ammo = new_ammo
	direction = new_direction.normalized()
	result = new_result
	follows = true
	set_process(false)
	if not can_play():
		return
	make_grains()
	play()
	redraw()

# a shot that misses has nothing to show here
func can_play():
	return result != null and not result["path"].is_empty()

func get_length():
	return TankView.shot_end(result)

func restart():
	follows = true
	super()

func clear_shot():
	result = null
	tank = null
	set_process(false)
	grains.clear()
	redraw()

# --- making the grains ---

# small grains around the hole, big ones where nothing happens
func grain_size(p):
	var away = abs(p.cross(way))
	var along = p.dot(way)
	var small = clamp(radius / 9, 1.4, 5.0)
	var big = 11.0
	if along < -8 * radius or along > result["armour_mm"] + 10 * radius:
		away = max(away, 8 * radius)
	var step = lerp(small, big, smoothstep(4 * radius, 12 * radius, away))
	return step if smooth else step * 3.0

func make_grains():
	grains.clear()
	# the picture always stands upright, so up is still up
	right = Vector3(direction.x, 0, direction.z)
	right = right.normalized() if right.length() > 0.1 else Vector3.RIGHT
	across = right.cross(Vector3.UP)
	origin = result["path"][0][0] + direction * FULL
	way = Vector2(direction.dot(right), direction.y).normalized()
	radius = result["hole_mm"]
	measure_tank()
	var old = result["before"]
	for i in range(tank["plates"].size()):
		add_plate(tank["plates"][i], old["holes"].filter(func(hole): return hole["plate"] == i) if old != null else [])
	for i in range(tank["parts"].size()):
		add_part(tank["parts"][i], result["parts"][i], old["parts"][i] if old != null else 0.0)
	for i in range(tank["crew"].size()):
		add_person(tank["crew"][i], result["crew"][i], result["hurt"][i], old["crew"][i] if old != null else 0, old["hurt"][i] if old != null else {})
	add_shell()
	grains.finish()
	set_numbers()

# how big the hull and the turret are
func measure_tank():
	hull_low = Vector2(1e9, 1e9)
	hull_high = -hull_low
	turret_box = AABB()
	# the hull roof carries the cab, so there it is the roof of the cab
	loose_roof = "Cab roof" if tank["plates"].any(func(plate): return plate["name"] == "Cab roof") else "Hull roof"
	var roof = null
	for plate in tank["plates"]:
		if plate["name"] == loose_roof:
			roof = plate["points"][0].y - origin.y
		if plate["where"] == "turret":
			for p in plate["points"]:
				turret_box = AABB(p, Vector3.ZERO) if turret_box == AABB() else turret_box.expand(p)
		elif plate["where"] == "hull" and not plate["outer"]:
			for p in cut_plate(plate):
				hull_low = hull_low.min(p)
				hull_high = hull_high.max(p)
	if roof != null:
		hull_high.y = roof

# tell the shader what happened
func set_numbers():
	var p = ammo["penetrator"]
	var shot = result["shot"]
	var end = result["depth_mm"]
	if result["path"].size() > 1 and not result["spalled"]:
		end = max(end, (result["path"][1][1] - origin).dot(direction))
	elif result["missed"] and shot["perforated"]:
		end += 3000
	var hot = clamp(0.5 + result["impact_velocity"] / 2600, 0.6, 0.9)
	if p["type"] in ["rod", "heat"]:
		hot = 1.0
	# how the plate breaks is in the result, see deform.gd
	var bend = Vector3(0.45, 0.9, 1.0) * radius
	if result["spalled"]:
		bend = Vector3(0.35, 0.8, 1.0) * radius
	if not shot["layers"].is_empty():
		var size = Deform.bend_size(shot["layers"][-1], 1000.0, radius, 1.0, 0.0)
		bend = Vector3(size["front"], size["back"], 0) * 1.3
	bend.z = 1.0
	var bounce = Vector2.ZERO
	if result["ricochet"]:
		for plate in tank["plates"]:
			var n = plate["normal"]
			if plate["name"] == result["plate"] and n.dot(direction) < 0 and abs(n.dot(result["path"][0][1] - plate["points"][0])) < 2:
				var away = direction - n * direction.dot(n) * 1.5
				bounce = Vector2(away.dot(right), away.y).normalized()
	var burst = TankView.burst_time(result)
	var blast = Vector3.ZERO
	var place = TankView.fire_place(tank, result)
	if place != null and result["exploded"]:
		var middle = flat(place)
		blast = Vector3(middle.x, middle.y, 1.0)
	var values = {"way": way, "times": Vector3(TankView.FLY_END, TankView.ARMOUR_END, TankView.INSIDE_END), "depth": max(1.0, result["depth_mm"]),
			"end": max(1.0, end), "radius": radius, "hot": hot, "tip": 1.4 if p["type"] in ["rod", "heat"] else 2.6, "bend": bend, "through": result["perforated"] or shot["perforated"] or result["spalled"],
			"spalled": result["spalled"], "burst_at": burst if burst != null else 1000.0,
			"shell_length": shell_length(), "rod_left": rod_left(), "bounce": bounce, "shattered": result["shattered"],
			"blast": blast, "hull": Vector4(hull_low.x, hull_high.x, hull_low.y, hull_high.y), "turret_middle": flat(turret_box.get_center()), "burning": result["fire"], "burn_start": -2.0 if result["before"] != null and result["before"]["fire"] else TankView.INSIDE_END, "ground": -origin.y, "people": PackedVector3Array(TankView.STATE_COLORS.map(func(c): return Vector3(c.r, c.g, c.b)) + [Vector3(0.85, 0.22, 0.14)])}
	for key in values:
		grains.set_value(key, values[key])

func rod_left():
	var p = ammo["penetrator"]
	if p["type"] != "rod":
		return 1.0
	var left = result["shot"]["residual_length_mm"]
	return clamp(left / p["length_mm"], 0.0, 1.0) if left != null else clamp(1.5 * p["diameter_mm"] / p["length_mm"], 0.0, 1.0)

func shell_length():
	var p = ammo["penetrator"]
	if p["type"] == "rod":
		return p["length_mm"]
	return p["diameter_mm"] * 3.2 if p["type"] != "heat" else ammo["calibre_mm"] * 3.0

# how much of this place is gone from earlier shots: 1 is a hole, a bit less is the burned edge
func old_hole(holes, plate, p, share):
	var most = 0.0
	for hole in holes:
		var away = p - hole["place"]
		var far = (away - hole["way"] * away.dot(hole["way"])).length() / hole["radius"]
		var deep = share if plate["normal"].dot(hole["way"]) < 0 else 1 - share
		if deep < hole["share"] + 0.03 * grains.luck.randf():
			most = max(most, clamp(2.0 - far, 0.0, 1.0))
	return most

# the points where the cut goes through the edges of the plate
func cut_plate(plate):
	var cuts = []
	var points = plate["points"]
	for i in range(points.size()):
		var a = points[i - 1]
		var b = points[i]
		var a_side = (a - origin).dot(across)
		var b_side = (b - origin).dot(across)
		if (a_side < 0) != (b_side < 0):
			cuts.append(flat(a.lerp(b, a_side / (a_side - b_side))))
	return cuts

func add_plate(plate, holes):
	var n = plate["normal"]
	var facing = Vector2(n.dot(right), n.y)
	# the cut goes along this plate, so there is nothing to see
	if facing.length() < 0.25:
		return
	var cuts = cut_plate(plate)
	var along = facing.orthogonal().normalized()
	cuts.sort_custom(func(a, b): return a.dot(along) < b.dot(along))
	var thick = min(plate["mm"] / facing.length(), plate["mm"] * 2.5)
	var inward = -facing.normalized()
	# from which side the shell comes
	var from_front = facing.dot(way) < 0
	var hole = plate["hole"]
	var group = Grains.TURRET if plate["where"] == "turret" else Grains.LOOSE if plate["name"] == loose_roof else Grains.STAYS
	for i in range(0, cuts.size() - 1, 2):
		var length = cuts[i].distance_to(cuts[i + 1])
		var s = 0.0
		while s < length:
			var top = cuts[i] + along * s
			var step = grain_size(top)
			s += step
			if hole != null:
				var place = origin + right * top.x
				if Vector2(place.x - hole[0], place.z - hole[1]).length() < hole[2]:
					continue
			var rows = max(1, int(round(thick / step)))
			for j in range(rows):
				var share = (j + 0.5) / rows
				var p = top + inward * thick * share + Vector2(grains.luck.randf() - 0.5, grains.luck.randf() - 0.5) * step * 0.3
				var color = plate_color(plate, share)
				if not holes.is_empty():
					var gone = old_hole(holes, plate, origin + right * p.x + Vector3(0, p.y, 0), share)
					if gone > 0.93 + 0.07 * grains.luck.randf():
						continue
					color = color.lerp(Color("2b2726"), gone * 0.8)
				grains.add(p.x, p.y, max(step, thick / rows), Grains.STEEL, color, floor(plate["mm"]) + (share if from_front else 1 - share), 0.12, group)

func plate_color(plate, share):
	if not plate["composite"] and plate["layers"].is_empty():
		return STEEL_COLOR
	if plate["layers"].is_empty():
		# nobody knows what is really inside, so just show that it is not one piece
		return STEEL_COLOR if share < 0.15 or share > 0.88 or fmod(share * 6, 1.0) < 0.5 else Color("8c8674")
	var whole = 0.0
	for row in plate["layers"]:
		whole += row[1]
	var at = share * whole
	for row in plate["layers"]:
		at -= row[1]
		if at <= 0:
			return STEEL_COLOR if row[0] == "armour_steel" else Color("a39a4c")
	return STEEL_COLOR

func is_inside(part, p):
	if part["type"] != "tube":
		return true
	var away = p - part["center"]
	away["xyz".find(part["axis"])] = 0
	return away.length() < part["radius"]

func add_part(part, broken, old):
	# what was broken before is black from the beginning, and doesn't get hot again
	if broken <= old:
		broken = 0.0
	# where the cut goes through the box around it
	var low = -1e9
	var high = 1e9
	for axis in [0, 2]:
		var from = part["center"][axis] - part["size"][axis] / 2 - origin[axis]
		var to = from + part["size"][axis]
		if abs(right[axis]) < 1e-6:
			if from > 0 or to < 0:
				return
			continue
		low = max(low, min(from / right[axis], to / right[axis]))
		high = min(high, max(from / right[axis], to / right[axis]))
	if low >= high:
		return
	var bottom = part["center"].y - part["size"].y / 2 - origin.y
	var top = bottom + part["size"].y
	var kind = {"ammo": Grains.AMMO, "fuel": Grains.FUEL}.get(part["kind"], Grains.PART)
	if part["outside"] and part["kind"] in ["gun", "track", "wheel"]:
		kind = Grains.STEEL
	# heavy things stay in the hull
	var group = Grains.TURRET if part["where"] == "turret" else Grains.STAYS if part["kind"] in ["gun", "engine", "gears", "track", "wheel"] else Grains.LOOSE
	var step = grain_size(Vector2(clamp(0.0, low, high), clamp(0.0, bottom, top))) if part["kind"] != "track" else 13.0
	step = clamp(step, 7.0 if smooth else 22.0, 30.0)
	var round_mm = TankView.main_calibre(tank) * 1250
	var y = bottom + step / 2
	while y < top:
		var x = low + step / 2
		while x < high:
			if is_inside(part, origin + right * x + Vector3(0, y, 0)):
				var color = part_color(part, x - low, y - bottom, high - low, top - bottom, round_mm)
				if color != null:
					if old > 0 and grains.luck.randf() < 0.75:
						color = color.lerp(Color("211c1a"), 0.35 + 0.35 * old)
					grains.add(x + (grains.luck.randf() - 0.5) * step * 0.3, y + (grains.luck.randf() - 0.5) * step * 0.3, step, kind, color, broken if kind != Grains.STEEL else 0.5, 0.2, group)
			x += step
		y += step

# x and y are from the corner of the part, null is empty
func part_color(part, x, y, width, height, round_mm):
	var edge = min(min(x, width - x), min(y, height - y))
	match part["kind"]:
		"ammo":
			# rounds on top of each other: brass, powder inside and a grey tip
			var row = height / max(1.0, floor(height / round_mm))
			var column = width / max(1.0, floor(width / (round_mm * 6)))
			var up = fmod(y, row) / row
			var on = fmod(x, column) / column
			if up < 0.08 or on > 0.98:
				return null
			if on > 0.7:
				return Color("8d95a3") if abs(up - 0.54) < 0.46 * (1 - on) / 0.3 else null
			return Color("c9b04c") if up < 0.24 or up > 0.86 or on < 0.05 else Color("6b5238")
		"fuel":
			return Color("8a8f99") if edge < 14 else Color("c98a2e")
		"engine", "gears":
			if edge < 30:
				return Color("7f8894")
			return Color("4c545f") if fmod(x, 170.0) < 95 and fmod(y, 240.0) < 170 else Color("6b7683")
		"electronics":
			return Color("2f7f66") if edge < 16 else Color("48b892") if fmod(x + y, 60.0) < 30 else Color("2a5c50")
		"safety":
			return Color("b8473c")
		"drive":
			return Color("7a6b9c")
		"track", "wheel":
			return Color("4a4e55")
	return Color("7b828f")

func add_person(person, state, hurt, old_state, old_hurt):
	if abs((person["center"] - origin).dot(across)) > person["radius"]:
		return
	var step = 10.0 if smooth else 26.0
	for i in range(person["shapes"].size()):
		var shape = person["shapes"][i]
		var middle = shape["center"] if shape["type"] == "round" else (shape["a"] + shape["b"]) / 2
		var reach = shape["size"][shape["size"].max_axis_index()] if shape["type"] == "round" else (shape["a"] - shape["b"]).length() / 2 + shape["radius"]
		if abs((middle - origin).dot(across)) > reach:
			continue
		# the number tells the shader which colour it gets when the fragments arrive
		var color = TankView.organ_color(shape) if shape["organ"] else TankView.STATE_COLORS[old_state].darkened(0.1 if old_state == 0 else 0.0)
		if shape["organ"] and old_hurt.has(i):
			color = Color(0.85, 0.22, 0.14)
		var after = state if not shape["organ"] else 4 if hurt.has(i) else 0
		var spin = Basis(Vector3(0, 0, 1), deg_to_rad(shape.get("tilt", 0.0))).inverse()
		var center = flat(middle)
		var fine = step if not shape["organ"] else step * 0.7
		var y = center.y - reach
		while y < center.y + reach:
			var x = center.x - reach
			while x < center.x + reach:
				var p = origin + right * x + Vector3(0, y, 0)
				var inside
				if shape["type"] == "round":
					inside = ((spin * (p - middle)) / shape["size"]).length() < 1
				else:
					inside = p.distance_to(Geometry3D.get_closest_point_to_segment(p, shape["a"], shape["b"])) < shape["radius"]
				if inside:
					grains.add(x, y, fine, Grains.CREW, color, after)
				x += fine
			y += fine

# the shell, x is the distance behind its tip
func add_shell():
	var p = ammo["penetrator"]
	var length = shell_length()
	var wide = p["diameter_mm"] / 2 if p["type"] != "heat" else ammo["calibre_mm"] / 2
	var step = clamp(wide / 7, 1.8, 6.0) * (1.0 if smooth else 2.0)
	if p["type"] == "rod":
		var metal = {"tungsten": Color("b9bfc6"), "uranium": Color("a7b98a")}.get(p["material"], Color("8f98a5"))
		fill_shell(Grains.ROD, length, step, func(x): return wide * min(1.0, x / (3 * wide)), metal)
		# fins
		fill_shell(Grains.ROD, length, step, func(x): return wide * 3.2 * clamp((x - length + 6 * wide) / (3 * wide), 0.0, 1.0) if x > length - 6 * wide else 0.0, Color("8fa59a"), wide)
		return
	var nose = func(x): return wide * sqrt(clamp(1 - pow(1 - min(x / (2.6 * wide), 1.0), 2.0), 0.0, 1.0))
	if p["type"] == "heat":
		fill_shell(Grains.BODY, length, step, func(x): return wide * clamp(x / (1.8 * wide), 0.12, 1.0) if x < length * 0.7 else wide * 0.45, Color("7c8a6a"))
		for i in range(900 if smooth else 300):
			grains.add(grains.luck.randf(), grains.luck.randf_range(-0.55, 0.55) * radius, 5.0 if smooth else 12.0, Grains.JET, Color("ffd27a"), 0.0)
		return
	if p["type"] == "HVAP":
		var body = ammo["calibre_mm"] / 2
		fill_shell(Grains.BODY, body * 5, clamp(body / 7, 1.8, 6.0) * (1.0 if smooth else 2.0), func(x): return body * min(1.0, x / (2.5 * body)), Color("a9b4bd"), wide)
		fill_shell(Grains.SHELL, length, step, nose, Color("59626e"))
		return
	if p["type"] in ["HE", "HESH"]:
		# a thin case that is full of explosive, a HESH shell is blunt and even thinner
		var case = wide * (0.18 if p["type"] == "HE" else 0.08)
		var shape = nose if p["type"] == "HE" else func(x): return wide * sqrt(clamp(1 - pow(1 - min(x / (0.8 * wide), 1.0), 2.0), 0.0, 1.0))
		var filling = func(x): return max(0.0, shape.call(x) - case) if x > case * 2 and x < length - case * 2 else 0.0
		fill_shell(Grains.BODY, length, step, shape, Look.SHELL_STEEL, 0.0, filling)
		fill_shell(Grains.BODY, length, step, filling, Look.EXTRA_COLORS["explosive"])
		return
	var charge = null
	if ammo.has("burst"):
		# a small room at the back with the explosive, as big as it really is
		var room = ammo["burst"]["filler_kg"] / 1600.0 * 1e9
		var half = max(pow(room / (PI * 4), 1 / 3.0), step * 0.8)
		charge = func(x): return half if x > length - wide * 0.6 - half * 4 and x < length - wide * 0.6 else 0.0
		fill_shell(Grains.SHELL, length, step, charge, Look.EXTRA_COLORS["explosive"])
	fill_shell(Grains.SHELL, length, step, nose, Look.SHELL_STEEL, 0.0, charge)
	if p["type"] == "APC":
		# the soft cap gets crushed on the armour
		fill_shell(Grains.BODY, wide * 1.6, step, func(x): return nose.call(x) * 1.06 + step, Color("93a1af"), 0.0, func(x): return nose.call(max(0.0, x - wide * 0.45)))

# outside and inside say how wide it is at every place
func fill_shell(kind, length, step, outside, color, empty = 0.0, inside = null):
	var x = step / 2
	while x < length:
		var most = outside.call(x)
		var least = inside.call(x) if inside != null else empty
		var y = -most + step / 2
		while y < most:
			if abs(y) >= least:
				grains.add(x, y, step, kind, color, 0.0)
			y += step
		x += step

# --- the wreck ---

# where the turret lands. It is on the same side as in the 3D picture, but this picture is flat,
# so it has to land next to the hull and not in front of it
func landing_x():
	var middle = flat(turret_box.get_center()).x
	if turret_box.size.y == 0:
		return middle
	var half = (abs(right.x) * turret_box.size.x + abs(right.z) * turret_box.size.z) / 2
	var to = Vector3(-1200, 0, turret_box.size.z / 2 + 2600).dot(right)
	return hull_high.x + half + 900 if to > 0 else hull_low.x - half - 900

# left and right end of everything that is left of the tank
func wreck_span():
	if turret_box.size.y == 0:
		return Vector2(hull_low.x, hull_high.x)
	var half = (abs(right.x) * turret_box.size.x + abs(right.z) * turret_box.size.z) / 2
	return Vector2(min(hull_low.x, landing_x() - half), max(hull_high.x, landing_x() + half))

# how far the turret is away from its place, and how much it has turned
func move_turret():
	var since = time - TankView.INSIDE_END
	var move = Vector2.ZERO
	var turn = 0.0
	if result["exploded"] and since > 0 and turret_box.size.y > 0:
		var share = clamp(since / TankView.TURRET_FLIGHT, 0.0, 1.0)
		var center = turret_box.get_center()
		# as high as in the 3D picture, which is in m
		var place = TankView.turret_place(AABB(turret_box.position / 1000, turret_box.size / 1000), since)
		move = Vector2((landing_x() - flat(center).x) * share, (place * (center / 1000)).y * 1000 - center.y)
		# the barrel goes up first, or it would hit the hull
		turn = PI * share * (1 if right.x >= 0 else -1)
	grains.set_value("turret_move", move)
	grains.set_value("turret_turn", turn)

# --- drawing ---

func draw_picture():
	pen.draw_rect(Rect2(Vector2.ZERO, size), Color("0d1117"))
	if result == null:
		return
	if follows:
		follow()
		place_grains()
	# squares of 10 cm, and of 1 m when it is far away
	for step in [100.0, 1000.0]:
		if step * zoom < (14 if smooth else 60):
			continue
		var color = Color("1a2230") if step < 1000 else Color("263145")
		var from = (Vector2.ZERO - size / 2) / zoom + Vector2(focus.x, -focus.y)
		var x = ceil(from.x / step) * step
		while to_screen(Vector2(x, 0)).x < size.x:
			var at = to_screen(Vector2(x, 0)).x
			pen.draw_line(Vector2(at, 0), Vector2(at, size.y), color, thin())
			x += step
		var y = ceil(from.y / step) * step
		while to_screen(Vector2(0, -y)).y < size.y:
			var at = to_screen(Vector2(0, -y)).y
			pen.draw_line(Vector2(0, at), Vector2(size.x, at), color, thin())
			y += step
	var floor_y = to_screen(Vector2(0, -origin.y)).y
	if floor_y < size.y:
		pen.draw_rect(Rect2(0, floor_y, size.x, size.y - floor_y), Color("1b1f22"))
	grains.set_value("clock", time)
	move_turret()

# the fragments inside, they get slower and colder
func draw_streaks():
	if result == null:
		return
	draw_burst()
	if not result["fragments"].is_empty():
		draw_pieces(0, min(result["first_piece"], result["fragments"].size()), TankView.ARMOUR_END)
		if result["first_piece"] < result["fragments"].size():
			draw_pieces(result["first_piece"], result["fragments"].size(), TankView.burst_time(result))

# a bright ball where the explosive goes off
func draw_burst():
	var begin = TankView.burst_time(result)
	if begin == null or time < begin or time > begin + 0.5:
		return
	var share = (time - begin) / 0.5
	var wide = TankView.burst_size(result["burst"]) * (0.4 + 0.8 * sqrt(share)) * zoom
	# very close it would cover everything
	wide = min(wide, size.y * 1.1)
	var p = to_screen(flat(result["burst"]["place"]))
	for row in [[1.0, Color("ff9a3c")], [0.55, Color("fff1c4")]]:
		pen.draw_texture_rect(TankView.soft_circle(), Rect2(p - Vector2.ONE * wide * row[0] / 2, Vector2.ONE * wide * row[0]), false, Color(row[1], 1 - share))

# from and to are the numbers of the fragments
func draw_pieces(from, to, begin):
	if time < begin:
		return
	var of_shell = from > 0 and from == result["first_piece"]
	var since = time - begin
	var share = 1 - exp(-since * 2.6)
	var hot = exp(-since * 0.9)
	var color = Color("ff7a2e").lerp(Color("fff1c4"), hot)
	# they were stuck in the things that are gone after the explosion
	var seen = 1.0
	if result["exploded"]:
		seen = 1 - smoothstep(TankView.INSIDE_END, TankView.INSIDE_END + 0.4, time)
		if seen <= 0:
			return
	# they come out of the back of the armour
	var back = Vector2.ZERO if of_shell else way * ((result["armour_mm"] if result["spalled"] else result["depth_mm"]) - (result["path"][1][0] - origin).dot(direction))
	for i in range(from, to, 1 if smooth else 2):
		var f = result["fragments"][i]
		var b = flat(f[1])
		var a = flat(f[0]) + back
		if (b - a).dot(way) <= 0 and not of_shell:
			continue
		# a bright piece with a short trail, and a weak line where it went
		var tip = a.lerp(b, share)
		var tail = a.lerp(b, max(0.0, share - 0.02 - 0.12 * hot))
		pen.draw_line(to_screen(a), to_screen(tip), Color(color, (0.03 + 0.09 * hot) * seen), thin())
		pen.draw_line(to_screen(tail), to_screen(tip), Color(color, (0.4 + 0.6 * hot) * seen), thin())
		pen.draw_circle(to_screen(tip), thin() * (1.3 if smooth else 0.6), Color(color, (0.5 + 0.5 * hot) * seen))

func draw_overlay():
	write(Vector2(10, 20), "Cut open along the shot", Look.MUTED, 12)
	if result == null or result["path"].is_empty():
		write(Vector2(0, size.y / 2), "Fire to see what happens inside of the armour", Look.MUTED, 14, HORIZONTAL_ALIGNMENT_CENTER, size.x)
		return
	FillerFX.draw_pulses(pen, to_screen(Vector2.ZERO), result, time - TankView.FLY_END)
	# how big it is
	var step = 1000.0 if zoom * 1000 < size.x * 0.5 else 100.0
	var from = Vector2(size.x - 12 - step * zoom, size.y - 12)
	pen.draw_line(from, from + Vector2(step * zoom, 0), Look.MUTED, 2.0)
	write(from + Vector2(0, -6), "1 m" if step > 100 else "10 cm", Look.MUTED, 12)
