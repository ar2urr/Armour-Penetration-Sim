# 3D picture of a whole tank with everything inside
# drag to turn it, scroll to zoom, click to aim. Fast mode uses tank_flat_view.gd instead
extends SubViewportContainer

const Look = preload("res://ui/look.gd")
const Rays = preload("res://solver/rays.gd")
const Details = preload("res://ui/tank_details.gd")
const Looks = preload("res://ui/tank_looks.gd")
const Shapes = preload("res://ui/tank_shapes.gd")

# where the shot starts and its direction, in mm
signal aimed(start, direction)

const KIND_COLORS = {"engine": Color("7f8b99"), "gears": Color("5f7f95"), "drive": Color("8c78b8"), "fuel": Color("d98a2b"),
		"ammo": Color("d8bd4a"), "electronics": Color("3fb58f"), "safety": Color("c9453a"), "gun": Color("59636e"),
		"track": Color("3a3936"), "wheel": Color("2f312f")}
# which checkbox shows it
const KIND_GROUPS = {"engine": "engine", "gears": "engine", "drive": "engine", "fuel": "fuel", "ammo": "ammo",
		"electronics": "electronics", "safety": "electronics", "gun": "gun", "track": "outside", "wheel": "outside"}
const ORGAN_COLORS = {"Brain": Color("e3a6b0"), "Heart": Color("c8303f"), "Main artery": Color("d8404b"), "lung": Color("e58f9b"),
		"Liver": Color("93443a"), "Stomach": Color("d9a071"), "Spleen": Color("8a4a68"), "Pancreas": Color("dcc06f"),
		"kidney": Color("a65247"), "Intestines": Color("dda58c"), "Bladder": Color("d9c65c"), "artery": Color("d8404b"),
		"Windpipe": Color("a9cfd6"), "eye": Color("f2f2f2")}
# fine, wounded, badly wounded, out of action
const STATE_COLORS = [Color("8fb3cf"), Color("e6c84f"), Color("e88a3a"), Color("6d3b3b")]
const HIT_COLOR = Color("ff4b2e")
# when each part of the shot ends, in seconds: in the air, in the armour, inside, cooling down
const FLY_END = 0.5
const ARMOUR_END = 1.3
const INSIDE_END = 1.9
const SHOT_END = 4.5
const FIRE_END = 9.0
# the armour next to the shot opens in normal mode, so you can see what happened inside, in m
const WINDOW = 0.62
# the same as in armour.gdshaderinc
const MOST_HOLES = 32

var viewport = SubViewport.new()
var camera = Camera3D.new()
var model = Node3D.new()
var effects = Node3D.new()
# one of everything that a shot needs. Godot forgets how to draw a material when nothing uses it,
# and learning it again would stop the picture for a moment in every shot
var spare = Node3D.new()
# says what happened, next to the hit
var sign_text = Label3D.new()
var lines = MeshInstance3D.new()
var groups = {}
var shown = {}

var tank = null
var look = null
var result = null
# what was already broken before the player fires, see tank_state() in damage.gd
var state = null
var opacity = 0.25
# normal is solid from the outside, X-ray shows what is inside
var solid = true
var slow = 1.0
var time = 0.0
var playing = false
var paused = false
# new smoke and sparks that are not in the picture yet
var waiting = []
# the same smoke and sparks again when the player goes back
var luck = 0
var armour_material
# the turret is separate in every group, so it can fly away
var lifted = {}
var turret_box = AABB()
# the links of every track, so they can fall off
var tracks = []
# materials of the parts and people, so they can change colour when they are hit
var part_materials = []
var part_colors = []
# other things outside that get black in a fire: [material, colour]
var painted = []
var burned = 0.0
# the painted middle of every wheel: [number of the part, material, colour]
var discs = []
# wheels of the same size share one mesh
var wheel_meshes = {}
var wheel_count = 0
# [node, place]
var wheel_nodes = []
var ground_material = ShaderMaterial.new()
var body_materials = []
var organ_materials = []

var focus = Vector3(0, 1.2, 0)
var turn = Vector2(-0.25, 0.9)
var distance = 11.0
var close_up = false
# during a shot the camera goes closer to the hit and a bit to the side, until the player moves it
var follow = true
var seen_distance = 11.0
# show the whole tank, also when the picture gets another size
var fitted = true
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
	# more light from above than from the ground
	var sky = ProceduralSkyMaterial.new()
	sky.sky_top_color = Color("c3d2e2")
	sky.sky_horizon_color = Color("8f9aa6")
	sky.ground_horizon_color = Color("5b5a56")
	sky.ground_bottom_color = Color("2c2b29")
	environment.sky = Sky.new()
	environment.sky.sky_material = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	environment.ambient_light_energy = 0.5
	var world = WorldEnvironment.new()
	world.environment = environment
	viewport.add_child(world)
	# the sun, and a weak cold light from the other side
	for look in [[Vector3(-0.85, 0.55, 0), 0.68, Color("fff3e2")], [Vector3(-0.35, -2.4, 0), 0.2, Color("a9c4e6")]]:
		var light = DirectionalLight3D.new()
		light.rotation = look[0]
		light.light_energy = look[1]
		light.light_color = look[2]
		light.shadow_enabled = look[1] > 0.5
		light.shadow_blur = 1.5
		light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		light.directional_shadow_max_distance = 40
		viewport.add_child(light)
	ground_material.shader = preload("res://ui/ground.gdshader")
	# behind everything else that is see-through
	ground_material.render_priority = -10
	var plane = PlaneMesh.new()
	plane.size = Vector2(24, 24)
	add_mesh(viewport, plane, Transform3D.IDENTITY, ground_material).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	camera.fov = 35
	camera.near = 0.02
	camera.far = 200.0
	viewport.add_child(camera)
	viewport.add_child(model)
	viewport.add_child(effects)
	lines.material_override = line_material(true)
	viewport.add_child(lines)
	make_spare()
	viewport.add_child(spare)
	sign_text.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sign_text.no_depth_test = true
	sign_text.fixed_size = true
	sign_text.pixel_size = 0.0011
	sign_text.font_size = 30
	sign_text.outline_size = 10
	sign_text.render_priority = 20
	sign_text.outline_render_priority = 19
	sign_text.hide()
	viewport.add_child(sign_text)
	resized.connect(func():
		if fitted:
			look_at_all()
		redraw())

func _ready():
	place_camera()
	set_process(false)
	# draw it once, too small to see
	RenderingServer.frame_post_draw.connect(func(): spare.hide(), CONNECT_ONE_SHOT)

# only draw when something changed
func redraw():
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

