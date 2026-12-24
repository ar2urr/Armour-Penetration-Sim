# the screen with the real tanks: look inside, fire at them and see what gets hit
extends "res://ui/base_screen.gd"

const CutView = preload("res://ui/cut_view.gd")
const Damage = preload("res://solver/damage.gd")
const Designer = preload("res://solver/designer.gd")
const Flight = preload("res://solver/flight.gd")
const Picker = preload("res://ui/picker.gd")
const Rays = preload("res://solver/rays.gd")
const Shapes = preload("res://solver/shapes.gd")
const TankFlatView = preload("res://ui/tank_flat_view.gd")
const TankView = preload("res://ui/tank_view.gd")

const STATE_NAMES = ["fine", "wounded", "badly wounded", "out of action"]
const GROUP_TEXTS = {"crew": "Crew", "ammo": "Ammo", "fuel": "Fuel", "electronics": "Electronics", "engine": "Engine and drive", "outside": "Tracks"}
# a normal enemy from that time
const ERA_SHELLS = {"First World War": "77 mm field gun AP", "Between the wars": "45 mm AP", "Second World War": "88 mm APC (Tiger I)",
		"Cold War": "105 mm HEAT", "Modern": "120 mm tungsten rod", "Test stands": "75 mm APC (Sherman)"}
const PLACES = [["Front", 0.0, PI / 2], ["Side", 0.0, 0.0], ["Rear", 0.0, -PI / 2], ["Above", -PI / 2, 0.0], ["Corner", -0.25, 0.9]]
const SMALLEST_CHANCE_SHOTS = 15
# what to say about reactive armour before and after the shot, see facing_plate() in damage.gd
const BLOCK_AIM = {
	"worked": "The reactive armour here is still unused",
	"tandem": "Reactive armour, but the first charge of this shell sets it off",
	"blown": "The explosion will set off the reactive armour",
	"used": "The reactive armour here is used up",
	"small": "Has reactive armour, but this shell is too small to set it off",
}
const BLOCK_NOTES = {
	"worked": "The reactive armour went off. It works only once at this place.",
	"tandem": "The first charge set off the reactive armour, so the main one hit the armour behind it.",
	"blown": "The explosion set off the reactive armour.",
	"used": "The reactive armour here was already used up.",
	"small": "The shell was too small to set off the reactive armour.",
}

var data = JSON.parse_string(FileAccess.get_file_as_string("res://data/tanks.json"))
# so you can also use your own drawn shell
var shell_screen = null
var shot = {"range_m": 500.0}
var tank = null
var info = {}
var ammo = null
var shell_name = ""
# the shell as it is in the list, and the explosive that is used instead of the real one ("" is the real one)
var design = null
var filler = ""
var start = null
var direction = null
var fast = false
var run_number = 0
# keep the shell after the player picked one
var own_choice = false
# false: every shot hits a new tank. true: the damage stays until the player repairs it
var keep_damage = false
# what is broken from the shots before, see tank_state() in damage.gd, or null
var damage = null
# every shot at this tank: {"result", "ammo", "start", "direction", "name"}
var shots = []
var rng = RandomNumberGenerator.new()

# the one that is shown now, 3D or flat
var view
var solid_view
var flat_view
var corner_button
# the tank cut open along the last shot
var cut_view
var cut_check
var cut_big = false
var mode_buttons = []
var keep_buttons = {}
var keep_label
var repair_button
# only shown in X-ray mode
var inside_row
var guess_label
var hint_label
var tank_menu
var shell_menu
# only shown for shells with explosive inside
var filler_row
var filler_menu
var facts_label
var shell_label
var aim_label
var fire_button
var headline
var badges
var chance_label
var through_meter
var out_meter
var notes_label
var damage_list
var shot_list
var shield = ShieldPanel.new()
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
	make_view_buttons(middle)
	var stage = Control.new()
	stage.size_flags_vertical = SIZE_EXPAND_FILL
	stage.clip_contents = true
	middle.add_child(stage)
	add_time_bar(middle, func(): return [view, cut_view])
	for one in [solid_view, flat_view]:
		one.aimed.connect(aim)
		one.visible = one == view
		one.set_anchors_preset(PRESET_FULL_RECT)
		stage.add_child(one)
	cut_view = CutView.new()
	cut_view.clicked.connect(func(): place_cut(not cut_big))
	stage.add_child(cut_view)
	hint_label = add_label(stage, "", Look.MUTED, 13)
	hint_label.position = Vector2(12, 8)
	hint_label.mouse_filter = MOUSE_FILTER_IGNORE
	place_cut(false)
	set_solid(true)
	make_results(columns)
	fill_tanks()
	# the real rounds from the csv file come after the simple ones
	for shell in Designer.rounds_file["rounds"]:
		data["shells"].append(shell.merged({"era": shell["group"]}))
	fill_shells()
	fill_fillers()
	open_tank("sherman")

