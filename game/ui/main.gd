# the whole game: buttons at the top to switch between the screens
extends PanelContainer

const DrawScreen = preload("res://ui/draw_screen.gd")
const FireScreen = preload("res://ui/fire_screen.gd")
const Look = preload("res://ui/look.gd")
const NumberScreen = preload("res://scenes/designer.tscn")
const TankScreen = preload("res://ui/tank_screen.gd")

var settings_path = "user://settings.cfg"
var drawings_path = "user://drawings.json"
var designs_path = "user://designs.json"

var shell_screen
var armour_screen
var fire_screen
var number_screen
var tank_screen
var screens = []
var buttons = []
var fast_check

func _ready():
	theme = Look.make_theme()
	add_theme_stylebox_override("panel", Look.box(Look.BACKGROUND, 0, 0))
	var list = VBoxContainer.new()
	list.add_theme_constant_override("separation", 0)
	add_child(list)
	var margin = MarginContainer.new()
	for side in ["left", "right", "top"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	list.add_child(margin)
	var top = HBoxContainer.new()
	margin.add_child(top)

	shell_screen = DrawScreen.new()
	shell_screen.kind = "shells"
	armour_screen = DrawScreen.new()
	armour_screen.kind = "armours"
	fire_screen = FireScreen.new()
	fire_screen.shell_screen = shell_screen
	fire_screen.armour_screen = armour_screen
	tank_screen = TankScreen.new()
	tank_screen.shell_screen = shell_screen
	number_screen = NumberScreen.instantiate()
	shell_screen.save_path = drawings_path
	armour_screen.save_path = drawings_path
	number_screen.save_path = designs_path
	add_screen(top, list, "Draw shell", shell_screen)
	add_screen(top, list, "Draw armour", armour_screen)
	add_screen(top, list, "Fire", fire_screen)
	add_screen(top, list, "Design with numbers", number_screen)
	add_screen(top, list, "Tanks", tank_screen)

	var space = Control.new()
	space.size_flags_horizontal = SIZE_EXPAND_FILL
	top.add_child(space)
	fast_check = CheckBox.new()
	fast_check.text = "Fast mode"
	fast_check.tooltip_text = "Pixel graphics without 3D, for slow computers. The results stay the same."
	fast_check.toggled.connect(set_fast)
	top.add_child(fast_check)

	var settings = ConfigFile.new()
	settings.load(settings_path)
	fast_check.button_pressed = settings.get_value("graphics", "fast", false)
	show_screen(0)

func add_screen(top, list, text, screen):
	var button = Button.new()
	button.text = text
	button.toggle_mode = true
	button.add_theme_font_size_override("font_size", 16)
	var on = Look.box(Look.ACCENT, 6)
	button.add_theme_stylebox_override("pressed", on)
	button.add_theme_stylebox_override("hover_pressed", on)
	button.add_theme_color_override("font_pressed_color", Look.BACKGROUND)
	button.add_theme_color_override("font_hover_pressed_color", Look.BACKGROUND)
	var i = screens.size()
	button.pressed.connect(func(): show_screen(i))
	top.add_child(button)
	buttons.append(button)
	screen.size_flags_vertical = SIZE_EXPAND_FILL
	list.add_child(screen)
	screens.append(screen)

func show_screen(number):
	for i in range(screens.size()):
		screens[i].visible = i == number
		buttons[i].set_pressed_no_signal(i == number)
	if screens[number] in [fire_screen, tank_screen]:
		screens[number].design_changed()

func set_fast(on):
	for screen in screens:
		screen.set_fast(on)
	# only draw a new frame when something moves, and not more than 30 per second
	OS.low_processor_usage_mode = on
	Engine.max_fps = 30 if on else 0
	var settings = ConfigFile.new()
	settings.set_value("graphics", "fast", on)
	settings.save(settings_path)
