# open every tank like a player would, fire at it and check that nothing breaks
# run from the repo root with: godot --headless --path game --script res://tests/test_tanks.gd
extends SceneTree

const Damage = preload("res://solver/damage.gd")
const Designer = preload("res://solver/designer.gd")
const Rays = preload("res://solver/rays.gd")
const TankView = preload("res://ui/tank_view.gd")
const Details = preload("res://ui/tank_details.gd")
const Looks = preload("res://ui/tank_looks.gd")

var checks = 0
var errors = 0

func check(text, ok):
	checks += 1
	if not ok:
		errors += 1
		print("FAIL ", text)

func _init():
	run()

# real rounds, and what their explosive does
func check_explosives(screen):
	check("real rounds are in the list", screen.data["shells"].size() == 29 + screen.Designer.rounds_file["rounds"].size())
	var names = {}
	for shell in screen.data["shells"]:
		names[shell["name"]] = true
	check("every name only once", names.size() == screen.data["shells"].size())
	screen.open_tank("t34")
	screen.open_shell("76 mm AP (T-34)")
	check("no explosive in a simple shell", not screen.filler_row.visible and not screen.ammo.has("burst"))
	var driver = screen.tank["crew"][0]["center"]
	var side = Vector3(0, 0, 1)
	screen.aim(driver - side * 12000, side)
	# explodes behind the armour
	screen.open_shell("88 mm PzGr. 39 (APCBC-HE)")
	check("explosive can be changed", screen.filler_row.visible and "59 g" in screen.shell_label.text and "Published" in screen.shell_label.tooltip_text)
	var inside = false
	for i in range(20):
		screen.fire()
		var result = screen.cut_view.result
		inside = inside or (result["burst"] != null and result["burst"]["inside"] and result["first_piece"] < result["fragments"].size())
	check("explodes inside", inside)
	screen.filler_menu.pick("tnt")
	var tnt_size = screen.ammo["burst"]["tnt_kg"]
	screen.filler_menu.pick("rdx")
	check("stronger filling, bigger explosion", screen.ammo["burst"]["tnt_kg"] > tnt_size)
	screen.filler_menu.pick("petn")
	check("sensitive filling", "hard hit" in screen.shell_label.text)
	screen.fire()
	check("goes off outside", screen.cut_view.result["burst"] != null and not screen.cut_view.result["burst"]["inside"])
	screen.filler_menu.pick("")
	check("real explosive again", screen.ammo["burst"]["waxed"] or not screen.ammo["burst"].get("early", false))
	# breaks the track
	screen.open_shell("122 mm OF-471 (HE-fragmentation)")
	screen.fire()
	check("HE stops the tank", not screen.cut_view.result["can_move"] and not screen.cut_view.result["perforated"])
	screen.open_shell("105 mm L35 HESH")
	var spalled = false
	for person in screen.tank["crew"]:
		screen.aim(person["center"] + Vector3(12000, 0, 0), Vector3(-1, 0, 0))
		screen.fire()
		spalled = spalled or screen.cut_view.result["spalled"]
		for one in [screen.view, screen.cut_view]:
			for time in [0.51, 0.3, 0.6, 0.5]:
				one._process(time)
	check("HESH breaks pieces off", spalled)

# reactive armour works once, and the player can read about it
func check_reactive_armour(screen):
	screen.open_tank("t90")
	screen.open_shell("125 mm tungsten rod")
	check("says it is only an example", "not fitted" in screen.shell_label.text)
	screen.set_keep(true)
	screen.aim(Vector3(9000, 1100, 350), Vector3(-1, 0, 0))
	check("block is ready", "still unused" in screen.aim_label.text)
	screen.fire()
	check("block went off", "went off" in screen.notes_label.text and screen.damage["blocks"].size() == 1)
	screen.show_aim()
	check("block is used up", "used up" in screen.aim_label.text)
	screen.fire()
	check("only once", "already used up" in screen.notes_label.text and screen.damage["blocks"].size() == 1)
	screen.repair()
	check("new block after the repair", "still unused" in screen.aim_label.text)
	for shell in Designer.rounds_file["rounds"]:
		if shell["id"] == "su_rpg7_pg7vr":
			screen.open_shell(shell["name"])
	check("tandem", "first charge" in screen.aim_label.text and "Estimated: " in screen.shell_label.text)
	screen.set_keep(false)
	screen.open_shell("88 mm APC (Tiger I)")
	check("fitted shell", "PzGr. 39" in screen.shell_label.text and "Published" in screen.shell_label.tooltip_text)

