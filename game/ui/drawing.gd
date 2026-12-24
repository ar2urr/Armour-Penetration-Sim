# side view of the shell and the armour, drawn to scale
extends "res://ui/shot_view.gd"

const Deform = preload("res://ui/deform.gd")
const Materials = preload("res://solver/materials.gd")
const GrainShot = preload("res://ui/grain_shot.gd")
const PAPER = GrainShot.PAPER
const SHELL_COLORS = {"AP": Color("c3a15c"), "APC": Color("c3a15c"), "HVAP": Color("a9b4bd"), "rod": Color("dfe4e8"), "heat": Color("8f9a5b")}

# when each part of the shot ends, in seconds
const FLY_END = 0.6
const HOLE_END = 1.6
const SHOT_END = 2.8

var shell = {}
var armour = {"layers": []}
var angle = 0.0
# pixels per mm and the height of the line of fire
var zoom = 1.0
var middle = 0.0
var labels = []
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
			draw_fragments(labels[0][-1]["end"], nose_now(labels[0])))

func show_design(new_shell, new_armour, new_angle):
	shell = new_shell
	armour = new_armour
	angle = new_angle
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

func shell_length():
	if shell["type"] == "rod":
		return shell["rod_length_mm"]
	return shell["length_calibres"] * shell["calibre_mm"]

func shell_width():
	return shell["rod_diameter_mm"] if shell["type"] == "rod" else shell["calibre_mm"]

# where everything goes: x of the front of the armour, half of its height, how far it leans and the angle
func fit():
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
	return [front, half, half * tan(a), a]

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
	if result == null or not smooth or armour["layers"].is_empty() or size.x < 40 or size.y < 60:
		return
	var fitted = fit()
	var front = fitted[0]
	var a = fitted[3]
	var entry = Vector2(front, middle)
	var plates = make_layers(front, fitted[1], fitted[2], a)
	var depth = (deepest(plates) - front) / zoom
	var scene = {"way": Vector2.RIGHT, "radius": hole_radius() / zoom, "pixel": 1 / zoom, "jet": shell["type"] == "heat",
			"visible": Rect2(-front / zoom, (middle - size.y) / zoom, size.x / zoom, size.y / zoom), "parts": [], "layers": [], "shell": shell_shapes(),
			"depth": depth, "end": (size.x - front) / zoom if result["perforated"] else depth,
			"shell_length": shell_length(), "rod_left": 1.0, "bounce": Vector2(sin(a), cos(a)) if result["ricochet"] else Vector2.ZERO,
			"times": Vector3(FLY_END, HOLE_END, SHOT_END - 0.35)}
	for i in range(plates.size()):
		var shape = PackedVector2Array()
		for p in plates[i]["shape"]:
			shape.append((p - entry) * Vector2(1, -1) / zoom)
		scene["parts"].append({"shape": shape, "color": plates[i]["color"],
				"metal": Materials.materials[plates[i]["layer"]["material"]]["group"] == "metal"})
		scene["layers"].append({"part": i, "start": (plates[i]["start"] - front) / zoom, "end": (plates[i]["end"] - front) / zoom})
	if shell["type"] == "rod":
		scene["rod_left"] = result["residual_length_mm"] / shell["rod_length_mm"] if result["perforated"] else 1.5 * shell["rod_diameter_mm"] / shell["rod_length_mm"]
	shot.make(scene, result)

# the upper half of every part of the shell: distance behind the tip and distance from the middle, in mm
func shell_shapes():
	var length = shell_length()
	var r = shell_width() / 2.0
	var kind = {"rod": GrainShot.ROD, "heat": GrainShot.BODY, "HVAP": GrainShot.BODY}.get(shell["type"], GrainShot.SHELL)
	var color = FillerFX.tint(shell, SHELL_COLORS[shell["type"]])
	var body = PackedVector2Array([Vector2(length, 0), Vector2(length, r)])
	var nose = min(length, (2.0 if shell["type"] == "rod" else 1.12) * 2 * r)
	if shell["type"] == "heat":
		body.append_array([Vector2(0.45 * length, r), Vector2(0.35 * length, 0.35 * r), Vector2(0, 0.2 * r), Vector2.ZERO])
	else:
		for i in range(13):
			var x = i / 12.0
			body.append(Vector2(nose * (1 - x), r * (1 - x if shell["type"] == "rod" else sqrt(2.25 - 1.25 * x * x) * 2 - 2)))
	var shapes = [{"shape": body, "color": color, "kind": kind}]
	if shell["type"] == "HVAP":
		# measured from the tip of the core, the body starts further in front
		var before = gap() / zoom
		for i in range(body.size()):
			body[i].x -= before
		shapes[0]["shape"] = body
		var core = core_length() / zoom
		var thin_r = shell["core_diameter_mm"] / 2.0
		shapes.append({"shape": PackedVector2Array([Vector2.ZERO, Vector2(0.35 * core, thin_r), Vector2(core, thin_r), Vector2(core, 0)]),
				"color": Color("56616c"), "kind": GrainShot.SHELL})
	elif shell["type"] == "heat":
		var cone = shell["cone_mm"] / 2.0
		var at = 0.48 * length
		shapes.append({"shape": PackedVector2Array([Vector2(at, cone), Vector2(at + 2.6 * cone, 0), Vector2(at + 3.0 * cone, 0), Vector2(at + 0.4 * cone, cone)]),
				"color": Color("d9743a"), "kind": kind})
	elif shell["type"] == "rod":
		shapes.append({"shape": PackedVector2Array([Vector2(length, r), Vector2(length, 3 * r), Vector2(length - 3 * r, 3 * r), Vector2(length - 6 * r, r)]),
				"color": color.darkened(0.3), "kind": kind})
	return shapes

