# side view of a drawn shell that hits drawn armour
extends "res://ui/view.gd"

const Materials = preload("res://solver/materials.gd")
const Shapes = preload("res://solver/shapes.gd")

signal aimed(height)

# when each part of the shot ends, in seconds
const FLY_END = 0.35
const HOLE_END = 0.8
const SHOT_END = 1.6

var shell = null
var info = {}
var armour = {"parts": []}
var layers = []
# the point the shot goes through, and its direction
var aim = Vector2.ZERO
var direction = Vector2.RIGHT
var result = null
var time = 0.0
var zoom = 1.0
var origin = Vector2.ZERO

func show_scene(new_shell, new_info, new_armour, new_layers, new_aim, new_direction):
	shell = new_shell
	info = new_info
	armour = new_armour
	layers = new_layers
	aim = new_aim
	direction = new_direction
	result = null
	set_process(false)
	redraw()

func show_shot(new_result):
	result = new_result
	time = 0.0
	set_process(true)

func _process(delta):
	time += delta
	if time > SHOT_END:
		time = SHOT_END
		set_process(false)
	redraw()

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

# where the hole ends at this moment
func hole_end():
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
	return lerp(layers[0]["start_mm"], end, clamp((time - FLY_END) / (HOLE_END - FLY_END), 0.0, 1.0))

func fill(points, color):
	# very small shapes can't be drawn
	if points.size() > 2 and not Geometry2D.triangulate_polygon(points).is_empty():
		pen.draw_colored_polygon(points, color)

func part_color(material):
	var group = Materials.materials[material]["group"] if Materials.materials.has(material) else ""
	return Look.material_color(material, group)

func part_points(part):
	var points = PackedVector2Array()
	for p in part["points"]:
		points.append(to_screen(Vector2(p[0], p[1])))
	return points

func draw_picture():
	if shell == null:
		return
	fit()
	pen.draw_line(on_line(-20000), on_line(20000), Color(Look.LINE, 0.8), thin())
	for part in armour["parts"]:
		var points = part_points(part)
		var color = part_color(part["material"])
		fill(points, Look.PANEL if part["material"] == "empty" else color)
		points.append(points[0])
		if smooth and part["material"] != "empty":
			pen.draw_polyline(points, color.darkened(0.4), 1.0, smooth)
	if result != null and time > FLY_END:
		draw_hole()
	if not info["problems"].is_empty():
		return
	draw_shell_now()
	if result != null and result["perforated"] and time > HOLE_END and not layers.is_empty():
		draw_fragments()

func draw_hole():
	var end = hole_end()
	var radius = info["width_mm"] / 2
	if info["kind"] == "heat":
		# the jet makes a hole about 5 times thinner than the cone
		radius /= 5
	radius = max(radius, 1.5 / zoom)
	for i in range(min(layers.size(), result["layers"].size())):
		# make it a bit longer at the front, so slanted sides are cut completely
		var from = layers[i]["start_mm"]
		var to = min(end, layers[i]["end_mm"])
		if to <= from:
			break
		var through = end >= layers[i]["end_mm"]
		var extra = 3 * radius
		var details = result["layers"][i]
		var points = part_points(armour["parts"][layers[i]["part"]])
		if details["breakage"] == "shatters":
			# in very thick walls the cracks don't get wider forever
			var widest = min(details["broken_radius_mm"], 2 * info["calibre_mm"])
			var wide = lerp(radius, max(radius, widest), (to - from) / (layers[i]["end_mm"] - from))
			draw_inside(points, from, to + (extra if through else 0.0), 1.5 * radius, wide, part_color(layers[i]["material"]).darkened(0.35))
		if details["melted_percent"] > 0:
			draw_inside(points, from - extra, to + (extra if through else 0.0), radius + 2.5 / zoom, radius + 2.5 / zoom, Color("d9541e"))
		draw_inside(points, from - extra, to + (extra if through else 0.0), radius, radius, Look.BACKGROUND)

	# the cracks can't be seen in holes that were already there
	for part in armour["parts"]:
		if part["material"] == "empty":
			fill(part_points(part), Look.PANEL)

