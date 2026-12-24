# shows what happened to a shot, and fires more of them to find the chance
extends PanelContainer

const Look = preload("res://ui/look.gd")

var headline
var chance_label
var notes_label
var table
# fast mode counts fewer shots
var fast = false
# goes up every time something changes, so old shots know they have to stop
var run_number = 0

func _init():
	var scroll = ScrollContainer.new()
	add_child(scroll)
	var lines = VBoxContainer.new()
	lines.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(lines)
	headline = add_label(lines, "", Look.TEXT, 20)
	chance_label = add_label(lines, "")
	notes_label = add_label(lines, "", Look.MUTED)
	for label in [headline, chance_label, notes_label]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	table = GridContainer.new()
	table.columns = 7
	table.add_theme_constant_override("h_separation", 11)
	table.add_theme_constant_override("v_separation", 5)
	lines.add_child(table)

func add_shield(panel):
	var lines = headline.get_parent()
	lines.add_child(panel)
	lines.move_child(panel, 0)

func add_label(parent, text, color = Look.TEXT, font_size = 14):
	var label = Label.new()
	label.text = text
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label

func clear_table():
	for child in table.get_children():
		table.remove_child(child)
		child.queue_free()

# stop counting shots
func stop():
	run_number += 1

func show_message(text):
	clear_table()
	headline.text = text
	headline.add_theme_color_override("font_color", Look.MUTED)
	chance_label.text = ""
	notes_label.text = ""

func result_text(result, kind, layers):
	if result["obliquity"] >= 90:
		return "Missed, the shell never reaches this side"
	if result["perforated"]:
		if kind == "heat":
			return "Went through, the jet could still cut %d mm of steel" % result["residual_depth_mm"]
		if kind == "rod":
			return "Went through, %d mm of rod left at %d m/s" % [result["residual_length_mm"], result["residual_velocity"]]
		return "Went through with %d m/s left" % result["residual_velocity"]
	if result["ricochet"]:
		return "Bounced off"
	var i = result["layers_perforated"]
	return "Stopped by layer %d, %s" % [i + 1, Look.nice_name(layers[i]["material"]).to_lower()]

func show_result(result, kind, layers):
	headline.text = result_text(result, kind, layers)
	headline.add_theme_color_override("font_color", Look.ACCENT if result["perforated"] else Look.STOPPED)
	chance_label.text = ""
	var notes = ["Hit at %d m/s, %d° away from straight on." % [result["impact_velocity"], round(result["obliquity"])]]
	if result["shattered"]:
		notes[0] += " The shell broke up."
	for warning in result["warnings"]:
		var line = "Note: " + warning
		if not line in notes:
			notes.append(line)
	notes_label.text = "\n".join(notes)
	clear_table()
	if result["layers"].is_empty():
		return
	for title in ["Layer", "Pressure", "Squeezed", "Hole edge", "Melted", "How it breaks", "Back breaks"]:
		add_label(table, title, Look.MUTED, 13)
	for layer in result["layers"]:
		add_label(table, Look.nice_name(layer["material"]), Look.TEXT, 13)
		add_label(table, "%.1f GPa" % layer["shock_pressure_gpa"], Look.TEXT, 13)
		add_label(table, "%.1f%%" % layer["compression_percent"], Look.TEXT, 13)
		add_label(table, "%d °C" % layer["hole_temperature_c"], Look.TEXT, 13)
		var melted = "no"
		if layer["melted_percent"] > 0:
			melted = "%d%%" % ceil(layer["melted_percent"])
			# some materials burn or break down instead of melting
			if layer["heat_effect"] != "melts":
				melted = layer["heat_effect"]
		add_label(table, melted, Look.TEXT, 13)
		add_label(table, layer["breakage"], Look.TEXT, 13)
		add_label(table, "yes" if layer["back_breaks_off"] else "no", Look.TEXT, 13)

# fire a lot more shots to get the chance, shoot is a function that fires one
func count_chance(shoot):
	run_number += 1
	var this_run = run_number
	var most = 100 if fast else 300
	var longest = 1000 if fast else 2000
	var shots = 0
	var hits = 0
	var start = Time.get_ticks_msec()
	var last_frame = start
	# stop early when it takes too long
	while shots < most and (shots < 20 or Time.get_ticks_msec() - start < longest):
		if shoot.call()["perforated"]:
			hits += 1
		shots += 1
		if Time.get_ticks_msec() - last_frame > (25 if fast else 8):
			chance_label.text = "Firing more shots to find the chance..."
			# let the game draw a frame so it doesn't freeze
			await get_tree().process_frame
			last_frame = Time.get_ticks_msec()
			if this_run != run_number:
				return
	chance_label.text = "Chance to get through: %d%% (%d of %d shots)" % [round(100.0 * hits / shots), hits, shots]
