# The editors use the catalogue names for cosmetic effects. They never feed
# a custom mix, mass or explosive property back into the simulation.
extends RefCounted

const ITEMS = preload("res://data/rounds.json")
const FIELD = "filler_fx"
static var sorted_ids = []

static func selected(part):
	var id = part.get(FIELD, "")
	return id if ITEMS.data["fillers"].has(id) else ""

# Short labels fit in the part cards. Keep the full name searchable.
static func display_name(id):
	return ITEMS.data["fillers"][id]["name"].get_slice(" (", 0)

static func names():
	if not sorted_ids.is_empty():
		return sorted_ids
	var options = ITEMS.data["fillers"]
	var ids = options.keys()
	ids.sort_custom(func(a, b): return options[a]["name"].naturalnocasecmp_to(options[b]["name"]) < 0)
	sorted_ids = ids
	return ids

static func color(id):
	return Color.from_hsv((id.hash() % 359) / 359.0, 0.57, 0.96)

static func tint(part, base):
	var id = selected(part)
	return base if id == "" else base.lerp(color(id), 0.62)

static func shell_ids(parts):
	var ids = []
	for part in parts:
		var id = selected(part)
		if id != "" and not ids.has(id):
			ids.append(id)
	return ids

# Replay time drives every spark, including when scrubbing backwards.
static func burst(pen, pos, id, elapsed, plate = false):
	if id == "" or elapsed < 0 or elapsed >= 0.62:
		return
	var t = elapsed / 0.62
	var fade = (1.0 - t) * (1.0 - t)
	var shade = color(id)
	var radius = 6.0 + (62 if plate else 91) * (1.0 - pow(1.0 - t, 3))
	var angle = PI if plate else 0.0
	pen.draw_arc(pos, radius, angle - 1.48, angle + 1.48, 32, Color(shade, fade * 0.78), 2.0, true)
	pen.draw_circle(pos, radius * 0.42, Color(shade, fade * 0.28))
	for i in range(14):
		var ray = Vector2.from_angle(angle + (i / 13.0 - 0.5) * 2.9)
		var tip = radius * (0.5 + ((id.hash() + i * 17) % 31) / 44.0)
		pen.draw_line(pos + ray * tip * 0.71, pos + ray * tip, Color(shade.lightened(0.32), fade), 2, true)
