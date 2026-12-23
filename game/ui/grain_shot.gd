# a drawn shell that hits drawn armour, made of grains like the cut-open tank (cut_view.gd)
# used by the pictures of the two screens for designs. How deep it goes and how every layer breaks comes from the simulator
# all places are in mm, (0, 0) is where the shell touches the armour and y goes up
extends "res://ui/grains.gd"

const Deform = preload("res://ui/deform.gd")
# as many as in grains.gdshaderinc
const MOST_LAYERS = 16
const PAPER = Color("0d1117")

var parts = []
var boxes = []
var layers_hit = []
var way = Vector2.RIGHT
var radius = 10.0
# how wide the dark edges of the layers are
var edge = 1.0

# scene has:
#   way, radius (of the hole), pixel (how many mm one pixel is), visible (Rect2)
#   parts: [{"shape", "color" (null is a hole), "metal"}], the later ones cover the ones before
#   layers: [{"part", "start", "end"}], distances along the way
#   shell: [{"shape" (distance behind the tip, distance from the middle), "color", "kind"}]
#   depth, end (of the way of the shell), shell_length, rod_left, bounce, jet, times
func make(scene, result):
	clear()
	parts = scene["parts"]
	way = scene["way"]
	radius = scene["radius"]
	boxes = []
	for part in parts:
		var box = Rect2(part["shape"][0], Vector2.ZERO)
		for p in part["shape"]:
			box = box.expand(p)
		boxes.append(box)
	prepare_layers(scene, result)
	fill_armour(scene["visible"], scene["pixel"])
	fill_shell(scene["shell"], scene["pixel"])
	if scene["jet"]:
		for i in range(700):
			add(luck.randf(), luck.randf_range(-0.55, 0.55) * radius, max(radius * 0.3, 2 * scene["pixel"]), JET, Color("ffd27a"), 0.0)
	finish()
	var blunt = scene["jet"] or scene["shell"].any(func(piece): return piece["kind"] == ROD)
	var values = {"way": way, "tip": 1.4 if blunt else 2.4, "times": scene["times"], "depth": max(0.1, scene["depth"]), "end": max(0.1, scene["end"]), "radius": radius,
			"hot": 1.0 if blunt else clamp(0.5 + result["impact_velocity"] / 2600, 0.6, 0.9),
			"through": result["perforated"], "shell_length": scene["shell_length"], "rod_left": scene["rod_left"], "bounce": scene["bounce"],
			"shattered": result["shattered"], "ground": -1e6, "clock": 0.0}
	for key in values:
		set_value(key, values[key])

# what every layer does when it is hit, the shader needs it for every grain
func prepare_layers(scene, result):
	var rows = scene["layers"]
	layers_hit = []
	var looks = []
	var more = []
	for i in range(rows.size()):
		var shape = parts[rows[i]["part"]]["shape"]
		var row = rows[i].duplicate()
		row["front_slope"] = Deform.edge_slope(shape, Vector2.ZERO, way, radius, row["start"])
		row["back_slope"] = Deform.edge_slope(shape, Vector2.ZERO, way, radius, row["end"])
		layers_hit.append(row)
		if i >= MOST_LAYERS - 1:
			continue
		var bend = {"front": 0.0, "back": 0.0, "dish": 0.0}
		var chips = 0.0
		var free = rows[i + 1]["start"] - row["end"] if i + 1 < rows.size() else 1e6
		if i < result["layers"].size():
			var details = result["layers"][i]
			bend = Deform.bend_size(details, row["end"] - row["start"], radius, 1.0, 0.0)
			Deform.hold(bend, i > 0 and row["start"] - rows[i - 1]["end"] < 1, free < 1)
			if i < result["layers_perforated"]:
				# how much of the back comes off
				chips = 1.8 if details["breakage"] == "shatters" else 1.0 if details["back_breaks_off"] else 0.3
		looks.append(Vector4(bend["front"], bend["back"], chips, max(free, 0.0)))
		more.append(Vector2(row["end"], 1.0 if parts[row["part"]]["metal"] else 0.25))
	while looks.size() < MOST_LAYERS:
		# for everything that isn't hit
		looks.append(Vector4(0, 0, 0, 1e6))
		more.append(Vector2(1e6, 0.5))
	set_value("layer_count", MOST_LAYERS)
	set_value("layer_looks", PackedVector4Array(looks))
	set_value("layer_more", PackedVector2Array(more))

