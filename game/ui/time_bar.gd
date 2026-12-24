# restart, pause and a slider to go to any moment of the shot
extends HBoxContainer

const Look = preload("res://ui/look.gd")

# gives the pictures that show the same shot, the first one says what time it is
var get_views
var restart_button = Button.new()
var pause_button = Button.new()
var slider = HSlider.new()
var label = Label.new()
# the shot goes on after the player lets go of the slider
var go_on = false

func _init(new_get_views):
	get_views = new_get_views
	restart_button.text = "Restart"
	restart_button.tooltip_text = "Show this shot again from the start (T)"
	restart_button.pressed.connect(restart)
	add_child(restart_button)
	pause_button.custom_minimum_size.x = 66
	pause_button.tooltip_text = "Stop the shot at this moment, or let it go on (P)"
	pause_button.pressed.connect(switch_pause)
	add_child(pause_button)
	slider.size_flags_horizontal = SIZE_EXPAND_FILL
	slider.size_flags_vertical = SIZE_SHRINK_CENTER
	slider.step = 0.01
	slider.tooltip_text = "Drag to any moment of the shot"
	slider.drag_started.connect(start_drag)
	slider.drag_ended.connect(func(_changed): end_drag())
	slider.value_changed.connect(go_to)
	add_child(slider)
	label.custom_minimum_size.x = 82
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	label.add_theme_color_override("font_color", Look.MUTED)
	add_child(label)
	show_time()

func _process(_delta):
	if is_visible_in_tree():
		show_time()

func can_play():
	return get_views.call()[0].can_play()

func is_over():
	var view = get_views.call()[0]
	return view.time >= view.get_length()

func show_time():
	var view = get_views.call()[0]
	var on = view.can_play()
	restart_button.disabled = not on
	pause_button.disabled = not on
	slider.editable = on
	pause_button.text = "Play" if on and (view.paused or is_over()) else "Pause"
	label.text = "%.2f / %.1f s" % [view.time, view.get_length()] if on else ""
	# without the signal, or it would move the shot
	if on:
		slider.max_value = view.get_length()
	slider.set_value_no_signal(view.time if on else 0.0)

func restart():
	if can_play():
		for view in get_views.call():
			view.restart()
		show_time()

func switch_pause():
	if not can_play():
		return
	if is_over():
		restart()
	else:
		set_paused(not get_views.call()[0].paused)

func set_paused(on):
	for view in get_views.call():
		view.set_paused(on)
	show_time()

func start_drag():
	go_on = not get_views.call()[0].paused and not is_over()
	set_paused(true)

func end_drag():
	if go_on:
		go_on = false
		set_paused(false)

func go_to(time):
	if not can_play():
		return
	# the player wants to look at this moment, so don't run away from it
	if is_over():
		set_paused(true)
	for view in get_views.call():
		view.set_time(time)
	show_time()