# the same tank again and again
func check_many_shots(screen, view):
	screen.open_tank("tiger1")
	screen.open_shell("76 mm AP (T-34)")
	screen.fire()
	check("single shot is normal", not screen.keep_damage and screen.damage == null and not screen.repair_button.visible)
	screen.fire()
	check("new tank for every shot", view.result["before"] == null and screen.shots.size() == 1)
	# the tank that is shown now is the first one
	screen.set_keep(true)
	check("goes on with this tank", screen.shots.size() == 1 and screen.damage["holes"].size() == view.result["holes"].size())
	screen.fire()
	screen.fire()
	check("three shots", screen.shots.size() == 3 and view.result["before"] != null and screen.shot_list.get_child_count() == 4)
	var last = view.result
	view.finish_shot()
	check("all holes are there", TankView.open_holes(screen.tank, last, null, view.time).size() == min(last["holes"].size(), TankView.MOST_HOLES))
	screen.cut_view._process(1.0)
	screen.cut_view.finish_shot()
	screen.show_aim()
	check("damage stays while aiming", view.state == screen.damage and view.result == null and TankView.open_holes(screen.tank, null, view.state, 0.0).size() == screen.damage["holes"].size())
	check("already made thinner", "earlier" in screen.aim_label.text or "hole here" in screen.aim_label.text)
	screen.replay(0)
	check("first shot again", view.result == screen.shots[0]["result"] and "Shot 1" in screen.headline.text)
	# another shell doesn't repair it
	screen.open_shell("88 mm APC (Tiger I)")
	check("another shell at the same tank", screen.damage["holes"].size() == last["holes"].size() and screen.shots.size() == 3)
	screen.repair()
	check("repaired", screen.damage == null and screen.shots.is_empty() and view.state == null and screen.repair_button.disabled)
	# nobody can fire at a wreck
	screen.open_tank("t34")
	var count = 0
	while count < 150 and (screen.damage == null or not screen.damage["exploded"]):
		var people = screen.tank["crew"]
		var direction = Vector3(1, -0.08, 0).rotated(Vector3.UP, count * 0.7)
		screen.aim(people[count % people.size()]["center"] - direction * 12000, direction)
		screen.fire()
		count += 1
	check("it explodes at some point", screen.damage["exploded"])
	check("wreck", screen.fire_button.disabled and screen.shots.size() == count)
	screen.show_aim()
	check("still a wreck", screen.fire_button.disabled and view.state["exploded"])
	screen.open_tank("t55")
	check("another tank is new", screen.damage == null and screen.shots.is_empty() and not screen.fire_button.disabled)
	screen.fire()
	screen.set_keep(false)
	check("back to single shots", screen.damage == null and view.state == null)