# the part you see at this place, -1 is nothing
func part_at(p):
	for i in range(parts.size() - 1, -1, -1):
		if boxes[i].has_point(p) and Geometry2D.is_point_in_polygon(p, parts[i]["shape"]):
			return i if parts[i]["color"] != null else -1
	return -1

func fill_armour(visible_area, pixel):
	if boxes.is_empty():
		return
	var area = boxes[0]
	for box in boxes:
		area = area.merge(box)
	area = area.intersection(visible_area)
	var fine = max(1.5 * pixel, radius / 14)
	edge = fine
	var step = max(fine, 3.6 * pixel, radius / 4)
	for row in layers_hit:
		# or a thin layer could be between two rows of grains
		step = max(fine, min(step, (row["end"] - row["start"]) * 0.7))
	var pieces = max(1, roundi(step / fine))
	var columns = ceili(area.size.x / step)
	var rows = ceili(area.size.y / step)
	var above = []
	for y in range(rows + 1):
		var line = PackedInt32Array()
		for x in range(columns + 1):
			line.append(part_at(area.position + Vector2(x, y) * step))
			if x == 0 or y == 0:
				continue
			var corner = area.position + Vector2(x - 1, y - 1) * step
			var same = line[x] == line[x - 1] and line[x] == above[x] and line[x] == above[x - 1]
			if same and line[x] < 0:
				continue
			var middle = corner + Vector2(step, step) / 2
			var near = abs(middle.cross(way)) < 4.5 * radius
			if same and not near:
				add_armour(middle, step, line[x])
				continue
			for i in range(pieces):
				for j in range(pieces):
					var p = corner + Vector2(i + 0.5, j + 0.5) * step / pieces
					var part = line[x] if same else part_at(p)
					if part >= 0:
						add_armour(p, step / pieces, part)
		above = line

func add_armour(p, size, part):
	var along = p.dot(way)
	var offset = p.dot(way.orthogonal())
	var number = MOST_LAYERS - 1
	var share = 0.5
	var nearest = INF
	var color = parts[part]["color"]
	for i in range(layers_hit.size()):
		var row = layers_hit[i]
		if row["part"] != part:
			continue
		var start = row["start"] + row["front_slope"] * offset
		var end = row["end"] + row["back_slope"] * offset
		var far = max(start - along, along - end, 0.0)
		if far < nearest:
			nearest = far
			number = min(i, MOST_LAYERS - 1)
			share = clamp((along - start) / max(end - start, 0.001), 0.0, 0.99)
			if along - start < edge or end - along < edge:
				# a dark edge, or two layers of the same material look like one
				color = parts[part]["color"].darkened(0.3)
	p += Vector2(luck.randf() - 0.5, luck.randf() - 0.5) * size * 0.3
	add(p.x, p.y, size, STEEL, color, number + share)

func fill_shell(pieces, pixel):
	for piece in pieces:
		var box = Rect2(piece["shape"][0], Vector2.ZERO)
		for p in piece["shape"]:
			box = box.expand(p)
		if box.size.x <= 0 or box.end.y <= 0:
			continue
		var step = max(1.4 * pixel, box.end.y / 14)
		# at least three rows
		step = min(step, box.end.y / 1.5)
		var rows = ceili(box.end.y / step)
		var x = box.position.x + step / 2
		while x < box.end.x:
			for i in range(rows):
				var y = (i + 0.5) * step
				if Geometry2D.is_point_in_polygon(Vector2(x, y), piece["shape"]):
					# the soft tip in front of a rod is crushed, only the rod goes in
					var kind = BODY if piece["kind"] == ROD and x < 0 else piece["kind"]
					add(x, y, step, kind, piece["color"], 0.0)
					add(x, -y, step, kind, piece["color"], 0.0)
			x += step
