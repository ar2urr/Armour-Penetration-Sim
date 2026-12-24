# Check game-only response curves, accumulated score and replay isolation.
extends SceneTree
const Shield = preload("res://ui/arcade_shield.gd")
const FX = preload("res://ui/filler_fx.gd")
var errors = 0
var checks = 0

func check(ok, description):
	checks += 1
	if not ok:
		errors += 1
		print("FAIL ", description)

func _initialize():
	run.call_deferred()

func check_catalogue():
	var ids = FX.names()
	var curves = []
	var max_difference = 0.0
	var patterns = {}
	for id in ids:
		var trial = Shield.new()
		var profile = Shield.profile(id)
		patterns[profile.name] = true
		var hit = trial.hit([id], {}, [0])
		if hit.wave not in curves:
			curves.append(hit.wave)
		check(hit.events.size() == profile.beats, "pulse count " + id)
		check(hit.wave.size() == Shield.TICKS + 1 and hit.wave[0] == 0.0, "clock " + id)
		check(hit.after > 0 and hit.after < Shield.FULL, "bounded " + id)
		check(hit == Shield.new().hit([id], {}, [0]), "deterministic " + id)
		# Cross-check the fixed clock against an independent 8x denser sweep.
		var peak = 0.0
		for i in range(Shield.TICKS * 8 + 1):
			var total = 0.0
			for event in hit.events:
				var t = (i / 8.0 - event.tick) / Shield.HZ
				if t >= 0:
					total += event.strength * exp(-3 * t) * sin(19 * t)
			peak = max(peak, abs(total))
		var sampled = 0.0
		for value in hit.wave:
			sampled = max(sampled, abs(value))
		max_difference = max(max_difference, abs(peak - sampled))
		check(abs(peak - sampled) < 0.05, "sampled peak " + id)
		check(roundi(peak) == hit.raw, "rounded score " + id)
		var board = Shield.new()
		var guards = {0: id, 1: id}
		var first = board.hit([id], guards, [0, 0])
		check(first.ready == 1 and first.active == [0], "one charge per part " + id)
		check(first.blocked == min(hit.raw, profile.guard), "guard amount " + id)
		var second = board.hit([id], guards, [0])
		check(second.blocked == 0 and second.before == first.after and second.ready == 1, "spent " + id)
		var third = board.hit([id], guards, [1])
		check(third.active == [1] and third.ready == 0, "other part " + id)
		for i in range(12):
			board.hit([id], guards, [0])
		check(board.points == 0, "shield breaks and stays at zero " + id)
		board.reset()
		check(board.points == 100 and board.hits == 0 and board.spent.is_empty(), "reset " + id)
	print(curves.size(), " distinct waves, largest peak difference ", max_difference)
	check(curves.size() == ids.size(), "each catalogue entry has a distinct waveform")
	check(patterns.size() == 3, "all patterns available")
	var combo = Shield.new().hit(ids, {}, [0])
	check(combo.after >= 0 and combo.after < 100, "mixed pulse train")
	check(FX.shell_ids([{FX.FIELD: ids[0]}, {FX.FIELD: ids[0]}]) == [ids[0]], "duplicate choice")

func run():
	check_catalogue()
	var game = load("res://scenes/main.tscn").instantiate()
	game.settings_path = "user://arcade_test.cfg"
	game.drawings_path = "user://arcade_drawings.json"
	game.designs_path = "user://arcade_designs.json"
	root.add_child(game)
	await process_frame
	var ids = FX.names()
	var fire = game.fire_screen
	var number = game.number_screen
	game.shell_screen.drawing.parts[0][FX.FIELD] = ids[0]
	game.armour_screen.drawing.parts[0][FX.FIELD] = ids[1]
	number.shell[FX.FIELD] = ids[0]
	number.armour.layers[0][FX.FIELD] = ids[1]
	for screen in [fire, number]:
		game.show_screen(game.screens.find(screen))
		if screen == number:
			screen.design_changed()
		await process_frame
		var panel = screen.shield
		var view = screen.view if screen == fire else screen.drawing
		check(panel.visible and panel.guards.size() == 1, "custom build active")
		screen.fire()
		var first = panel.record.duplicate(true)
		check(not first.is_empty() and first.active == [0], "first activation")
		view.set_paused(true)
		for t in [0.2, 1.5, 0.9]:
			view.set_time(t)
			await process_frame
		view.restart()
		screen.set_fast(true)
		await process_frame
		screen.set_fast(false)
		check(first == panel.record and panel.state.hits == 1, "scrub and fast do not spend")
		screen.design_changed()
		screen.fire()
		check(panel.record.count == 2 and panel.record.blocked == 0, "repeat on same target")
		panel.reset_button.pressed.emit()
		check(panel.state.points == 100 and panel.state.spent.is_empty(), "reset button")
		screen.fire()
		check(panel.record.ready == 0 and panel.record.count == 1, "rearmed")
		screen.results.stop()
		panel.strike({}, [])
		check(panel.state.hits == 1, "miss has no score")
		panel.configure([], [], func(): return view)
		var untouched = {}
		panel.strike(untouched, [0])
		check(not panel.visible and untouched.is_empty(), "legacy design")
	var tanks = game.tank_screen
	game.show_screen(game.screens.find(tanks))
	tanks.open_shell("drawn")
	tanks.set_keep(true)
	tanks.fire()
	var saved = tanks.shield.record.duplicate(true)
	check(saved.get("count", 0) == 1, "first tank shot")
	tanks.fire()
	var latest = tanks.shield.state.points
	tanks.replay(0)
	check(tanks.shield.record == saved and tanks.shield.state.points == latest, "replay snapshot")
	tanks.repair()
	check(tanks.shield.state.points == 100 and tanks.shield.record.is_empty(), "repair")
	game.queue_free()
	await process_frame
	print("%d checks, %d errors" % [checks, errors])
	quit(1 if errors else 0)