func make_controls(columns):
	var list = make_side_panel(columns, "1. Choose a tank", 325)
	tank_menu = add_picker(list, open_tank, "tank")
	facts_label = add_text(list)
	list.add_child(HSeparator.new())
	add_label(list, "2. Choose a shell", Look.TEXT, 20)
	shell_menu = add_picker(list, func(value):
		own_choice = true
		open_shell(value), "shell")
	filler_row = VBoxContainer.new()
	list.add_child(filler_row)
	add_label(filler_row, "Explosive inside", Look.MUTED, 14)
	filler_menu = add_picker(filler_row, func(value):
		filler = value
		design_changed(), "explosive")
	add_number(list, "Distance", shot, "range_m", 0, 4000, 50, "m")
	shell_label = add_text(list)
	shell_label.mouse_filter = MOUSE_FILTER_STOP
	list.add_child(HSeparator.new())
	add_label(list, "3. Click on the tank to aim", Look.TEXT, 20)
	aim_label = add_text(list, Look.TEXT)
	guess_label = add_text(list)
	guess_label.mouse_filter = MOUSE_FILTER_STOP
	guess_label.tooltip_text = "Only compares the two numbers. Every shot is a bit different, and a shell can bounce off when it hits at more than 70°. Rods and HEAT never bounce here"
	var space = Control.new()
	space.size_flags_vertical = SIZE_EXPAND_FILL
	list.add_child(space)
	keep_buttons = add_switch(list, [["Single shot", false, "Every shot hits a new tank"],
			["Multiple shots", true, "The damage stays, so you can fire at the same tank again and again (M)"]], set_keep, false)
	keep_label = add_text(list)
	var row = HBoxContainer.new()
	list.add_child(row)
	fire_button = add_fire_button(row, fire)
	fire_button.size_flags_horizontal = SIZE_EXPAND_FILL
	repair_button = add_button(row, "Repair", repair, "Make the tank new again (R)")
	add_slow_buttons(list, self)

# a menu with a search box, and buttons for the next one and the one before
func add_picker(parent, action, what):
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	parent.add_child(row)
	var menu = Picker.new()
	menu.picked.connect(action)
	menu.tooltip_text = "Click to choose or search a " + what
	add_button(row, "<", func(): menu.step(-1), "The %s before" % what)
	row.add_child(menu)
	add_button(row, ">", func(): menu.step(1), "The next " + what)
	return menu

