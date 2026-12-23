# 3D picture of a whole tank with everything inside
# drag to turn it, scroll to zoom, click to aim
extends SubViewportContainer

const Look = preload("res://ui/look.gd")
const Rays = preload("res://solver/rays.gd")

# where the shot starts and its direction, in mm
signal aimed(start, direction)

const KIND_COLORS = {"engine": Color("7f8b99"), "gears": Color("5f7f95"), "drive": Color("8c78b8"), "fuel": Color("d98a2b"),
		"ammo": Color("d8bd4a"), "electronics": Color("3fb58f"), "safety": Color("c9453a"), "gun": Color("59636e"),
		"track": Color("33373b"), "wheel": Color("4a4f45")}
# which checkbox shows it
const KIND_GROUPS = {"engine": "engine", "gears": "engine", "drive": "engine", "fuel": "fuel", "ammo": "ammo",
		"electronics": "electronics", "safety": "electronics", "gun": "gun", "track": "outside", "wheel": "outside"}
const PAINT = {"Germany": Color("a8935c"), "West Germany": Color("5c6b4a"), "United States": Color("6a6b45"), "Soviet Union": Color("4f6340"),
		"Russia": Color("4f6340"), "United Kingdom": Color("6b6a4a"), "France": Color("5f7262"), "Japan": Color("7a7048"),
		"Italy": Color("a0905f"), "Israel": Color("9c9478"), "Sweden": Color("55664a"), "China": Color("7d8052"), "Czechoslovakia": Color("72735c"),
		"India": Color("998a5c"), "Turkey": Color("8f8762"), "South Korea": Color("56644a"), "Ukraine": Color("667050")}
const ORGAN_COLORS = {"Brain": Color("e3a6b0"), "Heart": Color("c8303f"), "Main artery": Color("d8404b"), "lung": Color("e58f9b"),
		"Liver": Color("93443a"), "Stomach": Color("d9a071"), "Spleen": Color("8a4a68"), "Pancreas": Color("dcc06f"),
		"kidney": Color("a65247"), "Intestines": Color("dda58c"), "Bladder": Color("d9c65c"), "artery": Color("d8404b"),
		"Windpipe": Color("a9cfd6"), "eye": Color("f2f2f2")}
# fine, wounded, badly wounded, out of action
const STATE_COLORS = [Color("8fb3cf"), Color("e6c84f"), Color("e88a3a"), Color("6d3b3b")]
const HIT_COLOR = Color("ff4b2e")
const FLY_END = 0.5
const INSIDE_END = 1.3
const SHOT_END = 2.6

var viewport = SubViewport.new()
var camera = Camera3D.new()
var model = Node3D.new()
var effects = Node3D.new()
var lines = MeshInstance3D.new()
var groups = {}
var shown = {}

var tank = null
var result = null
var opacity = 0.25
var fast = false
var slow = 1.0
var time = 0.0
var playing = false
var armour_material
# materials of the parts and people, so they can change colour when they are hit
var part_materials = []
var part_colors = []
var body_materials = []
var organ_materials = []

var focus = Vector3(0, 1.2, 0)
var turn = Vector2(-0.25, 0.9)
var distance = 11.0
var close_up = false
var pressed_at = null
var aim_start = null
var aim_direction = null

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
	environment.ambient_light_color = Color("b9c6d3")
	environment.ambient_light_energy = 0.5
	var world = WorldEnvironment.new()
	world.environment = environment
	viewport.add_child(world)
	for angles in [Vector3(-0.8, 0.7, 0), Vector3(-0.3, -2.3, 0)]:
		var light = DirectionalLight3D.new()
		light.rotation = angles
		light.light_energy = 0.62 if angles.y > 0 else 0.2
		light.shadow_enabled = angles.y > 0
		light.directional_shadow_max_distance = 40
		viewport.add_child(light)
	camera.near = 0.02
	camera.far = 200.0
	viewport.add_child(camera)
	viewport.add_child(model)
	viewport.add_child(effects)
	lines.material_override = plain_material(Color.WHITE)
	lines.material_override.vertex_color_use_as_albedo = true
	viewport.add_child(lines)
	resized.connect(redraw)

