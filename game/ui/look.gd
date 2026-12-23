# colours and styles for the whole game
extends RefCounted

const BACKGROUND = Color("14181d")
const PANEL = Color("1d232b")
const FIELD = Color("2a323c")
const LINE = Color("3a4552")
const TEXT = Color("e8e6df")
const MUTED = Color("98a3ae")
const ACCENT = Color("e8a33d")
const STOPPED = Color("6fb7cc")
const PROBLEM = Color("ef7d6b")

const GROUP_NAMES = {"metal": "Metals", "ceramic": "Ceramics and glass", "plastic": "Plastics and rubber",
		"composite": "Composites", "ground": "Concrete, ground and wood"}
const GROUP_COLORS = {"metal": Color("76879a"), "ceramic": Color("d5d0c0"), "plastic": Color("4f9c95"),
		"composite": Color("a39a4c"), "ground": Color("94775a")}

# explosive and empty space are not in the material list, because plates can't be made of them
const EXTRA_COLORS = {"explosive": Color("b8574a"), "empty": Color("14181d"),
		# some metals have their own colour, so you can recognise them
		"copper": Color("c9793f"), "brass": Color("c2a44e"), "gold": Color("dfb743"), "silver": Color("c9ced3"),
		"lead": Color("565c66"), "tungsten_alloy": Color("dde2e6"), "tungsten_carbide": Color("4b545e"),
		"depleted_uranium": Color("a7b98a"), "armour_steel": Color("6b7a8c"), "mild_steel": Color("93a1af")}

# steel shells get this colour when they are fired, or you can't see them inside of steel armour
const SHELL_STEEL = Color("c3a15c")

# "aluminium_5083" -> "Aluminium 5083"
static func nice_name(material):
	if material == "empty":
		return "Empty space"
	var text = material.replace("_", " ")
	return text[0].to_upper() + text.substr(1)

# materials in the same group get slightly different shades
static func material_color(material, group):
	if EXTRA_COLORS.has(material):
		return EXTRA_COLORS[material]
	var shade = (material.hash() % 9 - 4) / 28.0
	var color = GROUP_COLORS[group]
	return color.lightened(shade) if shade > 0 else color.darkened(-shade)

# wider at the sides, for buttons
static func button_box(color, side = 10, padding = 6):
	var style = box(color, padding, 6)
	style.content_margin_left = side
	style.content_margin_right = side
	return style

static func box(color, padding = 0, corner = 4, border = 0):
	var style = StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(corner)
	style.set_content_margin_all(padding)
	style.set_border_width_all(border)
	style.border_color = LINE
	return style

# small square with a border for the checkboxes
static func check_icon(color):
	var image = Image.create(18, 18, false, Image.FORMAT_RGBA8)
	image.fill(MUTED)
	image.fill_rect(Rect2i(1, 1, 16, 16), FIELD)
	image.fill_rect(Rect2i(4, 4, 10, 10), color)
	return ImageTexture.create_from_image(image)

static func make_theme():
	var theme = Theme.new()
	theme.default_font_size = 14
	theme.set_stylebox("panel", "PanelContainer", box(PANEL, 12, 6))
	theme.set_color("font_color", "Label", TEXT)
	for type in ["Button", "OptionButton", "CheckBox"]:
		theme.set_color("font_color", type, TEXT)
		theme.set_color("font_disabled_color", type, Color(MUTED, 0.5))
	for type in ["Button", "OptionButton"]:
		theme.set_stylebox("normal", type, button_box(FIELD))
		theme.set_stylebox("hover", type, button_box(LINE))
		theme.set_stylebox("pressed", type, button_box(LINE))
		theme.set_stylebox("disabled", type, button_box(Color(FIELD, 0.4)))
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		theme.set_stylebox(state, "CheckBox", box(Color(0, 0, 0, 0), 4))
	theme.set_icon("unchecked", "CheckBox", check_icon(FIELD))
	theme.set_icon("checked", "CheckBox", check_icon(ACCENT))
	theme.set_color("font_pressed_color", "CheckBox", TEXT)
	var focus = box(Color(0, 0, 0, 0), 6, 6, 1)
	focus.border_color = ACCENT
	for type in ["Button", "OptionButton", "LineEdit", "CheckBox"]:
		theme.set_stylebox("focus", type, focus)
	theme.set_stylebox("normal", "LineEdit", box(FIELD, 5))
	theme.set_color("font_color", "LineEdit", TEXT)
	theme.set_color("font_placeholder_color", "LineEdit", MUTED)
	theme.set_stylebox("slider", "HSlider", box(LINE, 2, 2))
	theme.set_stylebox("grabber_area", "HSlider", box(ACCENT.darkened(0.25), 2, 2))
	theme.set_stylebox("grabber_area_highlight", "HSlider", box(ACCENT, 2, 2))
	theme.set_stylebox("panel", "PopupMenu", box(FIELD, 6, 4, 1))
	theme.set_stylebox("panel", "TooltipPanel", box(BACKGROUND, 8, 4, 1))
	theme.set_color("font_color", "TooltipLabel", TEXT)
	theme.set_stylebox("panel", "ItemList", box(Color(0, 0, 0, 0), 2))
	theme.set_stylebox("focus", "ItemList", box(Color(0, 0, 0, 0), 2))
	theme.set_stylebox("hovered", "ItemList", box(LINE, 2))
	for state in ["selected", "selected_focus", "hovered_selected", "hovered_selected_focus"]:
		theme.set_stylebox(state, "ItemList", box(ACCENT.darkened(0.45), 2))
	theme.set_color("font_color", "ItemList", TEXT)
	theme.set_color("font_selected_color", "ItemList", TEXT)
	theme.set_constant("v_separation", "ItemList", 7)
	theme.set_stylebox("background", "ProgressBar", box(FIELD, 0, 3))
	theme.set_stylebox("fill", "ProgressBar", box(ACCENT, 0, 3))
	theme.set_constant("separation", "VBoxContainer", 6)
	theme.set_constant("separation", "HBoxContainer", 8)
	return theme