# a hole along the line of fire, but only the part of it that is inside of the shape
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
	var nose = hole_end()
	var part = clamp((time - HOLE_END) / (SHOT_END - HOLE_END), 0.0, 1.0)
	if info["kind"] == "heat":
		# the shell explodes and only the jet goes on
		var flash = clamp(1 - (time - FLY_END) / 0.5, 0.0, 1.0)
		var from = on_line(start - info["standoff_mm"])
		pen.draw_circle(from, 0.22 * info["length_mm"] * zoom * (1.4 - flash), Color(1, 0.75, 0.35, flash * 0.8))
		if time < SHOT_END:
			if result["perforated"]:
				nose += part * size.x / zoom
			pen.draw_line(from, on_line(nose), Color("ffb347"), max(2.5, 0.05 * info["width_mm"] * zoom))
		return
	if result["ricochet"]:
		draw_bounce(start, angle)
		return
	var left = 1.0
	if info["kind"] == "rod":
		# the rod is used up on the way in
		var end = result["residual_length_mm"] / info["working_mm"] if result["perforated"] else 0.0
		left = lerp(1.0, end, clamp((time - FLY_END) / (HOLE_END - FLY_END), 0.0, 1.0))
	if result["perforated"]:
		nose += part * 0.6 * max(info["length_mm"], 0.3 * size.x / zoom)
	if result["shattered"]:
		draw_pieces(nose, angle)
	elif left > 0.02:
		draw_shell(on_line(nose), angle, left, true)

func draw_bounce(start, angle):
	var way = clamp((time - FLY_END) / (SHOT_END - FLY_END), 0.0, 1.0)
	# turn away from the plate, twice the angle between the shot and the plate
	var turn = -deg_to_rad(min(60.0, 2 * (90 - layers[0]["angle"]) + 8))
	# the plate leans back when it is hit further along the line a bit higher up
	var higher = Shapes.cut_parts([armour["parts"][layers[0]["part"]]], [aim.x, aim.y + 5], [direction.x, direction.y])
	if not higher.is_empty() and higher[0]["start"] < start:
		turn = -turn
	draw_shell(on_line(start) + Vector2.from_angle(angle + turn) * way * size.x * 0.4, angle + turn * min(1.0, way * 5), 1.0, true)

# pos is where the tip is, after the hit only the part that goes through armour is drawn
func draw_shell(pos, angle, left, only_core):
	var front = -INF
	for i in range(shell["parts"].size()):
		if (only_core and i == info["penetrator"]) or (not only_core and shell["parts"][i]["material"] != "empty"):
			front = max(front, Shapes.biggest(shell["parts"][i]["points"], 0))
	for i in range(shell["parts"].size()):
		if only_core and i != info["penetrator"]:
			continue
		for side in [1, -1]:
			var points = PackedVector2Array()
			for p in shell["parts"][i]["points"]:
				points.append(pos + (Vector2((p[0] - front) * left, p[1] * side) * zoom).rotated(angle))
			fill(points, part_color(shell["parts"][i]["material"]))

# a shell that broke up
func draw_pieces(nose, angle):
	var luck = RandomNumberGenerator.new()
	# same seed every time, so the pieces don't jump around
	luck.seed = 4
	var r = info["width_mm"] / 2 * zoom
	for i in range(16):
		var along = nose - luck.randf() * info["working_mm"]
		var pos = on_line(along) + Vector2(0, luck.randf_range(-0.7, 0.7) * r).rotated(angle)
		var turn = luck.randf() * TAU
		var points = PackedVector2Array()
		for corner in [Vector2(-0.3, -0.15), Vector2(0.3, -0.2), Vector2(0.05, 0.3)]:
			points.append(pos + (corner * r).rotated(turn))
		fill(points, part_color(shell["parts"][info["penetrator"]]["material"]))

func draw_fragments():
	var part = (time - HOLE_END) / (SHOT_END - HOLE_END)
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