func make_view_buttons(parent):
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	parent.add_child(row)
	var modes = add_switch(row, [["Normal", true, "The tank from the outside, with the holes and the fire (X)"],
			["X-ray", false, "See through the armour: crew, ammo, fuel and engine (X)"]], set_solid, true)
	mode_buttons = [modes[true], modes[false]]
	var places = HBoxContainer.new()
	places.add_theme_constant_override("separation", 3)
	row.add_child(places)
	add_label(places, "Look from ", Look.MUTED)
	for i in range(PLACES.size()):
		# the last one is the corner
		corner_button = add_button(places, PLACES[i][0], look_from_place.bind(i), "The shot always comes from where you look (%d)" % (i + 1))
	var space = Control.new()
	space.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(space)
	cut_check = CheckBox.new()
	cut_check.text = "Cutaway"
	cut_check.tooltip_text = "Show the tank cut open along the shot (C)"
	cut_check.button_pressed = true
	cut_check.toggled.connect(func(_on): place_cut(false))
	row.add_child(cut_check)

	inside_row = HBoxContainer.new()
	parent.add_child(inside_row)
	add_label(inside_row, "Show", Look.MUTED)
	for group in GROUP_TEXTS:
		var check = CheckBox.new()
		check.text = GROUP_TEXTS[group]
		check.button_pressed = true
		var color = {"crew": TankView.STATE_COLORS[0], "outside": Look.TEXT}.get(group, TankView.KIND_COLORS.get(group, Look.TEXT))
		for state in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]:
			check.add_theme_color_override(state, color.lightened(0.15))
		check.toggled.connect(func(on): view.set_shown(group, on))
		inside_row.add_child(check)
	add_label(inside_row, "Armour", Look.MUTED)
	opacity_slider = HSlider.new()
	opacity_slider.custom_minimum_size = Vector2(90, 24)
	opacity_slider.size_flags_horizontal = SIZE_EXPAND_FILL
	opacity_slider.max_value = 1.0
	opacity_slider.step = 0.01
	opacity_slider.value = view.opacity
	opacity_slider.tooltip_text = "How much you can see through the armour"
	opacity_slider.value_changed.connect(func(value): view.set_opacity(value))
	inside_row.add_child(opacity_slider)

func look_from_place(i):
	# in 2D there is no corner
	if PLACES[i][0] == "Corner" and fast:
		return
	view.look_from(PLACES[i][1], PLACES[i][2])
	view.look_at_all()

# normal mode or X-ray
func set_solid(on):
	for one in [solid_view, flat_view]:
		one.solid = on
	view.set_solid(on)
	for i in range(2):
		mode_buttons[i].set_pressed_no_signal((i == 0) == on)
	inside_row.visible = not on

# the cutaway is below the tank, or as big as the whole picture
func place_cut(big):
	cut_big = big
	cut_view.visible = cut_check.button_pressed
	for one in [solid_view, flat_view]:
		one.anchor_bottom = 0.54 if cut_view.visible else 1.0
		one.offset_bottom = 0
		one.visible = one == view and not (big and cut_view.visible)
	hint_label.visible = view.visible
	cut_view.anchor_right = 1.0
	cut_view.anchor_bottom = 1.0
	cut_view.anchor_top = 0.0 if big else 0.54
	cut_view.offset_top = 0 if big else 6
	cut_view.offset_right = 0
	cut_view.offset_bottom = 0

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
	list.add_theme_constant_override("separation", 8)
	shield.contact = TankView.FLY_END
	shield.reset_button.visible = false
	list.add_child(shield)
	headline = add_text(list, Look.TEXT)
	headline.add_theme_font_size_override("font_size", 22)
	badges = HFlowContainer.new()
	badges.add_theme_constant_override("h_separation", 5)
	badges.add_theme_constant_override("v_separation", 5)
	list.add_child(badges)
	notes_label = add_text(list)
	through_meter = add_meter(list, "Gets through")
	out_meter = add_meter(list, "Knocks it out")
	chance_label = add_text(list)
	chance_label.add_theme_font_size_override("font_size", 13)
	shot_list = VBoxContainer.new()
	list.add_child(shot_list)
	damage_list = VBoxContainer.new()
	list.add_child(damage_list)

# a name, a bar and a number, for the chances
func add_meter(parent, text):
	var box = VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	parent.add_child(box)
	var row = HBoxContainer.new()
	box.add_child(row)
	var title = add_label(row, text)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	var number = add_label(row, "")
	var bar = ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size.y = 8
	box.add_child(bar)
	box.visible = false
	return {"box": box, "name": title, "number": number, "bar": bar}

func set_meter(meter, share):
	meter["box"].visible = share != null
	if share != null:
		meter["bar"].value = share * 100
		meter["number"].text = "%d%%" % round(share * 100)

func hide_chances():
	set_meter(through_meter, null)
	set_meter(out_meter, null)
	chance_label.text = ""

