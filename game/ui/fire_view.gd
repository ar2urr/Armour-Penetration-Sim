# side view of a drawn shell that hits drawn armour
extends "res://ui/shot_view.gd"

const Deform = preload("res://ui/deform.gd")
const Materials = preload("res://solver/materials.gd")
const Shapes = preload("res://solver/shapes.gd")
const GrainShot = preload("res://ui/grain_shot.gd")
const PAPER = GrainShot.PAPER

signal aimed(height)

# when each part of the shot ends, in seconds
const FLY_END = 0.6
const HOLE_END = 1.6
const SHOT_END = 2.8

var shell = null
var info = {}
var armour = {"parts": []}
var layers = []
# the point the shot goes through, and its direction
var aim = Vector2.ZERO
var direction = Vector2.RIGHT
var zoom = 1.0
var origin = Vector2.ZERO
var shot = GrainShot.new()
# the fragments, behind the grains
var pieces_layer = null
# the grains fit to this size of the picture
var made_for = Vector2.ZERO

func _init():
	super()
	pieces_layer = Control.new()
	picture.add_child(pieces_layer)
	picture.add_child(shot)
	pieces_layer.draw.connect(func():
		pen = pieces_layer
		if grains_shown() and result["perforated"] and time > HOLE_END:
			draw_fragments())

func show_scene(new_shell, new_info, new_armour, new_layers, new_aim, new_direction):
	shell = new_shell
	info = new_info
	armour = new_armour
	layers = new_layers
	aim = new_aim
	direction = new_direction
	result = null
	shot.clear()
	set_process(false)
	redraw()

func show_shot(new_result):
	result = new_result
	make_shot()
	play()

func get_length():
	return SHOT_END

# click or drag to choose where to hit
func _gui_input(event):
	var pressed = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	var moved = event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT
	if (pressed or moved) and zoom > 0:
		var p = Vector2(event.position.x - origin.x, origin.y - event.position.y) / zoom
		# follow the direction of the shot back to the front of the armour
		aimed.emit(p.y - (p.x - aim.x) * direction.y / direction.x)

func to_screen(p):
	return origin + Vector2(p.x, -p.y) * zoom

# point on the line of fire, distance is in mm from the aim point
func on_line(distance):
	return to_screen(aim + direction * distance)

func fit():
	var box = Rect2(aim, Vector2.ZERO)
	for part in armour["parts"]:
		for p in part["points"]:
			box = box.expand(Vector2(p[0], p[1]))
	# leave space for the shell in front and for the fragments behind
	var length = info.get("length_mm", 0.0)
	box.position.x -= 1.3 * length
	box.size.x += 1.3 * length + max(0.7 * length, 0.3 * box.size.x)
	zoom = min((size.x - 30) / box.size.x, (size.y - 50) / max(box.size.y, info.get("calibre_mm", 0.0), 1.0))
	var center = box.get_center()
	origin = size / 2 - Vector2(center.x, -center.y) * zoom

# where the hole ends when everything is over
func deepest():
	if layers.is_empty():
		return size.x / zoom
	var i = result["layers_perforated"]
	var end = layers[-1]["end_mm"]
	if i < layers.size():
		var share = result["stopped_share"] if result["stopped_share"] != null else 0.0
		# a bounce only leaves a small mark
		if result["ricochet"]:
			share *= 0.2
		end = lerp(layers[i]["start_mm"], layers[i]["end_mm"], share)
	return end

# where the hole ends at this moment
func hole_end():
	var end = deepest()
	if layers.is_empty():
		return end
	# the part that goes in starts behind the cap or the body around it
	return Deform.way_in(layers[0]["start_mm"], end, gap(), clamp((time - FLY_END) / (HOLE_END - FLY_END), 0.0, 1.0))

# distance between the tip of the whole shell and the tip of the part that goes in
func gap():
	if info["kind"] == "heat":
		return 0.0
	var front = -INF
	for i in range(shell["parts"].size()):
		if shell["parts"][i]["material"] != "empty":
			front = max(front, tip_of(i))
	return front - tip_of(info["penetrator"])

