# the screen where you make your own shells and armour and shoot them at each other
extends "res://ui/base_screen.gd"

const Designer = preload("res://solver/designer.gd")
const Drawing = preload("res://ui/drawing.gd")
const Flight = preload("res://solver/flight.gd")
const Results = preload("res://ui/results.gd")
const Simulator = preload("res://solver/simulator.gd")

const SHELL_TYPES = {"AP": "AP: solid steel", "APC": "APC: steel with a soft cap", "HVAP": "HVAP: tungsten core",
		"rod": "Long rod (APFSDS)", "heat": "HEAT: shaped charge"}
const ROD_MATERIALS = {"tungsten": "Tungsten", "du": "Depleted uranium", "steel": "Steel"}

# everything the user can change
var shell = {}
var armour = {}
var shot = {"range_m": 500.0, "side_deg": 0.0}

var rng = RandomNumberGenerator.new()

# parts of the screen that change later
var shell_fields
var shell_info
var shell_messages
var layer_list
var armour_info
var slope_box
var drawing
var fire_button
var results
var shield = ShieldPanel.new()

func _init():
	save_path = "user://designs.json"
	designs = Designer.designs

func _ready():
	add_theme_stylebox_override("panel", Look.box(Look.BACKGROUND, 12, 0))
	rng.randomize()
	load_saved()
	var columns = HBoxContainer.new()
	columns.add_theme_constant_override("separation", 12)
	add_child(columns)
	make_shell_panel(columns)
	make_middle(columns)
	make_armour_panel(columns)
	fill_menu("shells")
	fill_menu("armours")
	open_design("shells", "76 mm APC (Sherman)")
	open_design("armours", "Panther front")

func help_text():
	return """Make a shell on the left and armour on the right with numbers instead of drawing.

1. Open a ready made design and change it, or build your own. Hold the mouse over a name to see what it means.
2. Add layers from the outside in. Use Filler to pick shell pulses and layer guards for the fictional arcade shield.
3. Fire (F) drains shield points. Each guard works once. Reset restores both. The shot report is separate.
4. Give your design a name and press Save to keep it."""

# --- the three parts of the screen ---

func make_shell_panel(parent):
	var list = make_side_panel(parent, "Shell", 315)
	add_open_menu(list, "shells")
	shell_fields = VBoxContainer.new()
	shell_fields.add_theme_constant_override("separation", 9)
	list.add_child(shell_fields)
	list.add_child(HSeparator.new())
	shell_info = add_text(list, Look.TEXT)
	shell_messages = add_text(list, Look.ACCENT)
	var space = Control.new()
	space.size_flags_vertical = SIZE_EXPAND_FILL
	list.add_child(space)
	add_save_row(list, "shells")

func make_middle(parent):
	var list = VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 12)
	parent.add_child(list)

	drawing = Drawing.new()
	drawing.size_flags_vertical = SIZE_EXPAND_FILL
	drawing.custom_minimum_size = Vector2(500, 300)
	drawing.clip_contents = true
	list.add_child(drawing)
	add_time_bar(list, func(): return [drawing])

	var controls = PanelContainer.new()
	list.add_child(controls)
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	controls.add_child(row)
	var numbers = VBoxContainer.new()
	numbers.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(numbers)
	add_number(numbers, "Distance", shot, "range_m", 0, 4000, 50, "m")
	add_number(numbers, "Turned by", shot, "side_deg", 0, 85, 1, "°", "How far the target is turned sideways")
	add_slow_buttons(numbers, drawing)
	fire_button = add_fire_button(row, fire)
	fire_button.custom_minimum_size = Vector2(120, 0)

	results = Results.new()
	results.add_shield(shield)
	shield.reset_requested.connect(func():
		shield.reset()
		design_changed())
	results.custom_minimum_size.y = 270
	list.add_child(results)

func make_armour_panel(parent):
	var list = make_side_panel(parent, "Armour", 370)
	add_open_menu(list, "armours")
	slope_box = VBoxContainer.new()
	list.add_child(slope_box)
	add_label(list, "Layers, from the outside to the inside", Look.MUTED, 13)
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list.add_child(scroll)
	layer_list = VBoxContainer.new()
	layer_list.size_flags_horizontal = SIZE_EXPAND_FILL
	layer_list.add_theme_constant_override("separation", 8)
	scroll.add_child(layer_list)
	add_button(list, "Add layer", add_layer)
	list.add_child(HSeparator.new())
	armour_info = add_text(list, Look.TEXT)
	add_save_row(list, "armours")