# small coloured boxes: can it still move and fire, and how many people are fine
func show_badges(state):
	clear(badges)
	if state == null or tank["parts"].is_empty():
		return
	var good = Color("3f7d5a")
	var bad = Color("9a4238")
	var rows = []
	if state["exploded"]:
		rows.append(["Destroyed", bad])
	else:
		if state["fire"]:
			rows.append(["On fire", bad])
		rows.append(["Can move", good] if state["can_move"] else ["Can't move", bad])
		rows.append(["Can fire", good] if state["can_fire"] else ["Can't fire", bad])
	var able = state["crew"].filter(func(one): return one < 2).size()
	rows.append(["Crew %d of %d" % [able, tank["crew"].size()], good if able == tank["crew"].size() else bad if able == 0 else Color("8a6a2c")])
	for row in rows:
		var label = add_label(badges, row[0], Color.WHITE, 14)
		label.add_theme_stylebox_override("normal", Look.button_box(row[1], 8, 3))
		if "Crew" in row[0]:
			label.mouse_filter = MOUSE_FILTER_STOP
			label.tooltip_text = "How many can still do their job"

func fill_tanks():
	var last = ""
	for row in data["tanks"]:
		if row["era"] != last:
			last = row["era"]
			tank_menu.add_title(last)
		tank_menu.add_row(row["name"] if row["year"] == 0 else "%s (%d)" % [row["name"], row["year"]], row["id"], row["nation"] + " " + row["era"])

func fill_shells():
	var last = ""
	for shell in data["shells"]:
		if shell["era"] != last:
			last = shell["era"]
			shell_menu.add_title(last)
		shell_menu.add_row(shell["name"], shell["name"], " ".join([shell["era"], shell["type"], shell.get("country", ""), shell.get("kind", "")]))
	if shell_screen != null:
		shell_menu.add_title("Yours")
		shell_menu.add_row("The shell you drew", "drawn", "own")

func fill_fillers():
	filler_menu.add_row("As in the real round", "")
	var fillers = Designer.rounds_file["fillers"]
	var ids = fillers.keys()
	ids.sort_custom(func(a, b): return fillers[a]["tnt"] > fillers[b]["tnt"])
	filler_menu.add_title("Strongest first, compared to TNT")
	for id in ids:
		filler_menu.add_row("%s (%s)" % [fillers[id]["name"], str(snapped(fillers[id]["tnt"], 0.01))], id, fillers[id]["use"])
	filler_menu.show_value("")

# say it when a shell isn't a real one, or when something about it is a guess
func where_from(shell):
	if not shell.get("estimated", []).is_empty():
		return "\nEstimated: " + ", ".join(shell["estimated"])
	if shell.has("fitted_to"):
		return "\nExample shell, " + ("not fitted to a real round" if shell["fitted_to"] == null else "gets through as much as the " + shell["fitted_to"])
	return ""

# what is known about a real round, for the tooltip
func round_facts(shell):
	var rows = []
	if shell.has("group"):
		rows.append("%s, %s, %s" % [shell["group"], shell["country"], shell["kind"]])
	if not shell["published"].is_empty():
		rows.append("Published: " + ", ".join(shell["published"].map(func(row):
			return "%d mm at %d m" % [row[1], row[0]] + (" (plate at %d°)" % row[2] if row[2] > 0 else ""))))
		if shell.has("quality"):
			rows.append("Quality of these numbers: " + shell["quality"])
	if not shell.get("estimated", []).is_empty():
		rows.append("Not in the data, so estimated: " + ", ".join(shell["estimated"]))
	return "\n".join(rows)

# one line about the explosive
func filler_facts(burst):
	var used = Designer.rounds_file["fillers"][design["filler"]]
	var grams = burst["filler_kg"] * 1000
	var text = "\nCarries %s of %s, %.2f times TNT" % ["%d g" % grams if grams < 1000 else "%.1f kg" % burst["filler_kg"], used["name"].get_slice(" (", 0), used["tnt"]]
	if burst["waxed"]:
		text += ", waxed so a hard hit does not set it off"
	elif used["sensitive"]:
		text += ", a hard hit can set it off on the armour"
	if used["explosion_c"] != null:
		text += ", goes off at %d °C" % used["explosion_c"]
	elif used["no_heat"]:
		text += ", does not go off from heat alone"
	if not used["guessed"].is_empty():
		text += "\nNot in the data, so estimated: " + ", ".join(used["guessed"])
	return text