# the things that are only for looks
func check_looks(screen, view):
	for row in screen.data["tanks"]:
		if row["id"].begins_with("dummy") or Rays.load_tank(row["id"])["parts"].is_empty():
			continue
		check(row["id"] + " has its own look", Looks.TANKS.has(row["id"]))
		var tank = Rays.load_tank(row["id"])
		var look = Looks.get_look(tank)
		for name in look["extra"]:
			check("%s knows %s" % [row["id"], name], name == "heavy_skirts" or Details.new().has_method("extra_" + name))
		check(row["id"] + " has only known words", look.keys().all(func(key): return Looks.NORMAL.has(key)))
		var details = Details.make(tank)
		check(row["id"] + " has details", details.size() > 25)
		# nothing floats far away from the tank
		var room = AABB(tank["plates"][0]["points"][0], Vector3.ZERO)
		for plate in tank["plates"]:
			for p in plate["points"]:
				room = room.expand(p)
		for part in tank["parts"]:
			room = room.expand(part["center"] - part["size"] / 2).expand(part["center"] + part["size"] / 2)
		room = room.grow(1000)
		room.size.y += 900
		check(row["id"] + " keeps them close", details.all(func(shape):
			return (Array(shape["points"]) if shape.has("points") else [shape["place"].origin]).all(func(p): return p.is_finite() and room.has_point(p))))
	# what happened inside is shown on the tank
	screen.set_solid(true)
	screen.open_tank("t34")
	screen.open_shell("88 mm APC (Tiger I)")
	var side = Vector3(0, 0, 1)
	screen.aim(screen.tank["crew"][0]["center"] - side * 12000, side)
	check("closed before the shot", view.window_size() == 0 and not view.groups["crew"].visible and not view.sign_text.visible)
	view.look_at_all()
	var before = view.camera.position
	var result = null
	for i in range(20):
		screen.fire()
		result = view.result
		if result["perforated"] and not result["exploded"]:
			break
	view._process(0.2)
	check("closed until it hits", view.window_size() == 0)
	view._process(1.4)
	check("open after it went through", view.window_size() > 0.6 and view.groups["crew"].visible and view.sign_text.visible and view.sign_text.text == "Went through")
	check("camera goes closer", view.seen_distance < view.distance)
	view.finish_shot()
	check("camera goes back", view.camera.position.distance_to(before) < 0.01 and view.window_size() > 0.6)
	screen.set_solid(false)
	check("no opening in the X-ray picture", view.window_size() == 0 and view.groups["crew"].visible)
	screen.set_solid(true)
	screen.show_aim()
	check("closed again", view.window_size() == 0 and not view.groups["crew"].visible and not view.sign_text.visible)
	screen.fire()
	view._process(1.5)
	var there = view.camera.position
	view.zoom(1.0)
	check("the player takes over the camera", not view.follow and view.camera.position.distance_to(there) < 0.01)
	view._process(1.5)
	check("and keeps it", view.camera.position.distance_to(there) < 0.01 or view.result["exploded"])
	# stopped by the armour, so there is nothing to see inside
	screen.open_tank("tiger2")
	screen.open_shell("37 mm APC (Pak 36)" if screen.data["shells"].any(func(shell): return shell["name"] == "37 mm APC (Pak 36)") else screen.data["shells"].filter(func(shell): return "37 mm" in shell["name"])[0]["name"])
	screen.aim(Vector3(12000, 1300, 100), Vector3(-1, 0, 0))
	screen.fire()
	view._process(1.5)
	check("stays closed when it is stopped", not view.result["perforated"] and view.window_size() == 0 and view.sign_text.visible and view.sign_text.text in ["Stopped", "Bounced off"])

