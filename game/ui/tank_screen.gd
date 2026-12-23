# the screen with the real tanks: look inside, fire at them and see what gets hit
extends "res://ui/base_screen.gd"

const Damage = preload("res://solver/damage.gd")
const Designer = preload("res://solver/designer.gd")
const Flight = preload("res://solver/flight.gd")
const Rays = preload("res://solver/rays.gd")
const Shapes = preload("res://solver/shapes.gd")
const TankFlatView = preload("res://ui/tank_flat_view.gd")
const TankView = preload("res://ui/tank_view.gd")

const STATE_NAMES = ["fine", "wounded", "badly wounded", "out of action"]
const GROUP_TEXTS = {"crew": "Crew", "ammo": "Ammo", "fuel": "Fuel", "electronics": "Electronics", "engine": "Engine and drive", "outside": "Tracks"}
# a normal enemy from that time
const ERA_SHELLS = {"First World War": "77 mm field gun AP", "Between the wars": "45 mm AP", "Second World War": "88 mm APC (Tiger I)",
		"Cold War": "105 mm HEAT", "Modern": "120 mm tungsten rod", "Test stands": "75 mm APC (Sherman)"}
const SMALLEST_CHANCE_SHOTS = 15

var data = JSON.parse_string(FileAccess.get_file_as_string("res://data/tanks.json"))
# so you can also use your own drawn shell
var shell_screen = null
var shot = {"range_m": 500.0}
var tank = null
var info = {}
var ammo = null
var shell_name = ""
var start = null
var direction = null
var fast = false
var run_number = 0
# keep the shell after the player picked one
var own_choice = false
var rng = RandomNumberGenerator.new()

# the one that is shown now, 3D or flat
var view
var solid_view
var flat_view
var corner_button
var tank_menu
var shell_menu
var facts_label
var shell_label
var aim_label
var fire_button
var headline
var chance_label
var notes_label
var damage_list
var opacity_slider

func _ready():
	add_theme_stylebox_override("panel", Look.box(Look.BACKGROUND, 12, 0))
	rng.randomize()
	var columns = HBoxContainer.new()
	columns.add_theme_constant_override("separation", 12)
	add_child(columns)
	solid_view = TankView.new()
	flat_view = TankFlatView.new()
	view = solid_view
	make_controls(columns)
	var middle = VBoxContainer.new()
	middle.size_flags_horizontal = SIZE_EXPAND_FILL
	columns.add_child(middle)
	for one in [solid_view, flat_view]:
		one.size_flags_vertical = SIZE_EXPAND_FILL
		one.aimed.connect(aim)
		one.visible = one == view
		middle.add_child(one)
	make_view_buttons(middle)
	make_results(columns)
	fill_tanks()
	fill_shells()
	open_tank("sherman")

func make_controls(columns):
	var list = make_side_panel(columns, "Tanks", 325)
	tank_menu = add_menu(list, func(i): open_tank(tank_menu.get_item_metadata(i)))
	facts_label = add_text(list)
	list.add_child(HSeparator.new())
	add_label(list, "Shell", Look.TEXT, 16)
	shell_menu = add_menu(list, func(i):
		own_choice = true
		open_shell(shell_menu.get_item_metadata(i)))
	add_number(list, "Distance", shot, "range_m", 0, 4000, 50, "m")
	shell_label = add_text(list)
	list.add_child(HSeparator.new())
	add_label(list, "Aim", Look.TEXT, 16)
	aim_label = add_text(list, Look.TEXT)
	fire_button = add_button(list, "Fire", fire)
	fire_button.custom_minimum_size.y = 48
	fire_button.add_theme_font_size_override("font_size", 20)
	for state in ["normal", "hover", "pressed"]:
		fire_button.add_theme_stylebox_override(state, Look.box(Look.ACCENT if state == "normal" else Look.ACCENT.lightened(0.2), 8))
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		fire_button.add_theme_color_override(state, Look.BACKGROUND)
	add_slow_buttons(list, self)