func open_tank(id):
	shield.reset()
	tank = Rays.load_tank(id)
	for row in data["tanks"]:
		if row["id"] == id:
			info = row
	tank["nation"] = info["nation"]
	tank_menu.show_value(id)
	damage = null
	shots = []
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
		shell_menu.show_value(shell_name)
	design_changed()

func open_shell(value):
	shell_name = value
	shell_menu.show_value(value)
	design_changed()

# called after every change, and when the screen is opened
func design_changed():
	run_number += 1
	if tank == null or shell_name == "":
		return
	ammo = null
	design = null
	shell_label.text = ""
	shell_label.tooltip_text = ""
	if shell_name == "drawn":
		var shell_info = Shapes.inspect_shell(shell_screen.drawing)
		shell_label.text = "\n".join(shell_info["problems"])
		if shell_info["problems"].is_empty():
			ammo = Shapes.drawn_ammo(shell_screen.drawing, shell_info)
			ammo["shell_fx"] = FillerFX.shell_ids(shell_screen.drawing["parts"])
	else:
		for shell in data["shells"]:
			if shell["name"] == shell_name:
				design = Designer.full_design(shell)
				if filler != "" and design.has("filler_kg") and design["type"] != "heat":
					design["filler"] = filler
					design["waxed"] = false
				ammo = Designer.design_ammo(design)
	# the jet of a HEAT shell depends on more than the explosive, so it can't be changed there
	filler_row.visible = design != null and design.has("filler_kg") and design["type"] != "heat"
	if ammo != null:
		var hit = Flight.impact_at(ammo["muzzle_velocity"], shot["range_m"], ammo["calibre_mm"], ammo["mass_kg"], ammo["form_factor"], ammo["drag_table"])
		var texts = {"HE": "Hits with %d m/s, the explosion breaks about %d mm of steel", "HESH": "Hits with %d m/s, breaks pieces off the back of up to %d mm of steel"}
		shell_label.text = texts.get(ammo["penetrator"]["type"], "Hits with %d m/s, gets through about %d mm of steel") % [hit["velocity"], Designer.steel_penetration(ammo, shot["range_m"])]
		if ammo.has("burst"):
			shell_label.text += filler_facts(ammo["burst"])
		if design != null:
			shell_label.text += where_from(design)
			if design.has("published"):
				shell_label.tooltip_text = round_facts(design)
	show_aim()

func aim(new_start, new_direction):
	start = new_start
	direction = new_direction
	run_number += 1
	show_aim()