# restart, pause and the slider, the tank and the cutaway always show the same moment
func check_time(screen, view):
	var bar = screen.time_bar
	var cut = screen.cut_view
	var same = func(): return abs(view.time - cut.time) < 0.0001
	screen.set_slow(1)
	screen.open_tank("t34")
	screen.open_shell("88 mm APC (Tiger I)")
	bar.show_time()
	check("nothing to play before a shot", bar.restart_button.disabled and bar.pause_button.disabled and not bar.slider.editable and not screen.press_key(KEY_T))
	screen.aim(screen.tank["crew"][0]["center"] - Vector3(0, 0, 12000), Vector3(0, 0, 1))
	screen.fire()
	var result = view.result
	var count = screen.shots.size()
	for one in [view, cut]:
		one._process(1.0)
	bar.show_time()
	check("slider moves with the shot", abs(bar.slider.value - 1.0) < 0.011 and bar.pause_button.text == "Pause" and bar.slider.max_value == view.get_length() and same.call())
	# another speed in the middle of the shot
	screen.set_slow(10)
	check("goes on at the same moment", abs(view.time - 1.0) < 0.0001 and same.call())
	for one in [view, cut]:
		one._process(1.0)
	check("but slower", abs(view.time - 1.1) < 0.0001 and same.call())
	screen.press_key(KEY_P)
	check("paused", view.paused and cut.paused and not cut.is_processing() and bar.pause_button.text == "Play")
	if view.is_processing():
		view._process(1.0)
	check("time stands still", abs(view.time - 1.1) < 0.0001)
	# back and forward with the slider
	for time in [2.5, 0.2, 1.7, 3.0]:
		bar.slider.value = time
		check("jumps to %.1f" % time, abs(view.time - time) < 0.0001 and same.call() and view.paused)
	bar.pause_button.pressed.emit()
	check("goes on", not view.paused and view.is_processing() and cut.is_processing())
	bar.start_drag()
	bar.slider.value = 0.7
	check("waits while dragging", view.paused and cut.paused)
	bar.end_drag()
	check("goes on after dragging", not view.paused and abs(view.time - 0.7) < 0.0001)
	bar.restart_button.pressed.emit()
	check("the same shot from the start", view.time == 0 and cut.time == 0 and view.result == result and cut.result == result and view.is_processing() and screen.shots.size() == count)
	view.finish_shot()
	cut.finish_shot()
	bar.show_time()
	check("it is over", bar.is_over() and bar.pause_button.text == "Play" and not cut.is_processing())
	bar.slider.value = 1.4
	check("stays at the moment you choose", view.paused and abs(view.time - 1.4) < 0.0001 and same.call())
	screen.set_slow(5)
	check("the speed doesn't start a paused shot", view.paused and abs(view.time - 1.4) < 0.0001)
	screen.press_key(KEY_T)
	check("restart with a key", view.time == 0 and not view.paused)
	view.finish_shot()
	cut.finish_shot()
	bar.switch_pause()
	check("play after the end is a restart", view.time == 0 and cut.time == 0 and not view.paused)
	bar.set_paused(true)
	screen.fire()
	check("a new shot is never paused", not view.paused and not cut.paused and view.time == 0)
	screen.set_slow(1)
	view.finish_shot()
	cut.finish_shot()

# smoke and sparks of the 3D picture fit to every moment
func check_effects(screen):
	var view = screen.solid_view
	screen.fire()
	view.set_time(0.3)
	check("no sparks in the air", view.effects.get_child_count() == 0)
	view.set_time(0.8)
	var sparks = view.effects.get_children().filter(func(child): return child is CPUParticles3D)
	check("sparks after the hit", sparks.size() == 3)
	var seeds = sparks.map(func(one): return one.seed)
	view.set_paused(true)
	for i in range(4):
		view._process(0.1)
	check("smoke stands still", sparks.all(func(one): return one.speed_scale == 0) and not view.is_processing())
	view.set_slow(5)
	view.set_paused(false)
	check("slow smoke", sparks.all(func(one): return abs(one.speed_scale - 0.2) < 0.001))
	view.set_slow(1)
	view.set_time(0.9)
	check("the same sparks again", view.effects.get_children().filter(func(child): return child is CPUParticles3D).slice(0, 3).map(func(one): return one.seed) == seeds)
	# the fire goes up from the tank, also after a jump while it is paused
	var result = null
	for i in range(200):
		screen.fire()
		result = view.result
		if result["fire"] or result["exploded"]:
			break
	screen.run_number += 1
	view.set_paused(true)
	view.set_time(5.0)
	await process_frame
	await process_frame
	var flames = view.effects.get_children().filter(func(child): return child is CPUParticles3D and not child.one_shot)
	check("fire after a jump", flames.size() == 2 and flames.all(func(one): return one.speed_scale == 0))
	# without a window Godot never moves them
	if DisplayServer.get_name() != "headless":
		check("it goes up", flames.all(func(one): return one.capture_aabb().size.y > 0.8 and one.capture_aabb().position.y > -2))
	view.finish_shot()
	check("nothing is left at the end", view.effects.get_child_count() == 0)

