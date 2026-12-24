# check that the godot code gives the same answers as the python code
# run from the repo root with: godot --headless --path game --script res://tests/test_solver.gd
extends SceneTree

const Aftermath = preload("res://solver/aftermath.gd")
const ApLimit = preload("res://solver/ap_limit.gd")
const Damage = preload("res://solver/damage.gd")
const Designer = preload("res://solver/designer.gd")
const Flight = preload("res://solver/flight.gd")
const Heat = preload("res://solver/heat.gd")
const LongRod = preload("res://solver/long_rod.gd")
const Rays = preload("res://solver/rays.gd")
const Ricochet = preload("res://solver/ricochet.gd")
const RodErosion = preload("res://solver/rod_erosion.gd")
const Shapes = preload("res://solver/shapes.gd")
const Simulator = preload("res://solver/simulator.gd")

# gives back the random numbers that python used, in the same order
class PlaybackRng:
	var numbers = []
	var used = 0

	func next():
		used += 1
		return numbers[used - 1] if used <= numbers.size() else 0.0

	func randf():
		return next()

	func randfn(_mean, _sd):
		return next()

	func randf_range(_low, _high):
		return next()

var checks = 0
var errors = 0

func fail(text):
	errors += 1
	if errors <= 20:
		print("FAIL ", text)

# go through lists and dictionaries and compare every value inside
func check(text, got, expected):
	if expected is Dictionary:
		if not got is Dictionary or got.size() != expected.size():
			fail(text + ": different keys")
			return
		for key in expected:
			check(text + "." + key, got.get(key), expected[key])
	elif expected is Array:
		if not got is Array or got.size() != expected.size():
			fail(text + ": different size")
			return
		for i in range(expected.size()):
			check(text + "[" + str(i) + "]", got[i], expected[i])
	else:
		checks += 1
		if expected is float and (got is float or got is int):
			if not abs(got - expected) <= 1e-6 * max(1.0, abs(expected)):
				fail("%s: got %s, python has %s" % [text, got, expected])
		elif typeof(got) != typeof(expected) or got != expected:
			fail("%s: got %s, python has %s" % [text, got, expected])

func check_shells(answers):
	for a in answers:
		var i = a["inputs"]
		var shell = ApLimit.get_shell(i[0])
		var text = "shell " + str(i)
		check(text + " v50", ApLimit.v50(shell, i[1], i[2], i[3], i[4], 0.5), a["v50"])
		check(text + " shatter", ApLimit.shatter_probability(shell, 800, i[1], i[2], i[3]), a["shatter"])
		check(text + " chance", ApLimit.perforation_probability(shell, 800, i[1], i[2], i[3], i[4]), a["chance"])
		check(text + " extrapolated", ApLimit.extrapolated(shell, i[1], i[2], i[3]), a["extrapolated"])

func check_functions(answers):
	var shell = ApLimit.get_shell("M62")
	var got = {"penetration": ApLimit.penetration(shell, 800, 30), "interval": ApLimit.penetration_interval(shell, 800, 30)}
	got["flight"] = []
	for r in [0, 100, 1500, 3000]:
		got["flight"].append(Flight.impact_at(800, r, 88, 10.2, 0.56))
	got["obliquity"] = []
	for s in [0, 40, 70]:
		for a in [0, 30, 100]:
			got["obliquity"].append(Flight.impact_obliquity(s, a, 1))
	got["heat"] = []
	for z in range(0, 3000, 50):
		got["heat"].append(Heat.heat_penetration(Heat.make_jet(859.05, 114.1), z))
	got["ricochet"] = []
	for a in range(0, 90, 5):
		got["ricochet"].append(Ricochet.ricochet_probability(a))
	got["rods"] = []
	for material in ["tungsten", "du", "steel"]:
		got["rods"].append(LongRod.min_velocity(material, 17500, 260, 500))
		for a in [0, 60, 75]:
			got["rods"].append(LongRod.perforation_limit(material, 600, 25, 17500, 1600, 300, a, 7850.0, 500))
	got["working_length"] = LongRod.working_length(500, 25, 60, 10)
	var path = RodErosion.erode(600, 1600, 4.8e9, 17500.0, 7850.0, 1.3e9, 300)
	got["erosion"] = [path[50], path[-1]]
	check("functions", got, answers)