# say what is on the way
func show_aim():
	if not keep_damage:
		shield.reset()
	shield.configure(ammo.get("shell_fx", []) if ammo != null else [], [], func(): return view)
	view.show_aim(start, direction, damage)
	cut_view.clear_shot()
	if not keep_damage:
		shots = []
	var names = []
	var worth = 0.0
	var found = false
	var holes = damage["holes"] if damage != null else []
	var radius = Damage.shell_radius(ammo) if ammo != null else 5.0
	var blocks = damage["blocks"] if damage != null else []
	var block = null
	for f in Rays.trace(tank, start, direction):
		if f[2] == "part" and tank["parts"][f[3]]["outside"]:
			names.append(tank["parts"][f[3]]["name"].to_lower())
		elif f[2] == "plate":
			var plate = tank["plates"][f[3]]
			var place = start + direction * f[0]
			var left = Damage.armour_left(holes, f[3], place, direction.normalized(), radius)
			var face = plate
			if ammo != null:
				var met = Damage.facing_plate(ammo, plate, f[3], place, direction, blocks, block != "tandem")
				face = met[0]
				block = met[1] if met[1] != null else block
			var layer = Damage.plate_layer(Damage.worn_plate(face, left), direction, tank["bhn"])
			worth += Damage.plate_worth(layer, ammo["penetrator"]["type"] if ammo != null else "")
			if plate["outer"]:
				names.append(plate["name"].to_lower())
				continue
			var kind = "%d mm of composite armour" % plate["mm"] if plate["composite"] else "%d mm" % plate["mm"]
			aim_label.text = "%s, %s, hit at %d°" % [plate["name"], kind, round(layer["angle"])]
			if not plate["layers"].is_empty():
				var rows = plate["layers"].map(func(row): return "%d mm %s" % [row[1], {"armour_steel": "steel", "glass_textolite": "glass textolite"}.get(row[0], row[0])])
				aim_label.text += "\nMade of " + ", ".join(rows)
			if not names.is_empty():
				aim_label.text += "\nBehind: " + ", ".join(names)
			if block != null:
				aim_label.text += "\n" + BLOCK_AIM[block]
			if left < 0.95:
				aim_label.text += "\n" + ("There is a hole here already" if left < 0.3 else "An earlier shot made it thinner here")
			aim_label.text += "\nAs good as %d mm of steel" % round(worth)
			found = true
			break
	if not found:
		aim_label.text = "Only the " + ", ".join(names) if not names.is_empty() else "Nothing, the shot misses. Click on the tank"
	guess_label.text = ""
	var wreck = damage != null and damage["exploded"]
	if found and ammo != null and not wreck:
		show_guess(worth)
	fire_button.disabled = ammo == null or wreck or (not found and names.is_empty())
	hint_label.text = "Click to aim, drag to %s, scroll to zoom" % ("move" if fast else "turn")
	headline.text = "Fix the shell first" if ammo == null else "The tank is destroyed" if wreck else "Ready to fire" if not fire_button.disabled else "The shot misses"
	headline.add_theme_color_override("font_color", Look.ACCENT if wreck else Look.MUTED)
	notes_label.visible = true
	notes_label.text = "Press Repair to get a new one." if wreck else "The shot comes from where you look."
	hide_chances()
	show_badges(damage)
	show_crew(damage)
	show_shots()
	show_keep()

# compares what the shell gets through with what is in the way
func show_guess(worth):
	var ratio = Designer.steel_penetration(ammo, shot["range_m"]) / max(worth, 1.0)
	var row = ["Should get through", Color("7fc79b")] if ratio > 1.15 else ["Should be stopped", Look.STOPPED] if ratio < 0.87 else ["Could go either way", Look.ACCENT]
	guess_label.text = row[0]
	if ammo["penetrator"]["type"] == "HESH" and ratio > 1.15:
		guess_label.text = "Should break pieces off the inside"
	guess_label.add_theme_color_override("font_color", row[1])

# --- one shot or many ---

func set_keep(on):
	for value in keep_buttons:
		keep_buttons[value].set_pressed_no_signal(value == on)
	if on == keep_damage:
		return
	keep_damage = on
	if on:
		# go on with the tank that is shown now
		if not shots.is_empty():
			damage = Damage.tank_state(shots[-1]["result"])
			fire_button.disabled = fire_button.disabled or damage["exploded"]
		show_shots()
		show_keep()
	else:
		repair()

func repair():
	shield.reset()
	damage = null
	shots = []
	run_number += 1
	show_aim()

func show_keep():
	repair_button.visible = keep_damage
	repair_button.disabled = shots.is_empty()
	keep_label.text = "Every shot hits a new tank."
	if keep_damage:
		keep_label.text = "The damage stays. " + ("No shots yet." if shots.is_empty() else "1 shot so far." if shots.size() == 1 else "%d shots so far." % shots.size())

# all shots at this tank, click on one to see it again
func show_shots():
	clear(shot_list)
	if not keep_damage or shots.is_empty():
		return
	add_label(shot_list, "Shots, click to see one again", Look.MUTED, 14)
	for i in range(shots.size() - 1, -1, -1):
		var one = shots[i]
		var button = add_button(shot_list, "%d. %s" % [i + 1, short_verdict(one["result"])], replay.bind(i), "%s\n%s\nClick to see it again" % [one["name"], Damage.verdict(tank, one["result"])])
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.clip_text = true

func short_verdict(result):
	var before = result["before"]
	if result["exploded"]:
		return "The ammo exploded"
	if result["missed"]:
		return "Hit something outside" if not result["path"].is_empty() else "Missed"
	if not result["perforated"] and not result["spalled"]:
		return "Bounced off" if result["ricochet"] else "Exploded outside" if result["burst"] != null else "Stopped"
	if result["fire"] and not (before != null and before["fire"]):
		return "Set it on fire"
	return "Went through" if result["perforated"] else "Broke the inside"