func draw_picture():
	if shell.is_empty():
		return
	var fitted = fit()
	var front = fitted[0]
	var half = fitted[1]
	var lean = fitted[2]
	var a = fitted[3]
	pen.draw_rect(Rect2(Vector2.ZERO, size), PAPER)
	if result != null and made_for != size:
		make_shot()
	if grains_shown():
		pen.draw_line(Vector2(0, middle), Vector2(size.x, middle), Color(Look.LINE, 0.6), thin())
		labels = [make_layers(front, half, lean, a), half, lean]
		place_shot(Vector2(front, middle))
		return
	pen.draw_line(Vector2(0, middle), Vector2(size.x, middle), Color(Look.LINE, 0.6), thin())
	var layers = draw_layers(front, half, lean, a)
	if result != null and time > FLY_END:
		draw_hole(layers, a, half)
	draw_shell_now(layers, front, a)
	if result != null and result["perforated"] and time > HOLE_END:
		draw_fragments(layers[-1]["end"], nose_now(layers))
	# the names are drawn later, on top of the picture
	labels = [layers, half, lean]

func draw_overlay():
	if not labels.is_empty():
		draw_labels(labels[0], labels[1], labels[2])
		var plates = labels[0]
		if result == null or plates.is_empty():
			return
		var front = plates[0]["start"]
		FillerFX.burst(pen, Vector2(front, middle), FillerFX.selected(shell), time - FLY_END)
		for i in range(min(plates.size(), result["layers"].size())):
			if FillerFX.selected(plates[i]["layer"]) == "":
				continue
			var start = plates[i]["start"]
			var hit_time = layer_time(start, front, deepest(plates), FLY_END, HOLE_END, gap() > 0)
			FillerFX.burst(pen, Vector2(start, middle), FillerFX.selected(plates[i]["layer"]), time - hit_time, true)

# where each plate starts and ends on the line of fire
func make_layers(front, half, lean, a):
	var layers = []
	var x = front
	for layer in armour["layers"]:
		var end = x + max(1.0, layer["thickness_mm"] / cos(a) * zoom)
		var color = FillerFX.tint(layer, Look.material_color(layer["material"], Materials.materials[layer["material"]]["group"]))
		var points = PackedVector2Array([Vector2(x + lean, middle - half), Vector2(end + lean, middle - half),
				Vector2(end - lean, middle + half), Vector2(x - lean, middle + half)])
		layers.append({"start": x, "end": end, "color": color, "layer": layer, "shape": points})
		x = end + layer["gap_mm"] / cos(a) * zoom
	return layers

func draw_layers(front, half, lean, a):
	var layers = make_layers(front, half, lean, a)
	if result != null and time > FLY_END:
		bend_layers(layers, a)
	for layer in layers:
		pen.draw_colored_polygon(layer["shape"], layer["color"])
		var edge = layer["shape"].duplicate()
		edge.append(edge[0])
		pen.draw_polyline(edge, layer["color"].darkened(0.4), 1.0, true)
	return layers

func hole_radius():
	var radius = shell_width() / 2.0
	if shell["type"] == "HVAP":
		# only the core goes in
		radius = shell["core_diameter_mm"] / 2.0
	if shell["type"] == "heat":
		# the jet makes a hole about 5 times thinner than the cone
		radius = shell["cone_mm"] / 10
	if shell["type"] == "rod":
		# the tip of a rod gets a bit wider while it is used up
		radius *= 1.15
	return max(1.5, radius * zoom)