# --- looking around ---

func place_camera():
	var seen = seen_from()
	seen_distance = seen[2]
	var spin = Basis.from_euler(Vector3(seen[0].x, seen[0].y, 0))
	camera.transform = Transform3D(spin, seen[1] + spin * Vector3(0, 0, seen_distance * further_away()))
	if armour_material != null and tank != null:
		show_window()
	draw_lines()
	redraw()

# where the camera is now: [angles, what it looks at, distance]
func seen_from():
	var share = follow_share()
	if share <= 0:
		return [turn, focus, distance]
	var path = result["path"][0]
	var way = (path[1] - path[0]).normalized()
	# look at the middle of what happens inside
	var place = (path[1] + way * (500 if opens(result) else 0)) / 1000
	return [turn + Vector2(-0.12, 0.62) * share, focus.lerp(place, share * 0.9), lerp(distance, min(distance, 5.2), share)]

# 0 is the normal place of the camera, 1 is close to the hit
func follow_share():
	if result == null or result["path"].is_empty() or not follow or close_up:
		return 0.0
	var last = INSIDE_END - 0.1 if result["exploded"] else shot_end(result) - 0.9
	return smoothstep(0.1, FLY_END + 0.35, time) * (1 - smoothstep(last, last + 0.9, time))

# the player moves the camera, so it stays where it is now
func stop_follow():
	if follow_share() > 0:
		var seen = seen_from()
		turn = seen[0]
		focus = seen[1]
		distance = seen[2]
		fitted = false
	follow = false

# or the turret flies out of the picture
func further_away():
	return 1 + 0.55 * smoothstep(-0.2, 0.5, since_blast()) if fitted else 1.0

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
	var top = 2.4
	for plate in tank["plates"]:
		for p in plate["points"]:
			back = min(back, p.x / 1000)
			front = max(front, p.x / 1000)
			top = max(top, p.y / 1000)
	for part in tank["parts"]:
		back = min(back, (part["center"].x - part["size"].x / 2) / 1000)
	for gun in tank["guns"]:
		# the gun sticks out at the front
		front = max(front, (gun["x"] + gun["length"]) / 1000)
	focus = Vector3((front + back) / 2, top / 2, 0)
	distance = max(max(4.5, front - back + 0.6) * 1.75 * size.y / max(size.x, 1.0), 8.3 * top / 2.4)
	fitted = true
	place_camera()

func look_at_person(number):
	focus = tank["crew"][number]["center"] / 1000
	distance = 2.6
	fitted = false
	set_close_up(true)
	place_camera()

# only show the people, or everything else is in the way
func set_close_up(on):
	close_up = on
	for group in groups:
		groups[group].visible = shown.get(group, true) and (group == "crew" or not on) and (on or is_seen(group))
	set_opacity(opacity)

# in normal mode the inside is behind the armour, only the dummies have nothing around them
func is_seen(group):
	return not solid or group in ["armour", "outside", "gun"] or tank["parts"].is_empty() or window_size() > 0

# did anything happen behind the armour
static func opens(result):
	return result != null and not result["path"].is_empty() and (result["perforated"] or result["spalled"])

# how wide the armour is open at this moment, in m
func window_size():
	if not solid or not opens(result) or tank["parts"].is_empty() or (result["exploded"] and time > INSIDE_END + 0.15):
		return 0.0
	return WINDOW * smoothstep(FLY_END + 0.1, FLY_END + 0.55, time)

func _gui_input(event):
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		if pressed_at != null and event.position.distance_to(pressed_at) > 5:
			pressed_at = null
		if pressed_at == null:
			stop_follow()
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
	stop_follow()
	distance = clamp(distance * factor, 0.8, 30.0)
	fitted = false
	place_camera()

# the shot comes from where you look
func aim_at(place):
	var direction = camera.project_ray_normal(place)
	var start = camera.project_ray_origin(place) * 1000 - direction * 12000
	aimed.emit(start, direction)

# the damage from before this shot, or null
func old_damage():
	return result["before"] if result != null else state

# seconds since the ammo exploded, below 0 is not yet
func since_blast():
	return blast_time(result, state, time)

static func blast_time(result, state, time):
	if result == null:
		return 100.0 if state != null and state["exploded"] else -100.0
	return time - INSIDE_END if result["exploded"] else -100.0

func show_aim(start, direction, new_state = null):
	aim_start = start
	aim_direction = direction
	state = new_state
	result = null
	stop_shot()
	show_damage()
	place_camera()

# --- making the model ---

func plain_material(color):
	var look = StandardMaterial3D.new()
	look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look.albedo_color = color
	look.cull_mode = BaseMaterial3D.CULL_DISABLED
	return look

func line_material(on_top):
	var look = plain_material(Color.WHITE)
	look.vertex_color_use_as_albedo = true
	# in front of everything, or you can't see it through the armour
	look.no_depth_test = on_top
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.render_priority = 10
	return look

func make_spare():
	var clear = ShaderMaterial.new()
	clear.shader = preload("res://ui/armour_clear.gdshader")
	for look in [line_material(true), line_material(false), flash_material(Color.WHITE), clear]:
		add_mesh(spare, box_mesh(Vector3.ONE), Transform3D.IDENTITY, look)
	for look in [spark_material(Color.WHITE), cloud_material(true), cloud_material(false)]:
		var many = MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.use_colors = true
		many.use_custom_data = true
		many.mesh = box_mesh(Vector3.ONE)
		many.instance_count = 1
		many.set_instance_transform(0, Transform3D.IDENTITY)
		var node = MultiMeshInstance3D.new()
		node.multimesh = many
		node.material_override = look
		spare.add_child(node)
	spare.position = focus
	spare.scale = Vector3.ONE * 0.0001

func make_material(color, alpha = 1.0, metallic = 0.0):
	var look = plain_material(color)
	look.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	look.metallic = metallic
	look.metallic_specular = 0.2
	look.roughness = 0.55 if metallic > 0 else 0.85
	set_alpha(look, alpha)
	return look

func make_painted(color):
	painted.append([make_material(color), color])
	return painted[-1][0]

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
	state = null
	aim_start = null
	stop_shot()
	build()
	look_at_all()

func build():
	for child in model.get_children():
		model.remove_child(child)
		child.queue_free()
	groups = {}
	lifted = {}
	tracks = []
	part_materials = []
	part_colors = []
	painted = []
	discs = []
	wheel_meshes = {}
	wheel_count = 0
	wheel_nodes = []
	body_materials = []
	organ_materials = []
	if tank == null:
		return
	look = Looks.get_look(tank)
	for group in ["armour", "outside", "gun", "engine", "fuel", "ammo", "electronics", "crew"]:
		groups[group] = Node3D.new()
		model.add_child(groups[group])
		lifted[group] = Node3D.new()
		groups[group].add_child(lifted[group])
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
	show_damage()