func check_designs(answers):
	for a in answers["shells"]:
		var shell = a["shell"]
		var ammo = Designer.design_ammo(shell)
		var got = {
			"shell": shell,
			"masses": Designer.shell_masses(shell),
			"problems": Designer.design_problems(shell),
			"warnings": Designer.design_warnings(shell),
			"speed": Designer.normal_speed(shell),
			"ammo": ammo,
			"steel": Designer.steel_penetration(ammo, 1000),
		}
		check("design", got, a)
	for a in answers["armours"]:
		check("armour layers", Designer.design_layers(a["armour"]), a["layers"])
		check("armour weight", Designer.armour_weight(a["armour"]), a["weight"])

func check_drawings(answers):
	for a in answers["shells"]:
		var info = Shapes.inspect_shell(a["drawing"])
		# part numbers are written as decimals in the file
		info["penetrator"] = float(info["penetrator"])
		check("drawn shell", info, a["info"])
		info["penetrator"] = int(info["penetrator"])
		check("drawn ammo", Shapes.drawn_ammo(a["drawing"], info), a["ammo"])
	for a in answers["shots"]:
		var layers = Shapes.drawn_layers(a["armour"], [0, a["armour"]["aim_y"]], a["up"], a["side"])
		for layer in layers:
			layer["part"] = float(layer["part"])
		check("drawn layers", layers, a["layers"])
		var rng = PlaybackRng.new()
		rng.numbers = a["numbers"]
		check("drawn shot", Simulator.simulate(a["ammo"], layers, 300, 0, 0, rng), a["result"])

func check_shots(answers):
	for i in range(answers.size()):
		var a = answers[i]
		var rng = PlaybackRng.new()
		rng.numbers = a["numbers"]
		var result = Simulator.simulate(a["ammo"], a["layers"], 700, a["slope"], a["side"], rng)
		check("shot " + str(i), result, a["result"])
		check("shot " + str(i) + " random numbers used", rng.used, float(a["numbers"].size()))

func vector(p):
	return Vector3(p[0], p[1], p[2])

# vectors in godot have fewer digits than the numbers in python, so these can be a little different
func check_near(text, got, expected):
	checks += 1
	if got.distance_to(vector(expected)) > 0.5:
		fail("%s: got %s, python has %s" % [text, got, expected])

# json has no whole numbers and no vectors
func read_state(saved):
	var state = saved.duplicate(true)
	for i in range(state["hurt"].size()):
		var hurt = {}
		for number in state["hurt"][i]:
			hurt[int(number)] = true
		state["hurt"][i] = hurt
	state["breaks"] = []
	state["crew"] = state["crew"].map(func(number): return int(number))
	state["used"] = state["used"].map(func(number): return int(number))
	for block in state["blocks"]:
		block["place"] = vector(block["place"])
	for hole in state["holes"]:
		hole["place"] = vector(hole["place"])
		hole["way"] = vector(hole["way"])
	return state

