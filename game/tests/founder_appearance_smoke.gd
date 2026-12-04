extends SceneTree
## Run this smoke in an isolated copy with an application name starting sect-founder-.

var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)


func _press(parent: Node, text: String) -> bool:
	for button: Button in parent.find_children("*", "Button", true, false):
		if button.text == text and not button.disabled:
			button.pressed.emit()
			return true
	return false


func _run() -> void:
	if not String(ProjectSettings.get_setting("application/config/name")).begins_with("sect-founder-"):
		push_error("Use an isolated project application name beginning sect-founder-.")
		quit(1)
		return
	SaveGame.delete()
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	await process_frame
	var main = current_scene
	main._start_screen._skip()
	_check(_press(main._start_screen, tr("UI_START_NEW")), "title opens founder picker")
	_check(main._event_panel.visible and main._choosing_founder, "new game opens founder picker")
	_check(main._event_panel.size.x <= main.size.x and main._event_panel.size.y <= main.size.y, "founder picker fits portrait viewport")
	main._autosave()
	_check(not SaveGame.exists(), "unconfirmed first-run preview cannot create a save")
	var heads := {}
	for d: Disciple in main.sim.disciples:
		heads[d.appearance.head] = true
	_check(heads.size() == main.sim.disciples.size(), "starting disciples are individually recognizable")
	var recruitment := SectSim.new(72)
	recruitment.levels["dorm"] = 2
	var candidate: Dictionary = recruitment.make_candidate("walkin")
	var recruited: Disciple = recruitment.recruit(candidate)
	_check(recruited != null and recruited.appearance == candidate.appearance, "recruit keeps the appearance shown before admission")
	if recruited != null:
		var retained := recruited.appearance.duplicate()
		recruited.job = "guard"
		_check(recruited.appearance == retained, "changing jobs leaves the new character's appearance alone")
	_check(_press(main._event_box, tr("LOOK_APRICOT")), "quick preset buttons available")
	_check(main._founder_parts.head == "disciple_apricot_f", "nonelder preset selected")
	# Third arrow button is previous-body: two head arrows, then two body arrows.
	var arrows: Array[Button] = []
	for b: Button in main._event_box.find_children("*", "Button", true, false):
		if b.text in ["‹", "›"]:
			arrows.append(b)
	_check(arrows.size() == 6, "separate head, body and expression controls")
	arrows[2].pressed.emit()
	_check(main._founder_parts.head == "disciple_apricot_f" and main._founder_parts.body == "disciple_celadon_m", "changing only outfit keeps head")
	var composed := ArtLibrary.paper_doll_frames(main._founder_parts, "sect_master", "down", 0, "idle")
	_check(composed.size() >= 2, "independent head and body layers compose")
	if composed.size() >= 2:
		var body_tex: AtlasTexture = composed[0].texture
		var head_tex: AtlasTexture = composed[1].texture
		_check(body_tex.atlas != head_tex.atlas, "preview uses separate source textures for the selected head and body")
	var looks := GameData.get_table("appearances")
	var shipped_heads: Array = looks.head_labels.keys()
	for id in looks.disciple_heads:
		if not shipped_heads.has(id):
			shipped_heads.append(id)
	for id in shipped_heads:
		_check(ArtLibrary.expression_choices(id).size() == 8, "all eight expressions available for " + id)
		var p := {"head": id, "body": id, "expression": "angry"}
		var front := ArtLibrary.paper_doll_frames(p, id, "down", 0, "idle")
		_check(front.size() == 2, "front expression is a separate texture: " + id)
		_check(ArtLibrary.paper_doll_frames(p, id, "up", 0, "walk").size() == 1, "back view does not overlay a face: " + id)
		_check(ArtLibrary.paper_doll_frames(p, id, "down", 0, "sleep").size() == 1, "sleep pose keeps authored face: " + id)
		_check(ArtLibrary.paper_portrait_frames(p, id).size() == front.size(), "expression remains in close-up: " + id)
	var person: Disciple = main.sim.disciples[0]
	var original := person.appearance.duplicate()
	person.mood = 96.0
	_check(ArtLibrary.member_portrait_parts(person).expression == "happy", "happy portrait responds to mood")
	person.injured_days = 1
	_check(ArtLibrary.member_portrait_parts(person).expression == "hurt" and person.appearance == original, "injury reaction doesn't mutate saved face")
	person.mood = 70.0
	person.injured_days = 0
	var battle := DuelView.new()
	battle.duel = DuelSim.new(main.sim.duel_fighter(person, 0), main.sim.duel_fighter(main.sim.disciples[1], 0), "spar", 42, main.sim.data)
	battle.duel.fighters[1].hp = float(battle.duel.fighters[1].max_hp) * 0.24
	battle.appearances[0] = original.duplicate()
	battle.appearances[1] = original.duplicate()
	_check(battle._fighter_expression_parts(1).expression == "nervous", "low HP looks nervous")
	battle._hurt_face[1] = 0.2
	_check(battle._fighter_expression_parts(1).expression == "hurt", "recent hit overrides nervous")
	battle.duel.over = true
	battle.duel.result = {"winner": 0, "loser": 1, "outcome": "ko"}
	_check(battle._fighter_expression_parts(0).expression == "smug" and battle._fighter_expression_parts(1).expression == "defeated", "winner and loser react differently")
	battle.duel.result.outcome = "stopped"
	_check(battle._fighter_expression_parts(1).expression == "confused", "stopped duel doesn't imply defeat")
	_check(battle.appearances[1] == original, "battle reactions don't mutate appearance")
	battle.free()
	var current_arrows: Array[Button] = []
	for b: Button in main._event_box.find_children("*", "Button", true, false):
		if b.text in ["‹", "›"]:
			current_arrows.append(b)
	current_arrows[5].pressed.emit()
	_check(main._founder_parts.expression == "happy", "expression picker cycles from natural to happy")
	if DisplayServer.get_name() != "headless" and not OS.get_cmdline_user_args().is_empty():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0])
	_check(_press(main._event_box, tr("UI_FOUNDER_BEGIN")), "opening the sect confirms selection")
	_check(not main._event_panel.visible and main._master_sprite.appearance == main.sim.master.appearance, "map founder uses selected appearance")
	_check(main.sim.master.appearance != {} and main.sim.master.id == -1, "authored parts stored without identity changes")
	var save := SectSim.new(7)
	_check(SaveGame.load_into(save) and save.master.appearance == main.sim.master.appearance, "real save round-trip preserves each part")
	_check(not save.set_founder_appearance({"head": "bad"}), "invalid part IDs are rejected without altering appearance")
	var legacy := save.to_save()
	legacy.master.erase("appearance")
	_check(save.load_save(legacy) and save.master.appearance.is_empty() and ArtLibrary.member_skin(save.master) == "sect_master", "older save keeps original elderly founder")
	# Use an existing atlas only as a resource-loading fixture, never as shipped expression art.
	var cfg := GameData.get_table("appearances")
	var atlas: Dictionary = ArtLibrary.data().characters.disciple_apricot_f
	cfg.expression_labels["fixture"] = "LOOK_EXPRESSION_FIXTURE"
	cfg.layers.expression["fixture"] = {"by_head": {"disciple_apricot_f": atlas}}
	_check(ArtLibrary.expression_choices("disciple_apricot_f").has("fixture") and not ArtLibrary.expression_choices("disciple_celadon_m").has("fixture"), "authored expressions only appear for compatible heads")
	var parts: Dictionary = main.sim.master.appearance.duplicate()
	parts.expression = "fixture"
	_check(ArtLibrary.paper_doll_frames(parts, "sect_master", "down", 0, "idle").size() == 3, "configured authored expression uses an independent third layer")
	cfg.expression_labels.erase("fixture")
	cfg.layers.expression.erase("fixture")
	main._set_tab(2)
	_check(_press(main._settings_view, tr("UI_RESTART")), "settings start existing restart confirmation")
	_check(_press(main._settings_view, tr("UI_RESTART_CONFIRM")), "confirm restart enters picker while preserving current save")
	_check(_press(main._event_box, tr("UI_RENAME_CANCEL")), "cancel closes restart picker")
	_check(not main._event_panel.visible and SaveGame.load_into(save) and save.master.appearance == main.sim.master.appearance, "cancel retains existing founder and save")
	main._restart_btn.pressed.emit()
	main._restart_btn.pressed.emit()
	_press(main._event_box, tr("LOOK_ROSE"))
	_check(_press(main._event_box, tr("UI_START_REPLACE")), "confirm new founder after restart")
	await scene_changed
	await process_frame
	main = current_scene
	_check(main.sim.master.appearance.get("head") == "disciple_rose_f" and not main._event_panel.visible, "restart reloads new save once and does not reopen picker")
	for failure in failures:
		push_error(failure)
	if failures.is_empty():
		print("PASS — founder paper-doll UI, independent parts, restart and legacy/disk saves")
	quit(0 if failures.is_empty() else 1)
