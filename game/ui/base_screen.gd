# things that every screen needs: labels, sliders, menus, and saving designs
extends PanelContainer

const Look = preload("res://ui/look.gd")
const Materials = preload("res://solver/materials.gd")

# ready made designs, like {"shells": {name: design}, "armours": {name: design}}
var designs = {}
# the ones made by the user
var saved = {"shells": {}, "armours": {}}
var save_path = ""

var menus = {}
var names = {}
var delete_buttons = {}

# every screen has its own version of these
func design_changed():
	pass

func set_design(_kind, _design):
	pass

func get_design(_kind):
	pass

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
	var label = add_label(parent, "", color, 13)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label

func add_button(parent, text, action, tooltip = ""):
	var button = Button.new()
	button.text = text
	button.tooltip_text = tooltip
	button.pressed.connect(action)
	parent.add_child(button)
	return button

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
	var group = ButtonGroup.new()
	for times in [1, 5, 10, 20, 30]:
		var button = add_button(row, "Off" if times == 1 else "%dx" % times, func(): view.set_slow(times),
				"Normal speed" if times == 1 else "%d times slower. After a shot this shows it again." % times)
		button.toggle_mode = true
		button.button_group = group
		button.button_pressed = times == 1
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		# five buttons have to fit next to each other
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			var color = Look.ACCENT.darkened(0.45) if "pressed" in state else Look.LINE
			var box = Look.box(color, 6)
			box.content_margin_left = 2
			box.content_margin_right = 2
			button.add_theme_stylebox_override(state, box)
	return row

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
