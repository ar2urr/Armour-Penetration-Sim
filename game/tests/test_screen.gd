# use the design screen like a player would and check that nothing breaks
# run from the repo root with: godot --headless --path game --script res://tests/test_screen.gd
extends SceneTree

const SAVE = "user://test_designs.json"

var checks = 0
var errors = 0

func check(text, ok):
	checks += 1
	if not ok:
		errors += 1
		print("FAIL ", text)

func open_screen():
	var screen = load("res://scenes/designer.tscn").instantiate()
	# don't touch the real saved designs
	screen.save_path = SAVE
	root.add_child(screen)
	await process_frame
	return screen

# find the number box that belongs to this label
func number_box(parent, text):
	for row in parent.get_children():
		if row is HBoxContainer and row.get_child(0) is Label and row.get_child(0).text == text:
			return row.get_child(2)

func remove_test_files():
	for path in [SAVE, SAVE + ".broken"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)

func _init():
	run()

func run():
	remove_test_files()
	var screen = await open_screen()
	var designs = screen.designs

	# every ready made shell against every ready made armour
	for shell in designs["shells"]:
		for armour in designs["armours"]:
			screen.open_design("shells", shell)
			screen.open_design("armours", armour)
			check(shell + " can fire", not screen.fire_button.disabled)
			var ammo = screen.Designer.design_ammo(screen.shell)
			var result = screen.Simulator.simulate(ammo, screen.Designer.design_layers(screen.armour), 500, screen.armour["slope_deg"])
			screen.results.show_result(result, screen.shell["type"], screen.armour["layers"])
			screen.drawing.show_shot(result)
			check("made of grains", screen.drawing.shot.count > 100 and screen.drawing.shot.layers_hit.size() == screen.armour["layers"].size())
			for time in [0.1, 0.5, 1.0, 1.6]:
				screen.drawing.time = time
				screen.drawing.redraw()
				await process_frame
			check("headline", screen.results.headline.text != "")

	# changing a number changes the design and the weight
	screen.open_design("shells", "90 mm AP")
	var text = screen.shell_info.text
	number_box(screen.shell_fields, "Length").value = 3.5
	check("length changed", is_equal_approx(screen.shell["length_calibres"], 3.5))
	check("weight changed", screen.shell_info.text != text)
	check("ready made shell didn't change", designs["shells"]["90 mm AP"]["length_calibres"] == 2.92)

	# impossible shells can't be fired
	screen.open_design("shells", "105 mm HEAT")
	number_box(screen.shell_fields, "Cone width").value = 150
	check("too big cone can't fire", screen.fire_button.disabled)
	number_box(screen.shell_fields, "Cone width").value = 80
	check("normal cone can fire", not screen.fire_button.disabled)

	# layers
	screen.open_design("armours", "Spaced steel")
	screen.add_layer()
	check("3 layers", screen.armour["layers"].size() == 3 and screen.layer_list.get_child_count() == 3)
	screen.armour["layers"][2]["material"] = "glass"
	screen.move_layer(2, 0)
	check("glass is first", screen.armour["layers"][0]["material"] == "glass")

	# save, close the screen and open it again
	screen.names["armours"].text = "my armour"
	screen.save_design("armours")
	screen.names["shells"].text = "90 mm AP"
	screen.save_design("shells")
	screen.queue_free()
	screen = await open_screen()
	screen.open_design("armours", "my armour")
	check("saved armour is back", screen.armour["layers"].size() == 3 and screen.armour["layers"][0]["material"] == "glass")
	check("can't replace a ready made shell", screen.saved["shells"].has("90 mm AP (mine)"))
	screen.delete_design("armours")
	check("deleted", not screen.saved["armours"].has("my armour"))

	# fire for real, and change something while it is still counting
	screen.open_design("shells", "120 mm tungsten rod")
	screen.fire()
	await process_frame
	screen.shot["range_m"] = 1000.0
	screen.design_changed()
	await create_timer(0.3).timeout
	check("old shots stopped", screen.results.chance_label.text == "")
	screen.open_design("shells", "76 mm APC (Sherman)")
	screen.fire()
	await create_timer(3).timeout
	check("chance is shown", "Chance to get through" in screen.results.chance_label.text)

	# a broken save file is kept, but the game still starts
	screen.queue_free()
	var file = FileAccess.open(SAVE, FileAccess.WRITE)
	file.store_string("{}")
	file.close()
	screen = await open_screen()
	check("broken file was kept", FileAccess.file_exists(SAVE + ".broken"))
	screen.queue_free()
	await process_frame
	remove_test_files()
	print("%d checks, %d errors" % [checks, errors])
	quit(1 if errors > 0 else 0)
