# 3D model of a drawing, shells are spun around the middle and armour is made 3D by stretching it
# drag to turn it, scroll to zoom
extends SubViewportContainer

const FillerFX = preload("res://ui/filler_fx.gd")
const Look = preload("res://ui/look.gd")
const Materials = preload("res://solver/materials.gd")
const SIDES = 40

var kind = "shells"
# take out a quarter of the shell to see what is inside
var cut_open = true
var viewport = SubViewport.new()
var camera = Camera3D.new()
var model = Node3D.new()
var turn = Vector2(-0.5, 0.35)
var distance = 2.9
# mm -> size in the 3D world
var model_scale = 1.0
var center = Vector2.ZERO

func _init():
	stretch = true
	clip_contents = true
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X
	add_child(viewport)
	var environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Look.PANEL
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("aebccb")
	environment.ambient_light_energy = 0.55
	var world = WorldEnvironment.new()
	world.environment = environment
	viewport.add_child(world)
	var light = DirectionalLight3D.new()
	light.rotation = Vector3(-0.7, 0.6, 0)
	light.light_energy = 1.1
	viewport.add_child(light)
	camera.fov = 40
	viewport.add_child(camera)
	viewport.add_child(model)
	resized.connect(redraw)

func _ready():
	if kind == "armours":
		# look at the side that gets hit
		turn.y = -0.6
	place_camera()

# only draw when something changed
func redraw():
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func place_camera():
	var spin = Basis.from_euler(Vector3(turn.x, turn.y, 0))
	camera.transform = Transform3D(spin, spin * Vector3(0, 0, distance))
	redraw()

func _gui_input(event):
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		turn -= Vector2(event.relative.y, event.relative.x) * 0.01
		turn.x = clamp(turn.x, -1.5, 1.5)
		place_camera()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_WHEEL_UP:
		zoom(0.93)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		zoom(1.07)
	elif event is InputEventPanGesture:
		zoom(1 + event.delta.y * 0.03)
	elif event is InputEventMagnifyGesture:
		zoom(1 / event.factor)

func zoom(factor):
	distance = clamp(distance * factor, 0.8, 8.0)
	place_camera()

# make the model again from the drawing
func show_parts(parts):
	for child in model.get_children():
		model.remove_child(child)
		child.queue_free()
	var box = null
	for part in parts:
		if part["material"] == "empty":
			continue
		for p in part["points"]:
			var pos = Vector2(p[0], p[1])
			box = box.expand(pos) if box != null else Rect2(pos, Vector2.ZERO)
	if box == null:
		redraw()
		return
	var height = 2 * box.end.y if kind == "shells" else box.size.y
	model_scale = 2.0 / max(box.size.x, height, 1.0)
	center = Vector2(box.get_center().x, 0.0 if kind == "shells" else box.get_center().y)
	# once a part has a hole inside, the flat sides are stacked on top of each other instead of cut
	var stacked = false
	for i in range(parts.size()):
		var visible_part = visible_shapes(parts, i)
		if visible_part["has_hole"]:
			stacked = true
		var is_empty = parts[i]["material"] == "empty"
		if is_empty and not stacked:
			continue
		var tool = SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		var flat = [clean(parts[i]["points"])] if stacked else visible_part["shapes"]
		# move every part out a tiny bit, so the later ones are in front
		var lift = 0.0015 * i if stacked else 0.0
		if kind == "shells":
			if not is_empty:
				for shape in visible_part["shapes"] + visible_part["holes"]:
					spin(tool, shape)
			if cut_open:
				for shape in flat:
					add_flat(tool, shape, func(p): return Vector3(p.x, p.y, lift), Vector3(0, 0, 1))
					add_flat(tool, shape, func(p): return Vector3(p.x, lift, p.y), Vector3(0, 1, 0))
		else:
			var half = 0.35 * height * model_scale
			if not is_empty:
				for shape in visible_part["shapes"] + visible_part["holes"]:
					stretch_shape(tool, shape, half)
			for shape in flat:
				add_flat(tool, shape, func(p): return Vector3(p.x, p.y, half + lift), Vector3(0, 0, 1))
				add_flat(tool, shape, func(p): return Vector3(p.x, p.y, -half - lift), Vector3(0, 0, -1))
		var mesh = MeshInstance3D.new()
		mesh.mesh = tool.commit()
		if mesh.mesh.get_surface_count() > 0:
			mesh.material_override = make_material(parts[i])
			model.add_child(mesh)
	redraw()

