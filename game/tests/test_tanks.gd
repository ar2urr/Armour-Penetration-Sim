# open every tank like a player would, fire at it and check that nothing breaks
# run from the repo root with: godot --headless --path game --script res://tests/test_tanks.gd
extends SceneTree

const Damage = preload("res://solver/damage.gd")
const Rays = preload("res://solver/rays.gd")

var checks = 0
var errors = 0

func check(text, ok):
	checks += 1
	if not ok:
		errors += 1
		print("FAIL ", text)

func _init():
	run()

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
	while not "Knocks it out" in screen.chance_label.text and Time.get_ticks_msec() - begin < 8000:
		await process_frame
	check("chances are shown", "Knocks it out" in screen.chance_label.text)
	# opening another tank while counting stops it
	screen.fire()
	screen.open_tank("t72")
	for i in range(5):
		await process_frame
	check("no old chance on a new tank", screen.chance_label.text == "")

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
	flat.look_at_person(1)
	check("only people in the 2D close up", flat.is_shown("crew") and not flat.is_shown("armour"))

	# the shot is still there after switching
	screen.open_tank("sherman")
	screen.fire()
	var result = flat.result
	main.set_fast(false)
	check("3D is back with the same shot", screen.view == screen.solid_view and screen.view.result == result and screen.view.part_materials.size() == screen.tank["parts"].size())
	check("2D is empty", flat.shapes.is_empty() and not flat.visible)
	screen.run_number += 1
	await process_frame

	for path in ["user://test_tanks.cfg", "user://test_tanks_drawings.json", "user://test_tanks_designs.json"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	print("%d checks, %d errors" % [checks, errors])
	quit(1 if errors > 0 else 0)