# fast mode goes on at the same moment
func check_switch(main, screen):
	screen.fire()
	screen.time_bar.set_paused(true)
	screen.time_bar.go_to(1.2)
	for on in [false, true]:
		main.set_fast(on)
		check("same moment in the other picture", abs(screen.view.time - 1.2) < 0.0001 and abs(screen.cut_view.time - 1.2) < 0.0001 and screen.view.paused and screen.cut_view.paused)
	screen.view.finish_shot()
	screen.cut_view.finish_shot()

func check_menus(main, screen):
	var menu = screen.tank_menu
	check("all tanks are in the menu", menu.rows.filter(func(row): return row.has("value")).size() == screen.data["tanks"].size())
	menu.search.text = "soviet 34"
	menu.fill()
	var found = range(menu.list.item_count).filter(func(i): return menu.list.is_item_selectable(i))
	check("search finds the T-34", found.size() >= 2 and found.all(func(i): return "34" in menu.list.get_item_text(i)))
	menu.pick_first()
	check("search opens it", screen.tank == screen.Rays.load_tank(menu.value) and "34" in menu.text)
	menu.search.text = "no such tank"
	menu.fill()
	menu.pick_first()
	check("nothing found", menu.list.item_count == 1 and "34" in menu.text)
	screen.open_tank(screen.data["tanks"][0]["id"])
	menu.step(-1)
	check("before the first is the last", menu.value == screen.data["tanks"][-1]["id"])
	menu.step(1)
	check("and back", menu.value == screen.data["tanks"][0]["id"])
	# the keys
	for row in [[KEY_X, func(): return not screen.view.solid], [KEY_X, func(): return screen.view.solid], [KEY_M, func(): return screen.keep_damage],
			[KEY_F, func(): return screen.shots.size() == 1], [KEY_R, func(): return screen.shots.is_empty()], [KEY_M, func(): return not screen.keep_damage],
			[KEY_C, func(): return not screen.cut_view.visible], [KEY_C, func(): return screen.cut_view.visible]]:
		var event = InputEventKey.new()
		event.keycode = row[0]
		event.pressed = true
		root.push_input(event)
		check("key " + OS.get_keycode_string(row[0]), row[1].call())
	for i in range(main.screens.size()):
		check("help", main.screens[i].help_text().length() > 100)

# fire until something special happens
func find_shot(screen, wanted):
	for i in range(400):
		var people = screen.tank["crew"]
		var direction = Vector3(1, -0.08, 0).rotated(Vector3.UP, i * 0.7)
		screen.aim(people[i % people.size()]["center"] - direction * 12000, direction)
		var result = Damage.shoot_tank(screen.ammo, screen.tank, screen.start, screen.direction, 500, screen.rng)
		if wanted.call(result):
			return result
	return null

# the cutaway after the ammo exploded
func check_wreck(cut):
	var move = func(): return cut.grains.layers[0].material.get_shader_parameter("turret_move")
	cut.set_time(1.0)
	cut.move_turret()
	check("turret is still on the hull", move.call() == Vector2.ZERO)
	cut.finish_shot()
	cut.move_turret()
	var x = cut.flat(cut.turret_box.get_center()).x + move.call().x
	check("turret lands next to the hull", x < cut.hull_low.x or x > cut.hull_high.x)
	check("turret lies on its roof", abs(cut.turret_box.get_center().y + move.call().y - cut.turret_box.size.y / 2) < 1)
	check("turret is upside down", abs(abs(cut.grains.layers[0].material.get_shader_parameter("turret_turn")) - PI) < 0.001)
	var span = cut.wreck_span()
	check("everything is in the picture", span.x <= cut.hull_low.x and span.y >= cut.hull_high.x and span.x < x and x < span.y)