static func get_paint(tank):
	return Looks.get_look(tank)["paint"] if Looks.TANKS.has(tank.get("id", "")) else Color("6d7480")

# everything that belongs to the turret goes to the part that can fly away
func parent_for(group, thing):
	return lifted[group] if thing["where"] == "turret" else groups[group]

func add_armour():
	armour_material = ShaderMaterial.new()
	armour_material.set_shader_parameter("paint", get_paint(tank))
	set_camo(armour_material)
	var turret = tank["plates"].filter(func(plate): return plate["where"] == "turret")
	add_plates(tank["plates"].filter(func(plate): return plate["where"] != "turret"), groups["armour"])
	add_plates(turret, lifted["armour"])
	add_details()
	turret_box = AABB()
	for plate in turret:
		for p in plate["points"]:
			turret_box = AABB(p / 1000, Vector3.ZERO) if turret_box.size == Vector3.ZERO and turret_box.position == Vector3.ZERO else turret_box.expand(p / 1000)

func add_plates(plates, parent):
	if plates.is_empty():
		return
	var tool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings = cast_rings(plates)
	for plate in plates:
		if plate["name"] == "Gun shield" and Details.shield_hidden(look) and not tank["parts"].is_empty():
			continue
		# the outside of a cast turret is drawn round
		var rounded = plate["cast"] and rings.size() > 1 and plate["name"].begins_with("Turret")
		if plate["name"] == "Turret roof" and rings.size() > 1:
			rounded = true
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
		if is_convex(flat):
			# triangles from the middle to every edge, so the shader knows how far away the edge is
			var middle = middle_of(points)
			for i in range(points.size()):
				var a = points[i - 1]
				var b = points[i]
				if a.distance_to(b) < 1:
					continue
				var far = (middle - a).cross((b - a).normalized()).length() / 1000
				if not rounded:
					add_triangle(tool, [middle, a, b], n, [Vector2(far, 1), Vector2(0, 1), Vector2(0, 1)])
				add_triangle(tool, [middle + inward, a + inward, b + inward], -n)
		else:
			for i in range(0, corners.size(), 3):
				var triangle = [points[corners[i]], points[corners[i + 1]], points[corners[i + 2]]]
				if not rounded:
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
	add_mesh(parent, tool.commit(), Transform3D.IDENTITY, armour_material)
	if rings.size() > 1:
		var all = Shapes.new()
		all.add(Shapes.cast(rings), Transform3D.IDENTITY, Color.WHITE)
		add_mesh(parent, all.commit(), Transform3D.IDENTITY, armour_material)
	for plate in plates:
		if plate["name"] == "Gun shield" and not (Details.shield_hidden(look) and not tank["parts"].is_empty()):
			# fill the space between the shield and the turret
			var box = AABB(plate["points"][0] / 1000, Vector3.ZERO)
			for p in plate["points"]:
				box = box.expand(p / 1000)
			var size = Vector3(0.4, box.size.y * 0.96, box.size.z * 0.96)
			# the hole needs the place in the tank, not in this box
			var filling = SurfaceTool.new()
			filling.append_from(box_mesh(size), 0, Transform3D(Basis.IDENTITY, box.get_center() - Vector3(0.21, 0, 0)))
			add_mesh(parent, filling.commit(), Transform3D.IDENTITY, armour_material)

static func middle_of(points):
	var middle = Vector3.ZERO
	for p in points:
		middle += p / points.size()
	return middle

static func is_convex(flat):
	var way = 0.0
	for i in range(flat.size()):
		var turn = (flat[i - 1] - flat[i - 2]).cross(flat[i] - flat[i - 1])
		if abs(turn) < 1:
			continue
		if way * turn < 0:
			return false
		way = turn
	return true

# the corners of a cast turret at every height, from the bottom to the top, in m. Empty for a welded one
static func cast_rings(plates):
	var walls = plates.filter(func(plate): return plate["cast"] and plate["name"].begins_with("Turret"))
	var count = 0
	while count < walls.size() and is_equal_approx(walls[count]["points"][0].y, walls[0]["points"][0].y):
		count += 1
	if count < 8 or walls.size() % count != 0:
		return []
	var rings = []
	for level in range(walls.size() / count):
		rings.append(range(count).map(func(i): return walls[level * count + i]["points"][0] / 1000))
	rings.append(range(count).map(func(i): return walls[walls.size() - count + i]["points"][3] / 1000))
	return rings

func set_camo(material):
	var camo = look["camo"]
	material.set_shader_parameter("camo", 0 if camo == null else ["", "spots", "soft", "stripes", "pixels", "angles"].find(camo[0]))
	if camo != null:
		material.set_shader_parameter("camo_a", camo[1])
		material.set_shader_parameter("camo_b", camo[2])
		material.set_shader_parameter("camo_size", camo[3])

# everything small on the armour, see tank_details.gd
func add_details():
	var details = Details.make(tank)
	for where in ["hull", "turret"]:
		var mesh = Shapes.from_details(details, where)
		if mesh.get_surface_count() > 0:
			add_mesh(lifted["armour"] if where == "turret" else groups["armour"], mesh, Transform3D.IDENTITY, armour_material)

func add_triangle(tool, points, normal, edges = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]):
	# the corners have to go clockwise when you look at the outside
	var side = (points[1] - points[0]).cross(points[2] - points[0])
	for i in ([0, 2, 1] if side.dot(normal) > 0 else [0, 1, 2]):
		tool.set_normal(normal)
		tool.set_uv2(edges[i])
		tool.add_vertex(points[i] / 1000)

static func part_group(part):
	return "outside" if part["outside"] and part["kind"] != "gun" else KIND_GROUPS[part["kind"]]

static func part_color(tank, part):
	var color = KIND_COLORS[part["kind"]]
	if part["outside"] and part["kind"] in ["gun", "fuel"]:
		return get_paint(tank).darkened(0.12)
	return color.darkened(0.5) if part["outside"] and part["kind"] == "electronics" else color

# broken is from 0 to 1
static func hit_color(color, broken):
	return color.lerp(HIT_COLOR, 0.0 if broken <= 0 else 0.35 + 0.55 * broken)