# where the tip is at this moment, also after it went through
func nose_now():
	var nose = hole_end()
	if result["perforated"] and time > HOLE_END:
		nose += way_out() * (time - HOLE_END) / (SHOT_END - HOLE_END)
	return nose

func way_out():
	return size.x / zoom if info["kind"] == "heat" else 0.6 * max(info["length_mm"], 0.3 * size.x / zoom)

# --- the shot made of grains, fast mode uses the simple shapes instead ---

func set_fast(on):
	super(on)
	if pieces_layer != null:
		make_shot()
		redraw()

func grains_shown():
	return result != null and shot.count > 0

func place_shot(place):
	shot.position = place
	shot.scale = Vector2(zoom, -zoom)
	shot.set_value("clock", time)
	pieces_layer.queue_redraw()

func make_shot():
	made_for = size
	shot.clear()
	if result == null or not smooth or layers.is_empty() or not info["problems"].is_empty() or size.x < 40 or size.y < 60:
		return
	fit()
	var start = layers[0]["start_mm"]
	var entry = aim + direction * start
	var scene = {"way": direction.normalized(), "radius": hole_radius(), "pixel": 1 / zoom, "jet": info["kind"] == "heat",
			"visible": Rect2(Vector2(-origin.x, origin.y - size.y) / zoom - entry, size / zoom), "parts": [], "layers": [], "shell": [],
			"depth": deepest() - start, "end": deepest() - start + (way_out() if result["perforated"] else 0.0),
			"shell_length": info["working_mm"] if info["kind"] == "rod" else info["length_mm"], "rod_left": 1.0, "bounce": Vector2.ZERO,
			"times": Vector3(FLY_END, HOLE_END, SHOT_END - 0.35)}
	for part in armour["parts"]:
		var shape = PackedVector2Array()
		for p in part["points"]:
			shape.append(Vector2(p[0], p[1]) - entry)
		var empty = part["material"] == "empty"
		scene["parts"].append({"shape": shape, "color": null if empty else FillerFX.tint(part, part_color(part["material"])),
				"metal": not empty and Materials.materials[part["material"]]["group"] == "metal"})
	for layer in layers:
		scene["layers"].append({"part": layer["part"], "start": layer["start_mm"] - start, "end": layer["end_mm"] - start})
	# everything is measured from the tip of the part that goes in
	var front = tip_of(info["penetrator"]) + gap()
	if info["kind"] != "heat":
		front = tip_of(info["penetrator"])
	else:
		for i in range(shell["parts"].size()):
			if shell["parts"][i]["material"] != "empty":
				front = max(front, tip_of(i))
	for i in range(shell["parts"].size()):
		var part = shell["parts"][i]
		if part["material"] == "empty":
			continue
		var shape = PackedVector2Array()
		for p in part["points"]:
			shape.append(Vector2(front - p[0], p[1]))
		var kind = GrainShot.BODY
		if info["kind"] == "rod":
			kind = GrainShot.ROD
		elif i == info["penetrator"] and info["kind"] != "heat":
			kind = GrainShot.SHELL
		scene["shell"].append({"shape": shape, "color": shell_part_color(part), "kind": kind})
	if info["kind"] == "rod":
		scene["rod_left"] = result["residual_length_mm"] / info["working_mm"] if result["perforated"] else 1.5 * info["width_mm"] / info["working_mm"]
	if result["ricochet"]:
		scene["bounce"] = direction.rotated(-bounce_turn(start))
	shot.make(scene, result)

func fill(points, color):
	# very small shapes can't be drawn
	if points.size() > 2 and not Geometry2D.triangulate_polygon(points).is_empty():
		pen.draw_colored_polygon(points, color)

func part_color(material):
	var group = Materials.materials[material]["group"] if Materials.materials.has(material) else ""
	return Look.material_color(material, group)

func shell_part_color(part):
	return FillerFX.tint(part, shell_color(part["material"]))

func shell_color(material):
	if material == "armour_steel":
		return Look.SHELL_STEEL
	return Look.SHELL_STEEL.darkened(0.25) if material == "mild_steel" else part_color(material)

func part_points(part):
	var points = PackedVector2Array()
	for p in part["points"]:
		points.append(to_screen(Vector2(p[0], p[1])))
	return points