func add_menu(parent, action):
	var menu = OptionButton.new()
	menu.clip_text = true
	menu.fit_to_longest_item = false
	menu.item_selected.connect(action)
	parent.add_child(menu)
	return menu

func make_view_buttons(parent):
	var row = HFlowContainer.new()
	parent.add_child(row)
	for place in [["Front", 0.0, PI / 2], ["Side", 0.0, 0.0], ["Rear", 0.0, -PI / 2], ["Above", -PI / 2, 0.0], ["Corner", -0.25, 0.9]]:
		# the last one is the corner
		corner_button = add_button(row, place[0], func():
			view.look_from(place[1], place[2])
			view.look_at_all(), "Look from here. The shot always comes from where you look")
	for group in GROUP_TEXTS:
		var check = CheckBox.new()
		check.text = GROUP_TEXTS[group]
		check.button_pressed = true
		var color = {"crew": TankView.STATE_COLORS[0], "outside": Look.TEXT}.get(group, TankView.KIND_COLORS.get(group, Look.TEXT))
		for state in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]:
			check.add_theme_color_override(state, color.lightened(0.15))
		check.toggled.connect(func(on): view.set_shown(group, on))
		row.add_child(check)
	add_label(row, "Armour", Look.MUTED)
	opacity_slider = HSlider.new()
	opacity_slider.custom_minimum_size = Vector2(110, 24)
	opacity_slider.max_value = 1.0
	opacity_slider.step = 0.01
	opacity_slider.value = view.opacity
	opacity_slider.tooltip_text = "How much you can see through the armour"
	opacity_slider.value_changed.connect(func(value): view.set_opacity(value))
	row.add_child(opacity_slider)

func make_results(columns):
	var panel = PanelContainer.new()
	panel.custom_minimum_size.x = 290
	columns.add_child(panel)
	var scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var list = VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(list)
	headline = add_text(list, Look.TEXT)
	headline.add_theme_font_size_override("font_size", 19)
	chance_label = add_text(list, Look.TEXT)
	notes_label = add_text(list)
	damage_list = VBoxContainer.new()
	list.add_child(damage_list)

func fill_tanks():
	var last = ""
	for row in data["tanks"]:
		if row["era"] != last:
			last = row["era"]
			tank_menu.add_separator(last)
		tank_menu.add_item(row["name"] if row["year"] == 0 else "%s (%d)" % [row["name"], row["year"]])
		tank_menu.set_item_metadata(-1, row["id"])

func fill_shells():
	var last = ""
	for shell in data["shells"]:
		if shell["era"] != last:
			last = shell["era"]
			shell_menu.add_separator(last)
		shell_menu.add_item(shell["name"])
		shell_menu.set_item_metadata(-1, shell["name"])
	if shell_screen != null:
		shell_menu.add_separator("Yours")
		shell_menu.add_item("The shell you drew")
		shell_menu.set_item_metadata(-1, "drawn")

func select(menu, value):
	for i in range(menu.item_count):
		if menu.get_item_metadata(i) == value:
			menu.select(i)

func open_tank(id):
	tank = Rays.load_tank(id)
	for row in data["tanks"]:
		if row["id"] == id:
			info = row
	tank["nation"] = info["nation"]
	select(tank_menu, id)
	var text = "A person behind a 20 mm steel plate, to see what fragments do."
	if info["year"] > 0:
		text = "%s, %s t, crew of %d" % [info["nation"], str(info["weight_t"]).trim_suffix(".0"), tank["crew"].size()]
	if info["note"] != "":
		text += "\n" + info["note"] + "."
	facts_label.text = text
	view.show_tank(tank)
	# start by aiming at the driver from the front
	var target = tank["crew"][0]["center"]
	for person in tank["crew"]:
		if "river" in person["role"]:
			target = person["center"]
	direction = Vector3(-1, -0.06, -0.3).normalized()
	start = target - direction * 12000
	if not own_choice:
		shell_name = ERA_SHELLS[info["era"]]
		select(shell_menu, shell_name)
	design_changed()

func open_shell(value):
	shell_name = value
	select(shell_menu, value)
	design_changed()

