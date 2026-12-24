# a picture with two layers: the picture itself and the text on top of it
# in fast mode the picture is drawn with big pixels, but the text stays sharp
extends Control

const FillerFX = preload("res://ui/filler_fx.gd")
const Look = preload("res://ui/look.gd")
const PIXEL = 4

var container = SubViewportContainer.new()
var viewport = SubViewport.new()
var picture = Control.new()
var overlay = Control.new()
var smooth = true
# the layer that is being drawn right now
var pen

func _init():
	clip_contents = true
	container.stretch = true
	container.mouse_filter = MOUSE_FILTER_IGNORE
	container.set_anchors_preset(PRESET_FULL_RECT)
	add_child(container)
	viewport.gui_disable_input = true
	container.add_child(viewport)
	viewport.add_child(picture)
	overlay.mouse_filter = MOUSE_FILTER_IGNORE
	overlay.set_anchors_preset(PRESET_FULL_RECT)
	add_child(overlay)
	picture.draw.connect(func():
		pen = picture
		pen.draw_rect(Rect2(Vector2.ZERO, size), Look.PANEL)
		draw_picture()
		# the picture can change where the text has to be
		overlay.queue_redraw())
	overlay.draw.connect(func():
		pen = overlay
		draw_overlay())
	resized.connect(redraw)
	set_fast(false)

func set_fast(on):
	smooth = not on
	container.stretch_shrink = PIXEL if on else 1
	container.texture_filter = TEXTURE_FILTER_NEAREST if on else TEXTURE_FILTER_LINEAR
	picture.scale = Vector2.ONE / (PIXEL if on else 1)
	redraw()

# the picture is only drawn again when something changed
func redraw():
	picture.size = size
	picture.queue_redraw()
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

# thinnest line that is still visible, one big pixel in fast mode
func thin():
	return 1.0 if smooth else float(PIXEL)

func draw_picture():
	pass

func draw_overlay():
	pass

func write(pos, text, color = Look.TEXT, font_size = 13, align = HORIZONTAL_ALIGNMENT_LEFT, width = -1):
	pen.draw_string(get_theme_default_font(), pos, text, align, width, font_size, color)