func add_part(part):
	var kind = part["kind"]
	var group = parent_for(part_group(part), part)
	var material = make_material(part_color(tank, part), 0.55 if kind == "fuel" and not part["outside"] else 1.0, 0.3 if kind in ["engine", "gears", "gun", "wheel"] else 0.0)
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
		if kind == "wheel":
			add_wheel(group, part, material)
		elif kind == "gun":
			var gun = gun_of(part)
			var long = gun["length"] / 1000
			var all = Shapes.new()
			all.add(Shapes.barrel(look["barrel"], gun["calibre"] / 1000.0, abs(long)), Transform3D.IDENTITY, Color.WHITE)
			add_mesh(group, all.commit(), along(Vector3(sign(long), 0, 0), Vector3(gun["x"], gun["y"], gun["z"]) / 1000), material)
		else:
			add_mesh(group, tube_mesh(length, part["radius"] / 1000), along(way, center), material)
		return
	if kind == "ammo":
		add_rounds(group, center, size, material)
	elif kind == "engine" and part["name"] == "Engine":
		add_engine(group, center, size, material)
	else:
		add_mesh(group, box_mesh(size), Transform3D(Basis.IDENTITY, center), material)
		if kind == "electronics" and not part["outside"]:
			# a small light so it looks like a device
			var light = make_material(Color("b8ffe6"))
			light.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			add_mesh(group, box_mesh(Vector3(size.x * 1.02, size.y * 0.25, size.z * 0.5)), Transform3D(Basis.IDENTITY, center + Vector3(0, size.y * 0.15, 0)), light)

# the gun that this barrel belongs to
func gun_of(part):
	var best = tank["guns"][0]
	for gun in tank["guns"]:
		if (Vector3(gun["x"] + gun["length"] / 2.0, gun["y"], gun["z"]) - part["center"]).length() < (Vector3(best["x"] + best["length"] / 2.0, best["y"], best["z"]) - part["center"]).length():
			best = gun
	return best

func add_wheel(group, part, material):
	var side = sign(part["center"].z)
	var kind = look["wheel"]
	if "drive" in part["name"]:
		kind = "drive"
	elif "guide" in part["name"]:
		kind = "guide"
	var center = part["center"] / 1000
	var width = part["size"].z / 1000 * 1.15
	if look["overlap"] and not kind in ["drive", "guide"]:
		# every second wheel is further outside
		wheel_count += 1
		center.z += side * width * (0.27 if wheel_count % 2 else -0.27)
		width *= 0.5
	var key = [kind, part["radius"], width]
	if not wheel_meshes.has(key):
		wheel_meshes[key] = Shapes.wheel(kind, part["radius"] / 1000, width)
	var node = add_mesh(group, wheel_meshes[key], along(Vector3(0, 0, side), center), null)
	# rubber outside, painted inside
	var color = get_paint(tank).darkened(0.08)
	discs.append([part_materials.size() - 1, make_material(color), color])
	wheel_nodes.append([node, center])
	var surfaces = node.mesh.get_surface_count()
	if surfaces > 1:
		node.set_surface_override_material(0, material)
	# a steel wheel is all painted
	node.set_surface_override_material(surfaces - 1, discs[-1][1])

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
	return node

static func main_calibre(tank):
	var biggest = 20.0
	for gun in tank["guns"]:
		biggest = max(biggest, gun["calibre"])
	return biggest / 1000

# fill the box with rounds that lie along its longest side
func add_rounds(group, center, size, material):
	var longest = size.max_axis_index()
	var others = [0, 1, 2].filter(func(axis): return axis != longest)
	var thick = clamp(main_calibre(tank) * 1.25, 0.05, min(size[others[0]], size[others[1]]))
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
	var thick = main_calibre(tank)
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

# how far the upper part of the track hangs down at every place
func hang(outline):
	var top = outline.map(func(p): return p.y).max()
	var ends = outline.filter(func(p): return p.y > top - 0.02).map(func(p): return p.x)
	var wheels = tank["parts"].filter(func(part): return part["kind"] == "wheel" and not "drive" in part["name"] and not "guide" in part["name"] and part["center"].z > 0)
	var room = 0.0
	if not wheels.is_empty():
		room = top - (wheels[0]["center"].y + wheels[0]["radius"]) / 1000 - 0.05
	var rollers = look["rollers"]
	return func(x):
		var share = clamp((x - ends.min()) / max(ends.max() - ends.min(), 0.001), 0.0, 1.0)
		if rollers > 0:
			# only a bit between the small wheels
			return 0.018 * abs(sin(PI * share * rollers))
		return clamp(room, 0.0, 0.13) * sqrt(sin(PI * share)) if room < 0.4 else 0.0

func add_track(belt):
	var outline = []
	for p in belt["outline"]:
		outline.append(Vector3(p[0], p[1] + 25, belt["z"]) / 1000)
	var sag = hang(outline)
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
			var p = a + way * left
			if way.x < -0.9:
				p.y -= sag.call(p.x)
			places.append(Transform3D(spin, p))
			left += link
		left -= length
	var material = make_material(KIND_COLORS["track"])
	material.set_meta("side", belt["z"])
	var node = add_many(groups["outside"], Shapes.link(link, belt["width"] / 1000, look["barrel"] == "sleeve"), places, material)
	tracks.append({"links": node.multimesh, "places": places, "z": belt["z"]})
	# colour it together with the invisible track parts
	for i in range(tank["parts"].size()):
		var part = tank["parts"][i]
		if part["kind"] == "track" and part["center"].z * belt["z"] > 0:
			part_materials[i] = material

func add_gun_extras(gun):
	var material = make_painted(get_paint(tank).darkened(0.2))
	var d = gun["calibre"] / 1000
	var start = Vector3(gun["x"], gun["y"], gun["z"]) / 1000
	var length = gun["length"] / 1000
	var group = parent_for("gun", gun)
	var end = along(Vector3(sign(length), 0, 0), start + Vector3(length, 0, 0))
	if gun["brake"]:
		var node = add_mesh(group, Shapes.muzzle(look["muzzle"], d), end, material)
		material.vertex_color_use_as_albedo = false
		node.material_override = material
	# the opening at the end
	add_mesh(group, tube_mesh(0.012, d * 0.5), end.translated_local(Vector3(0, d * 1.42 if gun["brake"] else 0.0, 0)), make_material(Color("0b0c0d")))
	if gun["evacuator"]:
		# keeps the smoke out of the turret
		var all = Shapes.new()
		var long = d * 5
		all.add(Shapes.turned([[d * 0.9, -long * 0.62], [d * 1.35, -long * 0.45], [d * 1.35, long * 0.45], [d * 0.9, long * 0.62]], 20), Transform3D.IDENTITY, Color.WHITE)
		var share = min(gun["evacuator"], 1 - long * 0.62 / abs(length))
		add_mesh(group, all.commit(), along(Vector3(sign(length), 0, 0), start + Vector3(length * share, 0, 0)), material)

