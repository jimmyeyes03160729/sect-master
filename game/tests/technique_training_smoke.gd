extends SceneTree
## Run: godot --headless --path game -s res://tests/technique_training_smoke.gd

class PickerFixture:
	extends "res://scripts/view/main.gd"

	func _autosave() -> void:
		pass  # Testing real click callbacks must not touch the player's save.


var failures: Array[String] = []


func _check(test: bool, label: String) -> void:
	if not test:
		failures.append(label)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var sim := SectSim.new(5021)
	for id in ["lieyan", "jingang", "hanshuang", "qingmu", "shuiyue"]:
		sim.library.append(id)
	_check(sim.technique_role("lieyan") == "offense", "fireball role")
	_check(sim.technique_role("jingang") == "defense", "shield role")
	_check(sim.technique_role("qingteng") == "defense", "heal role")
	_check(sim.technique_role("qingmu") == "enhancement", "HP bonus role")
	for d: Disciple in [sim.master, sim.disciples[0]]:
		d.element = "earth" # no element multiplier on this fixture
		d.comprehension = 50
		sim.set_technique(d, "tuna")
		d.tech_progress = 0.0
		_check(sim.set_side_technique(d, "lieyan") and sim.set_side_technique(d, "jingang"), "learn both side books")
		_check(not sim.set_side_technique(d, "qingmu"), "same role as main is rejected")
		_check(sim.active_techniques(d) == ["tuna", "lieyan", "jingang"], "three distinct roles in training")
		sim._practice_technique(d, 1.0)
		_check(is_equal_approx(d.tech_progress_for("tuna"), 1.0), "main trains at full speed")
		_check(is_equal_approx(d.tech_progress_for("lieyan"), 0.45) and is_equal_approx(d.tech_progress_for("jingang"), 0.45), "both side books train at 45%")
		_check(sim.set_side_technique(d, "hanshuang"), "replace the offense side slot")
		_check(is_equal_approx(d.tech_progress_for("lieyan"), 0.45), "inactive book retains progress")
		sim.set_technique(d, "lieyan")
		_check(is_equal_approx(d.tech_progress_for("lieyan"), 0.45) and is_equal_approx(d.tech_progress_for("tuna"), 1.0), "promoting and demoting retain progress")
		_check(sim.tech_training_role(d, "tuna") == "side" and sim.tech_training_role(d, "jingang") == "side", "previous main continues as a side when types differ")
		var before := sim.duel_fighter(d, 0)
		_check(sim.set_side_technique(d, "qingmu"), "replace enhancement slot")
		var after := sim.duel_fighter(d, 0)
		_check(is_equal_approx(float(after.max_hp) - float(before.max_hp), 7.0), "active enhancement adds battle HP")
		_check(float(after.max_mp) > 0.0 and is_equal_approx(float(after.max_mp), float(before.max_mp)), "side cultivation supplies mana")
		var learned: Array = after.spells.map(func(sp: Dictionary) -> String: return sp.id)
		_check(learned.has("lieyan") and learned.has("jingang") and learned.has("hanshuang"), "learned attack and defense spells coexist")
		_check(sim.set_side_technique(d, "qingmu") and sim.tech_training_role(d, "qingmu") == "", "side training can be paused")
		sim.set_side_technique(d, "qingmu")
		var last_level := d.tech_level("qingmu")
		d.set_tech_progress_for("qingmu", sim.tech_need(d, "qingmu") - 0.01)
		sim._practice_technique(d, 1.0)
		_check(d.tech_level("qingmu") == last_level + 1, "side books can advance a level")
	var saved := sim.to_save()
	var loaded := SectSim.new(17)
	_check(loaded.load_save(saved), "new save loads")
	_check(loaded.active_techniques(loaded.master) == sim.active_techniques(sim.master), "master side choices round trip")
	_check(is_equal_approx(loaded.disciples[0].tech_progress_for("tuna"), sim.disciples[0].tech_progress_for("tuna")), "side progress round trips")
	var legacy: Dictionary = saved.duplicate(true)
	legacy.master.erase("tech_side")
	legacy.master.erase("tech_book_progress")
	for d in legacy.disciples:
		d.erase("tech_side")
		d.erase("tech_book_progress")
	_check(loaded.load_save(legacy), "old save loads")
	_check(loaded.active_techniques(loaded.master).size() == 1 and is_equal_approx(loaded.master.tech_progress, float(legacy.master.tech_progress)), "legacy main slot and saved progress preserved")
	await _check_picker()
	for failure in failures:
		push_error(failure)
	if failures.is_empty():
		print("PASS — parallel technique training")
	quit(0 if failures.is_empty() else 1)


func _check_picker() -> void:
	var main := PickerFixture.new()
	main.run_founder_setup = false
	root.add_child(main)
	await process_frame
	# Keep the live scene's roster and its existing UI rows in sync.
	main.sim.library.assign(["tuna", "lieyan"])
	for target: Disciple in [main.sim.disciples[0], main.sim.master]:
		main.sim.set_technique(target, "tuna")
		if main.sim.tech_training_role(target, "lieyan") == "side":
			main.sim.set_side_technique(target, "lieyan")
		main._show_tech_picker(target.id)
		var add: Button
		for btn: Button in main._event_box.find_children("*", "Button", true, false):
			if btn.text == tr("UI_TECH_SET_SIDE"):
				add = btn
				break
		_check(add != null, "character picker provides an add-side button")
		if add != null:
			add.pressed.emit()
			_check(main.sim.tech_training_role(target, "lieyan") == "side", "actual add-side UI signal updates training")
			_check(main._event_box.find_children("*", "Button", true, false).any(
				func(btn: Button) -> bool: return btn.text == tr("UI_TECH_STOP_SIDE")), "picker refresh shows pause-side button")
		main._close_event_card()
	main.queue_free()
	await process_frame
