# the screen for drawing a shell or a piece of armour
extends "res://ui/base_screen.gd"

const Canvas = preload("res://ui/canvas.gd")
const ModelView = preload("res://ui/model_view.gd")
const Shapes = preload("res://solver/shapes.gd")

const KIND_NAMES = {"AP": "solid steel shell (AP)", "APC": "steel shell with a cap (APC)", "HVAP": "tungsten core shell (HVAP)",
		"rod": "long rod (APFSDS)", "heat": "shaped charge (HEAT)"}
const HINTS = {
	"edit": "Drag corners to move them. Drag a dot between two corners to add one. Right click a corner to remove it.",
	"points": "Click to place corners. Click the first one again to close the shape, or double click to finish.",
	"free": "Hold the mouse button and draw. Let go to finish.",
}

# "shells" or "armours"
var kind = "shells"
var drawing = {"parts": []}
# what the drawn shell is, from Shapes.inspect_shell
var info = {}
var dirty = false
var fast = false

var canvas
var model_view
var model_box
var part_list
var number_fields
var point_fields
var info_label
var message_label
var hint_label
var mode_buttons = {}

func _init():
	designs = Shapes.drawings

func _ready():
	add_theme_stylebox_override("panel", Look.box(Look.BACKGROUND, 12, 0))
	load_saved()
	var columns = HBoxContainer.new()
	columns.add_theme_constant_override("separation", 12)
	add_child(columns)
	make_left(columns)
	make_canvas(columns)
	make_right(columns)
	fill_menu(kind)
	open_design(kind, designs[kind].keys()[0])

func help_text():
	if kind == "shells":
		return """Draw one half of a shell, the other half is mirrored. The 3D model shows how it looks.

1. Open a ready made shell to start with, or press Clear for empty paper.
2. Corners draws a part by clicking, Freehand by holding the mouse button, Move changes parts.
3. Pick a material for each part. Pick a pulse under Filler to test its fictional arcade pattern in Fire.
4. Draw armour next, then go to Fire. You can also fire your shell at a tank."""
	return """Draw plates from the side. The shot comes from the left.

1. Open ready made armour to start with, or press Clear for empty paper.
2. Corners draws a plate by clicking, Freehand by holding the mouse button, Move changes plates.
3. Pick a material for each plate. Pick a filler to give a plate a single-use arcade guard. Reset recharges it.
4. Go to Fire to test it with your shell."""

# --- the three parts of the screen ---

func make_left(parent):
	var list = make_side_panel(parent, "Shell" if kind == "shells" else "Armour", 315)
	add_open_menu(list, kind)
	add_label(list, "Draw a new part", Look.MUTED, 13)
	var row = HBoxContainer.new()
	list.add_child(row)
	add_mode_button(row, "Move", "edit", "Move and change the parts")
	add_mode_button(row, "Corners", "points", "Draw a part by clicking its corners")
	add_mode_button(row, "Freehand", "free", "Draw a part with the mouse")
	var tools = HBoxContainer.new()
	list.add_child(tools)
	add_button(tools, "Undo", func(): canvas.undo(), "Ctrl+Z or Cmd+Z")
	add_button(tools, "Show all", func(): canvas.fit())
	add_button(tools, "Clear", clear_drawing, "Start with empty paper, you can undo this")
	add_label(list, "Parts, the lower ones cover the ones above", Look.MUTED, 13)
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list.add_child(scroll)
	part_list = VBoxContainer.new()
	part_list.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(part_list)
	add_save_row(list, kind)

func add_mode_button(parent, text, mode, tooltip):
	var button = add_button(parent, text, func(): set_mode(mode), tooltip)
	button.toggle_mode = true
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	var on = Look.box(Look.ACCENT.darkened(0.45), 6)
	button.add_theme_stylebox_override("pressed", on)
	button.add_theme_stylebox_override("hover_pressed", on)
	mode_buttons[mode] = button

func make_canvas(parent):
	var list = VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	parent.add_child(list)
	canvas = Canvas.new()
	canvas.kind = kind
	canvas.size_flags_vertical = SIZE_EXPAND_FILL
	canvas.changed.connect(design_changed)
	canvas.selection_changed.connect(func():
		show_parts()
		show_point())
	list.add_child(canvas)
	hint_label = add_text(list)
	set_mode("edit")