func make_material(part):
	var material = part["material"]
	var group = Materials.materials[material]["group"] if Materials.materials.has(material) else ""
	var look = StandardMaterial3D.new()
	look.albedo_color = FillerFX.tint(part, Look.material_color(material, group))
	look.metallic = 0.35 if group == "metal" else 0.0
	look.roughness = 0.45 if group == "metal" else 0.85
	look.cull_mode = BaseMaterial3D.CULL_DISABLED
	return look

# to the size of the 3D world, and always in the same turning direction
func clean(points):
	var result = PackedVector2Array()
	for p in points:
		result.append((Vector2(p[0], p[1]) - center) * model_scale)
	if Geometry2D.is_polygon_clockwise(result):
		result.reverse()
	return result

# what is left of a part when all the later parts are taken out of it
func visible_shapes(parts, i):
	var shapes = [clean(parts[i]["points"])]
	var holes = []
	for j in range(i + 1, parts.size()):
		var cutter = clean(parts[j]["points"])
		var left = []
		for shape in shapes:
			for piece in Geometry2D.clip_polygons(shape, cutter):
				if Geometry2D.is_polygon_clockwise(piece):
					holes.append(piece)
				else:
					left.append(piece)
		shapes = left
	return {"shapes": shapes, "holes": holes, "has_hole": not holes.is_empty()}

func add_triangle(tool, points, normals):
	# the corners have to go clockwise when you look at the outside, or the light is wrong
	var side = (points[1] - points[0]).cross(points[2] - points[0])
	for i in ([0, 2, 1] if side.dot(normals[0]) > 0 else [0, 1, 2]):
		tool.set_normal(normals[i])
		tool.add_vertex(points[i])

func add_flat(tool, shape, place, normal):
	var corners = Geometry2D.triangulate_polygon(shape)
	for i in range(0, corners.size(), 3):
		add_triangle(tool, [place.call(shape[corners[i]]), place.call(shape[corners[i + 1]]), place.call(shape[corners[i + 2]])],
				[normal, normal, normal])

# spin every edge around the middle
func spin(tool, shape):
	var start = PI / 2 if cut_open else 0.0
	for i in range(shape.size()):
		var a = shape[i - 1]
		var b = shape[i]
		# edges on the middle line don't make a surface
		if (a.y < 1e-5 and b.y < 1e-5) or a.distance_to(b) < 1e-6:
			continue
		var side = (b - a).orthogonal().normalized()
		for j in range(SIDES):
			var angle1 = start + (TAU - start) * j / SIDES
			var angle2 = start + (TAU - start) * (j + 1) / SIDES
			var n1 = around(side, angle1)
			var n2 = around(side, angle2)
			var corners = [around(a, angle1), around(b, angle1), around(b, angle2), around(a, angle2)]
			add_triangle(tool, [corners[0], corners[1], corners[2]], [n1, n1, n2])
			add_triangle(tool, [corners[0], corners[2], corners[3]], [n1, n2, n2])

func around(p, angle):
	return Vector3(p.x, p.y * cos(angle), p.y * sin(angle))

func stretch_shape(tool, shape, half):
	for i in range(shape.size()):
		var a = shape[i - 1]
		var b = shape[i]
		var side = (b - a).orthogonal().normalized()
		var n = Vector3(side.x, side.y, 0)
		var corners = [Vector3(a.x, a.y, half), Vector3(b.x, b.y, half), Vector3(b.x, b.y, -half), Vector3(a.x, a.y, -half)]
		add_triangle(tool, [corners[0], corners[1], corners[2]], [n, n, n])
		add_triangle(tool, [corners[0], corners[2], corners[3]], [n, n, n])
