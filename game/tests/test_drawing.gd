# draw things with a fake mouse and check that they end up right
# run from the repo root with: godot --headless --path game --script res://tests/test_drawing.gd
extends SceneTree

const Deform = preload("res://ui/deform.gd")
const Simulator = preload("res://solver/simulator.gd")

const FILES = ["user://test_settings.cfg", "user://test_drawings.json", "user://test_designs.json"]

var checks = 0
var errors = 0

func check(text, ok):
	checks += 1
	if not ok:
		errors += 1
		print("FAIL ", text)

func remove_test_files():
	for path in FILES:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)

func open_game():
	var game = load("res://scenes/main.tscn").instantiate()
	# don't touch the real saved drawings
	game.settings_path = FILES[0]
	game.drawings_path = FILES[1]
	game.designs_path = FILES[2]
	root.add_child(game)
	await wait()
	game.show_screen(0)
	await wait()
	return game

func wait():
	for i in range(3):
		await process_frame

# these go through the whole window, like a real mouse
func mouse_button(canvas, p, down, button = MOUSE_BUTTON_LEFT):
	var event = InputEventMouseButton.new()
	event.position = canvas.get_global_rect().position + canvas.to_screen(p)
	event.global_position = event.position
	event.button_index = button
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	event.pressed = down
	root.push_input(event, true)

func move(canvas, p, down = true):
	var event = InputEventMouseMotion.new()
	event.position = canvas.get_global_rect().position + canvas.to_screen(p)
	event.global_position = event.position
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	root.push_input(event, true)

func click(canvas, p, button = MOUSE_BUTTON_LEFT):
	mouse_button(canvas, p, true, button)
	mouse_button(canvas, p, false, button)

func drag(canvas, points):
	mouse_button(canvas, points[0], true)
	for p in points:
		move(canvas, p)
	mouse_button(canvas, points[-1], false)

# how far the back of a plate moves when it is hit, right after the hit or when it is over
func bulge(material, settle):
	var ammo = Simulator.make_ammo(792, 76.2, 7.0, Simulator.ApLimit.get_shell("M62"))
	var details = Simulator.simulate(ammo, [Simulator.make_layer(material, 60)])["layers"][0]
	var plate = PackedVector2Array([Vector2(0, -400), Vector2(60, -400), Vector2(60, 400), Vector2(0, 400)])
	var size = Deform.bend_size(details, 60.0, 38.0, 1.0, settle)
	var furthest = 0.0
	for p in Deform.bend(plate, Vector2.ZERO, Vector2.RIGHT, 0.0, 60.0, 38.0, size, 38.0, 38.0):
		furthest = max(furthest, p.x - 60)
		# far away from the hit nothing should move
		if abs(p.y) == 400:
			check(material + " stays at the ends", near(p.x, 0, 0.1) or near(p.x, 60, 0.1))
	return furthest

# the hole has to be exactly as big as the shell, not bigger
func check_hole():
	var tip = Deform.make_profile([Vector2(0, 0), Vector2(40, 20), Vector2(100, 20), Vector2(100, 0)], 100.0)
	check("no hole in front of the tip", Deform.radius_at(tip, -1) == 0)
	check("pointed hole", near(Deform.radius_at(tip, 20), 10, 0.5))
	check("full width behind the tip", near(Deform.radius_at(tip, 60), 20, 0.1))
	var furthest = 0.0
	for p in Deform.tunnel(tip, Vector2.ZERO, Vector2.RIGHT, 70.0, -50.0):
		furthest = max(furthest, p.x)
		check("hole is not wider than the shell", abs(p.y) <= Deform.radius_at(tip, 70 - p.x) + 0.01)
	check("hole ends at the tip", near(furthest, 70, 0.01))
	# broken shells keep their size while they are inside of the armour
	var shape = Deform.tunnel(tip, Vector2.ZERO, Vector2.RIGHT, 100.0, 0.0)
	var area = 0.0
	for piece in Deform.break_up(shape, Vector2.ZERO, Vector2.RIGHT, 100.0, 100.0, 20.0, INF, 1.0):
		for p in piece["points"]:
			check("piece is inside of the hole", abs(p.y) <= 20.01 and p.x <= 100)
		area += shape_area(piece["points"])
	check("pieces fill the hole", area > 0.8 * shape_area(shape) and area < shape_area(shape))