func make_right(parent):
	var list = make_side_panel(parent, "", 330)
	list.get_child(0).queue_free()
	model_box = VBoxContainer.new()
	list.add_child(model_box)
	var top = HBoxContainer.new()
	model_box.add_child(top)
	add_label(top, "3D model", Look.TEXT, 20).size_flags_horizontal = SIZE_EXPAND_FILL
	model_view = ModelView.new()
	model_view.kind = kind
	model_view.custom_minimum_size.y = 290
	model_view.tooltip_text = "Drag to turn it, scroll to zoom"
	model_box.add_child(model_view)
	if kind == "shells":
		var check = CheckBox.new()
		check.text = "Cut open"
		check.button_pressed = true
		check.toggled.connect(func(on):
			model_view.cut_open = on
			design_changed())
		top.add_child(check)
	number_fields = VBoxContainer.new()
	list.add_child(number_fields)
	point_fields = VBoxContainer.new()
	list.add_child(point_fields)
	info_label = add_text(list, Look.TEXT)
	message_label = add_text(list, Look.ACCENT)

func set_mode(mode):
	canvas.set_mode(mode)
	hint_label.text = HINTS[mode]
	if mode == "points" and kind == "shells":
		hint_label.text += " Only draw one half, the other one is a mirror."
	for name in mode_buttons:
		mode_buttons[name].set_pressed_no_signal(name == mode)

func set_fast(on):
	fast = on
	canvas.set_fast(on)
	model_box.visible = not on
	design_changed()

# --- lists that depend on the drawing ---

func add_material_menu(parent, material, action):
	var menu = OptionButton.new()
	menu.size_flags_horizontal = SIZE_EXPAND_FILL
	menu.clip_text = true
	menu.fit_to_longest_item = false
	menu.add_separator("Special")
	for extra in (["explosive", "empty"] if kind == "shells" else ["empty"]):
		menu.add_item(Look.nice_name(extra))
		menu.set_item_metadata(-1, extra)
	for group in Look.GROUP_NAMES:
		menu.add_separator(Look.GROUP_NAMES[group])
		for name in Materials.materials:
			if Materials.materials[name]["group"] == group:
				menu.add_item(Look.nice_name(name))
				menu.set_item_metadata(-1, name)
	for i in range(menu.item_count):
		if menu.get_item_metadata(i) == material:
			menu.select(i)
	menu.item_selected.connect(func(i): action.call(menu.get_item_metadata(i)))
	parent.add_child(menu)

func show_parts():
	clear(part_list)
	for i in range(drawing["parts"].size()):
		add_part_card(i)

func add_part_card(i):
	var part = drawing["parts"][i]
	var is_selected = i == canvas.selected
	var card = PanelContainer.new()
	var style = Look.box(Look.BACKGROUND, 7, 5, 1)
	style.border_color = Look.ACCENT if is_selected else Look.BACKGROUND
	card.add_theme_stylebox_override("panel", style)
	card.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			canvas.select(i))
	part_list.add_child(card)
	var list = VBoxContainer.new()
	list.mouse_filter = MOUSE_FILTER_PASS
	card.add_child(list)
	var row = HBoxContainer.new()
	row.mouse_filter = MOUSE_FILTER_PASS
	list.add_child(row)
	var color = ColorRect.new()
	var group = Materials.materials[part["material"]]["group"] if Materials.materials.has(part["material"]) else ""
	color.color = Look.material_color(part["material"], group)
	color.custom_minimum_size.x = 10
	color.mouse_filter = MOUSE_FILTER_PASS
	row.add_child(color)
	add_material_menu(row, part["material"], func(material):
		canvas.remember()
		part["material"] = material
		if material == "empty":
			part.erase(FillerFX.FIELD)
		canvas.new_material = material
		canvas.select(i)
		design_changed())
	if part["material"] != "empty":
		add_filler_picker(list, part, kind == "armours", canvas.remember)
	if not is_selected:
		return
	var buttons = HBoxContainer.new()
	list.add_child(buttons)
	add_button(buttons, "Up", func(): move_part(i, i - 1), "Put it under the part above").disabled = i == 0
	add_button(buttons, "Down", func(): move_part(i, i + 1), "Put it on top of the part below").disabled = i == drawing["parts"].size() - 1
	add_button(buttons, "Copy", copy_part)
	add_button(buttons, "Remove", func():
		canvas.point = -1
		canvas.delete_selected())
	if kind == "armours" and part["material"] == "armour_steel":
		add_number(list, "Hardness", part, "bhn", 150, 500, 5, "BHN", "Normal armour is about 260")
		add_check(list, "Cast steel", part, "cast", "Cast armour is about 5% weaker than rolled")