func draw_picture():
	if shell == null:
		return
	fit()
	pen.draw_rect(Rect2(Vector2.ZERO, size), PAPER)
	if result != null and made_for != size:
		make_shot()
	if grains_shown():
		pen.draw_line(on_line(-20000), on_line(20000), Color(Look.LINE, 0.8), thin())
		place_shot(on_line(layers[0]["start_mm"]))
		return
	pen.draw_line(on_line(-20000), on_line(20000), Color(Look.LINE, 0.8), thin())
	var shapes = bent_shapes()
	for i in range(shapes.size()):
		var part = armour["parts"][i]
		var points = shapes[i].duplicate()
		var color = FillerFX.tint(part, part_color(part["material"]))
		fill(points, PAPER if part["material"] == "empty" else color)
		points.append(points[0])
		if smooth and part["material"] != "empty":
			pen.draw_polyline(points, color.darkened(0.4), 1.0, smooth)
	if result != null and time > FLY_END:
		draw_hole(shapes)
	if not info["problems"].is_empty():
		return
	draw_shell_now()
	if result != null and result["perforated"] and time > HOLE_END and not layers.is_empty():
		draw_fragments()

func hole_radius():
	var radius = info["width_mm"] / 2
	if info["kind"] == "heat":
		# the jet makes a hole about 5 times thinner than the cone
		radius /= 5
	if info["kind"] == "rod":
		# the tip of a rod gets a bit wider while it is used up
		radius *= 1.15
	return max(radius, 1.5 / zoom)

# shape of the tip in pixels, the hole is cut with it
func profile():
	var radius = hole_radius() * zoom
	if info["kind"] == "heat":
		return Deform.round_profile(radius, 3 * radius)
	if info["kind"] == "rod":
		return Deform.round_profile(radius, radius)
	var points = shell["parts"][info["penetrator"]]["points"]
	var front = tip_of(info["penetrator"])
	var edge = []
	for i in range(points.size() + 1):
		var p = points[i % points.size()]
		edge.append(Vector2(front - p[0], p[1]) * zoom)
	return Deform.make_profile(edge, info["working_mm"] * zoom)

# the shape of every part at this moment
func bent_shapes():
	var shapes = []
	for part in armour["parts"]:
		shapes.append(part_points(part))
	if result == null or time <= FLY_END:
		return shapes
	var end = nose_now()
	var radius = hole_radius() * zoom
	var tip = profile()
	var settle = smoothstep(HOLE_END, HOLE_END + 0.4, time)
	for i in range(min(layers.size(), result["layers"].size())):
		var layer = layers[i]
		var reached = clamp((end - layer["start_mm"]) / (layer["end_mm"] - layer["start_mm"]), 0.0, 1.0)
		if reached == 0:
			break
		var size = Deform.bend_size(result["layers"][i], layer["thickness_mm"] * zoom, radius, reached, settle)
		Deform.hold(size, i > 0 and layer["start_mm"] - layers[i - 1]["end_mm"] < 1,
				i + 1 < layers.size() and layers[i + 1]["start_mm"] - layer["end_mm"] < 1)
		shapes[layer["part"]] = Deform.bend(shapes[layer["part"]], to_screen(aim), Vector2(direction.x, -direction.y),
				layer["start_mm"] * zoom, layer["end_mm"] * zoom, radius, size,
				Deform.radius_at(tip, (end - layer["start_mm"]) * zoom), Deform.radius_at(tip, (end - layer["end_mm"]) * zoom))
	return shapes

