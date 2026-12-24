# the screen where the drawn shell is fired at the drawn armour
extends "res://ui/base_screen.gd"

const FireView = preload("res://ui/fire_view.gd")
const Flight = preload("res://solver/flight.gd")
const Results = preload("res://ui/results.gd")
const Shapes = preload("res://solver/shapes.gd")
const Simulator = preload("res://solver/simulator.gd")

# the drawings come from these two screens
var shell_screen
var armour_screen

var shot = {"range_m": 500.0, "side_deg": 0.0, "aim_y": 0.0, "up_deg": 0.0}
var last_armour = null
var rng = RandomNumberGenerator.new()
var ammo = null
var layers = []

var view
var results
var shield = ShieldPanel.new()
var fire_button
var aim_number
var layer_label
var shell_label

func _ready():
	add_theme_stylebox_override("panel", Look.box(Look.BACKGROUND, 12, 0))
	rng.randomize()
	var columns = HBoxContainer.new()
	columns.add_theme_constant_override("separation", 12)
	add_child(columns)
	var list = make_side_panel(columns, "Fire", 325)
	add_number(list, "Distance", shot, "range_m", 0, 4000, 50, "m")
	aim_number = add_number(list, "Aim height", shot, "aim_y", -5000, 5000, 1, "mm", "You can also click in the picture")
	add_number(list, "Shot angle", shot, "up_deg", -60, 60, 1, "°", "Below 0 is from above, like a shot from a plane or a hill")
	add_number(list, "Turned by", shot, "side_deg", 0, 85, 1, "°", "How far the target is turned sideways")
	fire_button = add_fire_button(list, fire)
	list.add_child(HSeparator.new())
	shell_label = add_text(list, Look.TEXT)
	add_label(list, "On the way through", Look.MUTED, 13)
	layer_label = add_text(list, Look.TEXT)

	var middle = VBoxContainer.new()
	middle.size_flags_horizontal = SIZE_EXPAND_FILL
	middle.add_theme_constant_override("separation", 12)
	columns.add_child(middle)
	view = FireView.new()
	view.size_flags_vertical = SIZE_EXPAND_FILL
	add_slow_buttons(list, view)
	list.move_child(list.get_child(-1), fire_button.get_index())
	view.aimed.connect(func(height): aim_number.value = round(height))
	middle.add_child(view)
	add_time_bar(middle, func(): return [view])
	results = Results.new()
	results.add_shield(shield)
	shield.reset_requested.connect(func():
		shield.reset()
		design_changed())
	results.custom_minimum_size.y = 250
	middle.add_child(results)

func help_text():
	return """This is the test range for the shell and the armour you drew.

Custom fillers activate a fictional arcade shield. Each guard works once. Reset restores charges and points. These points are separate from the shot report.

1. Click in the picture where the shell should hit, or use the sliders for the distance and the angle.
2. Press Fire (F). Below you see what happened to every layer, and how often this shot gets through.
3. Drag the slider under the picture to any moment of the shot. Restart (T) shows it from the start, Pause (P) stops it, and you can change the slow motion at any time."""

func set_fast(on):
	view.set_fast(on)
	results.fast = on

# called after every change, and when the screen is opened
func design_changed():
	results.stop()
	var shell = shell_screen.drawing
	var armour = armour_screen.drawing
	if not is_same(armour, last_armour):
		# new armour, so aim at a good place
		last_armour = armour
		shot["aim_y"] = armour.get("aim_y", 0.0)
		aim_number.set_value_no_signal(shot["aim_y"])
	var info = Shapes.inspect_shell(shell)
	var fall = 0.0
	ammo = null
	shell_label.text = "\n".join(info["problems"])
	if info["problems"].is_empty():
		ammo = Shapes.drawn_ammo(shell, info)
		var hit = Flight.impact_at(ammo["muzzle_velocity"], shot["range_m"], ammo["calibre_mm"], ammo["mass_kg"],
				ammo["form_factor"], ammo["drag_table"])
		fall = hit["fall_angle_deg"]
		shell_label.text = "Shell: %s, %.1f kg\nHits with %d m/s" % [shell_screen.KIND_NAMES[info["kind"]], info["mass_kg"], hit["velocity"]]
	var effects = FillerFX.shell_ids(shell["parts"])
	shield.configure(effects, armour["parts"], func(): return view)
	if not effects.is_empty():
		var names_used = effects.map(func(id): return FillerFX.display_name(id) + " · " + FillerFX.Shield.profile(id).name)
		shell_label.text += "\nFiller FX · " + ", ".join(names_used)
	# start at the front of the armour
	var front = 0.0
	if not armour["parts"].is_empty():
		front = INF
		for part in armour["parts"]:
			front = min(front, Shapes.smallest(part["points"], 0))
	var up = shot["up_deg"] - fall
	layers = Shapes.drawn_layers(armour, [front, shot["aim_y"]], up, shot["side_deg"])
	var direction = Shapes.shot_direction(up, shot["side_deg"])[0]
	view.show_scene(shell, info, armour, layers, Vector2(front, shot["aim_y"]), Vector2(direction[0], direction[1]))
	var lines = []
	for i in range(layers.size()):
		var layer = layers[i]
		lines.append("%d. %s: %d mm thick, hit at %d°, %d mm to go through" % [i + 1, Look.nice_name(layer["material"]),
				round(layer["thickness_mm"]), round(layer["angle"]), round(layer["thickness_mm"] / layer["cos"])])
		var id = FillerFX.selected(armour["parts"][layer["part"]])
		if id != "":
			lines[-1] += "\nFiller FX · %s · Guard %d" % [FillerFX.display_name(id), FillerFX.Shield.profile(id).guard]
	layer_label.text = "\n".join(lines) if not lines.is_empty() else "Nothing, the shot misses"
	fire_button.disabled = ammo == null or layers.is_empty()
	results.show_message("Press Fire to test it")
	if ammo == null:
		results.show_message("Fix the shell first")
	elif layers.is_empty():
		results.show_message("The shot misses, choose another place to hit")

func fire():
	# keep the same shell and armour until all the shots are done
	var this_ammo = ammo
	var these_layers = layers
	var shoot = func():
		return Simulator.simulate(this_ammo, these_layers, shot["range_m"], 0.0, 0.0, rng)
	var result = shoot.call()
	var touched = these_layers.slice(0, result["layers"].size()).map(func(layer): return layer["part"])
	shield.strike(result, touched)
	view.show_shot(result)
	results.show_result(result, view.info["kind"], these_layers)
	results.count_chance(shoot)