# called after every change, and when the screen is opened
func design_changed():
	run_number += 1
	if tank == null or shell_name == "":
		return
	ammo = null
	shell_label.text = ""
	if shell_name == "drawn":
		var shell_info = Shapes.inspect_shell(shell_screen.drawing)
		shell_label.text = "\n".join(shell_info["problems"])
		if shell_info["problems"].is_empty():
			ammo = Shapes.drawn_ammo(shell_screen.drawing, shell_info)
	else:
		for shell in data["shells"]:
			if shell["name"] == shell_name:
				ammo = Designer.design_ammo(Designer.full_design(shell))
	if ammo != null:
		var hit = Flight.impact_at(ammo["muzzle_velocity"], shot["range_m"], ammo["calibre_mm"], ammo["mass_kg"], ammo["form_factor"], ammo["drag_table"])
		shell_label.text = "Hits with %d m/s, gets through about %d mm of steel" % [hit["velocity"], Designer.steel_penetration(ammo, shot["range_m"])]
	show_aim()

func aim(new_start, new_direction):
	start = new_start
	direction = new_direction
	run_number += 1
	show_aim()

# say what is on the way
func show_aim():
	view.show_aim(start, direction)
	var names = []
	var worth = 0.0
	var found = false
	for f in Rays.trace(tank, start, direction):
		if f[2] == "part" and tank["parts"][f[3]]["outside"]:
			names.append(tank["parts"][f[3]]["name"].to_lower())
		elif f[2] == "plate":
			var plate = tank["plates"][f[3]]
			var layer = Damage.plate_layer(plate, direction, tank["bhn"])
			worth += Damage.plate_worth(layer, "heat" if ammo != null and ammo["penetrator"]["type"] == "heat" else "")
			if plate["outer"]:
				names.append(plate["name"].to_lower())
				continue
			var kind = "%d mm of composite armour" % plate["mm"] if plate["composite"] else "%d mm" % plate["mm"]
			aim_label.text = "%s, %s, hit at %d°" % [plate["name"], kind, round(layer["angle"])]
			if not plate["layers"].is_empty():
				var rows = plate["layers"].map(func(row): return "%d mm %s" % [row[1], {"armour_steel": "steel", "fibreglass": "glass fibre"}.get(row[0], row[0])])
				aim_label.text += "\nMade of " + ", ".join(rows)
			if not names.is_empty():
				aim_label.text += "\nBehind: " + ", ".join(names)
			aim_label.text += "\nAs good as %d mm of steel" % round(worth)
			found = true
			break
	if not found:
		aim_label.text = "Only the " + ", ".join(names) if not names.is_empty() else "Nothing, the shot misses. Click on the tank"
	fire_button.disabled = ammo == null or (not found and names.is_empty())
	headline.text = "Click on the tank to aim, then press Fire" if ammo != null else "Fix the shell first"
	headline.add_theme_color_override("font_color", Look.MUTED)
	chance_label.text = ""
	notes_label.text = "The shot comes from where you look. Drag to %s, scroll to zoom." % ("move" if fast else "turn")
	show_crew(null)

# shows everyone in the tank, and after a shot what happened to them
func show_crew(result):
	clear(damage_list)
	add_label(damage_list, "Crew", Look.MUTED, 13)
	for i in range(tank["crew"].size()):
		var person = tank["crew"][i]
		var state = result["crew"][i] if result != null else 0
		var text = person["role"]
		if result != null:
			text += ": " + STATE_NAMES[state]
		var button = add_button(damage_list, text, func(): view.look_at_person(i), "Look at this person")
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.clip_text = true
		if state > 0:
			button.add_theme_color_override("font_color", TankView.STATE_COLORS[state].lightened(0.35 if state == 3 else 0.1))
		if result != null and not result["hurt"][i].is_empty():
			var organs = []
			var outside = []
			for number in result["hurt"][i]:
				var shape = person["shapes"][int(number)]
				(organs if shape["organ"] else outside).append(shape["name"].to_lower())
			var hit = organs + outside
			var line = add_text(damage_list)
			line.text = "Hit: " + ", ".join(hit.slice(0, 9)) + (" and %d more" % (hit.size() - 9) if hit.size() > 9 else "")
	if result == null:
		return
	# the same names together, like the two fuel tanks
	var worst = {}
	for i in range(tank["parts"].size()):
		if result["parts"][i] > 0:
			var part_name = tank["parts"][i]["name"]
			worst[part_name] = max(worst.get(part_name, 0.0), result["parts"][i])
	if worst.is_empty():
		return
	add_label(damage_list, "Parts", Look.MUTED, 13)
	for part_name in worst:
		var broken = worst[part_name] >= 1
		add_label(damage_list, "%s: %s" % [part_name, "broken" if broken else "damaged"], TankView.HIT_COLOR.lightened(0.2) if broken else Look.ACCENT, 14)