func bend_layers(layers, a):
	var end = nose_now(layers)
	var tip = profile()
	var settle = smoothstep(HOLE_END, HOLE_END + 0.4, time)
	for i in range(min(layers.size(), result["layers"].size())):
		var layer = layers[i]
		var reached = clamp((end - layer["start"]) / (layer["end"] - layer["start"]), 0.0, 1.0)
		if reached == 0:
			break
		var size = Deform.bend_size(result["layers"][i], (layer["end"] - layer["start"]) * cos(a), hole_radius(), reached, settle)
		Deform.hold(size, i > 0 and layer["start"] - layers[i - 1]["end"] < 1,
				i + 1 < layers.size() and layers[i + 1]["start"] - layer["end"] < 1)
		layer["shape"] = Deform.bend(layer["shape"], Vector2(0, middle), Vector2.RIGHT, layer["start"], layer["end"], hole_radius(), size,
				Deform.radius_at(tip, end - layer["start"]), Deform.radius_at(tip, end - layer["end"]))

# x where the hole ends when everything is over
func deepest(layers):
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
	return end

# x where the hole ends at this moment
func hole_end(layers):
	var end = deepest(layers)
	if layers.is_empty():
		return end
	var part = clamp((time - FLY_END) / (HOLE_END - FLY_END), 0.0, 1.0)
	# the part that goes in starts behind the tip of the body around it
	return Deform.way_in(layers[0]["start"], end, gap(), part)

# distance between the tip of the whole shell and the tip of the core
func gap():
	if shell["type"] != "HVAP":
		return 0.0
	return (shell_length() * zoom - core_length()) / 2

func core_length():
	return shell["core_length_calibres"] * shell["core_diameter_mm"] * zoom

# where the tip is at this moment, also after it went through
func nose_now(layers):
	var nose = hole_end(layers)
	if result["perforated"] and time > HOLE_END:
		nose = lerp(nose, size.x + (0.0 if shell["type"] == "heat" else -12.0), (time - HOLE_END) / (SHOT_END - HOLE_END))
	return nose

# shape of the tip in pixels, the hole is cut with it
func profile():
	var radius = hole_radius()
	if shell["type"] == "heat":
		return Deform.round_profile(radius, 3 * radius)
	if shell["type"] == "rod":
		return Deform.round_profile(radius, radius)
	if shell["type"] == "HVAP":
		return PackedVector2Array([Vector2.ZERO, Vector2(0.35 * core_length(), radius)])
	var points = PackedVector2Array()
	for i in range(12, -1, -1):
		var x = i / 12.0
		points.append(Vector2(1.12 * 2 * radius * (1 - x), radius * (sqrt(2.25 - 1.25 * x * x) * 2 - 2)))
	return points

func draw_hole(layers, a, half):
	var end = nose_now(layers)
	var radius = hole_radius()
	var tip = profile()
	var center = Vector2(0, middle)
	# start in front of the armour, because the edge of the hole comes up
	var back = min(layers[0]["start"], end) - 5 * radius if not layers.is_empty() else 0.0
	for i in range(min(layers.size(), result["layers"].size())):
		var x1 = layers[i]["start"]
		var x2 = min(end, layers[i]["end"])
		if x2 <= x1:
			break
		var info = result["layers"][i]
		if info["breakage"] == "shatters":
			# brittle materials break in a cone, but not outside of the plate
			var wide = min(info["broken_radius_mm"] * zoom, 0.9 * half)
			if end < layers[i]["end"]:
				wide = lerp(radius, wide, (x2 - x1) / (layers[i]["end"] - x1))
			draw_slanted(x1, x2, radius * 1.5, wide, a, layers[i]["color"].darkened(0.35))
		for line in Deform.cracks(layers[i]["shape"], Vector2(0, middle), Vector2.RIGHT, x1, layers[i]["end"],
				max(radius, 4.0), (x2 - x1) / (layers[i]["end"] - x1), info):
			pen.draw_polyline(line, layers[i]["color"].darkened(0.7), 1.5 if smooth else thin(), smooth)
		if info["melted_percent"] > 0:
			for piece in Geometry2D.intersect_polygons(layers[i]["shape"], Deform.tunnel(tip, center, Vector2.RIGHT, end, back, 2.5)):
				fill(piece, Color("d9541e"))
		for piece in Geometry2D.intersect_polygons(layers[i]["shape"], Deform.tunnel(tip, center, Vector2.RIGHT, end, back)):
			fill(piece, PAPER)

func fill(points, color):
	# very small shapes can't be drawn
	if points.size() > 2 and not Geometry2D.triangulate_polygon(points).is_empty():
		pen.draw_colored_polygon(points, color)