func _ready():
	place_camera()
	set_process(false)

# only draw when something changed
func redraw():
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

# --- looking around ---

func place_camera():
	var spin = Basis.from_euler(Vector3(turn.x, turn.y, 0))
	camera.transform = Transform3D(spin, focus + spin * Vector3(0, 0, 40.0 if fast else distance))
	if fast:
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.size = distance * 0.6
	else:
		camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		camera.fov = 35
	draw_lines()
	redraw()

func look_from(x, y):
	turn = Vector2(x, y)
	place_camera()

# look at the whole tank again
func look_at_all():
	if tank == null:
		return
	set_close_up(false)
	var back = -1.0
	var front = 1.0
	for plate in tank["plates"]:
		for p in plate["points"]:
			back = min(back, p.x / 1000)
			front = max(front, p.x / 1000)
	for part in tank["parts"]:
		back = min(back, (part["center"].x - part["size"].x / 2) / 1000)
	for gun in tank["guns"]:
		# the gun sticks out at the front
		front = max(front, (gun["x"] + gun["length"]) / 1000)
	focus = Vector3((front + back) / 2, 1.2, 0)
	distance = max(4.5, front - back + 0.6) * 1.55
	place_camera()

func look_at_person(number):
	focus = tank["crew"][number]["center"] / 1000
	distance = 2.6
	set_close_up(true)
	place_camera()

# only show the people, or everything else is in the way
func set_close_up(on):
	close_up = on
	for group in groups:
		groups[group].visible = shown.get(group, true) and (group == "crew" or not on)
	set_opacity(opacity)

func _gui_input(event):
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		if pressed_at != null and event.position.distance_to(pressed_at) > 5:
			pressed_at = null
		# fast mode is flat, so there it can't be turned
		if pressed_at == null and not fast:
			turn -= Vector2(event.relative.y, event.relative.x) * 0.008
			turn.x = clamp(turn.x, -1.55, 1.2)
			place_camera()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			pressed_at = event.position
		elif pressed_at != null:
			aim_at(event.position)
			pressed_at = null
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_WHEEL_UP:
		zoom(0.93)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		zoom(1.07)
	elif event is InputEventPanGesture:
		zoom(1 + event.delta.y * 0.03)
	elif event is InputEventMagnifyGesture:
		zoom(1 / event.factor)

func zoom(factor):
	distance = clamp(distance * factor, 0.8, 30.0)
	place_camera()

# the shot comes from where you look
func aim_at(place):
	var pixel = place / stretch_shrink
	var direction = camera.project_ray_normal(pixel)
	var start = camera.project_ray_origin(pixel) * 1000 - direction * 12000
	aimed.emit(start, direction)

func show_aim(start, direction):
	aim_start = start
	aim_direction = direction
	result = null
	stop_shot()
	color_everything()
	draw_lines()
	redraw()

# --- making the model ---

func plain_material(color):
	var look = StandardMaterial3D.new()
	look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look.albedo_color = color
	look.cull_mode = BaseMaterial3D.CULL_DISABLED
	return look

func make_material(color, alpha = 1.0, metallic = 0.0):
	var look = plain_material(color)
	if not fast:
		look.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		look.metallic = metallic
		look.metallic_specular = 0.2
		look.roughness = 0.55 if metallic > 0 else 0.85
	set_alpha(look, alpha)
	return look

func set_alpha(look, alpha):
	look.albedo_color.a = alpha
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if alpha < 0.99 else BaseMaterial3D.TRANSPARENCY_DISABLED

func add_mesh(parent, mesh, place, material):
	var node = MeshInstance3D.new()
	node.mesh = mesh
	node.transform = place
	node.material_override = material
	parent.add_child(node)
	return node

func box_mesh(size):
	var mesh = BoxMesh.new()
	mesh.size = size
	return mesh

