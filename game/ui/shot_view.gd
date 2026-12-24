# a picture that plays a shot. It can be stopped, slowed down and moved to any moment
# tank_view.gd has the same functions for the 3D picture, time_bar.gd uses them
extends "res://ui/view.gd"

var result = null
# how many times slower the shot is shown
var slow = 1.0
# in seconds, 0 is when the shell starts to fly
var time = 0.0
var paused = false

func _ready():
	set_process(false)

# when the shot is over, every picture has its own
func get_length():
	return 0.0

func can_play():
	return result != null

# Position a layer's flash on the playback timeline.
static func layer_time(at, front, end, begin_time, end_time, has_gap):
	var fraction = clamp((at - front) / max(end - front, 0.001), 0.0, 1.0)
	# Deform.way_in uses the first quarter of this interval for the outer body.
	if has_gap and at > front:
		fraction = 0.25 + 0.75 * fraction
	return lerp(begin_time, end_time, fraction)

func play():
	time = 0.0
	paused = false
	set_process(true)

func restart():
	paused = false
	set_time(0.0)

# go to any moment, back or forward
func set_time(new_time):
	if not can_play():
		return
	time = clamp(new_time, 0.0, get_length())
	set_paused(paused)
	redraw()

func set_paused(on):
	paused = on
	set_process(can_play() and not paused and time < get_length())

# a shot that is not over goes on with the new speed, one that is over is shown again
func set_slow(times):
	slow = float(times)
	if can_play() and time >= get_length():
		restart()

# go to the end right away
func finish_shot():
	set_time(get_length())

func _process(delta):
	time = min(time + delta / slow, get_length())
	if time >= get_length():
		set_process(false)
	redraw()