func check_modes(screen):
	var view = screen.view
	screen.open_tank("t72")
	screen.set_solid(true)
	check("normal mode hides the inside", view.groups["armour"].visible and not view.groups["crew"].visible and not view.groups["ammo"].visible)
	check("slider is only for X-ray", not screen.inside_row.visible)
	view.look_at_person(0)
	check("close up in normal mode", view.groups["crew"].visible and not view.groups["armour"].visible)
	view.look_at_all()
	check("inside is hidden again", not view.groups["crew"].visible)
	screen.set_solid(false)
	check("X-ray shows the inside", view.groups["crew"].visible and screen.inside_row.visible and screen.mode_buttons[1].button_pressed)
	screen.set_solid(true)

	# the turret flies when the ammo explodes, and is back for the next shot
	screen.open_shell("88 mm APC (Tiger I)")
	screen.open_tank("t34")
	var result = find_shot(screen, func(one): return one["exploded"])
	check("something explodes", result != null)
	if result != null:
		screen.show_shot(result)
		check("no hole before the hit", view.armour_material.get_shader_parameter("hole_count") == 0)
		view._process(1.0)
		check("hole after the hit", view.armour_material.get_shader_parameter("hole_count") > 0)
		check("turret is still there", view.lifted["armour"].transform == Transform3D.IDENTITY)
		view.finish_shot()
		check("turret is gone", view.lifted["armour"].position.length() > 1 and view.burned > 0.9)
		check_wreck(screen.cut_view)
		screen.show_aim()
		check("tank is new again", view.lifted["armour"].transform == Transform3D.IDENTITY and view.burned == 0.0 and view.armour_material.get_shader_parameter("hole_count") == 0)
	check("cutaway is empty again", screen.cut_view.result == null)

	# a track that breaks loses links
	result = null
	for i in range(100):
		var x = view.tracks[0]["places"][i % view.tracks[0]["places"].size()].origin * 1000
		screen.aim(Vector3(x.x, x.y, x.z - 12000 if x.z < 0 else x.z + 12000), Vector3(0, 0, 1 if x.z < 0 else -1))
		var one = Damage.shoot_tank(screen.ammo, screen.tank, screen.start, screen.direction, 500, screen.rng)
		for k in range(one["parts"].size()):
			if screen.tank["parts"][k]["kind"] == "track" and one["parts"][k] >= 1:
				result = one
		if result != null:
			break
	check("a track breaks", result != null)
	if result != null:
		screen.show_shot(result)
		view.finish_shot()
		# without a window Godot doesn't keep the places of the links, so only look at the mark
		for track in view.tracks:
			var broken = range(result["parts"].size()).any(func(k):
				var part = screen.tank["parts"][k]
				return part["kind"] == "track" and result["parts"][k] >= 1 and part["center"].z * track["z"] > 0)
			check("only broken tracks lose links", track.get("dropped", false) == broken)
		screen.show_aim()
		check("tracks are whole again", not view.tracks.any(func(track): return track.get("dropped", false)))

	# every shell in the cutaway, small and big
	# the real rounds are alike, so every fifth is enough, but everything that explodes on the outside
	for i in range(screen.data["shells"].size()):
		var shell = screen.data["shells"][i]
		if shell.has("group") and i % 5 > 0 and not shell["type"] in ["HE", "HESH"]:
			continue
		screen.open_shell(shell["name"])
		screen.fire()
		if not screen.cut_view.result["path"].is_empty():
			check(shell["name"] + " in the cutaway", screen.cut_view.grains.count > 100)
		for time in [0.4, 0.5, 0.6, 1.0]:
			screen.cut_view._process(time)
			await process_frame
	screen.cut_view.clicked.emit()
	check("cutaway is big", screen.cut_big and not view.visible)
	screen.cut_view.clicked.emit()
	check("cutaway is small", not screen.cut_big and view.visible)
	screen.cut_check.button_pressed = false
	check("cutaway is off", not screen.cut_view.visible and view.anchor_bottom == 1.0)
	screen.cut_check.button_pressed = true
	check("cutaway is on", screen.cut_view.visible)