func fire():
	var this_ammo = ammo
	var this_tank = tank
	var this_start = start
	var this_direction = direction
	var range_m = shot["range_m"]
	var shoot = func(): return Damage.shoot_tank(this_ammo, this_tank, this_start, this_direction, range_m, rng)
	var result = shoot.call()
	view.show_shot(result)
	show_result(result)
	count_chance(shoot)

func show_result(result):
	headline.text = Damage.verdict(tank, result)
	headline.add_theme_color_override("font_color", Look.ACCENT if result["perforated"] else Look.STOPPED)
	var notes = []
	if result["shattered"]:
		notes.append("The shell broke up.")
	if result["ammo_burned"] and not result["exploded"]:
		notes.append("The ammo burned out through the roof, the crew was behind the doors.")
	if result["fire_out"]:
		notes.append("There was a fire, but it was put out.")
	if not result["exploded"] and result["perforated"] and not tank["parts"].is_empty():
		notes.append("Can move: %s. Can fire: %s." % ["yes" if result["can_move"] else "no", "yes" if result["can_fire"] else "no"])
	for warning in result["warnings"]:
		if not "Note: " + warning in notes:
			notes.append("Note: " + warning)
	notes_label.text = "\n".join(notes)
	show_crew(result)

# can't fight any more
static func is_knocked_out(result):
	return result["exploded"] or result["fire"] or (result["perforated"] and not result["can_move"] and not result["can_fire"])

# fire a lot more shots to get the chances
func count_chance(shoot):
	run_number += 1
	var this_run = run_number
	var most = 60 if fast else 150
	var longest = 1500 if fast else 3000
	var shots = 0
	var through = 0
	var out = 0
	var begin = Time.get_ticks_msec()
	while shots < most and (shots < SMALLEST_CHANCE_SHOTS or Time.get_ticks_msec() - begin < longest):
		var result = shoot.call()
		through += 1 if result["perforated"] else 0
		out += 1 if is_knocked_out(result) else 0
		shots += 1
		chance_label.text = "Firing more shots to find the chances..."
		# one shot per frame, so the picture keeps moving
		await get_tree().process_frame
		if this_run != run_number:
			return
	chance_label.text = "Gets through: %d%%\nKnocks it out: %d%%\n(from %d shots at this place)" % [round(100.0 * through / shots), round(100.0 * out / shots), shots]
	if tank["parts"].is_empty():
		chance_label.text = "Gets through: %d%% (from %d shots)" % [round(100.0 * through / shots), shots]

func set_slow(times):
	solid_view.slow = float(times)
	flat_view.slow = float(times)
	view.set_slow(times)

# fast mode has a 2D picture instead of the 3D model
func set_fast(on):
	fast = on
	var old = view
	view = flat_view if on else solid_view
	corner_button.visible = not on
	if view == old:
		return
	var result = old.result
	view.shown = old.shown.duplicate()
	view.opacity = old.opacity
	view.show_tank(tank)
	if result == null:
		# also changes the text about the mouse
		show_aim()
	else:
		view.show_aim(start, direction)
		view.show_shot(result)
		view.finish_shot()
	# don't keep both of them in memory
	old.show_tank(null)
	old.visible = false
	view.visible = true
