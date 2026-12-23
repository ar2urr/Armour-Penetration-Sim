# side view of the shell and the armour, drawn to scale
extends "res://ui/view.gd"

const Materials = preload("res://solver/materials.gd")

# when each part of the shot ends, in seconds
const FLY_END = 0.35
const HOLE_END = 0.8
const SHOT_END = 1.6

var shell = {}
var armour = {"layers": []}
var angle = 0.0
var result = null
var time = 0.0
# pixels per mm and the height of the line of fire
var zoom = 1.0
var middle = 0.0
var labels = []

func show_design(new_shell, new_armour, new_angle):
	shell = new_shell
	armour = new_armour
	angle = new_angle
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

func shell_length():
	if shell["type"] == "rod":
		return shell["rod_length_mm"]
	return shell["length_calibres"] * shell["calibre_mm"]

func shell_width():
	return shell["rod_diameter_mm"] if shell["type"] == "rod" else shell["calibre_mm"]

func draw_picture():
	if shell.is_empty():
		return
	middle = size.y * 0.55
	# more than 80 degrees doesn't fit on the screen
	var a = deg_to_rad(min(angle, 80.0))
	var total = 0.0
	for layer in armour["layers"]:
		total += (layer["thickness_mm"] + layer["gap_mm"]) / cos(a)
	# leaning plates need more space on both sides
	var side = 1.6 * shell_width() * tan(a)
	var before = max(1.35 * shell_length(), side)
	var behind = max(0.8 * shell_length(), 0.45 * total, side)
	zoom = size.x / (before + total + behind)
	var front = before * zoom
	# half of the height of the plates
	var space = min(front, size.x - front - total * zoom) - 14
	# leave room above the plates for all the names
	var half = min((0.34 if armour["layers"].size() < 5 else 0.28) * size.y, space / max(tan(a), 0.01))
	var lean = half * tan(a)

	pen.draw_line(Vector2(0, middle), Vector2(size.x, middle), Color(Look.LINE, 0.6), thin())
	var layers = draw_layers(front, half, lean, a)
	if result != null and time > FLY_END:
		draw_hole(layers, a, half)
	draw_shell_now(layers, front, a)
	if result != null and result["perforated"] and time > HOLE_END:
		draw_fragments(layers[-1]["end"])
	# the names are drawn later, on top of the picture
	labels = [layers, half, lean]

func draw_overlay():
	if not labels.is_empty():
		draw_labels(labels[0], labels[1], labels[2])

# draw all the plates and return where each one starts and ends on the line of fire
func draw_layers(front, half, lean, a):
	var layers = []
	var x = front
	for layer in armour["layers"]:
		var end = x + max(1.0, layer["thickness_mm"] / cos(a) * zoom)
		var color = Look.material_color(layer["material"], Materials.materials[layer["material"]]["group"])
		var points = PackedVector2Array([Vector2(x + lean, middle - half), Vector2(end + lean, middle - half),
				Vector2(end - lean, middle + half), Vector2(x - lean, middle + half)])
		pen.draw_colored_polygon(points, color)
		pen.draw_line(points[0], points[3], color.darkened(0.4), 1.0, true)
		pen.draw_line(points[1], points[2], color.darkened(0.4), 1.0, true)
		layers.append({"start": x, "end": end, "color": color, "layer": layer})
		x = end + layer["gap_mm"] / cos(a) * zoom
	return layers

# x where the hole ends at this moment
func hole_end(layers):
	if layers.is_empty():
		return size.x
	var i = result["layers_perforated"]
	var end = layers[-1]["end"]
	if i < layers.size():
		var share = result["stopped_share"] if result["stopped_share"] != null else 0.0
		# a bounce only leaves a small mark
		if result["ricochet"]:
			share *= 0.2
		end = lerp(layers[i]["start"], layers[i]["end"], share)
	var part = clamp((time - FLY_END) / (HOLE_END - FLY_END), 0.0, 1.0)
	return lerp(layers[0]["start"], end, part)

func draw_hole(layers, a, half):
	var end = hole_end(layers)
	var radius = shell_width() / 2.0
	if shell["type"] == "HVAP":
		# only the core goes in
		radius = shell["core_diameter_mm"] / 2.0
	if shell["type"] == "heat":
		# the jet makes a hole about 5 times thinner than the cone
		radius = shell["cone_mm"] / 10
	radius = max(1.5, radius * zoom)
	for i in range(min(layers.size(), result["layers"].size())):
		var x1 = layers[i]["start"]
		var x2 = min(end, layers[i]["end"])
		if x2 <= x1:
			break
		var info = result["layers"][i]
		var through = end >= layers[i]["end"]
		if info["breakage"] == "shatters":
			# brittle materials break in a cone, but not outside of the plate
			var wide = min(info["broken_radius_mm"] * zoom, 0.9 * half)
			if not through:
				wide = lerp(radius, wide, (x2 - x1) / (layers[i]["end"] - x1))
			draw_slanted(x1, x2, radius * 1.5, wide, a, layers[i]["color"].darkened(0.35))
		if info["melted_percent"] > 0:
			draw_slanted(x1, x2, radius + 2.5, radius + 2.5, a, Color("d9541e"))
		draw_slanted(x1, x2, radius, radius, a, Look.BACKGROUND)

