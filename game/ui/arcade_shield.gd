# A fictional spring shield for custom builds. Only catalogue keys, game time
# and the ordered list of touched part indices cross into this mini-game.
extends RefCounted

const FULL = 100
const HZ = 240
const TICKS = 432
const PATTERNS = ["Pulse", "Echo", "Ripple"]

var points = FULL
var spent = {}
var hits = 0

func reset():
	points = FULL
	hits = 0
	spent.clear()

# Stable across saves, catalogue sorting and frame rates. No CSV measurements.
static func profile(id):
	if id == "":
		return {"name": "Plain", "beats": 1, "interval": 0, "kick": 21.0, "guard": 0}
	var key = ("arcade-v1/" + id + "/pattern").hash()
	var type = key % 3
	return {"name": PATTERNS[type], "beats": type + 1, "interval": 38 + (key >> 4) % 39,
			"kick": 32.0 + (("arcade-v1/" + id + "/kick").hash() % 14001) / 1000.0, "guard": 10 + (key >> 13) % 19}

# One identical choice on several shell parts counts once. Share the pulse
# budget among distinct choices rather than rewarding duplicate geometry.
static func pulses(ids):
	var events = []
	var sources = [""] if ids.is_empty() else ids
	for id in sources:
		var p = profile(id)
		for i in range(p.beats):
			events.append({"id": id, "tick": i * p.interval, "strength": p.kick / (sqrt(p.beats) * sources.size())})
	return events

# Exact damped spring motion between impulses, sampled on a fixed game clock.
# The peak sets the arcade score. Rendering and chance trials never advance it.
static func response(events):
	var trace = PackedFloat32Array()
	trace.resize(TICKS + 1)
	for event in events:
		for tick in range(event.tick, TICKS + 1):
			var t = float(tick - event.tick) / HZ
			trace[tick] += event.strength * exp(-3.0 * t) * sin(19.0 * t)
	return trace

# Called once per actual shot. A plate can appear more than once in a drawing.
# A keyed charge fires once, even if that plate intersects the view twice.
func hit(ids, guards, touched):
	var activated = []
	var capacity = 0
	for index in touched:
		if not guards.has(index) or spent.has(index) or points == 0:
			continue
		spent[index] = true
		activated.append(index)
		capacity += profile(guards[index]).guard
	var events = pulses(ids)
	var wave = response(events)
	var peak = 0.0
	for sample in wave:
		peak = max(peak, abs(sample))
	var raw = roundi(peak)
	var blocked = mini(raw, capacity)
	var before = points
	points = maxi(0, points - (raw - blocked))
	hits += 1
	return {"before": before, "after": points, "count": hits, "raw": raw, "blocked": blocked,
			"active": activated, "ready": guards.size() - spent.size(), "wave": wave, "events": events}
