# Shared by Fire, Design with numbers and the tank's drawn-shell replay.
extends VBoxContainer

signal reset_requested

const Shield = preload("res://ui/arcade_shield.gd")
const FX = preload("res://ui/filler_fx.gd")
const Look = preload("res://ui/look.gd")
var state = Shield.new()
var guards = {}
var sources = []
var target_parts = []
var record = {}
var title = Label.new()
var details = Label.new()
var meter = ProgressBar.new()
var reset_button = Button.new()
var chart = Control.new()
var get_view
var contact = 0.6
var cursor = -1

func _init():
	visible = false
	add_theme_constant_override("separation", 4)
	var row = HBoxContainer.new()
	add_child(row)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 14)
	row.add_child(title)
	reset_button.text = "Reset"
	reset_button.tooltip_text = "Restore the arcade shield and all guard charges"
	reset_button.pressed.connect(func(): reset_requested.emit())
	row.add_child(reset_button)
	var strip = HBoxContainer.new()
	add_child(strip)
	meter.show_percentage = false
	meter.size_flags_horizontal = SIZE_EXPAND_FILL
	meter.size_flags_vertical = SIZE_SHRINK_CENTER
	meter.custom_minimum_size.y = 8
	strip.add_child(meter)
	chart.custom_minimum_size = Vector2(100, 24)
	chart.draw.connect(draw_wave)
	strip.add_child(chart)
	details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.add_theme_font_size_override("font_size", 13)
	details.add_theme_color_override("font_color", Look.MUTED)
	add_child(details)
	tooltip_text = "Fictional game points. Each guard works once. The wave shows shield motion during replay. Penetration and damage are separate."
	mouse_filter = MOUSE_FILTER_STOP

func configure(ids, parts, view_getter):
	get_view = view_getter
	sources = ids
	if parts != target_parts:
		target_parts = parts.duplicate(true)
		state.reset()
	guards = {}
	for i in range(parts.size()):
		var id = FX.selected(parts[i])
		if id != "" and parts[i].get("material") != "empty":
			guards[i] = id
	show_record({})

func reset():
	state.reset()
	show_record({})

func strike(result, touched):
	if (sources.is_empty() and guards.is_empty()) or touched.is_empty():
		show_record({})
		return
	var report = state.hit(sources, guards, touched)
	result["arcade"] = report
	show_record(report)

func show_record(report):
	record = report
	visible = not (record.is_empty() and sources.is_empty() and guards.is_empty())
	chart.visible = not record.is_empty()
	reset_button.disabled = state.hits == 0
	cursor = -1
	var score = report.get("after", state.points)
	var shade = Look.STOPPED if score > 0 else Look.PROBLEM
	title.text = "Arcade shield   %d / 100" % score if score > 0 else "Arcade shield   BROKEN"
	title.add_theme_color_override("font_color", shade)
	meter.add_theme_stylebox_override("fill", Look.box(shade, 0, 3))
	meter.value = score
	var lines = []
	if record.is_empty():
		var patterns = sources.map(func(id): return Shield.profile(id).name)
		lines.append(" + ".join(patterns) if not patterns.is_empty() else "Plain hit")
	else:
		lines.append("Hit %d" % record.count)
		lines.append("%d pulse%s" % [record.events.size(), "" if record.events.size() == 1 else "s"])
		lines.append("%d lost" % (record.before - record.after))
		if record.blocked > 0:
			lines.append("%d blocked" % record.blocked)
	if not guards.is_empty():
		lines.append("%d/%d guards ready" % [report.get("ready", guards.size() - state.spent.size()), guards.size()])
	details.text = "  ·  ".join(lines)
	chart.queue_redraw()

func _process(_delta):
	if not is_visible_in_tree() or record.is_empty():
		return
	var tick = clampi(roundi((get_view.call().time - contact) * Shield.HZ), 0, Shield.TICKS)
	if tick != cursor:
		cursor = tick
		chart.queue_redraw()

func draw_wave():
	if record.is_empty():
		return
	var mid = chart.size.y * 0.5
	var width = chart.size.x
	var points = PackedVector2Array()
	for i in range(0, Shield.TICKS + 1, 3):
		points.append(Vector2(width * i / Shield.TICKS, mid - record.wave[i] * mid / 48.0))
	chart.draw_line(Vector2(0, mid), Vector2(width, mid), Look.LINE)
	chart.draw_polyline(points, Look.STOPPED, 1.4, true)
	for event in record.events:
		var mark = Vector2(width * event.tick / Shield.TICKS, mid)
		chart.draw_circle(mark, 2.2, Look.ACCENT if event.id == "" else FX.color(event.id))
	var x = width * max(0, cursor) / Shield.TICKS
	chart.draw_line(Vector2(x, 0), Vector2(x, chart.size.y), Look.ACCENT, 1.5)
