# a button that opens a list you can search in, for menus that are too long to scroll through
extends Button

const Look = preload("res://ui/look.gd")

signal picked(value)

# {"title": text} or {"text", "value", "words": what you can search for}
var rows = []
var value = null
var popup = PopupPanel.new()
var search = LineEdit.new()
var list = ItemList.new()

func _init():
	alignment = HORIZONTAL_ALIGNMENT_LEFT
	clip_text = true
	icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	size_flags_horizontal = SIZE_EXPAND_FILL
	add_child(popup)
	popup.add_theme_stylebox_override("panel", Look.box(Look.FIELD, 8, 6, 1))
	var box = VBoxContainer.new()
	popup.add_child(box)
	search.placeholder_text = "Type to search"
	search.clear_button_enabled = true
	box.add_child(search)
	list.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(list)
	pressed.connect(open)
	search.text_changed.connect(func(_text): fill())
	search.text_submitted.connect(func(_text): pick_first())
	search.gui_input.connect(func(event):
		if event is InputEventKey and event.pressed and event.keycode == KEY_DOWN:
			list.grab_focus()
			var first = first_row()
			if first >= 0 and list.get_selected_items().is_empty():
				list.select(first)
			search.accept_event())
	# one click is enough
	list.item_clicked.connect(func(i, _place, button):
		if button == MOUSE_BUTTON_LEFT:
			pick(list.get_item_metadata(i)))
	list.item_activated.connect(func(i): pick(list.get_item_metadata(i)))

func add_title(title):
	rows.append({"title": title})

func add_row(row_text, row_value, words = ""):
	rows.append({"text": row_text, "value": row_value, "words": (row_text + " " + words).to_lower()})

# show this one, without the signal
func show_value(new_value):
	value = new_value
	for row in rows:
		if row.get("value") == value and row.has("value"):
			text = row["text"]

func open():
	search.text = ""
	fill()
	var rect = get_global_rect()
	var bounds = get_viewport_rect().size
	var above = rect.position.y - 12
	var below = bounds.y - rect.end.y - 12
	var height = min(max(above, below), 560)
	var width = min(max(size.x, 360), bounds.x - 20)
	var x = clamp(rect.position.x, 10, bounds.x - width - 10)
	var y = rect.end.y + 2 if below >= height else rect.position.y - height - 2
	popup.popup(Rect2i(x, y, width, height))
	search.grab_focus()

# only what fits to the search, every word has to be there
func fill():
	list.clear()
	var words = search.text.to_lower().split(" ", false)
	var title = null
	for row in rows:
		if row.has("title"):
			title = row["title"]
			continue
		if not Array(words).all(func(word): return word in row["words"]):
			continue
		if title != null:
			var i = list.add_item(title, null, false)
			list.set_item_custom_fg_color(i, Look.ACCENT)
			title = null
		var i = list.add_item(row["text"])
		list.set_item_metadata(i, row["value"])
		list.set_item_tooltip(i, row["text"])
		if row["value"] == value:
			list.select(i)
	if list.item_count == 0:
		list.add_item("Nothing found", null, false)
	elif not list.get_selected_items().is_empty():
		list.ensure_current_is_visible.call_deferred()

func first_row():
	for i in range(list.item_count):
		if list.is_item_selectable(i):
			return i
	return -1

func pick_first():
	var i = first_row()
	if i >= 0:
		pick(list.get_item_metadata(i))

func pick(new_value):
	if new_value == null:
		return
	popup.hide()
	show_value(new_value)
	picked.emit(new_value)

# the next or the one before
func step(by):
	var values = rows.filter(func(row): return row.has("value")).map(func(row): return row["value"])
	pick(values[posmod(values.find(value) + by, values.size())])