func tube_mesh(length, radius, top_radius = -1.0):
	var mesh = CylinderMesh.new()
	mesh.height = length
	mesh.bottom_radius = radius
	mesh.top_radius = top_radius if top_radius >= 0 else radius
	mesh.radial_segments = 20
	mesh.rings = 1
	return mesh

# turns a tube (they stand upright in godot) so it goes along this direction
func along(direction, position):
	var up = direction.normalized()
	var side = up.cross(Vector3.UP if abs(up.y) < 0.9 else Vector3.RIGHT).normalized()
	return Transform3D(Basis(side, up, side.cross(up)), position)

func show_tank(new_tank):
	tank = new_tank
	result = null
	aim_start = null
	stop_shot()
	build()
	look_at_all()

func build():
	for child in model.get_children():
		model.remove_child(child)
		child.queue_free()
	groups = {}
	part_materials = []
	part_colors = []
	body_materials = []
	organ_materials = []
	if tank == null:
		return
	for group in ["armour", "outside", "gun", "engine", "fuel", "ammo", "electronics", "crew"]:
		groups[group] = Node3D.new()
		model.add_child(groups[group])
	add_armour()
	for part in tank["parts"]:
		add_part(part)
	for belt in tank["belts"]:
		add_track(belt)
	for gun in tank["guns"]:
		add_gun_extras(gun)
	for person in tank["crew"]:
		add_person(person)
	set_close_up(close_up)
	color_everything()

func get_paint():
	return PAINT.get(tank.get("nation", ""), Color("6d7480"))

func add_armour():
	var tool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for plate in tank["plates"]:
		var points = plate["points"]
		var flat = PackedVector2Array()
		for p in points:
			flat.append(Vector2(p[plate["a"]], p[plate["b"]]))
		var corners = Geometry2D.triangulate_polygon(flat)
		var n = plate["normal"]
		# very thick plates would stick out on the other side
		var inward = -n * min(plate["mm"], 60.0)
		# composite armour is a bit lighter
		tool.set_color(Color(1.15, 1.13, 1.08) if plate["composite"] else Color.WHITE)
		for i in range(0, corners.size(), 3):
			var triangle = [points[corners[i]], points[corners[i + 1]], points[corners[i + 2]]]
			add_triangle(tool, triangle, n)
			add_triangle(tool, triangle.map(func(p): return p + inward), -n)
		for i in range(points.size()):
			var a = points[i - 1]
			var b = points[i]
			if a.distance_to(b) < 1:
				continue
			var side = (b - a).cross(inward).normalized()
			add_triangle(tool, [a, b, b + inward], side)
			add_triangle(tool, [a, b + inward, a + inward], side)
	armour_material = make_material(get_paint())
	armour_material.vertex_color_use_as_albedo = true
	add_mesh(groups["armour"], tool.commit(), Transform3D.IDENTITY, armour_material)
	for plate in tank["plates"]:
		if plate["name"] == "Gun shield":
			# fill the space between the shield and the turret
			var box = AABB(plate["points"][0] / 1000, Vector3.ZERO)
			for p in plate["points"]:
				box = box.expand(p / 1000)
			var size = Vector3(0.4, box.size.y * 0.96, box.size.z * 0.96)
			add_mesh(groups["armour"], box_mesh(size), Transform3D(Basis.IDENTITY, box.get_center() - Vector3(0.21, 0, 0)), armour_material)

func add_triangle(tool, points, normal):
	# the corners have to go clockwise when you look at the outside
	var side = (points[1] - points[0]).cross(points[2] - points[0])
	for i in ([0, 2, 1] if side.dot(normal) > 0 else [0, 1, 2]):
		tool.set_normal(normal)
		tool.add_vertex(points[i] / 1000)

