# the paper where shells and armour are drawn
# everything is in mm, x goes to the right and y goes up
extends "res://ui/view.gd"

const Materials = preload("res://solver/materials.gd")

signal changed
signal selection_changed

# "shells" are mirrored, so you only draw one half
var kind = "shells"
var parts = []
var selected = -1
var point = -1
# "edit", "points" (click the corners) or "free" (draw with the mouse button down)
var mode = "edit"
var new_material = "armour_steel"
var snap = 1.0

# pixels per mm, and where 0, 0 is on the screen
var zoom = 1.0
var origin = Vector2.ZERO
# what the mouse is moving right now: "", "point", "part", "paper" or "free"
var dragging = ""
var drag_from = Vector2.ZERO
var drag_points = []
# the shape that is not finished yet
var stroke = []
var mouse = Vector2.ZERO
# older versions for undo
var history = []

func _ready():
	focus_mode = FOCUS_ALL
	mouse_default_cursor_shape = CURSOR_CROSS
	resized.connect(fit)

func to_screen(p):
	return origin + Vector2(p[0], -p[1]) * zoom

func to_paper(pos):
	var p = (pos - origin) / zoom
	# both halves of a shell are the same
	return Vector2(p.x, abs(p.y) if kind == "shells" else -p.y)

func open(new_parts):
	parts = new_parts
	selected = -1
	point = -1
	stroke = []
	history = []
	fit()
	selection_changed.emit()

# zoom so that everything is visible
func fit():
	var box = null
	for part in parts:
		for p in part["points"]:
			var pos = Vector2(p[0], p[1])
			box = box.expand(pos) if box != null else Rect2(pos, Vector2.ZERO)
			if kind == "shells":
				box = box.expand(Vector2(p[0], -p[1]))
	if box == null:
		box = Rect2(-50, -100, 400, 200)
	zoom = min((size.x - 110) / max(box.size.x, 1.0), (size.y - 110) / max(box.size.y, 1.0))
	zoom = clamp(zoom, 0.02, 20)
	var center = box.get_center()
	origin = size / 2 - Vector2(center.x, -center.y) * zoom
	redraw()

# --- changing shapes ---

func remember():
	history.append(parts.duplicate(true))
	if history.size() > 100:
		history.pop_front()

func undo():
	if not stroke.is_empty():
		stroke.pop_back()
	elif not history.is_empty():
		# keep the same list, because the screen uses it too
		parts.assign(history.pop_back())
		select(-1)
		changed.emit()
	redraw()

func select(i, new_point = -1):
	selected = i
	point = new_point
	selection_changed.emit()
	redraw()

func set_mode(new_mode):
	mode = new_mode
	stroke = []
	dragging = ""
	redraw()

# round to the grid, but stick to other corners and to the middle of the shell
func snapped_point(p, skip_part = -1):
	for i in range(parts.size()):
		if i == skip_part:
			continue
		for other in parts[i]["points"]:
			if Vector2(other[0], other[1]).distance_to(p) * zoom < 7:
				return [other[0], other[1]]
	var y = snapped(p.y, snap)
	if kind == "shells" and p.y * zoom < 7:
		y = 0.0
	return [snapped(p.x, snap), y]

# turn the stroke into a new part
func finish(closed):
	var points = []
	for p in stroke:
		if points.is_empty() or points[-1] != p:
			points.append(p)
	stroke = []
	if points.size() > 1 and points[0] == points[-1]:
		points.pop_back()
	if kind == "shells" and not closed and points.size() > 1:
		# an open line is the outside of the shell, so close it along the middle
		if points[-1][1] > 0:
			points.append([points[-1][0], 0.0])
		if points[0][1] > 0:
			points.push_front([points[0][0], 0.0])
	# ignore very small shapes, they are usually a wrong click
	if points.size() < 3 or shape_area(points) * zoom * zoom < 30:
		redraw()
		return
	remember()
	var part = {"material": new_material, "points": points}
	if kind == "armours":
		part["bhn"] = 260.0
		part["cast"] = false
	parts.append(part)
	select(parts.size() - 1)
	changed.emit()

func shape_area(points):
	var area = 0.0
	for i in range(points.size()):
		area += points[i - 1][0] * points[i][1] - points[i][0] * points[i - 1][1]
	return abs(area) / 2

# a hand drawn line has hundreds of points, keep only the important ones
# (find the point that is furthest from the straight line and split there)
func simplify(points, allowed):
	if points.size() < 3:
		return points
	var a = Vector2(points[0][0], points[0][1])
	var b = Vector2(points[-1][0], points[-1][1])
	var worst = 0.0
	var split = 0
	for i in range(1, points.size() - 1):
		var p = Vector2(points[i][0], points[i][1])
		var distance = p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
		if distance > worst:
			worst = distance
			split = i
	if worst <= allowed:
		return [points[0], points[-1]]
	return simplify(points.slice(0, split + 1), allowed).slice(0, -1) + simplify(points.slice(split), allowed)