# broken area from x1 to x2, both ends lean the same way as the plate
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
		# some of the copper stays behind in the hole
		var radius = 0.75 * hole_radius()
		var jet = Deform.round_profile(radius, 3 * radius)
		if time < SHOT_END:
			fill(Deform.tunnel(jet, Vector2(0, middle), Vector2.RIGHT, nose_now(layers), front - 0.3 * length), Color("ffb347"))
		elif not result["perforated"]:
			fill(Deform.tunnel(jet, Vector2(0, middle), Vector2.RIGHT, hole_end(layers), front), Look.material_color("copper", "metal"))
		return
	var nose = nose_now(layers)
	if result["ricochet"]:
		# it slides up along the plate and flies away
		var up = Vector2(sin(a), -cos(a))
		var way = clamp((time - FLY_END) / (SHOT_END - FLY_END), 0.0, 1.0)
		var out = Vector2(-cos(a), -sin(a)) * shell_width() / 2.0 * zoom * min(1.0, way * 4)
		draw_shell(Vector2(front, middle) + out + up * way * size.y * 0.55, up.angle() * min(1.0, way * 4), 1.0)
		return
	var left = 1.0
	if shell["type"] == "rod":
		# the rod is used up on the way in, a stopped one leaves a short piece at the bottom of the hole
		var end = result["residual_length_mm"] / shell["rod_length_mm"] if result["perforated"] else 1.5 * shell["rod_diameter_mm"] / shell["rod_length_mm"]
		left = lerp(1.0, end, clamp((time - FLY_END) / (HOLE_END - FLY_END), 0.0, 1.0))
	if shell["type"] == "HVAP":
		draw_crushed_body(hole_end(layers), front, a)
	if result["shattered"]:
		draw_pieces(nose, length, layers[-1]["end"] if result["perforated"] and not layers.is_empty() else INF, front)
	else:
		if shell["type"] == "rod":
			draw_used_rod(nose, length * left)
		elif shell["type"] == "HVAP":
			draw_core(Vector2(nose, middle))
		else:
			draw_shell(Vector2(nose, middle), 0.0, left)

# the light body around a tungsten core can't go in, so it gets crushed on the front of the armour
func draw_crushed_body(nose, front, a):
	var r = shell_width() / 2.0 * zoom
	var back = nose - (shell_length() * zoom + core_length()) / 2
	# the front of the plate leans, so the top and the bottom are cut at different places
	var top = min(front + r * tan(a), nose)
	var bottom = min(front - r * tan(a), nose)
	if back < bottom:
		pen.draw_colored_polygon(PackedVector2Array([Vector2(back, middle - r), Vector2(top, middle - r),
				Vector2(bottom, middle + r), Vector2(back, middle + r)]), Color("a9b4bd").darkened(0.25))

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
	var color = FillerFX.tint(shell, SHELL_COLORS[shell["type"]])
	pen.draw_colored_polygon(points, color)
	if shell["type"] == "HVAP":
		draw_core(Vector2(-gap(), 0))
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
	var length = core_length()
	var r = shell["core_diameter_mm"] / 2.0 * zoom
	var points = PackedVector2Array([Vector2(-length, -r), Vector2(-0.35 * length, -r), Vector2.ZERO,
			Vector2(-0.35 * length, r), Vector2(-length, r)])
	for i in range(points.size()):
		points[i] += nose
	pen.draw_colored_polygon(points, Color("56616c"))
	if smooth:
		# light edge, so it is visible in a dark hole
		pen.draw_polyline(points, Look.TEXT, 1.0, true)

# a rod after the hit, the tip is squashed so it fills the hole
func draw_used_rod(nose, length):
	var head = hole_radius()
	var points = Deform.round_profile(head, head)
	points.append(Vector2(1.5 * head, head))
	points.append(Vector2(2.5 * head, max(1.0, shell_width() / 2.0 * zoom)))
	fill(Deform.tunnel(points, Vector2(0, middle), Vector2.RIGHT, nose, nose - length), Color("dfe4e8"))

# a shell that broke up
func draw_pieces(nose, length, free_from, front):
	var color = Look.SHELL_STEEL
	if shell["type"] == "HVAP":
		length = core_length()
		color = Color("56616c")
	var shape = Deform.tunnel(profile(), Vector2(0, middle), Vector2.RIGHT, nose, nose - length)
	for piece in Deform.break_up(shape, Vector2(0, middle), Vector2.RIGHT, nose, length, hole_radius(), free_from,
			clamp((nose - front) / (2 * hole_radius()), 0.0, 1.0)):
		fill(piece["points"], color.lightened(piece["bright"] * 0.35))

func draw_fragments(x, nose):
	# they start when the tip breaks through the back
	var opened = x + hole_radius()
	if nose < opened:
		return
	var part = (time - HOLE_END) / (SHOT_END - HOLE_END) * (nose - opened) / (nose - x)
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