func shape_area(points):
	var area = 0.0
	for i in range(points.size()):
		area += points[i - 1].cross(points[i])
	return abs(area) / 2

func check_bending():
	check("steel bulges", bulge("armour_steel", 1.0) > 20)
	check("lead bulges more than steel", bulge("lead", 1.0) > bulge("armour_steel", 1.0) * 1.2)
	check("ceramic does not bend", bulge("alumina", 1.0) == 0)
	check("rubber goes back", bulge("rubber", 1.0) < bulge("rubber", 0.0) * 0.3)

func near(a, b, allowed = 1.5):
	return abs(a - b) <= allowed

func _init():
	run()

func run():
	remove_test_files()
	check_bending()
	check_hole()
	var game = await open_game()
	var screen = game.shell_screen
	var canvas = screen.canvas

	# --- draw a shell by clicking the outside of it, from the back to the tip ---
	screen.clear_drawing()
	await wait()
	check("empty paper has a problem", not screen.info["problems"].is_empty())
	screen.set_mode("points")
	for p in [[0, 0], [0, 40], [140, 40], [200, 20], [240, 0]]:
		click(canvas, p)
	click(canvas, [0, 0])
	await wait()
	check("one part", canvas.parts.size() == 1)
	check("five corners", canvas.parts[0]["points"].size() == 5)
	check("it is an AP shell", screen.info["kind"] == "AP")
	check("80 mm wide", near(screen.info["calibre_mm"], 80))
	var weight = screen.info["mass_kg"]
	check("weight is ok", weight > 6 and weight < 9)

	# --- pull a corner, then undo ---
	screen.set_mode("edit")
	drag(canvas, [[0, 40], [0, 45], [0, 50]])
	drag(canvas, [[140, 40], [140, 50]])
	await wait()
	check("100 mm wide now", near(screen.info["calibre_mm"], 100))
	check("heavier now", screen.info["mass_kg"] > weight * 1.2)
	canvas.undo()
	canvas.undo()
	await wait()
	check("undo", near(screen.info["mass_kg"], weight, 0.001))

	# --- the other half is a mirror, so it can be used too ---
	click(canvas, [100, -20])
	check("clicked on the lower half", canvas.selected == 0)
	var steps = canvas.history.size()
	click(canvas, [100, 20])
	check("a click is not a change", canvas.history.size() == steps)
	# new corner from the dot in the middle of an edge, and remove it again
	drag(canvas, [[70, 40], [70, 30]])
	check("new corner", canvas.parts[0]["points"].size() == 6)
	click(canvas, [70, 30], MOUSE_BUTTON_RIGHT)
	check("corner removed", canvas.parts[0]["points"].size() == 5)

	# --- a tungsten core drawn freehand on top makes it another kind of shell ---
	screen.set_mode("free")
	canvas.new_material = "tungsten_carbide"
	var line = [[20, 0]]
	for i in range(21):
		line.append([20, i])
	for i in range(30):
		line.append([20 + i * 3, 20])
	for i in range(20):
		line.append([110 + i * 1.5, 20 - i])
	line.append([140, 0])
	drag(canvas, line)
	canvas.parts[0]["material"] = "aluminium_2024"
	screen.design_changed()
	await wait()
	check("two parts", canvas.parts.size() == 2)
	check("few corners are left", canvas.parts[1]["points"].size() < 9)
	check("tungsten core", screen.info["kind"] == "HVAP" and near(screen.info["width_mm"], 40, 3))

	# --- save it ---
	screen.names["shells"].text = "my shell"
	screen.save_design("shells")
	check("saved", FileAccess.file_exists(FILES[1]))

	# --- draw armour: a leaning plate of 100 mm, seen by a flat shot ---
	game.show_screen(1)
	var armour = game.armour_screen
	armour.clear_drawing()
	await wait()
	armour.canvas.new_material = "armour_steel"
	armour.set_mode("points")
	for p in [[0, -100], [200, 100], [300, 100], [100, -100]]:
		click(armour.canvas, p)
	click(armour.canvas, [0, -100])
	await wait()
	check("armour part", armour.canvas.parts.size() == 1)
	armour.names["armours"].text = "my plate"
	armour.save_design("armours")
	check("shell is still saved", JSON.parse_string(FileAccess.get_file_as_string(FILES[1]))["shells"].has("my shell"))

	# --- fire ---
	game.show_screen(2)
	var fire = game.fire_screen
	fire.shot["range_m"] = 0.0
	fire.design_changed()
	check("one layer", fire.layers.size() == 1)
	check("45 degrees", near(fire.layers[0]["angle"], 45, 1))
	check("71 mm thick", near(fire.layers[0]["thickness_mm"], 70.7, 1.5))
	# click in the picture to aim higher
	var before = fire.shot["aim_y"]
	await wait()
	var event = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = fire.view.get_global_rect().position + fire.view.to_screen(Vector2(150, 50))
	root.push_input(event, true)
	check("aim moved", near(fire.shot["aim_y"], 50, 3) and fire.shot["aim_y"] != before)
	fire.fire()
	await create_timer(2.5).timeout
	check("chance is shown", "Chance to get through" in fire.results.chance_label.text)
	# --- slow motion, on both screens ---
	game.number_screen.fire()
	for view in [fire.view, game.number_screen.drawing]:
		for times in [1, 5, 10, 20, 30]:
			view.slow = times
			view.show_shot(view.result)
			view._process(0.3)
			check("%dx slower" % times, near(view.time, 0.3 / times, 0.0001))
		var old = view.result
		view.set_slow(5)
		check("a shot that is not over goes on", view.time > 0)
		view._process(100)
		check("shot is over", view.time == view.SHOT_END and not view.is_processing())
		view.set_slow(10)
		check("same shot again", view.time == 0 and view.is_processing() and view.result == old)
		# the bar under the picture
		var bar = (fire if view == fire.view else game.number_screen).time_bar
		view._process(4.0)
		view.set_slow(20)
		check("another speed goes on", near(view.time, 0.4, 0.0001))
		bar.slider.value = 2.0
		check("slider goes to any moment", near(view.time, 2.0, 0.0001) and view.is_processing())
		bar.switch_pause()
		check("paused", view.paused and not view.is_processing())
		bar.restart()
		check("restart", view.time == 0 and view.is_processing() and view.result == old)
		view.set_slow(1)
	fire.shot["aim_y"] = 900.0
	fire.design_changed()
	check("miss can't be fired", fire.fire_button.disabled)

	# --- every ready made shell at every ready made armour, half of them in fast mode ---
	var answers = {}
	for fast in [false, true]:
		game.fast_check.button_pressed = fast
		check("3D is hidden in fast mode", screen.model_box.visible == not fast)
		for shell_name in screen.designs["shells"]:
			for armour_name in screen.designs["armours"]:
				screen.open_design("shells", shell_name)
				armour.open_design("armours", armour_name)
				screen.update_info()
				armour.update_info()
				fire.design_changed()
				fire.rng.seed = 1
				var ok = not fire.fire_button.disabled
				check(shell_name + " at " + armour_name, ok)
				if not ok:
					continue
				fire.fire()
				check("grains only without fast mode", (fire.view.shot.count > 100) == not fast)
				if fire.view.info["kind"] in ["AP", "APC"]:
					# or the shell disappears when it goes in
					check("shell has another colour than the armour", fire.view.shell_color("armour_steel") != fire.view.part_color(fire.layers[0]["material"]))
				# fast mode only changes the graphics
				var key = shell_name + armour_name
				if fast:
					check("same result in fast mode", answers[key] == fire.view.result)
				answers[key] = fire.view.result
				for time in [0.3, 1.1, 2.2, 2.8]:
					fire.view.time = time
					fire.view.redraw()
					await process_frame

	# --- close the game and open it again ---
	game.queue_free()
	await wait()
	game = await open_game()
	check("fast mode is remembered", game.fast_check.button_pressed)
	game.shell_screen.open_design("shells", "my shell")
	game.shell_screen.update_info()
	check("my shell is back", game.shell_screen.info["kind"] == "HVAP")
	game.queue_free()
	await wait()
	remove_test_files()
	print("%d checks, %d errors" % [checks, errors])
	quit(1 if errors > 0 else 0)