func add_part(part):
	var kind = part["kind"]
	var group = groups["outside" if part["outside"] and kind != "gun" else KIND_GROUPS[kind]]
	var color = KIND_COLORS[kind]
	if part["outside"] and kind in ["gun", "fuel"]:
		color = get_paint().darkened(0.12)
	elif part["outside"] and kind == "electronics":
		color = color.darkened(0.5)
	var material = make_material(color, 0.55 if kind == "fuel" and not part["outside"] else 1.0, 0.3 if kind in ["engine", "gears", "gun", "wheel"] else 0.0)
	part_materials.append(material)
	part_colors.append(material.albedo_color)
	var size = part["size"] / 1000
	var center = part["center"] / 1000
	# the tracks are drawn as links, see add_track
	if kind == "track":
		return
	if part["type"] == "tube":
		var way = part["to"] - part["from"]
		var length = way.length() / 1000
		if "carousel" in part["name"].to_lower():
			add_carousel(group, center, part["radius"] / 1000, size.y, material)
			return
		add_mesh(group, tube_mesh(length, part["radius"] / 1000), along(way, center), material)
		if kind == "wheel":
			# a hub, so it looks more like a wheel
			add_mesh(group, tube_mesh(length * 1.15, part["radius"] / 2800), along(way, center), make_material(get_paint().darkened(0.1)))
		return
	if kind == "ammo" and not fast:
		add_rounds(group, center, size, material)
	elif kind == "engine" and part["name"] == "Engine" and not fast:
		add_engine(group, center, size, material)
	else:
		add_mesh(group, box_mesh(size), Transform3D(Basis.IDENTITY, center), material)
		if kind == "electronics" and not fast:
			# a small light so it looks like a device
			var light = make_material(Color("b8ffe6"))
			light.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			add_mesh(group, box_mesh(Vector3(size.x * 1.02, size.y * 0.25, size.z * 0.5)), Transform3D(Basis.IDENTITY, center + Vector3(0, size.y * 0.15, 0)), light)

func add_many(group, mesh, places, material):
	var many = MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.mesh = mesh
	many.instance_count = places.size()
	for i in range(places.size()):
		many.set_instance_transform(i, places[i])
	var node = MultiMeshInstance3D.new()
	node.multimesh = many
	node.material_override = material
	group.add_child(node)

func main_calibre():
	var biggest = 20.0
	for gun in tank["guns"]:
		biggest = max(biggest, gun["calibre"])
	return biggest / 1000

# fill the box with rounds that lie along its longest side
func add_rounds(group, center, size, material):
	var longest = size.max_axis_index()
	var others = [0, 1, 2].filter(func(axis): return axis != longest)
	var thick = clamp(main_calibre() * 1.25, 0.05, min(size[others[0]], size[others[1]]))
	var length = min(size[longest], thick * 6)
	var rows = max(1, int(size[longest] / length))
	var direction = Vector3.ZERO
	direction[longest] = 1
	var places = []
	var tips = []
	for r in range(rows):
		for i in range(max(1, int(size[others[0]] / thick))):
			for j in range(max(1, int(size[others[1]] / thick))):
				var p = center - size / 2
				p[longest] += (r + 0.5) * size[longest] / rows
				p[others[0]] += (i + 0.5) * size[others[0]] / max(1, int(size[others[0]] / thick))
				p[others[1]] += (j + 0.5) * size[others[1]] / max(1, int(size[others[1]] / thick))
				places.append(along(direction, p - direction * length * 0.14))
				tips.append(along(direction, p + direction * length * 0.31))
	add_many(group, tube_mesh(length * 0.62, thick * 0.45), places, material)
	add_many(group, tube_mesh(length * 0.28, thick * 0.4, thick * 0.05), tips, make_material(Color("6f6a5a")))

# rounds in a circle on the floor, like in the T-72
func add_carousel(group, center, radius, height, material):
	var places = []
	var tips = []
	var thick = main_calibre()
	for level in [-0.25, 0.25]:
		for i in range(22):
			var out = Vector3(cos(TAU * i / 22), 0, sin(TAU * i / 22))
			var p = center + Vector3(0, height * level, 0)
			places.append(along(out, p + out * radius * 0.5))
			tips.append(along(out, p + out * radius * 0.85))
	add_many(group, tube_mesh(radius * 0.45, thick * 0.45), places, material)
	add_many(group, tube_mesh(radius * 0.25, thick * 0.4, thick * 0.05), tips, make_material(Color("6f6a5a")))