func delete_selected():
	if selected < 0:
		return
	remember()
	if point >= 0 and parts[selected]["points"].size() > 3:
		parts[selected]["points"].remove_at(point)
		select(selected)
	else:
		parts.remove_at(selected)
		select(-1)
	changed.emit()

# --- mouse and keyboard ---

func packed(points):
	var result = PackedVector2Array()
	for p in points:
		result.append(Vector2(p[0], p[1]))
	return result

func part_at(pos):
	for i in range(parts.size() - 1, -1, -1):
		if Geometry2D.is_point_in_polygon(to_paper(pos), packed(parts[i]["points"])):
			return i
	return -1

# number of the corner under the mouse, or -1
func point_at(pos):
	if selected >= 0:
		var points = parts[selected]["points"]
		for i in range(points.size()):
			if to_screen(points[i]).distance_to(pos) < 9:
				return i
	return -1

# number of the edge where the middle is under the mouse, or -1
func edge_at(pos):
	if selected >= 0:
		var points = parts[selected]["points"]
		for i in range(points.size()):
			var a = to_screen(points[i - 1])
			var b = to_screen(points[i])
			if a.distance_to(b) > 30 and ((a + b) / 2).distance_to(pos) < 8:
				return i
	return -1

func zoom_at(pos, factor):
	var new_zoom = clamp(zoom * factor, 0.02, 40)
	origin = pos - (pos - origin) * new_zoom / zoom
	zoom = new_zoom
	redraw()