# hole from x1 to x2, both ends lean the same way as the plate
func draw_slanted(x1, x2, radius1, radius2, a, color):
	var lean = tan(a)
	pen.draw_colored_polygon(PackedVector2Array([
			Vector2(x1 + radius1 * lean, middle - radius1), Vector2(x2 + radius2 * lean, middle - radius2),
			Vector2(x2 - radius2 * lean, middle + radius2), Vector2(x1 - radius1 * lean, middle + radius1)]), color)

# where the shell is at this moment and what is left of it
func draw_shell_now(layers, front, a):
	var length = shell_length() * zoom
	if result == null:
		draw_shell(Vector2(front - 0.2 * length, middle), 0.0, 1.0)
		return
	if time <= FLY_END:
		draw_shell(Vector2(lerp(0.0, front, time / FLY_END), middle), 0.0, 1.0)
		return
	if shell["type"] == "heat":
		# the shell explodes and only the jet goes on
		var flash = clamp(1 - (time - FLY_END) / 0.5, 0.0, 1.0)
		pen.draw_circle(Vector2(front - 0.3 * length, middle), 0.35 * length * (1.4 - flash), Color(1, 0.75, 0.35, flash * 0.8))
		if time < SHOT_END:
			var tip = hole_end(layers)
			if result["perforated"] and time > HOLE_END:
				tip = lerp(tip, size.x, (time - HOLE_END) / (SHOT_END - HOLE_END))
			pen.draw_line(Vector2(front - 0.3 * length, middle), Vector2(tip, middle), Color("ffb347"), max(2.5, 0.05 * shell["cone_mm"] * zoom))
		return
	var part = clamp((time - HOLE_END) / (SHOT_END - HOLE_END), 0.0, 1.0)
	var nose = hole_end(layers)
	if result["ricochet"]:
		# it slides up along the plate and flies away
		var up = Vector2(sin(a), -cos(a))
		var way = clamp((time - FLY_END) / (SHOT_END - FLY_END), 0.0, 1.0)
		var out = Vector2(-cos(a), -sin(a)) * shell_width() / 2.0 * zoom * min(1.0, way * 4)
		draw_shell(Vector2(front, middle) + out + up * way * size.y * 0.55, up.angle() * min(1.0, way * 4), 1.0)
		return
	var left = 1.0
	if shell["type"] == "rod":
		# the rod is used up on the way in
		var end = result["residual_length_mm"] / shell["rod_length_mm"] if result["perforated"] else 0.0
		left = lerp(1.0, end, clamp((time - FLY_END) / (HOLE_END - FLY_END), 0.0, 1.0))
	if result["perforated"]:
		nose += part * (size.x - nose - 12)
	if result["shattered"]:
		draw_pieces(nose, length)
	elif left > 0.02:
		if shell["type"] == "HVAP":
			draw_core(Vector2(nose, middle))
		else:
			draw_shell(Vector2(nose, middle), 0.0, left)

# nose is the position of the tip, left is how much of the length is still there
func draw_shell(nose, turn, left):
	var length = shell_length() * zoom * left
	var r = max(1.0, shell_width() / 2.0 * zoom)
	pen.draw_set_transform(nose, turn)
	var points = PackedVector2Array([Vector2(-length, -r)])
	var nose_length = min(length, (2.0 if shell["type"] == "rod" else 1.12) * 2 * r)
	# go along the curve of the nose, first the top and then back along the bottom
	var curve = []
	for i in range(13):
		var x = i / 12.0
		var y = 1 - x if shell["type"] == "rod" else sqrt(2.25 - 1.25 * x * x) * 2 - 2
		curve.append(Vector2(-nose_length * (1 - x), -r * y))
	if shell["type"] == "heat":
		# long thin tip
		curve = [Vector2(-0.45 * length, -r), Vector2(-0.35 * length, -0.35 * r), Vector2(0, -0.2 * r)]
	points.append_array(curve)
	curve.reverse()
	for p in curve:
		# the tip is only needed once
		if p.y < -0.01:
			points.append(Vector2(p.x, -p.y))
	points.append(Vector2(-length, r))
	var color = {"AP": Color("c3a15c"), "APC": Color("c3a15c"), "HVAP": Color("a9b4bd"), "rod": Color("dfe4e8"), "heat": Color("8f9a5b")}[shell["type"]]
	pen.draw_colored_polygon(points, color)
	if shell["type"] == "HVAP":
		var core_length = shell["core_length_calibres"] * shell["core_diameter_mm"] * zoom
		draw_core(Vector2(-(length - core_length) / 2, 0))
	if shell["type"] == "heat":
		# the cone opens towards the target
		var cone = shell["cone_mm"] / 2.0 * zoom
		pen.draw_polyline(PackedVector2Array([Vector2(-0.48 * length, -cone), Vector2(-0.48 * length - 2.6 * cone, 0),
				Vector2(-0.48 * length, cone)]), Color("d9743a"), 2.0, true)
	if shell["type"] == "rod" and left == 1.0:
		# fins
		for side in [-1, 1]:
			pen.draw_colored_polygon(PackedVector2Array([Vector2(-length, side * r), Vector2(-length, side * 3 * r),
					Vector2(-length + 3 * r, side * 3 * r), Vector2(-length + 6 * r, side * r)]), color.darkened(0.3))
	pen.draw_set_transform(Vector2.ZERO)