# --- fields that depend on the design ---

# every type of shell needs different numbers
func show_shell_fields():
	clear(shell_fields)
	var f = shell_fields
	add_choice(f, "Type", shell, "type", SHELL_TYPES, show_shell_fields)
	add_filler_picker(f, shell, false)
	add_number(f, "Calibre", shell, "calibre_mm", 20, 200, 0.1, "mm", "Width of the gun barrel")
	var speed = add_number(f, "Speed", shell, "velocity", 200, 2000, 1, "m/s", "Speed when it leaves the gun")
	add_button(f, "Use a normal speed for this gun", func(): speed.value = round(Designer.normal_speed(shell)),
			"What a normal tank gun of this calibre could do with a shell this heavy")
	if shell["type"] == "rod":
		add_choice(f, "Rod material", shell, "rod_material", ROD_MATERIALS)
		add_number(f, "Rod length", shell, "rod_length_mm", 60, 1000, 5, "mm")
		add_number(f, "Rod width", shell, "rod_diameter_mm", 5, 60, 0.5, "mm")
		return
	add_number(f, "Length", shell, "length_calibres", 2, 6, 0.01, "× cal.", "Length divided by the calibre. Longer is heavier.")
	if shell["type"] == "heat":
		add_number(f, "Cone width", shell, "cone_mm", 15, 190, 1, "mm", "Width of the copper cone that turns into the jet")
		add_number(f, "Standoff", shell, "standoff_mm", 0, 1000, 5, "mm", "Distance from the cone to the armour when it goes off")
		add_number(f, "Build quality", shell, "build_quality", 50, 100, 1, "%", "100% is a very carefully made laboratory charge")
		return
	if shell["type"] == "HVAP":
		add_number(f, "Core width", shell, "core_diameter_mm", 8, 150, 0.1, "mm")
		add_number(f, "Core length", shell, "core_length_calibres", 2, 6, 0.01, "× width", "Length of the core divided by its width")
	add_check(f, "Pointed windshield", shell, "windshield", "Thin cover on the nose, so it loses less speed on the way")

func show_layers():
	clear(slope_box)
	add_number(slope_box, "Leans back by", armour, "slope_deg", 0, 85, 1, "°")
	clear(layer_list)
	for i in range(armour["layers"].size()):
		add_layer_card(i)

func add_layer_card(i):
	var layer = armour["layers"][i]
	var card = PanelContainer.new()
	card.add_theme_stylebox_override("panel", Look.box(Look.BACKGROUND, 9, 5))
	layer_list.add_child(card)
	var list = VBoxContainer.new()
	card.add_child(list)

	var row = HBoxContainer.new()
	list.add_child(row)
	var color = ColorRect.new()
	color.color = Look.material_color(layer["material"], Materials.materials[layer["material"]]["group"])
	color.custom_minimum_size.x = 8
	row.add_child(color)
	add_material_menu(row, layer)
	var up = add_button(row, "Up", func(): move_layer(i, i - 1), "Move towards the outside")
	up.disabled = i == 0
	var down = add_button(row, "Down", func(): move_layer(i, i + 1), "Move towards the inside")
	down.disabled = i == armour["layers"].size() - 1
	add_button(row, "Remove", func():
		armour["layers"].remove_at(i)
		show_layers()
		design_changed())

	add_filler_picker(list, layer, true)
	add_number(list, "Thickness", layer, "thickness_mm", 1, 10000, 1, "mm")
	add_number(list, "Gap behind", layer, "gap_mm", 0, 2000, 5, "mm", "Empty space behind this layer")
	if layer["material"] == "armour_steel":
		add_number(list, "Hardness", layer, "bhn", 150, 500, 5, "BHN", "Normal armour is about 260. Very hard steel gets brittle.")
		add_check(list, "Cast steel", layer, "cast", "Cast armour is about 5% weaker than rolled")