func replay(i):
	var one = shots[i]
	# the chances belong to the last shot
	run_number += 1
	hide_chances()
	view.show_aim(one["start"], one["direction"], damage)
	view.show_shot(one["result"])
	cut_view.show_shot(tank, one["ammo"], one["direction"], one["result"])
	show_result(one["result"])
	headline.text = "Shot %d: %s" % [i + 1, headline.text]

func press_key(key):
	match key:
		KEY_X:
			set_solid(not view.solid)
		KEY_C:
			cut_check.button_pressed = not cut_check.button_pressed
		KEY_M:
			set_keep(not keep_damage)
		KEY_R:
			if keep_damage and not shots.is_empty():
				repair()
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5:
			look_from_place(key - KEY_1)
		_:
			return super(key)
	return true

func help_text():
	return """1. Choose a tank and a shell. You can type to search in both lists.
2. Click on the tank to aim. The shot comes from where you look, so turn the tank first.
3. Press Fire. The picture below the tank shows it cut open along the shot, click on it to make it big.

Drag the slider under the picture to any moment of the shot. Restart shows it from the start, and you can change the slow motion while it runs.

Single shot: every shot hits a new tank.
Multiple shots: the damage stays. Break the tracks first, or hit the same place until you get through. Repair makes the tank new again.

Drawn shell pulses drain an arcade shield. Multiple shots keeps the score. Repair resets it.

The list has simple shells first, then real rounds sorted by gun. Point at the text below for the published numbers. HE explodes outside and breaks tracks and thin armour, HESH breaks pieces off the back of a solid plate, and filled AP shells explode behind the armour. You can also try another explosive in them. The text also says which numbers are estimated.

Some modern tanks have reactive armour. It works once at every place, then only the armour behind it is left. A tandem HEAT shell sets it off with a small first charge. Its strength is a published estimate, so a rod isn't bent or broken by it here.

Tests give the penetration of shells and rods. How the crew, the parts, the ammo and the fuel react is a guess.

Normal shows the tank from the outside, X-ray shows what is inside. Click on someone in the crew list to see them up close.

Keys: F fire, M single or multiple shots, R repair, X normal or X-ray, C cutaway, 1 to 5 look from another side, T restart the shot, P pause"""

# shows everyone in the tank, and after a shot what happened to them
func show_crew(result):
	clear(damage_list)
	add_label(damage_list, "Crew, click to look at someone", Look.MUTED, 14)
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
			line.text = "Hit: " + ", ".join(hit.slice(0, 4)) + (" and %d more" % (hit.size() - 4) if hit.size() > 5 else ", " + hit[4] if hit.size() == 5 else "")
			line.mouse_filter = MOUSE_FILTER_STOP
			line.tooltip_text = "\n".join(hit)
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
	add_label(damage_list, "Parts", Look.MUTED, 14)
	for part_name in worst:
		var broken = worst[part_name] >= 1
		add_label(damage_list, "%s: %s" % [part_name, "broken" if broken else "damaged"], TankView.HIT_COLOR.lightened(0.2) if broken else Look.ACCENT, 14)

func fire():
	if damage != null and damage["exploded"]:
		return
	var this_ammo = ammo
	var this_tank = tank
	var this_start = start
	var this_direction = direction
	var range_m = shot["range_m"]
	var before = damage if keep_damage else null
	var shoot = func(): return Damage.shoot_tank(this_ammo, this_tank, this_start, this_direction, range_m, rng, before)
	var result = shoot.call()
	if not keep_damage:
		shield.reset()
		shots = []
	if not result["missed"] and not result["path"].is_empty():
		shield.strike(result, [0])
	shots.append({"result": result, "ammo": ammo, "start": start, "direction": direction, "name": shell_menu.text})
	if keep_damage:
		damage = Damage.tank_state(result)
		fire_button.disabled = result["exploded"]
	show_shot(result)
	show_result(result)
	show_shots()
	show_keep()
	count_chance(shoot, before == null or not is_knocked_out(before))

