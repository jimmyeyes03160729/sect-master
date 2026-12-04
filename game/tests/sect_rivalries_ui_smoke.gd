extends SceneTree
## Run in an isolated project user folder. -- <folder> saves three rendered previews.

class Fixture:
	extends "res://scripts/view/main.gd"

	func _autosave() -> void:
		pass


var failures: Array[String] = []
var output_dir := ""


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		output_dir = args[0]
	_run.call_deferred()


func _check(value: bool, label: String) -> void:
	if not value:
		failures.append(label)


func _press(main: Fixture, label: String) -> bool:
	for b: Button in main._event_box.find_children("*", "Button", true, false):
		if b.text == label and not b.disabled:
			b.pressed.emit()
			return true
	return false


func _shot(name: String) -> void:
	if output_dir == "" or DisplayServer.get_name() == "headless":
		return
	await process_frame
	await RenderingServer.frame_post_draw
	var im := root.get_texture().get_image()
	if im == null or im.save_png(output_dir.path_join(name)) != OK:
		failures.append("could not save " + name)


func _run() -> void:
	var main := Fixture.new()
	main.run_founder_setup = false
	root.add_child(main)
	main.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	main.speed = 0
	var sim := main.sim
	var alive := sim.disciples.size()
	if alive < 4:
		push_error("Use a fresh isolated QA save with at least four disciples")
		quit(1)
		return
	main._hide_event_panel()
	sim.levels["training"] = 3
	sim.pending_card = {"id": "brawl", "target": int(sim.disciples[0].id), "other": int(sim.disciples[1].id)}
	main._show_event_card()
	_check(_press(main, tr("TOUR_CARD_BRAWL_O")), "existing story has enabled Latrine Cup choice")
	_check(_press(main, tr("UI_CARD_OK")), "story result can be dismissed")
	_check(main._event_panel.visible and sim.tournament.get("kind", "") == "toilet", "story opens the correct tournament bracket")
	await _shot("01_tournament_bracket.png")
	for i in 3:
		if not _press(main, tr("UI_COMPETITION_WATCH")):
			failures.append("round watch button missing")
			break
		var view := main._duel_view
		_check(view.visible and view.duel.mode == "spar" and main._tournament_match_open, "opens actual nonlethal duel view")
		view._on_skip()
		view._process(0.016)
		view._on_back()
	_check(sim.disciples.size() == alive and String(sim.tournament.get("status", "")) == "finished", "all three rounds leave roster alive and settle champion")
	_check(_press(main, tr("UI_CARD_OK")), "finished tournament can be acknowledged")

	var a: Disciple = sim.disciples[0]
	var b: Disciple = sim.disciples[1]
	for i in 5:
		sim.record_grievance(a.id, b.id, "foul", "smoke-test:%d" % i)
	_check(not sim.grievance_rows(a.id).is_empty(), "known grievance visible in disciple card")
	var testimony: Array[Dictionary] = []
	GrievanceRules.tick(sim, testimony)
	main._hide_event_panel()
	_check(main._poll_grievances() and main._event_panel.visible, "high-risk alert automatically opens")
	await _shot("02_grievance_warning.png")
	_check(_press(main, tr("UI_GRIEVANCE_ACT_SEPARATE")), "warning can be handled from the actual intervention button")
	var rows := sim.grievance_rows(a.id)
	_check(not rows.is_empty() and int(rows[0].separated_days) > 0, "separation protects without forgetting the grievance")

	# A new encounter after the separation. Set the same state shape the simulation emits.
	sim.total_days += 8
	sim.dismiss_grievance_alert()
	sim.pending_private_duel = {"from": a.id, "to": b.id, "approach": "ambush", "seed": 6092}
	main._hide_event_panel()
	_check(main._poll_grievances() and main._event_panel.visible, "private encounter offers the last pre-fight chance")
	_check(_press(main, tr("UI_GRIEVANCE_WATCH")), "player can enter the private battle from the modal")
	var private_view := main._duel_view
	if private_view.visible and private_view.duel.mode == "private":
		_check(private_view.floor_art != null and private_view.spectators.is_empty() and not private_view._btn_stop.visible,
			"bamboo scene never shows a public crowd or in-battle intervention button")
		await _shot("03_bamboo_private_duel.png")
		private_view._on_skip()
		private_view._process(0.016)
		_check(sim.disciples.size() == alive - 1, "private duel removes exactly one actual disciple")
		private_view._on_back()
	else:
		failures.append("private duel view did not open")

	main.queue_free()
	await process_frame
	for msg in failures:
		push_error(msg)
	if failures.is_empty():
		print("PASS — rivalry and tournament UI")
	quit(0 if failures.is_empty() else 1)