func _gui_input(event):
	if event is InputEventMouseButton and event.pressed:
		grab_focus()
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_at(event.position, 1.1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_at(event.position, 1 / 1.1)
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			dragging = "paper"
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			var i = point_at(event.position)
			if mode == "edit" and i >= 0:
				point = i
				delete_selected()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			left_click(event.position, event.double_click)
		accept_event()
	elif event is InputEventMouseButton:
		if dragging == "free":
			finish_free(event.position)
		elif dragging in ["point", "part"]:
			# a click without moving is not a change
			if not history.is_empty() and history[-1] == parts:
				history.pop_back()
			selection_changed.emit()
		dragging = ""
		redraw()
	elif event is InputEventMagnifyGesture:
		zoom_at(event.position, event.factor)
	elif event is InputEventPanGesture:
		origin -= event.delta * 12
		redraw()
	elif event is InputEventMouseMotion:
		mouse = event.position
		mouse_moved(event)
	elif event is InputEventKey and event.pressed:
		if event.keycode == KEY_Z and event.is_command_or_control_pressed():
			undo()
		elif event.keycode in [KEY_DELETE, KEY_BACKSPACE]:
			delete_selected()
		elif event.keycode in [KEY_ENTER, KEY_KP_ENTER] and mode == "points":
			finish(false)
		elif event.keycode == KEY_ESCAPE:
			stroke = []
			redraw()
		else:
			return
		accept_event()

func left_click(pos, double_click):
	var p = to_paper(pos)
	if mode == "points":
		if double_click:
			finish(false)
		elif stroke.size() > 2 and to_screen(stroke[0]).distance_to(pos) < 10:
			finish(true)
		else:
			stroke.append(snapped_point(p))
		redraw()
		return
	if mode == "free":
		dragging = "free"
		stroke = [[p.x, p.y]]
		return
	drag_from = p
	var i = point_at(pos)
	if i >= 0:
		remember()
		dragging = "point"
		select(selected, i)
		return
	i = edge_at(pos)
	if i >= 0:
		# pull a new corner out of the edge
		remember()
		var points = parts[selected]["points"]
		points.insert(i, [(points[i - 1][0] + points[i][0]) / 2.0, (points[i - 1][1] + points[i][1]) / 2.0])
		dragging = "point"
		select(selected, i)
		return
	i = part_at(pos)
	select(i)
	dragging = "paper"
	if i >= 0:
		remember()
		dragging = "part"
		drag_points = parts[i]["points"].duplicate(true)

func mouse_moved(event):
	var p = to_paper(event.position)
	if dragging == "paper":
		origin += event.relative
	elif dragging == "free":
		stroke.append([p.x, p.y])
	elif dragging == "point":
		var new_point = snapped_point(p, selected)
		parts[selected]["points"][point] = new_point
		changed.emit()
	elif dragging == "part":
		var move = (p - drag_from).snapped(Vector2(snap, snap))
		if kind == "shells":
			# parts in the middle stay in the middle
			var lowest = INF
			for old in drag_points:
				lowest = min(lowest, old[1])
			move.y = 0.0 if lowest == 0 else max(move.y, -lowest)
		var points = parts[selected]["points"]
		for i in range(points.size()):
			points[i] = [drag_points[i][0] + move.x, drag_points[i][1] + move.y]
		changed.emit()
	elif mode != "points" and selected < 0:
		return
	redraw()

func finish_free(pos):
	var closed = stroke.size() > 5 and to_screen(stroke[0]).distance_to(pos) < 15
	var points = simplify(stroke, 2.5 / zoom)
	stroke = []
	for p in points:
		stroke.append(snapped_point(Vector2(p[0], p[1])))
	finish(closed)

# --- drawing ---

func grid_step():
	for step in [1, 5, 10, 50, 100, 500, 1000, 5000]:
		if step * zoom > 9:
			return float(step)
	return 10000.0

func draw_picture():
	# fast mode only has the lines with numbers
	var step = grid_step() * (1 if smooth else 5)
	var i = ceil(-origin.x / zoom / step)
	while origin.x + i * step * zoom < size.x:
		var x = origin.x + i * step * zoom
		pen.draw_line(Vector2(x, 0), Vector2(x, size.y), Color(Look.LINE, 0.22 if smooth and int(i) % 5 != 0 else 0.55), thin())
		i += 1
	i = ceil(-origin.y / zoom / step)
	while origin.y + i * step * zoom < size.y:
		var y = origin.y + i * step * zoom
		pen.draw_line(Vector2(0, y), Vector2(size.x, y), Color(Look.LINE, 0.22 if smooth and int(i) % 5 != 0 else 0.55), thin())
		i += 1
	for part in parts:
		draw_part(part)

func draw_part(part):
	var group = Materials.materials[part["material"]]["group"] if Materials.materials.has(part["material"]) else ""
	var color = FillerFX.tint(part, Look.material_color(part["material"], group))
	for side in ([1, -1] if kind == "shells" else [1]):
		var points = PackedVector2Array()
		for p in part["points"]:
			points.append(to_screen([p[0], p[1] * side]))
		# a shape that crosses itself can't be filled
		if not Geometry2D.triangulate_polygon(points).is_empty():
			pen.draw_colored_polygon(points, color)
		if not smooth and part["material"] != "empty":
			continue
		points.append(points[0])
		pen.draw_polyline(points, Look.MUTED if part["material"] == "empty" else color.darkened(0.45), thin(), smooth)

func draw_overlay():
	var step = grid_step() * 5
	var i = ceil((30 - origin.x) / zoom / step)
	while origin.x + i * step * zoom < size.x - 40:
		write(Vector2(origin.x + i * step * zoom + 3, size.y - 6), "%d" % (i * step), Look.MUTED, 11)
		i += 1
	i = ceil((20 - origin.y) / zoom / step)
	while origin.y + i * step * zoom < size.y - 20:
		write(Vector2(4, origin.y + i * step * zoom - 3), "%d" % (-i * step), Look.MUTED, 11)
		i += 1
	if kind == "shells":
		pen.draw_dashed_line(Vector2(0, origin.y), Vector2(size.x, origin.y), Look.ACCENT, 1.0, 8.0)
		write(Vector2(size.x - 72, 20), "Front  →", Look.ACCENT)
	else:
		write(Vector2(12, 20), "Shots come from here  →", Look.ACCENT)
	if selected >= 0:
		draw_handles(parts[selected]["points"])
	draw_stroke()

func draw_handles(points):
	var line = PackedVector2Array()
	for p in points:
		line.append(to_screen(p))
	line.append(line[0])
	pen.draw_polyline(line, Look.ACCENT, 1.5, true)
	if mode != "edit":
		return
	for i in range(points.size()):
		var a = to_screen(points[i - 1])
		var b = to_screen(points[i])
		if a.distance_to(b) > 30:
			pen.draw_circle((a + b) / 2, 3, Color(Look.ACCENT, 0.6))
	for i in range(points.size()):
		var pos = to_screen(points[i])
		pen.draw_rect(Rect2(pos - Vector2(5, 5), Vector2(10, 10)), Look.BACKGROUND)
		pen.draw_rect(Rect2(pos - Vector2(4, 4), Vector2(8, 8)), Look.TEXT if i == point else Look.ACCENT)
	if dragging == "point":
		var p = points[point]
		write(to_screen(p) + Vector2(12, -10), "%s, %s mm" % [str(snapped(p[0], 0.1)), str(snapped(p[1], 0.1))])

func draw_stroke():
	if mode == "edit":
		return
	var line = PackedVector2Array()
	for p in stroke:
		line.append(to_screen(p))
	if mode == "points":
		var next = snapped_point(to_paper(mouse))
		line.append(to_screen(next))
		pen.draw_circle(to_screen(next), 4, Look.ACCENT)
		write(to_screen(next) + Vector2(12, -10), "%s, %s mm" % [str(snapped(next[0], 0.1)), str(snapped(next[1], 0.1))])
		for p in stroke:
			pen.draw_circle(to_screen(p), 4, Look.TEXT)
	if line.size() > 1:
		pen.draw_polyline(line, Look.ACCENT, 2.0, true)
