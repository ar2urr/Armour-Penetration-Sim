# things that every screen needs: labels, sliders, menus, and saving designs
extends PanelContainer

const ShieldPanel = preload("res://ui/shield_panel.gd")
const FillerFX = preload("res://ui/filler_fx.gd")
const Look = preload("res://ui/look.gd")
const Materials = preload("res://solver/materials.gd")
const TimeBar = preload("res://ui/time_bar.gd")

# ready made designs, like {"shells": {name: design}, "armours": {name: design}}
var designs = {}
# the ones made by the user
var saved = {"shells": {}, "armours": {}}
var save_path = ""

var menus = {}
var names = {}
var delete_buttons = {}
# only on the screens that show a shot
var time_bar = null

# every screen has its own version of these
func design_changed():
	pass

func set_design(_kind, _design):
	pass

func get_design(_kind):
	pass

# what the Help button shows
func help_text():
	return ""

# F fires on every screen that has a Fire button. Text boxes get their letters first
func _unhandled_key_input(event):
	if not is_visible_in_tree() or not event.pressed or event.echo or event.ctrl_pressed or event.meta_pressed or event.alt_pressed:
		return
	if press_key(event.keycode):
		get_viewport().set_input_as_handled()

func press_key(key):
	var button = get("fire_button")
	if key == KEY_F and button != null and not button.disabled:
		button.pressed.emit()
		return true
	if time_bar != null and time_bar.can_play() and key in [KEY_T, KEY_P]:
		if key == KEY_T:
			time_bar.restart()
		else:
			time_bar.switch_pause()
		return true
	return false

# fast mode: no 3D and pixels instead of smooth pictures
func set_fast(_on):
	pass

# --- small helpers for making the screen ---

func add_label(parent, text, color = Look.TEXT, font_size = 14):
	var label = Label.new()
	label.text = text
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label

# label that goes to the next line when the text is too long
func add_text(parent, color = Look.MUTED):
	var label = add_label(parent, "", color, 14)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label

func add_button(parent, text, action, tooltip = ""):
	var button = Button.new()
	button.text = text
	button.tooltip_text = tooltip
	button.pressed.connect(action)
	parent.add_child(button)
	return button

# the big orange button
func add_fire_button(parent, action):
	var button = add_button(parent, "Fire", action, "Fire the shell (F)")
	button.custom_minimum_size.y = 50
	button.add_theme_font_size_override("font_size", 20)
	for state in ["normal", "hover", "pressed"]:
		button.add_theme_stylebox_override(state, Look.button_box(Look.ACCENT if state == "normal" else Look.ACCENT.lightened(0.2), 10, 8))
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, Look.BACKGROUND)
	return button

# buttons next to each other where only one is on, options = [[text, value, tooltip]], returns {value: button}
func add_switch(parent, options, action, selected):
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	parent.add_child(row)
	var group = ButtonGroup.new()
	var buttons = {}
	for option in options:
		var button = add_button(row, option[0], func(): action.call(option[1]), option[2])
		button.toggle_mode = true
		button.button_group = group
		button.set_pressed_no_signal(option[1] == selected)
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			var color = Look.ACCENT.darkened(0.45) if "pressed" in state else Look.LINE if state == "hover" else Look.FIELD
			# many buttons have to fit next to each other
			button.add_theme_stylebox_override(state, Look.button_box(color, 4 if options.size() > 3 else 10))
		buttons[option[1]] = button
	return buttons

# a slider and a number box that change target[key]
func add_number(parent, text, target, key, low, high, step, unit, tooltip = ""):
	var row = HBoxContainer.new()
	row.tooltip_text = tooltip
	parent.add_child(row)
	var label = add_label(row, text, Look.MUTED)
	label.custom_minimum_size.x = 104
	var slider = HSlider.new()
	slider.size_flags_horizontal = SIZE_EXPAND_FILL
	slider.size_flags_vertical = SIZE_SHRINK_CENTER
	# or scrolling through the layers would change the numbers
	slider.scrollable = false
	row.add_child(slider)
	var number = SpinBox.new()
	number.suffix = unit
	number.custom_minimum_size.x = 112
	row.add_child(number)
	number.min_value = low
	number.max_value = high
	number.step = step
	# small numbers get more space on the slider when the range is very big
	number.exp_edit = low > 0 and high / low > 100
	number.value = target[key]
	# now they always have the same value
	number.share(slider)
	number.value_changed.connect(func(value):
		target[key] = value
		design_changed())
	return number

# a menu that changes target[key], options = {value: text}
func add_choice(parent, text, target, key, options, after = null):
	var row = HBoxContainer.new()
	parent.add_child(row)
	var label = add_label(row, text, Look.MUTED)
	label.custom_minimum_size.x = 104
	var menu = OptionButton.new()
	menu.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(menu)
	for value in options:
		menu.add_item(options[value])
		menu.set_item_metadata(-1, value)
		if value == target[key]:
			menu.select(menu.item_count - 1)
	menu.item_selected.connect(func(i):
		target[key] = menu.get_item_metadata(i)
		if after != null:
			after.call()
		design_changed())
	return menu