func run():
	var main = load("res://scenes/main.tscn").instantiate()
	# don't touch the real settings and designs
	main.settings_path = "user://test_tanks.cfg"
	main.drawings_path = "user://test_tanks_drawings.json"
	main.designs_path = "user://test_tanks_designs.json"
	root.add_child(main)
	await process_frame
	var screen = main.tank_screen
	main.show_screen(main.screens.find(screen))
	screen.rng.seed = 7
	check("tank screen is shown", screen.visible)
	check("many tanks", screen.data["tanks"].size() > 60)

	# all tanks: open, look and fire at every second person
	for row in screen.data["tanks"]:
		screen.open_tank(row["id"])
		var tank = screen.tank
		check(row["id"] + " can fire", not screen.fire_button.disabled)
		check(row["id"] + " has armour in front of the driver", " mm" in screen.aim_label.text)
		check(row["id"] + " shows everything", screen.view.part_materials.size() == tank["parts"].size() and screen.view.body_materials.size() == tank["crew"].size())
		for i in range(0, tank["crew"].size(), 2):
			var direction = Vector3(1, -0.1, 0).rotated(Vector3.UP, i * 1.3 + 0.4)
			screen.aim(tank["crew"][i]["center"] - direction * 12000, direction)
			var result = Damage.shoot_tank(screen.ammo, tank, screen.start, screen.direction, 500, screen.rng)
			screen.view.show_shot(result)
			screen.show_result(result)
			screen.view.finish_shot()
			if i == 0:
				# the same shot in the cutaway
				var cut = screen.cut_view
				cut.show_shot(tank, screen.ammo, direction, result)
				check(row["id"] + " can be cut open", cut.grains.count > 100)
				cut.finish_shot()
			check(row["id"] + " verdict", screen.headline.text == Damage.verdict(tank, result) and not result["missed"])
			for state in result["crew"]:
				check("state of the crew", state >= 0 and state <= 3)
			if result["exploded"]:
				check("nobody is fine after an explosion", result["crew"].min() == 3)

	# every shell
	screen.open_tank("t55")
	for shell in screen.data["shells"]:
		screen.open_shell(shell["name"])
		check(shell["name"] + " works", screen.ammo != null and "mm of steel" in screen.shell_label.text)
	screen.open_shell("drawn")
	check("own shell works", screen.ammo != null)

	await check_modes(screen)
	check_explosives(screen)
	check_reactive_armour(screen)
	check_many_shots(screen, screen.view)
	check_looks(screen, screen.view)
	check_time(screen, screen.view)
	await check_effects(screen)
	check_menus(main, screen)

	# clicking on the tank aims at it
	screen.open_tank("tiger1")
	screen.view.look_from(0.0, PI / 2)
	await process_frame
	screen.view.aim_at(screen.view.size / 2)
	check("click hits the front", "front" in screen.aim_label.text or "shield" in screen.aim_label.text)
	check("the shot goes to the back", screen.direction.x < -0.9)
	screen.view.aim_at(Vector2(5, 5))
	check("click next to the tank", screen.fire_button.disabled)

	# a whole shot with the animation and the chances
	screen.open_tank("sherman")
	screen.open_shell("88 mm APC (Tiger I)")
	screen.fire()
	screen.view.set_slow(5)
	for i in range(4):
		screen.view._process(3.0)
		await process_frame
	screen.view.set_slow(1)
	var begin = Time.get_ticks_msec()
	while not screen.out_meter["box"].visible and Time.get_ticks_msec() - begin < 8000:
		await process_frame
	check("chances are shown", screen.out_meter["box"].visible and "%" in screen.through_meter["number"].text and "times" in screen.chance_label.text)
	# opening another tank while counting stops it
	screen.fire()
	screen.open_tank("t72")
	for i in range(5):
		await process_frame
	check("no old chance on a new tank", screen.chance_label.text == "" and not screen.out_meter["box"].visible)

	screen.set_solid(false)
	# looking at one person, hiding things and fast mode
	screen.view.look_at_person(1)
	check("only people in the close up", screen.view.groups["crew"].visible and not screen.view.groups["fuel"].visible)
	screen.view.look_at_all()
	check("everything is back", screen.view.groups["fuel"].visible)
	screen.view.set_shown("fuel", false)
	check("fuel is hidden", not screen.view.groups["fuel"].visible)
	screen.view.set_shown("fuel", true)
	# fast mode draws every tank in 2D, and nothing in 3D
	screen.view.set_shown("ammo", false)
	main.set_fast(true)
	var flat = screen.flat_view
	check("fast mode is flat", screen.view == flat and flat.visible and not screen.solid_view.visible and flat.container.stretch_shrink == 4)
	check("no 3D model in fast mode", screen.solid_view.model.get_child_count() == 0)
	check("no corner view in 2D", not screen.corner_button.visible)
	check("hidden things stay hidden", not flat.is_shown("ammo") and flat.is_shown("fuel"))
	flat.set_shown("ammo", true)
	for row in screen.data["tanks"]:
		screen.open_tank(row["id"])
		var tank = screen.tank
		for place in [[0.0, 0.0], [0.0, PI / 2], [0.0, -PI / 2], [-PI / 2, 0.0]]:
			flat.look_from(place[0], place[1])
			flat.look_at_all()
			var parts = {}
			var people = {}
			var plates = 0
			for shape in flat.shapes:
				if shape.has("person"):
					people[shape["person"]] = true
				plates += 1 if shape.has("plate") else 0
				for number in shape.get("parts", [shape["part"]] if shape.has("part") else []):
					parts[number] = true
			check(row["id"] + " has everything in 2D", parts.size() == tank["parts"].size() and people.size() == tank["crew"].size() and plates >= tank["plates"].size())
			await process_frame
			var window = Rect2(Vector2.ZERO, flat.size)
			check(row["id"] + " fits in the picture", tank["crew"].all(func(person): return window.has_point(flat.to_screen(person["center"]))))
		screen.fire()
		flat._process(1.0)
		flat._process(1.0)
		await process_frame
		flat.finish_shot()
		await process_frame

	# clicking in 2D goes straight into the picture
	screen.open_tank("tiger1")
	for place in [[0.0, PI / 2, Vector3(-1, 0, 0), "front"], [0.0, -PI / 2, Vector3(1, 0, 0), "rear"], [0.0, 0.0, Vector3(0, 0, -1), "side"], [-PI / 2, 0.0, Vector3(0, -1, 0), "roof"]]:
		flat.look_from(place[0], place[1])
		flat.look_at_all()
		await process_frame
		var target = Vector3(-600, 1300, 300)
		flat.aim_at(flat.to_screen(target))
		check("2D shot from the " + place[3], screen.direction == place[2] and (target - screen.start).cross(place[2]).length() < 1)
		check("2D click hits the " + place[3], place[3] in screen.aim_label.text.to_lower())
	flat.aim_at(Vector2(2, 2))
	check("2D click next to the tank", screen.fire_button.disabled)
	flat.look_at_all()
	screen.set_solid(true)
	check("normal mode in 2D", flat.is_shown("armour") and not flat.is_shown("crew") and not flat.is_shown("ammo"))
	screen.set_solid(false)
	check("X-ray in 2D", flat.is_shown("crew") and flat.is_shown("ammo"))
	flat.look_at_person(1)
	check("only people in the 2D close up", flat.is_shown("crew") and not flat.is_shown("armour"))

	# the shot is still there after switching
	screen.open_tank("sherman")
	check_many_shots(screen, flat)
	check_time(screen, flat)
	check_switch(main, screen)
	screen.open_tank("sherman")
	screen.set_keep(true)
	screen.fire()
	screen.fire()
	var result = flat.result
	main.set_fast(false)
	check("damage is still there in 3D", screen.damage != null and screen.view.state == screen.damage)
	check("3D is back with the same shot", screen.view == screen.solid_view and screen.view.result == result and screen.view.part_materials.size() == screen.tank["parts"].size())
	check("mode stays after switching", not screen.view.solid and screen.cut_view.result == result)
	check("2D is empty", flat.shapes.is_empty() and not flat.visible)
	screen.run_number += 1
	await process_frame

	for path in ["user://test_tanks.cfg", "user://test_tanks_drawings.json", "user://test_tanks_designs.json"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	print("%d checks, %d errors" % [checks, errors])
	quit(1 if errors > 0 else 0)