# tungsten core, nose is the position of the tip
func draw_core(nose):
	var length = shell["core_length_calibres"] * shell["core_diameter_mm"] * zoom
	var r = shell["core_diameter_mm"] / 2.0 * zoom
	var points = PackedVector2Array([Vector2(-length, -r), Vector2(-0.35 * length, -r), Vector2.ZERO,
			Vector2(-0.35 * length, r), Vector2(-length, r)])
	for i in range(points.size()):
		points[i] += nose
	pen.draw_colored_polygon(points, Color("56616c"))

# a shell that broke up
func draw_pieces(nose, length):
	var luck = RandomNumberGenerator.new()
	# same seed every time, so the pieces don't jump around
	luck.seed = 4
	var r = shell_width() / 2.0 * zoom
	if shell["type"] == "HVAP":
		r = shell["core_diameter_mm"] / 2.0 * zoom
		length *= 0.5
	for i in range(16):
		var pos = Vector2(nose - luck.randf() * 0.8 * length, middle + luck.randf_range(-0.7, 0.7) * r)
		pen.draw_set_transform(pos, luck.randf() * TAU)
		pen.draw_colored_polygon(PackedVector2Array([Vector2(-0.3, -0.15) * r, Vector2(0.3, -0.2) * r, Vector2(0.05, 0.3) * r]), Color("c3a15c"))
	pen.draw_set_transform(Vector2.ZERO)

func draw_fragments(x):
	var part = (time - HOLE_END) / (SHOT_END - HOLE_END)
	var fastest = 1.0
	for f in result["fragments"]:
		fastest = max(fastest, f["velocity"])
	for f in result["fragments"]:
		# we look from the side, so only the up and down part of the angle is visible
		var turn = deg_to_rad(f["angle_deg"]) * sin(deg_to_rad(f["azimuth_deg"]))
		var pos = Vector2(x, middle) + Vector2.from_angle(turn) * part * f["velocity"] / fastest * (size.x - x)
		pen.draw_circle(pos, clamp(pow(f["mass_kg"] * 1000, 1 / 3.0), 0.8, 4.0), Color("e9c08a"))

func draw_labels(layers, half, lean):
	# every name starts above its own layer, go from the inside to the outside
	# and use a higher row when the name would cover the next one
	var row_starts = []
	for row in range(int((middle - half - 16) / 16)):
		row_starts.append(INF)
	for i in range(layers.size() - 1, -1, -1):
		var layer = layers[i]["layer"]
		var text = "%s %d mm" % [Look.nice_name(layer["material"]), layer["thickness_mm"]]
		var width = get_theme_default_font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		var x = (layers[i]["start"] + layers[i]["end"]) / 2 + lean
		var left = max(12, min(x + 4, size.x - width - 12))
		# with very many layers some names are left out
		for row in range(row_starts.size()):
			if left + width + 8 < row_starts[row]:
				var y = middle - half - 10 - row * 16
				if left > x:
					pen.draw_line(Vector2(x, middle - half - 2), Vector2(x, y - 9), Look.MUTED, 1.0)
				write(Vector2(left, y), text)
				# lower rows are now taken by the line
				for j in range(row + 1):
					row_starts[j] = left
				break
	if not layers.is_empty() and angle >= 1:
		write(Vector2(12, size.y - 14), "Hits %d° away from straight on" % round(angle), Look.MUTED)
	# scale bar with a round length
	var bar = 10.0
	for mm in [20, 50, 100, 200, 500, 1000, 2000, 5000, 10000]:
		if mm * zoom < 0.2 * size.x:
			bar = float(mm)
	var end = Vector2(size.x - 14, size.y - 16)
	pen.draw_line(end - Vector2(bar * zoom, 0), end, Look.MUTED, 2.0)
	write(end - Vector2(200, 7), "%d mm" % bar, Look.MUTED, 13, HORIZONTAL_ALIGNMENT_RIGHT, 200)