func draw_hole(shapes):
	var end = nose_now()
	var radius = hole_radius()
	var way = Vector2(direction.x, -direction.y)
	var tip = profile()
	# start in front of the armour, because the edge of the hole comes up
	var back = (min(layers[0]["start_mm"], end) - 5 * radius) * zoom if not layers.is_empty() else 0.0
	for i in range(min(layers.size(), result["layers"].size())):
		var from = layers[i]["start_mm"]
		var to = min(end, layers[i]["end_mm"])
		if to <= from:
			break
		var details = result["layers"][i]
		var points = shapes[layers[i]["part"]]
		if details["breakage"] == "shatters":
			# in very thick walls the cracks don't get wider forever
			var widest = min(details["broken_radius_mm"], 2 * info["calibre_mm"])
			var wide = lerp(radius, max(radius, widest), (to - from) / (layers[i]["end_mm"] - from))
			draw_inside(points, from, to, 1.5 * radius, wide, part_color(layers[i]["material"]).darkened(0.35))
		var reached = (to - from) / (layers[i]["end_mm"] - from)
		for line in Deform.cracks(points, to_screen(aim), way, from * zoom, layers[i]["end_mm"] * zoom,
				max(radius * zoom, 4.0), reached, details):
			pen.draw_polyline(line, part_color(layers[i]["material"]).darkened(0.7), 1.5 if smooth else thin(), smooth)
		if details["melted_percent"] > 0:
			for piece in Geometry2D.intersect_polygons(points, Deform.tunnel(tip, to_screen(aim), way, end * zoom, back, 2.5)):
				fill(piece, Color("d9541e"))
		for piece in Geometry2D.intersect_polygons(points, Deform.tunnel(tip, to_screen(aim), way, end * zoom, back)):
			fill(piece, PAPER)

	# the cracks can't be seen in holes that were already there
	for part in armour["parts"]:
		if part["material"] == "empty":
			fill(part_points(part), PAPER)

# a broken area along the line of fire, but only the part of it that is inside of the shape
func draw_inside(shape, from, to, radius1, radius2, color):
	var side = Vector2(-direction.y, direction.x)
	var hole = PackedVector2Array([to_screen(aim + direction * from + side * radius1), to_screen(aim + direction * to + side * radius2),
			to_screen(aim + direction * to - side * radius2), to_screen(aim + direction * from - side * radius1)])
	for piece in Geometry2D.intersect_polygons(shape, hole):
		fill(piece, color)

func draw_shell_now():
	var start = layers[0]["start_mm"] if not layers.is_empty() else 0.0
	var angle = Vector2(direction.x, -direction.y).angle()
	if result == null:
		draw_shell(on_line(start - 0.15 * info["length_mm"]), angle, 1.0, false)
		return
	if time <= FLY_END or layers.is_empty():
		var end = start if not layers.is_empty() else size.x / zoom
		draw_shell(on_line(lerp(start - 1.2 * info["length_mm"], end, min(1.0, time / FLY_END))), angle, 1.0, false)
		return
	var nose = nose_now()
	var way = Vector2(direction.x, -direction.y)
	if info["kind"] == "heat":
		# the shell explodes and only the jet goes on
		var flash = clamp(1 - (time - FLY_END) / 0.5, 0.0, 1.0)
		var from = on_line(start - info["standoff_mm"])
		pen.draw_circle(from, 0.22 * info["length_mm"] * zoom * (1.4 - flash), Color(1, 0.75, 0.35, flash * 0.8))
		# some of the copper stays behind in the hole
		var radius = 0.75 * hole_radius() * zoom
		var jet = Deform.round_profile(radius, 3 * radius)
		if time < SHOT_END:
			fill(Deform.tunnel(jet, to_screen(aim), way, nose * zoom, (start - info["standoff_mm"]) * zoom), Color("ffb347"))
		elif not result["perforated"]:
			fill(Deform.tunnel(jet, to_screen(aim), way, hole_end() * zoom, start * zoom), Look.material_color("copper", "metal"))
		return
	if result["ricochet"]:
		draw_bounce(start, angle)
		return
	var left = 1.0
	if info["kind"] == "rod":
		# the rod is used up on the way in, a stopped one leaves a short piece at the bottom of the hole
		var end = result["residual_length_mm"] / info["working_mm"] if result["perforated"] else 1.5 * info["width_mm"] / info["working_mm"]
		left = lerp(1.0, end, clamp((time - FLY_END) / (HOLE_END - FLY_END), 0.0, 1.0))
	# only fins are pulled along by the part that goes through
	draw_outer_parts(nose if info["kind"] == "rod" else hole_end(), left, start, angle)
	if result["shattered"]:
		draw_pieces(nose, angle)
	elif info["kind"] == "rod":
		draw_used_rod(nose, left)
	else:
		draw_shell(on_line(nose), angle, left, true)