# a block with two rows of cylinders
func add_engine(group, center, size, material):
	add_mesh(group, box_mesh(size * Vector3(1, 0.5, 0.6)), Transform3D(Basis.IDENTITY, center - Vector3(0, size.y * 0.25, 0)), material)
	var places = []
	var count = 6
	for side in [-1, 1]:
		var tilt = Vector3(0, 1, side * 0.75)
		for i in range(count):
			places.append(along(tilt, center + Vector3((i - (count - 1) / 2.0) * size.x / count, size.y * 0.15, side * size.z * 0.22)))
		add_mesh(group, tube_mesh(size.x * 0.95, size.y * 0.07), along(Vector3.RIGHT, center + Vector3(0, size.y * 0.02, side * size.z * 0.44)), make_material(Color("8a5a3c"), 1.0, 0.4))
	add_many(group, tube_mesh(size.y * 0.62, size.x / count * 0.4), places, material)

func add_track(belt):
	var outline = []
	for p in belt["outline"]:
		outline.append(Vector3(p[0], p[1] + 25, belt["z"]) / 1000)
	var link = 0.15
	var places = []
	# walk around the outline and put down a link every 15 cm
	var left = 0.0
	for i in range(outline.size()):
		var a = outline[i - 1]
		var b = outline[i]
		var length = a.distance_to(b)
		if length < 0.001:
			continue
		var way = (b - a) / length
		var spin = Basis(way, Vector3(0, 0, 1).cross(way), Vector3(0, 0, 1))
		while left < length:
			places.append(Transform3D(spin, a + way * left))
			left += link
		left -= length
	var material = make_material(KIND_COLORS["track"])
	material.set_meta("side", belt["z"])
	add_many(groups["outside"], box_mesh(Vector3(link * 0.86, 0.05, belt["width"] / 1000)), places, material)
	# colour it together with the invisible track parts
	for i in range(tank["parts"].size()):
		var part = tank["parts"][i]
		if part["kind"] == "track" and part["center"].z * belt["z"] > 0:
			part_materials[i] = material

func add_gun_extras(gun):
	var material = make_material(get_paint().darkened(0.2))
	var d = gun["calibre"] / 1000
	var start = Vector3(gun["x"], gun["y"], gun["z"]) / 1000
	var length = gun["length"] / 1000
	var place = func(share): return along(Vector3.RIGHT, start + Vector3(length * share, 0, 0))
	if gun["brake"]:
		add_mesh(groups["gun"], tube_mesh(d * 2.8, d * 1.25), place.call(1.0), material)
	if gun["evacuator"]:
		add_mesh(groups["gun"], tube_mesh(d * 5, d * 1.3), place.call(gun["evacuator"]), material)

func organ_color(shape):
	if shape["bone"]:
		return Color("ebe4cf")
	for key in ORGAN_COLORS:
		if key in shape["name"]:
			return ORGAN_COLORS[key]
	return Color("d08a80")

func add_person(person):
	var body = make_material(STATE_COLORS[0], 0.3)
	body_materials.append(body)
	var organs = []
	var ball = SphereMesh.new()
	ball.radial_segments = 20
	ball.rings = 10
	for shape in person["shapes"]:
		var material = make_material(organ_color(shape)) if shape["organ"] else body
		organs.append(material)
		var node
		if shape["type"] == "round":
			var spin = Basis(Vector3(0, 0, 1), deg_to_rad(shape["tilt"]))
			# this ball is 1 m wide, so it gets twice the radius
			node = add_mesh(groups["crew"], ball, Transform3D(spin * Basis.from_scale(shape["size"] / 500), shape["center"] / 1000), material)
		else:
			var mesh = CapsuleMesh.new()
			mesh.radius = shape["radius"] / 1000
			mesh.height = (shape["b"] - shape["a"]).length() / 1000 + 2 * mesh.radius
			mesh.radial_segments = 14
			mesh.rings = 4
			node = add_mesh(groups["crew"], mesh, along(shape["b"] - shape["a"], (shape["a"] + shape["b"]) / 2000), material)
		if shape["organ"]:
			# in front of the see-through body and armour
			node.sorting_offset = 1.0
	organ_materials.append(organs)