func show_shot(result):
	view.show_shot(result)
	cut_view.show_shot(tank, ammo, direction, result)

func show_result(result):
	shield.show_record(result.get("arcade", {}))
	headline.text = Damage.verdict(tank, result)
	headline.add_theme_color_override("font_color", Look.ACCENT if result["perforated"] or result["spalled"] else Look.STOPPED)
	var notes = []
	if result["shattered"]:
		notes.append("The shell broke up.")
	if result["burst"] != null and result["burst"]["inside"]:
		notes.append("The explosive in the shell went off inside.")
	elif result["burst"] != null and result["burst"].get("why") == "impact":
		notes.append("The filling went off on the armour because the hit was hard enough.")
	elif result["burst"] != null and result["burst"].get("why") == "heat":
		notes.append("The filling went off because it got too hot.")
	if result["exploded"] and result["ammo_c"] >= 475.0:
		notes.append("The fire heated the ammo until it went off.")
	var pressed = result["pressed"].filter(func(state): return state > 0).size()
	if pressed > 0:
		notes.append("The pressure hurt %s." % ("everyone inside" if pressed == tank["crew"].size() else "%d of the crew" % pressed))
	if result["ammo_burned"] and not result["exploded"]:
		notes.append("The ammo burned out through the roof, the crew was behind the doors.")
	if result["fire_out"]:
		notes.append("There was a fire, but it was put out.")
	if result["block"] != null:
		notes.append(BLOCK_NOTES[result["block"]])
	if result["old_hole"]:
		notes.append("It went in where the armour was already open.")
	for warning in result["warnings"]:
		if not "Note: " + warning in notes:
			notes.append("Note: " + warning)
	if (result["perforated"] or result["spalled"]) and not tank["parts"].is_empty():
		notes.append("Wounds, fires and broken parts are estimates, not test results.")
	notes_label.text = "\n".join(notes)
	notes_label.visible = not notes.is_empty()
	show_badges(result)
	show_crew(result)

# can't fight any more
static func is_knocked_out(result):
	return result["exploded"] or result["fire"] or (not result["can_move"] and not result["can_fire"])

# fire a lot more shots to get the chances
func count_chance(shoot, count_out = true):
	run_number += 1
	var this_run = run_number
	var most = 60 if fast else 150
	var longest = 1500 if fast else 3000
	var count = 0
	hide_chances()
	var through = 0
	var out = 0
	var begin = Time.get_ticks_msec()
	while count < most and (count < SMALLEST_CHANCE_SHOTS or Time.get_ticks_msec() - begin < longest):
		var result = shoot.call()
		through += 1 if result["perforated"] or result["spalled"] else 0
		out += 1 if is_knocked_out(result) else 0
		count += 1
		chance_label.text = "Firing more shots to find the chances..."
		# one shot per frame, so the picture keeps moving
		await get_tree().process_frame
		if this_run != run_number:
			return
	set_meter(through_meter, float(through) / count)
	through_meter["name"].text = "Works inside" if ammo["penetrator"]["type"] in ["HE", "HESH"] else "Gets through"
	# it can't be knocked out twice
	set_meter(out_meter, float(out) / count if count_out and not tank["parts"].is_empty() else null)
	chance_label.text = "The same shot fired %d times" % count

func set_slow(times):
	for one in [solid_view, flat_view, cut_view]:
		one.set_slow(times)

# fast mode has a 2D picture instead of the 3D model
func set_fast(on):
	fast = on
	var old = view
	view = flat_view if on else solid_view
	corner_button.visible = not on
	cut_view.set_fast(on)
	if view == old:
		return
	var result = old.result
	view.shown = old.shown.duplicate()
	view.opacity = old.opacity
	view.show_tank(tank)
	if result == null and tank != null:
		# also changes the text about the mouse
		show_aim()
	else:
		view.show_aim(start, direction, damage)
		view.show_shot(result)
		# go on at the same moment
		view.paused = old.paused
		view.set_time(old.time)
	# don't keep both of them in memory
	old.show_tank(null)
	place_cut(cut_big)