# how far the shell turns on the screen when it bounces off
func bounce_turn(start):
	# turn away from the plate, twice the angle between the shot and the plate
	var turn = -deg_to_rad(min(60.0, 2 * (90 - layers[0]["angle"]) + 8))
	# the plate leans back when it is hit further along the line a bit higher up
	var higher = Shapes.cut_parts([armour["parts"][layers[0]["part"]]], [aim.x, aim.y + 5], [direction.x, direction.y])
	if not higher.is_empty() and higher[0]["start"] < start:
		turn = -turn
	return turn

func draw_bounce(start, angle):
	var way = clamp((time - FLY_END) / (SHOT_END - FLY_END), 0.0, 1.0)
	var turn = bounce_turn(start)
	draw_shell(on_line(start) + Vector2.from_angle(angle + turn) * way * size.x * 0.4, angle + turn * min(1.0, way * 5), 1.0, false)

# caps, fins and the body around a core can't go in, so they get crushed on the front of the armour
func draw_outer_parts(nose, left, start, angle):
	# direction of the front of the armour, measured a bit higher up
	var surface = Vector2(-direction.y, direction.x)
	var higher = aim + surface * 5
	var hit = Shapes.cut_parts([armour["parts"][layers[0]["part"]]], [higher.x, higher.y], [direction.x, direction.y])
	if not hit.is_empty() and abs(hit[0]["start"] - start) < 50:
		surface = (surface * 5 + direction * (hit[0]["start"] - start)).normalized()
	var a = aim + direction * start + surface * 5000
	var b = aim + direction * start - surface * 5000
	# everything behind the front is cut off
	var behind = PackedVector2Array([to_screen(a), to_screen(b), to_screen(b + direction * 20000), to_screen(a + direction * 20000)])
	var front = tip_of(info["penetrator"])
	if info["kind"] == "rod":
		# the fins follow the back of the rod until they hit the armour
		front = Shapes.smallest(shell["parts"][info["penetrator"]]["points"], 0)
		nose -= info["working_mm"] * left
		for i in range(shell["parts"].size()):
			if i != info["penetrator"] and shell["parts"][i]["material"] != "empty":
				nose = min(nose, start - 0.5 * (tip_of(i) - front))
	for i in range(shell["parts"].size()):
		var material = shell["parts"][i]["material"]
		if i == info["penetrator"] or material == "empty":
			continue
		for side in [1, -1]:
			for piece in Geometry2D.clip_polygons(shell_points(i, side, front, on_line(nose), angle, 1.0), behind):
				fill(piece, shell_part_color(shell["parts"][i]).darkened(0.25))

func tip_of(i):
	return Shapes.biggest(shell["parts"][i]["points"], 0)

func shell_points(i, side, front, pos, angle, left):
	var points = PackedVector2Array()
	for p in shell["parts"][i]["points"]:
		points.append(pos + (Vector2((p[0] - front) * left, p[1] * side) * zoom).rotated(angle))
	return points

# pos is where the tip is, after the hit only the part that goes through armour is drawn
func draw_shell(pos, angle, left, only_core):
	var front = -INF
	for i in range(shell["parts"].size()):
		if (only_core and i == info["penetrator"]) or (not only_core and shell["parts"][i]["material"] != "empty"):
			front = max(front, tip_of(i))
	for i in range(shell["parts"].size()):
		if only_core and i != info["penetrator"]:
			continue
		for side in [1, -1]:
			fill(shell_points(i, side, front, pos, angle, left), shell_part_color(shell["parts"][i]))
	if only_core and smooth:
		# light edge, so dark cores are visible in a dark hole
		for side in [1, -1]:
			var edge = PackedVector2Array()
			for p in shell["parts"][info["penetrator"]]["points"]:
				if p[1] > 0 or p[0] == front:
					edge.append(pos + (Vector2((p[0] - front) * left, p[1] * side) * zoom).rotated(angle))
			if edge.size() > 1:
				pen.draw_polyline(edge, Look.TEXT, 1.0, true)