# --- showing and hiding ---

func set_shown(group, on):
	shown[group] = on
	set_close_up(false)
	redraw()

# 1 is normal armour, 0 is invisible
func set_opacity(value):
	opacity = value
	if tank == null:
		return
	set_alpha(armour_material, value)
	groups["armour"].visible = value > 0.01 and not close_up
	for i in range(tank["parts"].size()):
		if tank["parts"][i]["kind"] in ["track", "wheel"]:
			# or they hide what is behind them
			set_alpha(part_materials[i], clamp(value * 1.6, 0.12, 1.0))
	redraw()

func set_fast(on):
	fast = on
	stretch_shrink = 4 if on else 1
	texture_filter = TEXTURE_FILTER_NEAREST if on else TEXTURE_FILTER_LINEAR
	viewport.msaa_3d = Viewport.MSAA_DISABLED if on else Viewport.MSAA_4X
	if on:
		# straight from the side
		turn = Vector2.ZERO
	build()
	place_camera()

# --- the shot ---

func set_slow(times):
	slow = float(times)
	if result != null:
		show_shot(result)

func show_shot(new_result):
	stop_shot()
	result = new_result
	time = 0.0
	playing = true
	color_everything()
	set_process(true)

func stop_shot():
	playing = false
	set_process(false)
	for child in effects.get_children():
		effects.remove_child(child)
		child.queue_free()

func _process(delta):
	if not playing:
		return
	var before = time
	time += delta / slow
	if before < INSIDE_END and time >= INSIDE_END:
		color_everything()
		start_effects()
	move_effects()
	draw_lines()
	redraw()
	if time >= SHOT_END and not (result["fire"] or result["exploded"]):
		playing = false
		set_process(false)
	elif time > 7.0:
		stop_shot()
		redraw()

# go to the end right away
func finish_shot():
	time = SHOT_END
	color_everything()
	draw_lines()
	redraw()

func color_everything():
	if tank == null:
		return
	var done = result != null and time >= INSIDE_END
	for i in range(part_materials.size()):
		var material = part_materials[i]
		var alpha = material.albedo_color.a
		var broken = result["parts"][i] if done else 0.0
		if tank["parts"][i]["kind"] == "track" and done:
			# all pieces of this track have the same material
			for j in range(part_materials.size()):
				if part_materials[j] == material:
					broken = max(broken, result["parts"][j])
		material.albedo_color = part_colors[i].lerp(HIT_COLOR, 0.0 if broken <= 0 else 0.35 + 0.55 * broken)
		material.albedo_color.a = alpha
	for i in range(body_materials.size()):
		body_materials[i].albedo_color = Color(STATE_COLORS[result["crew"][i] if done else 0], 0.3)
		var shapes = tank["crew"][i]["shapes"]
		for j in range(shapes.size()):
			if shapes[j]["organ"]:
				organ_materials[i][j].albedo_color = HIT_COLOR if done and result["hurt"][i].has(j) else organ_color(shapes[j])

# a thin strip that always looks at the camera
func add_strip(tool, a, b, width, color):
	if a.distance_to(b) < 0.001:
		return
	var look = camera.transform.basis.z if fast else (camera.position - (a + b) / 2)
	var side = (b - a).cross(look).normalized() * width / 2
	tool.set_color(color)
	for p in [a - side, a + side, b + side, a - side, b + side, b - side]:
		tool.add_vertex(p)

