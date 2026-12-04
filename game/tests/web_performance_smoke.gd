extends SceneTree
## Use an isolated application name to prevent testing against a real save.

var _failures := 0
var _overlay_draws := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		_failures += 1
		push_error(label)


func _run() -> void:
	if not String(ProjectSettings.get_setting("application/config/name")).begins_with("sect-web-qa-"):
		push_error("Use isolated application name: sect-web-qa-...")
		quit(1)
		return
	var view = load("res://scenes/main.tscn").instantiate()
	if "run_founder_setup" in view:
		view.run_founder_setup = false
	root.add_child(view)
	view.speed = 0
	for s in view._sprites.values():
		s.path.clear()
	await process_frame
	_check(int(ProjectSettings.get_setting("application/run/max_fps.web")) == 30, "Web has a 30 FPS setting")
	_check(bool(ProjectSettings.get_setting("application/run/low_processor_mode.web")), "Web only draws on renderer changes")
	_check(not view._map.is_processing(), "the authored static pond does not trigger whole-map redraws")
	var start_water: int = view._map._water_frame
	var draws_60hz := 0
	for frame in 60:
		if view._web_draw_due(1000000 + roundi(frame * 1000000.0 / 60.0)):
			draws_60hz += 1
	_check(draws_60hz == 30, "render cadence halves 60 Hz browser callbacks")
	view._web_next_draw_usec = 0
	var draws_120hz := 0
	for frame in 120:
		if view._web_draw_due(1000000 + roundi(frame * 1000000.0 / 120.0)):
			draws_120hz += 1
	_check(draws_120hz == 30, "render cadence caps 120 Hz browser callbacks")
	if DisplayServer.get_name() != "headless":
		view._overlay.draw.connect(func() -> void: _overlay_draws += 1)
		await create_timer(0.85).timeout
		_check(_overlay_draws <= 2, "idle map overlay does not redraw every frame")
		var previous := _overlay_draws
		view._select(view.sim.disciples[0].id)
		await RenderingServer.frame_post_draw
		_check(_overlay_draws > previous, "selection invalidates overlay")
	_check(view._map._water_frame == start_water, "pond has no invisible animation")
	view._set_web_hidden(true)
	_check(paused and view._web_background_pause, "hidden tab freezes the tree")
	view._set_web_hidden(true)
	view._set_web_hidden(false)
	_check(not paused and not view._web_background_pause, "returning to tab resumes the tree")
	paused = true
	view._set_web_hidden(true)
	view._set_web_hidden(false)
	_check(paused, "returning to tab does not cancel existing pauses")
	paused = false
	if _failures == 0:
		print("PASS — web FPS settings, static map, overlay and background pause/resume")
	quit(_failures)