# a rod after the hit, the tip is squashed so it fills the hole
func draw_used_rod(nose, left):
	var head = hole_radius() * zoom
	var r = max(info["width_mm"] / 2 * zoom, 1.0)
	var points = Deform.round_profile(head, head)
	points.append(Vector2(1.5 * head, head))
	points.append(Vector2(2.5 * head, r))
	fill(Deform.tunnel(points, to_screen(aim), Vector2(direction.x, -direction.y), nose * zoom, (nose - info["working_mm"] * left) * zoom),
			shell_part_color(shell["parts"][info["penetrator"]]))

# a shell that broke up
func draw_pieces(nose, angle):
	var color = shell_part_color(shell["parts"][info["penetrator"]])
	var broken = clamp((nose - layers[0]["start_mm"]) / info["width_mm"], 0.0, 1.0)
	var free_from = layers[-1]["end_mm"] * zoom if result["perforated"] else INF
	for side in [1, -1]:
		var half = shell_points(info["penetrator"], side, tip_of(info["penetrator"]), on_line(nose), angle, 1.0)
		for piece in Deform.break_up(half, to_screen(aim), Vector2(direction.x, -direction.y), nose * zoom,
				info["working_mm"] * zoom, info["width_mm"] / 2 * zoom, free_from, broken):
			fill(piece["points"], color.lightened(piece["bright"] * 0.35))

func draw_fragments():
	# they start when the tip breaks through the back
	var nose = nose_now()
	var opened = layers[-1]["end_mm"] + hole_radius()
	if nose < opened:
		return
	var part = (time - HOLE_END) / (SHOT_END - HOLE_END) * (nose - opened) / (nose - layers[-1]["end_mm"])
	var fastest = 1.0
	for f in result["fragments"]:
		fastest = max(fastest, f["velocity"])
	var from = on_line(layers[-1]["end_mm"])
	var angle = Vector2(direction.x, -direction.y).angle()
	for f in result["fragments"]:
		# we look from the side, so only the up and down part of the angle is visible
		var turn = angle + deg_to_rad(f["angle_deg"]) * sin(deg_to_rad(f["azimuth_deg"]))
		var pos = from + Vector2.from_angle(turn) * part * f["velocity"] / fastest * 0.3 * size.x
		pen.draw_circle(pos, clamp(pow(f["mass_kg"] * 1000, 1 / 3.0), 0.8, 4.0), Color("e9c08a"))

func draw_overlay():
	write(Vector2(12, 20), "Click or drag to choose where to hit", Look.MUTED)
	if shell == null:
		return
	if result != null and not layers.is_empty():
		FillerFX.draw_pulses(pen, on_line(layers[0]["start_mm"]), result, time - FLY_END)
		var shown = {}
		for i in range(min(layers.size(), result["layers"].size())):
			var index = layers[i]["part"]
			if shown.has(index) or not FillerFX.guard_fired(result, index):
				continue
			shown[index] = true
			var part = armour["parts"][index]
			var start = layers[i]["start_mm"]
			var hit_time = layer_time(start, layers[0]["start_mm"], deepest(), FLY_END, HOLE_END, gap() > 0)
			FillerFX.draw_guard(pen, on_line(start), FillerFX.selected(part), time - hit_time)
	# number of every layer, next to the line of fire
	var last = Vector2(-100, 0)
	for i in range(layers.size()):
		var pos = on_line((layers[i]["start_mm"] + layers[i]["end_mm"]) / 2)
		# not on top of the one before
		pos.x = max(pos.x, last.x + 20)
		pos.y -= max(info.get("calibre_mm", 0.0) / 2 * zoom, 10) + 16
		pen.draw_circle(pos, 9, Look.BACKGROUND)
		write(pos + Vector2(-10, 5), str(i + 1), Look.TEXT, 13, HORIZONTAL_ALIGNMENT_CENTER, 20)
		last = pos
	# scale bar with a round length
	var bar = 10.0
	for mm in [20, 50, 100, 200, 500, 1000, 2000, 5000, 10000]:
		if mm * zoom < 0.2 * size.x:
			bar = float(mm)
	var end = Vector2(size.x - 14, size.y - 16)
	pen.draw_line(end - Vector2(bar * zoom, 0), end, Look.MUTED, 2.0)
	write(end - Vector2(200, 7), "%d mm" % bar, Look.MUTED, 13, HORIZONTAL_ALIGNMENT_RIGHT, 200)