func draw_lines():
	var tool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var thin = distance * (0.004 if fast else 0.0018)
	if result != null and not result["path"].is_empty():
		var path = result["path"]
		var a = path[0][0] / 1000
		var b = path[0][1] / 1000
		var share = clamp(time / FLY_END, 0.0, 1.0)
		add_strip(tool, a, a.lerp(b, share), thin * 3, Color("ffd27a"))
		if time > FLY_END:
			var inside = clamp((time - FLY_END) / (INSIDE_END - FLY_END), 0.0, 1.0)
			var fragments = result["fragments"]
			# with big pixels they would cover everything, so show fewer
			for i in range(0, fragments.size(), 3 if fast else 1):
				var f = fragments[i]
				add_strip(tool, f[0] / 1000, (f[0] / 1000).lerp(f[1] / 1000, inside), thin, Color("ff9b4a"))
			if path.size() > 1:
				add_strip(tool, path[1][0] / 1000, (path[1][0] / 1000).lerp(path[1][1] / 1000, inside), thin * 3, Color("fff0c0"))
	elif aim_start != null:
		var place = aim_point() / 1000
		add_strip(tool, place - aim_direction * 1.6, place, thin * 2, Look.ACCENT)
		for turned in [camera.transform.basis.x, camera.transform.basis.y]:
			var arm = thin * (4 if fast else 9)
			add_strip(tool, place - turned * arm, place + turned * arm, thin * (1.0 if fast else 1.5), Color.WHITE)
	lines.mesh = tool.commit()
	# in front of everything, or you can't see it through the armour
	lines.material_override.no_depth_test = true
	lines.material_override.render_priority = 10

# the first thing on the way
func aim_point():
	for f in Rays.trace(tank, aim_start, aim_direction):
		if f[2] == "plate" or (f[2] == "part" and tank["parts"][f[3]]["outside"]):
			return aim_start + aim_direction * f[0]
	return aim_start + aim_direction * 12000

func start_effects():
	var place = null
	for i in range(tank["parts"].size()):
		if result["parts"][i] > 0:
			var kind = tank["parts"][i]["kind"]
			if (kind == "ammo" and (result["exploded"] or result["ammo_burned"])) or (kind == "fuel" and result["fire"]):
				place = tank["parts"][i]["center"] / 1000
	if place == null:
		return
	if result["exploded"]:
		var ball = SphereMesh.new()
		var material = plain_material(Color("ffb347"))
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		add_mesh(effects, ball, Transform3D(Basis.IDENTITY, place), material).set_meta("flash", true)
	if fast:
		return
	for look in [[Color("ff8a2b"), 0.9, 0.22, 60], [Color(0.16, 0.16, 0.17, 0.55), 2.6, 0.5, 50]]:
		var smoke = CPUParticles3D.new()
		var mesh = SphereMesh.new()
		mesh.radius = look[2]
		mesh.height = look[2] * 2
		mesh.radial_segments = 8
		mesh.rings = 4
		mesh.material = plain_material(look[0])
		mesh.material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		smoke.mesh = mesh
		smoke.amount = look[3]
		smoke.lifetime = look[1]
		smoke.direction = Vector3.UP
		smoke.spread = 25
		smoke.gravity = Vector3(0, 1.5, 0)
		smoke.initial_velocity_min = 0.8
		smoke.initial_velocity_max = 2.4
		smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		smoke.emission_sphere_radius = 0.35
		smoke.scale_amount_min = 0.4
		smoke.scale_amount_max = 1.2
		smoke.speed_scale = 1 / slow
		smoke.position = place
		effects.add_child(smoke)

func move_effects():
	for child in effects.get_children():
		if child.has_meta("flash"):
			var share = (time - INSIDE_END) / 0.7
			child.scale = Vector3.ONE * (0.5 + 7 * sqrt(clamp(share, 0.0, 1.0)))
			child.material_override.albedo_color.a = clamp(0.85 * (1 - share), 0.0, 1.0)
			child.visible = share < 1