func check_tanks(answers):
	for i in range(answers.size()):
		var a = answers[i]
		var tank = Rays.load_tank(a["tank"])
		var rng = PlaybackRng.new()
		rng.numbers = a["numbers"]
		var result = Damage.shoot_tank(a["ammo"], tank, vector(a["o"]), vector(a["d"]), 200, rng, read_state(a["before"]) if a.has("before") else null)
		var expected = a["result"]
		var text = "tank shot %d (%s)" % [i, a["tank"]]
		check(text + " verdict", Damage.verdict(tank, result), a["verdict"])
		check(text + " random numbers used", rng.used, float(a["numbers"].size()))
		for key in ["missed", "perforated", "ricochet", "shattered", "spalled", "pressed", "plate", "exploded", "ammo_burned", "fire", "fire_out",
				"can_move", "can_fire", "parts", "crew", "block"]:
			check(text + " " + key, result[key], expected[key])
		for key in ["worth_mm", "angle", "impact_velocity"]:
			checks += 1
			if abs(result[key] - expected[key]) > 0.01 * max(1.0, expected[key]):
				fail("%s %s: got %s, python has %s" % [text, key, result[key], expected[key]])
		check(text + " used reactive armour", result["blocks"].map(func(block): return block["plate"]), expected["blocks"].map(func(block): return int(block["plate"])))
		check(text + " number of holes", result["holes"].size(), expected["holes"].size())
		for j in range(min(result["holes"].size(), expected["holes"].size())):
			check(text + " hole in plate", result["holes"][j]["plate"], expected["holes"][j]["plate"])
			check_near(text + " hole", result["holes"][j]["place"], expected["holes"][j]["place"])
			checks += 1
			if abs(result["holes"][j]["share"] - expected["holes"][j]["share"]) > 0.02:
				fail("%s how deep: got %s, python has %s" % [text, result["holes"][j]["share"], expected["holes"][j]["share"]])
		for j in range(tank["crew"].size()):
			var organs = result["hurt"][j].keys()
			organs.sort()
			check(text + " organs", organs, expected["hurt"][j])
		for j in range(expected["path"].size()):
			for k in range(2):
				check_near(text + " path", result["path"][j][k], expected["path"][j][k])
		for j in range(expected["fragments"].size()):
			check_near(text + " fragment", result["fragments"][j][1], expected["fragments"][j][1])
		if a.get("last") != null:
			check_near(text + " last fragment", result["fragments"][-1][1], a["last"][1])
		check(text + " has an explosion", result["burst"] != null, expected["burst"] != null)
		if result["burst"] != null and expected["burst"] != null:
			check(text + " explosion inside", result["burst"]["inside"], expected["burst"]["inside"])
			check(text + " explosion size", result["burst"]["tnt_kg"], expected["burst"]["tnt_kg"])
			check_near(text + " explosion", result["burst"]["place"], expected["burst"]["place"])

func check_rounds(answers):
	var rounds = Designer.rounds_file["rounds"]
	check("number of rounds", rounds.size(), answers.size())
	for i in range(min(rounds.size(), answers.size())):
		var ammo = Designer.design_ammo(Designer.full_design(rounds[i]))
		check(answers[i]["name"] + " ammo", ammo, answers[i]["ammo"])
		check(answers[i]["name"] + " steel", Designer.steel_penetration(ammo, 1000.0), answers[i]["steel"])

# the playback doesn't test godot's own random numbers, so compare the chance with the formula
func check_real_random():
	var shell = ApLimit.get_shell("M62")
	var ammo = Simulator.make_ammo(792, 76.2, 7.0, shell)
	var chance = ApLimit.perforation_probability(shell, 792, 135)
	var share = Simulator.estimate(ammo, [Simulator.make_plate(135)], 4000)
	print("chance from the formula: %.3f, from 4000 shots: %.3f" % [chance, share])
	checks += 1
	if abs(chance - share) > 0.03:
		fail("simulated chance is too far from the formula")
	# with no rng given every shot should be different
	var a = Simulator.simulate(ammo, [Simulator.make_plate(50)])
	var b = Simulator.simulate(ammo, [Simulator.make_plate(50)])
	checks += 1
	if a["residual_velocity"] == b["residual_velocity"]:
		fail("two random shots are the same")

func _init():
	var file = FileAccess.open("res://tests/python_answers.json", FileAccess.READ)
	var answers = JSON.parse_string(file.get_as_text())
	check_shells(answers["shells"])
	check_functions(answers["functions"])
	check_designs(answers["designs"])
	check_drawings(answers["drawings"])
	check_shots(answers["shots"])
	check_tanks(answers["tanks"])
	check_rounds(answers["rounds"])
	check_tanks(answers["explosives"])
	check_real_random()
	print("%d checks, %d errors" % [checks, errors])
	quit(1 if errors > 0 else 0)