static func organ_color(shape):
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
			node = add_mesh(parent_for("crew", person), ball, Transform3D(spin * Basis.from_scale(shape["size"] / 500), shape["center"] / 1000), material)
		else:
			var mesh = CapsuleMesh.new()
			mesh.radius = shape["radius"] / 1000
			mesh.height = (shape["b"] - shape["a"]).length() / 1000 + 2 * mesh.radius
			mesh.radial_segments = 14
			mesh.rings = 4
			node = add_mesh(parent_for("crew", person), mesh, along(shape["b"] - shape["a"], (shape["a"] + shape["b"]) / 2000), material)
		if shape["organ"]:
			# in front of the see-through body and armour
			node.sorting_offset = 1.0
	organ_materials.append(organs)

# --- showing and hiding ---

func set_shown(group, on):
	shown[group] = on
	set_close_up(false)
	redraw()

func set_solid(on):
	solid = on
	if tank != null:
		set_close_up(false)
		show_damage()
		draw_lines()
	redraw()

# 1 is normal armour, 0 is invisible, only for the X-ray mode
func set_opacity(new_value):
	opacity = new_value
	if tank == null:
		return
	var value = 1.0 if solid else opacity
	armour_material.shader = preload("res://ui/armour.gdshader") if value > 0.99 else preload("res://ui/armour_clear.gdshader")
	armour_material.set_shader_parameter("paint", Color(get_paint(tank), value))
	groups["armour"].visible = value > 0.01 and not close_up
	for i in range(tank["parts"].size()):
		if tank["parts"][i]["kind"] in ["track", "wheel"]:
			# or they hide what is behind them
			set_alpha(part_materials[i], clamp(value * 1.6, 0.12, 1.0))
	for row in discs:
		set_alpha(row[1], clamp(value * 1.6, 0.12, 1.0))
	redraw()

# --- the shot ---

# the same functions as in shot_view.gd

func get_length():
	return shot_end(result)

func can_play():
	return result != null

func show_shot(new_result):
	result = new_result
	luck = randi()
	restart()

func restart():
	follow = true
	paused = false
	set_time(0.0)

# go to any moment, back or forward
func set_time(new_time):
	if not can_play():
		return
	stop_shot()
	time = clamp(new_time, 0.0, get_length())
	playing = time < get_length()
	if playing:
		start_between(-1.0, time, true)
	show_damage()
	move_effects()
	place_camera()
	set_process(playing)

func set_paused(on):
	paused = on
	set_speeds()
	set_process(playing)

# a shot that is not over goes on with the new speed, one that is over is shown again
func set_slow(times):
	slow = float(times)
	set_speeds()
	if can_play() and time >= get_length():
		restart()

func stop_shot():
	playing = false
	set_process(false)
	# right away, or new smoke in the same frame would not be drawn
	for child in effects.get_children():
		child.free()

# go to the end right away
func finish_shot():
	set_time(get_length())

func _process(delta):
	if not playing:
		return
	if paused:
		# once more, for the smoke
		redraw()
		set_process(false)
		return
	var before = time
	time = min(time + delta / slow, get_length())
	start_between(before, time, false)
	show_damage()
	move_effects()
	place_camera()
	if time >= get_length():
		stop_shot()

# the smoke and sparks that start between two moments
# after a jump they have to look like they started long ago
func start_between(before, now, jump):
	for row in [[FLY_END, start_sparks], [burst_time(result), start_burst], [INSIDE_END, start_effects]]:
		if row[0] == null or before >= row[0] or now < row[0]:
			continue
		row[1].call()
		# Godot starts them as soon as they are added, so everything has to be ready before
		for particles in waiting:
			effects.add_child(particles)
			if jump and now > row[0]:
				particles.request_particles_process(now - row[0])
		waiting = []
	set_speeds()

func set_speeds():
	for child in effects.get_children():
		if child is CPUParticles3D:
			child.speed_scale = 0.0 if paused else 1 / slow

# --- what is broken at this moment ---

func show_damage():
	if tank == null:
		return
	var places = []
	var ways = []
	var heats = []
	for row in open_holes(tank, result, state, time):
		var hole = row[0]
		var plate = tank["plates"][hole["plate"]]
		var depth = plate["mm"] / max(0.09, abs(plate["normal"].dot(hole["way"]))) * hole["share"] / 1000
		var place = hole["place"] / 1000
		places.append(Vector4(place.x, place.y, place.z, hole_radius(hole["radius"])))
		# a bit deeper when it is open, or the back would still be closed
		ways.append(Vector4(hole["way"].x, hole["way"].y, hole["way"].z, depth + (0.05 if hole["share"] > 0.99 else 0.0)))
		heats.append(row[1])
	armour_material.set_shader_parameter("hole_count", places.size())
	places.resize(MOST_HOLES)
	ways.resize(MOST_HOLES)
	heats.resize(MOST_HOLES)
	armour_material.set_shader_parameter("hole_places", PackedVector4Array(places.map(func(p): return p if p != null else Vector4.ZERO)))
	armour_material.set_shader_parameter("hole_ways", PackedVector4Array(ways.map(func(p): return p if p != null else Vector4.ZERO)))
	armour_material.set_shader_parameter("hole_heats", PackedFloat32Array(heats.map(func(p): return p if p != null else 0.0)))
	show_window()
	burned = burned_now()
	armour_material.set_shader_parameter("burned", burned)
	ground_material.set_shader_parameter("burned", burned)
	color_everything()
	var place = turret_place(turret_box, since_blast())
	for group in lifted:
		lifted[group].transform = place
	for track in tracks:
		drop_links(track)

# open the armour between the camera and the shot
func show_window():
	var size = window_size()
	armour_material.set_shader_parameter("window", size)
	if size > 0:
		var path = result["path"]
		var way = (path[0][1] - path[0][0]).normalized()
		var from = path[0][1]
		var long = 900.0
		if path.size() > 1:
			long = clamp((path[1][1] - from).dot(way), 500.0, 1900.0)
		armour_material.set_shader_parameter("window_from", from / 1000)
		armour_material.set_shader_parameter("window_to", (from + way * long) / 1000)
		armour_material.set_shader_parameter("eye", camera.position)
	if not close_up:
		for group in groups:
			groups[group].visible = shown.get(group, true) and is_seen(group) and (group != "armour" or solid or opacity > 0.01)
	# a wheel in front of the opening would hide everything
	for row in wheel_nodes:
		row[0].visible = size <= 0 or not hides_window(row[1])