# number boxes for the selected corner, for when the mouse is not exact enough
func show_point():
	clear(point_fields)
	if canvas.selected < 0 or canvas.point < 0:
		return
	add_label(point_fields, "Selected corner", Look.MUTED, 13)
	var p = drawing["parts"][canvas.selected]["points"][canvas.point]
	for i in range(2):
		var row = HBoxContainer.new()
		point_fields.add_child(row)
		var label = add_label(row, ["Along", "From middle" if kind == "shells" else "Height"][i], Look.MUTED)
		label.custom_minimum_size.x = 104
		var number = SpinBox.new()
		number.suffix = "mm"
		number.step = 0.1
		number.min_value = 0 if kind == "shells" and i == 1 else -20000
		number.max_value = 20000
		number.value = p[i]
		number.size_flags_horizontal = SIZE_EXPAND_FILL
		number.value_changed.connect(func(value):
			canvas.remember()
			drawing["parts"][canvas.selected]["points"][canvas.point][i] = value
			canvas.redraw()
			design_changed())
		row.add_child(number)

func show_number_fields():
	clear(number_fields)
	if kind != "shells":
		return
	add_number(number_fields, "Speed", drawing, "velocity", 200, 2000, 1, "m/s", "Speed when it leaves the gun")
	add_number(number_fields, "Gun size", drawing, "gun_mm", 20, 200, 1, "mm", "Only for long rods, other shells are as wide as the gun")
	add_number(number_fields, "Build quality", drawing, "build_quality", 50, 100, 1, "%", "Only for shaped charges, 100% is a laboratory one")

# --- things that happen when the user does something ---

func move_part(from, to):
	canvas.remember()
	var part = drawing["parts"].pop_at(from)
	drawing["parts"].insert(to, part)
	canvas.select(to)
	design_changed()

func copy_part():
	canvas.remember()
	var part = drawing["parts"][canvas.selected].duplicate(true)
	# move the copy a bit, or you wouldn't see it
	for p in part["points"]:
		p[0] += 20
	drawing["parts"].append(part)
	canvas.select(drawing["parts"].size() - 1)
	design_changed()

func clear_drawing():
	canvas.remember()
	drawing["parts"].clear()
	canvas.select(-1)
	design_changed()

func set_design(_kind, design):
	drawing = design
	canvas.open(drawing["parts"])
	show_number_fields()
	show_parts()

func get_design(_kind):
	return drawing

# a lot can change in one frame when the mouse moves, so only calculate once per frame
func design_changed():
	dirty = true

func _process(_delta):
	if dirty and is_visible_in_tree():
		update_info()

func update_info():
	dirty = false
	canvas.redraw()
	if not fast:
		model_view.show_parts(drawing["parts"])
	if kind == "armours":
		show_armour_info()
		return
	info = Shapes.inspect_shell(drawing)
	var text = "Length: %d mm, width: %s mm\nWeight: %.2f kg" % [info["length_mm"], str(snapped(info["calibre_mm"], 0.1)), info["mass_kg"]]
	if info["problems"].is_empty():
		text = "This is a " + KIND_NAMES[info["kind"]] + "\n" + text
		text += "\nEnergy: %.1f MJ\nNormal speed for this gun: %d m/s" % [info["energy_mj"], info["normal_speed"]]
		var ammo = Shapes.drawn_ammo(drawing, info)
		text += "\nGets through about %d mm of armour steel up close" % Shapes.Designer.steel_penetration(ammo)
	info_label.text = text
	message_label.text = "\n".join(info["problems"] + info["warnings"])
	message_label.add_theme_color_override("font_color", Look.ACCENT if info["problems"].is_empty() else Look.PROBLEM)

func show_armour_info():
	message_label.text = ""
	if drawing["parts"].is_empty():
		info_label.text = "Draw a shape first"
		return
	var text = "%d parts" % drawing["parts"].size()
	if canvas.selected >= 0:
		var points = drawing["parts"][canvas.selected]["points"]
		text += "\nSelected part: %d mm wide, %d mm high" % [
				Shapes.biggest(points, 0) - Shapes.smallest(points, 0), Shapes.biggest(points, 1) - Shapes.smallest(points, 1)]
	info_label.text = text + "\nThickness and angle are measured where the shot hits, on the Fire screen."
