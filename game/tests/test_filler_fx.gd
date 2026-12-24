# godot --headless --path game --script res://tests/test_filler_fx.gd
extends SceneTree

const FX = preload("res://ui/filler_fx.gd")
const DRAWINGS = "user://test_fx_drawings.json"
const DESIGNS = "user://test_fx_designs.json"
var errors = 0
var checks = 0

func check(ok, message):
	checks += 1
	if not ok:
		errors += 1
		print("FAIL ", message)

func _initialize():
	run.call_deferred()

func clear_files():
	for path in [DRAWINGS, DESIGNS]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)

func picker(parent):
	return parent.find_child("FillerPicker", true, false)

func run():
	clear_files()
	var game = load("res://scenes/main.tscn").instantiate()
	game.drawings_path = DRAWINGS
	game.designs_path = DESIGNS
	game.settings_path = "user://test_fx_settings.cfg"
	root.add_child(game)
	await process_frame
	var ids = FX.names()
	var csv = FileAccess.open("res://data/fillers.csv", FileAccess.READ)
	csv.get_csv_line()
	var rows = []
	while csv.get_position() < csv.get_length():
		var row = csv.get_csv_line()
		if not row[0].is_empty():
			rows.append(row[0])
	check(ids.size() == rows.size() and rows.all(func(id): return id in ids), "all CSV entries")
	for screen in [game.shell_screen, game.armour_screen]:
		game.show_screen(game.screens.find(screen))
		await process_frame
		var menu = picker(screen.part_list)
		check(menu.value == "", "old drawings default to None")
		menu.fill()
		check(menu.list.item_count == ids.size() + 2, "catalogue, heading and None")
		menu.search.text = FX.ITEMS.data["fillers"][ids[0]]["name"]
		menu.fill()
		menu.pick_first()
		check(FX.selected(screen.drawing.parts[0]) == ids[0], "search and pick")
		screen.canvas.undo()
		check(FX.selected(screen.drawing.parts[0]) == "", "undo")
		picker(screen.part_list).pick(ids[1])
		screen.names[screen.kind].text = "Custom"
		screen.save_design(screen.kind)
		screen.load_saved()
		screen.open_design(screen.kind, "Custom")
		check(picker(screen.part_list).value == ids[1], "reopen drawing")
		screen.canvas.select(0)
		screen.copy_part()
		check(FX.selected(screen.drawing.parts[-1]) == ids[1], "copy")
		screen.canvas.undo()
		screen.update_info()
	var number = game.number_screen
	game.show_screen(game.screens.find(number))
	await process_frame
	var original = number.Designer.design_ammo(number.shell)
	var shell_picker = picker(number.shell_fields)
	for id in ids:
		shell_picker.pick(id)
		check(FX.selected(number.shell) == id, "numeric shell " + id)
	check(original == number.Designer.design_ammo(number.shell), "unchanged simulation")
	number.add_layer()
	picker(number.layer_list.get_child(0)).pick(ids[2])
	number.move_layer(0, 1)
	check(FX.selected(number.armour.layers[1]) == ids[2], "move layer")
	for kind in ["shells", "armours"]:
		number.names[kind].text = "Custom"
		number.save_design(kind)
		number.load_saved()
		number.open_design(kind, "Custom")
	check(picker(number.shell_fields).value == ids[-1], "reopen numeric shell")
	check(picker(number.layer_list.get_child(1)).value == ids[2], "reopen numeric layer")
	for fast in [true, false]:
		for screen in [game.fire_screen, number]:
			game.show_screen(game.screens.find(screen))
			screen.set_fast(fast)
			await process_frame
			var view = screen.view if screen == game.fire_screen else screen.drawing
			screen.fire()
			view.set_paused(true)
			for t in [0.7, 1.8, 0.65]:
				view.set_time(t)
				await process_frame
			check(view.can_play(), "scrub replay")
			screen.results.stop()
	check("Filler FX" in game.fire_screen.shell_label.text and "Filler FX" in game.fire_screen.layer_label.text, "Fire summary")
	picker(number.shell_fields).pick("")
	check(not number.shell.has(FX.FIELD), "remove effect")
	var tanks = game.tank_screen
	game.show_screen(game.screens.find(tanks))
	tanks.open_shell("drawn")
	check(tanks.ammo.get("shell_fx") == [ids[1]], "cutaway gets drawn shell effects")
	game.queue_free()
	await process_frame
	clear_files()
	print("%d checks, %d errors" % [checks, errors])
	quit(1 if errors else 0)