func hides_window(place):
	var path = result["path"][0]
	var way = (path[1] - path[0]).normalized()
	var look_way = (place - camera.position).normalized()
	for far in [0.2, 0.6, 1.0]:
		var inside = path[1] / 1000 + way * far
		var along_look = (inside - camera.position).dot(look_way)
		if (camera.position + look_way * along_look).distance_to(inside) < WINDOW and camera.position.distance_to(place) < along_look:
			return true
	return false

# all holes that are there at this moment, the newest last: [hole, how hot it is]
static func open_holes(_tank, result, state, time):
	var old = result["before"] if result != null else state
	var rows = []
	for hole in (old["holes"] if old != null else []):
		rows.append([hole, 0.0])
	if result != null and not result["path"].is_empty():
		var way = (result["path"][0][1] - result["path"][0][0]).normalized()
		for hole in result["holes"].slice(rows.size()):
			# the path starts 1.5 m in front of the tank
			var far = (hole["place"] - result["path"][0][0]).dot(way) - 1500
			var begin = FLY_END if far <= result["depth_mm"] + 20 else INSIDE_END
			if time >= begin:
				rows.append([hole, 1.2 * exp(-(time - begin) * 0.75)])
	return rows.slice(-MOST_HOLES)

# 0 is clean paint, 1 is all black
func burned_now():
	var old = old_damage()
	var before = 0.0
	if old != null:
		before = 0.92 if old["exploded"] else 0.45 if old["fire"] else 0.0
	var since = time - INSIDE_END
	if result == null or since <= 0:
		return before
	if result["exploded"]:
		return lerp(before, 0.92, smoothstep(0.0, 0.5, since))
	return lerp(before, 0.45, smoothstep(0.0, 4.0, since)) if result["fire"] else before

# half of the width of the hole in metres, very small ones would not be visible
static func hole_radius(mm):
	return clamp(mm / 1000, 0.022, 0.12)

# how long the turret is in the air, in seconds
const TURRET_FLIGHT = 2.0

# when the ammo explodes the turret flies up, turns over and lands next to the tank
static func turret_place(box, since):
	if since <= 0 or box.size.y < 0.05:
		return Transform3D.IDENTITY
	var share = clamp(since / TURRET_FLIGHT, 0.0, 1.0)
	var center = box.get_center()
	# it ends upside down on its roof
	var land = Vector3(center.x - 1.2, box.size.y / 2, center.z + box.size.z / 2 + 2.6)
	var middle = center.lerp(land, share) + Vector3(0, 10.0 * share * (1 - share), 0)
	var turn = Basis(Vector3.RIGHT, PI * share) * Basis(Vector3.UP, 0.5 * share)
	return Transform3D(turn, middle - turn * center)

# the links next to a hit fall on the ground
func drop_links(track):
	var hits = []
	var old = old_damage()
	var count = 0
	if old != null:
		count = old["breaks"].size()
		for hit in old["breaks"]:
			hits.append([hit, 1.0])
	if result != null and time >= FLY_END:
		for hit in result["breaks"].slice(count):
			hits.append([hit, clamp((time - FLY_END) / 0.6, 0.0, 1.0)])
	hits = hits.filter(func(row): return tank["parts"][row[0]["part"]]["center"].z * track["z"] > 0)
	if hits.is_empty() and not track.get("dropped", false):
		return
	track["dropped"] = not hits.is_empty()
	for i in range(track["places"].size()):
		var link = track["places"][i]
		var fall = 0.0
		for row in hits:
			var place = row[0]["place"] / 1000
			if Vector2(link.origin.x - place.x, link.origin.y - place.y).length() < 0.75:
				fall = max(fall, row[1])
		if fall > 0:
			var chance = fposmod(sin(i * 12.9) * 437.5, 1.0)
			link = Transform3D(link.basis.rotated(Vector3(0, 0, 1), (chance - 0.5) * 2.5 * fall),
					link.origin.lerp(Vector3(link.origin.x + (chance - 0.5) * 0.7, 0.03 + 0.05 * chance, link.origin.z + sign(track["z"]) * chance * 0.6), fall * fall))
		track["links"].set_instance_transform(i, link)

func color_everything():
	if tank == null:
		return
	# what is broken now
	var now = result if result != null and time >= INSIDE_END else old_damage()
	for i in range(part_materials.size()):
		var material = part_materials[i]
		var alpha = material.albedo_color.a
		var broken = now["parts"][i] if now != null else 0.0
		if tank["parts"][i]["kind"] == "track" and now != null:
			# all pieces of this track have the same material
			for j in range(part_materials.size()):
				if part_materials[j] == material:
					broken = max(broken, now["parts"][j])
		# from the outside broken things are black, in the X-ray picture they are red
		var color = part_colors[i]
		if solid and tank["parts"][i]["kind"] == "electronics" and tank["parts"][i]["outside"]:
			# sights are painted too, they are only green in the X-ray picture
			color = get_paint(tank).darkened(0.45)
		# and so is everything behind the opening in the armour
		material.albedo_color = color.darkened(max(0.6 * broken, 0.88 * burned)) if solid and tank["parts"][i]["outside"] else hit_color(color, broken)
		material.albedo_color.a = alpha
	for row in discs:
		var alpha = row[1].albedo_color.a
		var broken = now["parts"][row[0]] if now != null else 0.0
		row[1].albedo_color = Color(row[2].darkened(max(0.5 * broken, 0.88 * burned)) if solid else hit_color(row[2], broken), alpha)
	for row in painted:
		row[0].albedo_color = row[1].darkened(0.88 * burned if solid else 0.0)
	for i in range(body_materials.size()):
		body_materials[i].albedo_color = Color(STATE_COLORS[now["crew"][i] if now != null else 0], 0.3)
		var shapes = tank["crew"][i]["shapes"]
		for j in range(shapes.size()):
			if shapes[j]["organ"]:
				organ_materials[i][j].albedo_color = HIT_COLOR if now != null and now["hurt"][i].has(j) else organ_color(shapes[j])

# a thin strip that always looks at the camera
func add_strip(tool, a, b, width, color):
	if a.distance_to(b) < 0.001:
		return
	var look = camera.position - (a + b) / 2
	var side = (b - a).cross(look).normalized() * width / 2
	tool.set_color(color)
	for p in [a - side, a + side, b + side, a - side, b + side, b - side]:
		tool.add_vertex(p)