func add_material_menu(parent, layer):
	var menu = OptionButton.new()
	menu.size_flags_horizontal = SIZE_EXPAND_FILL
	menu.clip_text = true
	menu.fit_to_longest_item = false
	for group in Look.GROUP_NAMES:
		menu.add_separator(Look.GROUP_NAMES[group])
		for material in Materials.materials:
			if Materials.materials[material]["group"] == group:
				menu.add_item(Look.nice_name(material))
				menu.set_item_metadata(-1, material)
				if material == layer["material"]:
					menu.select(menu.item_count - 1)
	menu.item_selected.connect(func(i):
		layer["material"] = menu.get_item_metadata(i)
		show_layers()
		design_changed())
	parent.add_child(menu)

func add_layer():
	armour["layers"].append({"material": "armour_steel", "thickness_mm": 20.0, "gap_mm": 0.0, "bhn": 260.0, "cast": false})
	show_layers()
	design_changed()

func move_layer(from, to):
	var layer = armour["layers"].pop_at(from)
	armour["layers"].insert(to, layer)
	show_layers()
	design_changed()

# --- things that happen when the user does something ---

# called after every change
func design_changed():
	# the screen is still being made
	if shell.is_empty() or armour.is_empty():
		return
	results.stop()
	var masses = Designer.shell_masses(shell)
	var problems = Designer.design_problems(shell)
	var ammo = Designer.design_ammo(shell)
	var text = "Weight: %.1f kg" % masses[1]
	if shell["type"] == "HVAP":
		text += ", core %.1f kg" % masses[0]
	elif shell["type"] == "rod":
		text += ", about %.1f kg in the barrel" % masses[2]
	text += "\nEnergy: %.1f MJ" % (Designer.muzzle_energy(shell) / 1e6)
	if problems.is_empty():
		text += "\nGets through about %d mm of armour steel at %d\u00a0m, straight on" % [
				Designer.steel_penetration(ammo, shot["range_m"]), shot["range_m"]]
	shell_info.text = text
	var messages = problems if not problems.is_empty() else Designer.design_warnings(shell)
	shell_messages.text = "\n".join(messages)
	shell_messages.add_theme_color_override("font_color", Look.ACCENT if problems.is_empty() else Look.PROBLEM)

	var thickness = 0.0
	for layer in armour["layers"]:
		thickness += layer["thickness_mm"] + layer["gap_mm"]
	var weight = Designer.armour_weight(armour)
	armour_info.text = "Total depth: %d mm with gaps\nWeight: %d kg per m², same as %d mm of steel" % [
			thickness, weight, weight / 7.85]

	var angle = 0.0
	if problems.is_empty():
		var hit = Flight.impact_at(ammo["muzzle_velocity"], shot["range_m"], ammo["calibre_mm"], ammo["mass_kg"],
				ammo["form_factor"], ammo["drag_table"])
		angle = Flight.impact_obliquity(armour["slope_deg"], shot["side_deg"], hit["fall_angle_deg"])
	fire_button.disabled = not problems.is_empty() or armour["layers"].is_empty()
	drawing.show_design(shell, armour, angle)
	shield.configure(FillerFX.shell_ids([shell]), armour["layers"], func(): return drawing)
	results.show_message("Press Fire to test it")
	if not problems.is_empty():
		results.show_message("Fix the shell first")
	elif armour["layers"].is_empty():
		results.show_message("Add a layer of armour first")

func set_design(kind, design):
	if kind == "shells":
		shell = Designer.full_design(design)
		show_shell_fields()
	else:
		armour = design
		show_layers()

func get_design(kind):
	return shell if kind == "shells" else armour

func set_fast(on):
	drawing.set_fast(on)
	results.fast = on

func fire():
	var ammo = Designer.design_ammo(shell)
	var layers = Designer.design_layers(armour)
	var shoot = func():
		return Simulator.simulate(ammo, layers, shot["range_m"], armour["slope_deg"], shot["side_deg"], rng)
	var result = shoot.call()
	shield.strike(result, range(min(result["layers"].size(), layers.size())))
	drawing.show_shot(result)
	results.show_result(result, shell["type"], layers)
	results.count_chance(shoot)