# One picker per part. The stored ID stays independent of the base material.
func add_filler_picker(parent, part, guard, before = Callable()):
	var row = HBoxContainer.new()
	parent.add_child(row)
	var label = add_label(row, "Filler", Look.MUTED, 13)
	label.tooltip_text = "Choose a filler for the arcade shield."
	label.mouse_filter = MOUSE_FILTER_STOP
	var menu = preload("res://ui/picker.gd").new()
	menu.name = "FillerPicker"
	row.add_child(menu)
	menu.add_row("No filler", "")
	var ids = FillerFX.names()
	menu.add_title("%d fillers · fictional arcade stats" % ids.size())
	for id in ids:
		var p = FillerFX.Shield.profile(id)
		var tag = "Guard %d" % p.guard if guard else p.name
		menu.add_row("%s · %s" % [tag, FillerFX.display_name(id)], id, id.replace("_", " ") + " " + FillerFX.ITEMS.data["fillers"][id]["name"])
	var refresh = func():
		var id = FillerFX.selected(part)
		menu.show_value(id)
		label.add_theme_color_override("font_color", Look.MUTED if id == "" else FillerFX.color(id))
		var hint = "One use per plate. Reset the shield to recharge." if guard else "Pulse, Echo and Ripple create one, two or three pulses."
		menu.tooltip_text = menu.text + "\n" + hint + "\nFictional shield points only. The shot model stays unchanged."
	refresh.call()
	menu.picked.connect(func(id):
		if id == FillerFX.selected(part):
			return
		if before.is_valid():
			before.call()
		if id == "":
			part.erase(FillerFX.FIELD)
		else:
			part[FillerFX.FIELD] = id
		refresh.call()
		design_changed())
	return menu

func add_check(parent, text, target, key, tooltip = ""):
	var check = CheckBox.new()
	check.text = text
	check.tooltip_text = tooltip
	check.button_pressed = target[key]
	check.toggled.connect(func(on):
		target[key] = on
		design_changed())
	parent.add_child(check)

# buttons to watch the shot slower, view is the picture of the shot
func add_slow_buttons(parent, view):
	var row = HBoxContainer.new()
	parent.add_child(row)
	add_label(row, "Slow motion", Look.MUTED).custom_minimum_size.x = 104
	var options = []
	for times in [1, 5, 10, 20, 30]:
		options.append(["Off" if times == 1 else "%dx" % times, times,
				"Normal speed" if times == 1 else "%d times slower, also during a shot. When it is over this shows it again." % times])
	var buttons = add_switch(row, options, func(times): view.set_slow(times), 1)
	buttons[1].get_parent().size_flags_horizontal = SIZE_EXPAND_FILL
	return row

# restart, pause and the slider for the time, get_views gives the pictures of the shot
func add_time_bar(parent, get_views):
	time_bar = TimeBar.new(get_views)
	parent.add_child(time_bar)

func clear(node):
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()

func make_side_panel(parent, title, width):
	var panel = PanelContainer.new()
	panel.custom_minimum_size.x = width
	parent.add_child(panel)
	var list = VBoxContainer.new()
	list.add_theme_constant_override("separation", 9)
	panel.add_child(list)
	add_label(list, title, Look.TEXT, 20)
	return list

# menu with the ready made and saved designs, and a row for saving, kind is "shells" or "armours"
func add_open_menu(parent, kind):
	var row = HBoxContainer.new()
	parent.add_child(row)
	var menu = OptionButton.new()
	menu.size_flags_horizontal = SIZE_EXPAND_FILL
	menu.clip_text = true
	menu.fit_to_longest_item = false
	menu.item_selected.connect(func(i): open_design(kind, menu.get_item_metadata(i)))
	row.add_child(menu)
	menus[kind] = menu
	delete_buttons[kind] = add_button(row, "Delete", func(): delete_design(kind), "Delete this saved design")

func add_save_row(parent, kind):
	var row = HBoxContainer.new()
	parent.add_child(row)
	var name_box = LineEdit.new()
	name_box.placeholder_text = "Name of your design"
	name_box.max_length = 40
	name_box.size_flags_horizontal = SIZE_EXPAND_FILL
	name_box.text_submitted.connect(func(_text): save_design(kind))
	row.add_child(name_box)
	names[kind] = name_box
	add_button(row, "Save", func(): save_design(kind))

# --- saving and opening designs ---

func load_saved():
	if not FileAccess.file_exists(save_path):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	if data is Dictionary and data.get("shells") is Dictionary and data.get("armours") is Dictionary:
		saved = data
	else:
		# keep the broken file, so nothing gets lost when a new one is saved
		DirAccess.rename_absolute(save_path, save_path + ".broken")
		print("could not read the saved designs, moved them to ", save_path, ".broken")

func write_saved():
	var file = FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		OS.alert("Could not save the design")
		return
	file.store_string(JSON.stringify(saved, "\t"))

func fill_menu(kind):
	var menu = menus[kind]
	menu.clear()
	menu.add_separator("Ready made")
	for design_name in designs[kind]:
		menu.add_item(design_name)
		menu.set_item_metadata(-1, design_name)
	if not saved[kind].is_empty():
		menu.add_separator("Your designs")
		for design_name in saved[kind]:
			menu.add_item(design_name)
			menu.set_item_metadata(-1, design_name)

func open_design(kind, design_name):
	var is_saved = saved[kind].has(design_name)
	# copy it, so changing it doesn't change the original
	var design = (saved[kind] if is_saved else designs[kind])[design_name].duplicate(true)
	set_design(kind, design)
	names[kind].text = design_name if is_saved else ""
	delete_buttons[kind].visible = is_saved
	var menu = menus[kind]
	for i in range(menu.item_count):
		if menu.get_item_metadata(i) == design_name:
			menu.select(i)
	design_changed()

func save_design(kind):
	var design_name = names[kind].text.strip_edges()
	if design_name == "":
		names[kind].grab_focus()
		return
	if designs[kind].has(design_name):
		# the ready made ones can't be replaced
		design_name += " (mine)"
	# another screen can use the same file, so read it again first
	load_saved()
	saved[kind][design_name] = get_design(kind).duplicate(true)
	write_saved()
	fill_menu(kind)
	open_design(kind, design_name)

func delete_design(kind):
	load_saved()
	saved[kind].erase(names[kind].text)
	write_saved()
	fill_menu(kind)
	open_design(kind, designs[kind].keys()[0])