func draw_lines():
	var tool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var thin = seen_distance * 0.0018
	var inside_seen = not solid or window_size() > 0
	show_sign()
	if result != null and not result["path"].is_empty():
		var path = result["path"]
		var a = path[0][0] / 1000
		var b = path[0][1] / 1000
		var share = clamp(time / FLY_END, 0.0, 1.0)
		if solid:
			# only the shell with a short trail
			if share < 1:
				add_strip(tool, a.lerp(b, max(0.0, share - 0.35)), a.lerp(b, share), thin * 3, Color("ffd27a"))
		else:
			add_strip(tool, a, a.lerp(b, share), thin * 3, Color("ffd27a"))
		if time > FLY_END and inside_seen:
			var inside = clamp((time - FLY_END) / (INSIDE_END - FLY_END), 0.0, 1.0)
			var fragments = result["fragments"]
			# not so bright after a while, or they hide what they hit
			var color = Color(Color("ff9b4a"), 1 - 0.55 * smoothstep(INSIDE_END, INSIDE_END + 1.2, time))
			for f in fragments:
				add_strip(tool, f[0] / 1000, (f[0] / 1000).lerp(f[1] / 1000, inside), thin, color)
			if path.size() > 1:
				add_strip(tool, path[1][0] / 1000, (path[1][0] / 1000).lerp(path[1][1] / 1000, inside), thin * 3, Color("fff0c0"))
		if time > FLY_END and not (result["exploded"] and time > INSIDE_END):
			draw_hit(tool, b, (b - a).normalized(), thin)
	elif aim_start != null:
		var place = aim_point(tank, aim_start, aim_direction) / 1000
		add_strip(tool, place - aim_direction * 1.6, place, thin * 2, Look.ACCENT)
		for turned in [camera.transform.basis.x, camera.transform.basis.y]:
			var arm = thin * 9
			add_strip(tool, place - turned * arm, place + turned * arm, thin * 1.5, Color.WHITE)
	lines.mesh = tool.commit()

# a ring around the hit, and the way of a shell that bounces off
func draw_hit(tool, place, way, thin):
	var since = time - FLY_END
	var color = sign_color(result)
	# it starts big, so you see where to look
	var radius = lerp(0.75, 0.17, smoothstep(0.0, 0.35, since))
	var last = null
	for i in range(37):
		var angle = TAU * i / 36
		var p = place + (camera.transform.basis.x * cos(angle) + camera.transform.basis.y * sin(angle)) * radius
		if last != null:
			add_strip(tool, last, p, thin * 1.6, Color(color, 0.9))
		last = p
	if result["ricochet"] and not result["perforated"]:
		var n = null
		for plate in tank["plates"]:
			if plate["name"] == result["plate"] and abs(plate["normal"].dot(place * 1000 - plate["points"][0])) < 5:
				n = plate["normal"]
		if n != null:
			var off = (way - n * way.dot(n) * 1.7).normalized()
			var far = smoothstep(0.0, 0.7, since) * 3.5
			add_strip(tool, place + off * max(0.0, far - 1.6), place + off * far, thin * 2.5, Color("ffd27a"))

static func sign_color(result):
	return Look.ACCENT if opens(result) else Look.STOPPED

static func sign_words(result):
	if result["missed"]:
		return "Only hit something outside"
	if result["perforated"]:
		return "Went through"
	if result["spalled"]:
		return "Broke pieces off inside"
	if result["burst"] != null:
		return "Exploded outside"
	return "Bounced off" if result["ricochet"] else "Stopped"

func show_sign():
	sign_text.visible = result != null and not result["path"].is_empty() and time > FLY_END + 0.15 and not close_up and not result["exploded"]
	if sign_text.visible:
		sign_text.text = sign_words(result)
		sign_text.modulate = sign_color(result).lightened(0.25)
		# always above the ring
		sign_text.position = result["path"][0][1] / 1000 + camera.transform.basis.y * (0.26 + seen_distance * 0.03)

# the first thing on the way
static func aim_point(tank, start, direction):
	for f in Rays.trace(tank, start, direction):
		if f[2] == "plate" or (f[2] == "part" and tank["parts"][f[3]]["outside"]):
			return start + direction * f[0]
	return start + direction * 12000

static func shot_end(result):
	return FIRE_END if result["fire"] or result["exploded"] or result["ammo_burned"] else SHOT_END

# where the ammo or fuel burns, or null
static func fire_place(tank, result):
	var place = null
	for i in range(tank["parts"].size()):
		if result["parts"][i] > 0:
			var kind = tank["parts"][i]["kind"]
			if (kind == "ammo" and (result["exploded"] or result["ammo_burned"])) or (kind == "fuel" and result["fire"]):
				place = tank["parts"][i]["center"]
	return place

# when the explosive goes off, or null
static func burst_time(result):
	if result == null or result["burst"] == null:
		return null
	if not result["burst"]["inside"]:
		return FLY_END
	# a broken shell goes off right behind the armour
	return INSIDE_END - 0.05 if result["first_piece"] < 1000000 else ARMOUR_END

# how wide the flash is in mm
static func burst_size(burst):
	return 1500.0 * pow(burst["tnt_kg"], 1 / 3.0)

func start_burst():
	var burst = result["burst"]
	# from the outside you can't see what happens inside
	if burst["inside"] and solid:
		return
	var place = burst["place"] / 1000
	var big = burst_size(burst) / 1000
	add_flash(place, Color("ffc978")).set_meta("burst", big)
	if burst["inside"]:
		return
	var way = (result["path"][0][0] - result["path"][0][1]).normalized()
	for look in [[[Color(0.3, 0.26, 0.22, 0.0), Color(0.24, 0.21, 0.19, 0.6), Color(0.3, 0.28, 0.26, 0.35), Color(0.35, 0.34, 0.33, 0.0)], 2.4, 0.3, 26, false, 1.6],
			[[Color(1.0, 0.85, 0.5, 0.0), Color(1.0, 0.6, 0.2, 0.7), Color(0.9, 0.25, 0.05, 0.3), Color(0.3, 0.04, 0.0, 0.0)], 0.45, 0.22, 22, true, 3.0]]:
		var cloud = make_particles(Color.WHITE, look[1], look[2] * big, look[3])
		make_soft(cloud, look[0], look[2] * big, look[4])
		cloud.one_shot = true
		cloud.explosiveness = 0.95
		cloud.direction = way + Vector3(0, 0.3, 0)
		cloud.spread = 80
		cloud.gravity = Vector3(0, 0.5, 0)
		cloud.initial_velocity_min = 0.2 * look[5] * big
		cloud.initial_velocity_max = look[5] * big
		cloud.position = place

func start_effects():
	var place = fire_place(tank, result)
	if place == null:
		return
	place /= 1000
	if result["exploded"]:
		add_flash(place, Color("ffb347")).set_meta("flash", true)
	if solid:
		# you can only see what comes out at the top
		place.y = max(place.y, turret_box.end.y if turret_box.size.y > 0 and not result["exploded"] else 1.6)
	# much more when everything explodes
	var big = 2.2 if result["exploded"] else 1.0
	# smoke first, the flames are drawn on top of it
	var smoke_colors = [Color(0.35, 0.2, 0.1, 0.0), Color(0.13, 0.12, 0.12, 0.6), Color(0.2, 0.2, 0.21, 0.35), Color(0.25, 0.25, 0.26, 0.0)]
	var fire_colors = [Color(1.0, 0.8, 0.45, 0.0), Color(1.0, 0.62, 0.2, 0.55), Color(0.9, 0.25, 0.05, 0.35), Color(0.3, 0.04, 0.0, 0.0)]
	for look in [[smoke_colors, 2.8, 0.75, 60, false], [fire_colors, 0.95, 0.42, 90, true]]:
		var smoke = make_particles(Color.WHITE, look[1], look[2] * sqrt(big), int(look[3] * big))
		make_soft(smoke, look[0], look[2] * sqrt(big), look[4])
		smoke.direction = Vector3.UP
		smoke.spread = 25
		smoke.gravity = Vector3(0, 1.5, 0)
		smoke.initial_velocity_min = 0.8
		smoke.initial_velocity_max = 2.4 * big
		smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		smoke.emission_sphere_radius = 0.35 * big
		smoke.position = place
	if result["exploded"]:
		# pieces of everything
		var pieces = make_particles(Color("ffb35c"), 1.8, 0.045, 140)
		pieces.one_shot = true
		pieces.explosiveness = 1.0
		pieces.direction = Vector3.UP
		pieces.spread = 80
		pieces.gravity = Vector3(0, -9.8, 0)
		pieces.initial_velocity_min = 3.0
		pieces.initial_velocity_max = 13.0
		pieces.position = place

# a glow that always faces you and shines over everything
func flash_material(color):
	var look = plain_material(color)
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	look.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	look.billboard_keep_scale = true
	look.no_depth_test = true
	look.albedo_texture = soft_circle()
	return look

func add_flash(place, color):
	var mesh = QuadMesh.new()
	mesh.size = Vector2.ONE * 1.4
	return add_mesh(effects, mesh, Transform3D(Basis.IDENTITY, place), flash_material(color))

func spark_material(color):
	var look = plain_material(color)
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return look

# light clouds get brighter on top of each other
func cloud_material(light):
	var look = plain_material(Color.WHITE)
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.vertex_color_use_as_albedo = true
	look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	# particles that did not start yet have no size, without this they would be big black circles
	look.billboard_keep_scale = true
	look.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if light else BaseMaterial3D.BLEND_MODE_MIX
	look.render_priority = 1 if light else 0
	look.albedo_texture = soft_circle()
	return look

# round clouds without an edge that change their colour
func make_soft(particles, colors, radius, light):
	var mesh = QuadMesh.new()
	mesh.size = Vector2.ONE * radius * 2
	mesh.material = cloud_material(light)
	particles.mesh = mesh
	var ramp = Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.15, 0.55, 1.0])
	ramp.colors = PackedColorArray(colors)
	particles.color_ramp = ramp

static var circle = null

static func soft_circle():
	if circle != null:
		return circle
	var gradient = Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.6), Color(1, 1, 1, 0)])
	var texture = GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 64
	texture.height = 64
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	circle = texture
	return texture

# starts in start_between(), everything else can be changed before
func make_particles(color, lifetime, radius, amount):
	var particles = CPUParticles3D.new()
	var mesh = SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2
	mesh.radial_segments = 8
	mesh.rings = 4
	mesh.material = spark_material(color)
	particles.mesh = mesh
	particles.amount = amount
	particles.lifetime = lifetime
	particles.scale_amount_min = 0.4
	particles.scale_amount_max = 1.2
	# the same ones every time this shot is shown
	particles.use_fixed_seed = true
	particles.seed = luck + effects.get_child_count() + waiting.size()
	waiting.append(particles)
	return particles

# where the shell hits the armour
func start_sparks():
	if result["path"].is_empty():
		return
	var place = result["path"][0][1] / 1000
	var way = (result["path"][0][1] - result["path"][0][0]).normalized()
	for look in [[Color("ffe2a0"), 0.55, 0.012, 90, 9.0], [Color("ff8a2b"), 0.9, 0.02, 40, 5.0], [Color(0.5, 0.48, 0.45, 0.4), 1.3, 0.16, 14, 1.2]]:
		var sparks = make_particles(look[0], look[1], look[2], look[3])
		sparks.one_shot = true
		sparks.explosiveness = 0.95
		sparks.direction = -way + Vector3(0, 0.25, 0)
		sparks.spread = 55
		sparks.gravity = Vector3(0, -6.0 if look[4] > 2 else 0.6, 0)
		sparks.initial_velocity_min = look[4] * 0.25
		sparks.initial_velocity_max = look[4]
		sparks.position = place
		if look[4] < 2:
			make_soft(sparks, [Color(0.6, 0.55, 0.5, 0.0), Color(0.5, 0.48, 0.45, 0.5), Color(0.4, 0.4, 0.4, 0.3), Color(0.4, 0.4, 0.4, 0.0)], 0.3, false)
	var flash = add_flash(place, Color("fff0c8"))
	flash.set_meta("spark", true)
	flash.scale = Vector3.ONE * 0.01

func move_effects():
	for child in effects.get_children():
		if child.has_meta("flash"):
			var share = (time - INSIDE_END) / 0.7
			child.scale = Vector3.ONE * (0.5 + 7 * sqrt(clamp(share, 0.0, 1.0)))
			child.material_override.albedo_color.a = clamp(0.85 * (1 - share), 0.0, 1.0)
			child.visible = share < 1
		elif child.has_meta("burst"):
			var share = (time - burst_time(result)) / 0.4
			child.scale = Vector3.ONE * child.get_meta("burst") * (0.3 + 0.8 * sqrt(clamp(share, 0.0, 1.0)))
			child.material_override.albedo_color.a = clamp(1 - share, 0.0, 1.0)
			child.visible = share < 1
		elif child.has_meta("spark"):
			var share = (time - FLY_END) / 0.18
			child.scale = Vector3.ONE * (0.15 + 0.7 * sqrt(clamp(share, 0.0, 1.0)))
			child.material_override.albedo_color.a = clamp(1 - share, 0.0, 1.0)
			child.visible = share < 1
