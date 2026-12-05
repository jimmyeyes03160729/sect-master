extends SceneTree
## Use a fixture with application/config/name beginning sect-start- (no live save).
var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(value: bool, message: String) -> void:
	if not value:
		failures.append(message)


func _frames() -> void:
	for i in 5:
		await process_frame


func _button(parent: Node, key: String) -> Button:
	for b: Button in parent.find_children("*", "Button", true, false):
		if b.text == tr(key):
			return b
	return null


func _press(parent: Node, key: String) -> void:
	var button := _button(parent, key)
	_check(button != null and not button.disabled, "enabled button exists: " + key)
	if button != null and not button.disabled:
		button.pressed.emit()


func _snapshot(prefix: String, suffix: String) -> void:
	if prefix.is_empty() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	_check(root.get_texture().get_image().save_png(prefix + suffix + ".png") == OK, "write screenshot " + suffix)


func _run() -> void:
	if not String(ProjectSettings.get_setting("application/config/name")).begins_with("sect-start-"):
		push_error("Refusing to touch a non-fixture save")
		quit(1)
		return
	var args := OS.get_cmdline_user_args()
	var prefix: String = args[0] if not args.is_empty() else ""
	SaveGame.delete()
	var old := SectSim.new(2110)
	old.stones = 9196
	SaveGame.save(old)
	var old_hash := FileAccess.get_sha256(SaveGame.PATH)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.min_size = Vector2i.ZERO
	root.size = Vector2i(320, 480)
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	await _frames()
	var main = current_scene
	var start = main._start_screen
	_check(start.stage == 0, "opening starts on the play reminder")
	start._show_stage(1)
	_check(start.stage == 1, "can show separate studio stamp")
	_press(start, "UI_START_SKIP")
	_check(start.stage == 2 and not main._gameplay_started, "skip goes to title without starting simulation")
	# 網頁版沒有系統字型可退：按鈕與文字用的字型要真的有這些字，否則會變成方框亂碼
	for c: Control in start.find_children("*", "Control", true, false):
		if not (c is Button or c is Label):
			continue
		var font: Font = c.get_theme_font("font")
		for ch in String(c.text):
			if ch == " " or ch == "\n":
				continue
			_check(_font_has(font, ch), "字型缺字「%s」：%s" % [ch, c.text])
	var day: int = main.sim.total_days
	main._process(70.0)
	main._autosave()
	_check(day == main.sim.total_days and FileAccess.get_sha256(SaveGame.PATH) == old_hash, "title cannot advance or overwrite an existing save")
	for layout in [Vector2i(320, 480), Vector2i(360, 640), Vector2i(390, 844), Vector2i(840, 480)]:
		root.size = layout
		await _frames()
		if layout == Vector2i(390, 844):
			await _snapshot(prefix, "-portrait")
		if layout == Vector2i(840, 480):
			await _snapshot(prefix, "-wide")
		for key in ["UI_START_CONTINUE", "UI_START_NEW"]:
			var b := _button(start, key)
			_check(b != null and not b.disabled, "button usable: " + key)
			if b != null:
				var rect := b.get_global_rect()
				_check(rect.position.x >= 0 and rect.end.x <= start.size.x + 1 and rect.position.y >= 0 and rect.end.y <= start.size.y + 1, "title button fits %s: %s" % [layout, rect])
	root.size = Vector2i(390, 844)
	await _frames()
	_press(start, "UI_START_NEW")
	await _frames()
	await _snapshot(prefix, "-replace")
	_check(main._event_panel.visible and not start.visible and main._founder_restart, "new with existing save routes through replacement confirmation")
	_check(_button(main._event_box, "UI_START_REPLACE") != null, "replacement action explicit")
	main._autosave()
	_check(FileAccess.get_sha256(SaveGame.PATH) == old_hash, "preparing a replacement leaves save unchanged")
	_press(main._event_box, "UI_START_BACK")
	_check(start.visible and not main._event_panel.visible and FileAccess.get_sha256(SaveGame.PATH) == old_hash, "cancel returns to title and keeps byte-identical save")
	_press(start, "UI_START_CONTINUE")
	_check(main._gameplay_started and main._start_screen == null and main.sim.stones == 9196, "continue resumes the prior sect")
	SaveGame.delete()
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	await _frames()
	main = current_scene
	start = main._start_screen
	_press(start, "UI_START_SKIP")
	var cont := _button(start, "UI_START_CONTINUE")
	_check(cont != null and cont.disabled, "no-save title prevents continue")
	_press(start, "UI_START_NEW")
	_check(main._choosing_founder and not main._founder_restart, "fresh start routes to paper doll without a replacement")
	_press(main._event_box, "UI_START_BACK")
	_check(start.visible and not SaveGame.exists(), "fresh founder cancel doesn't create any save")
	_press(start, "UI_START_NEW")
	_press(main._event_box, "UI_FOUNDER_BEGIN")
	_check(main._gameplay_started and main._start_screen == null and SaveGame.exists() and main.sim.master.appearance != {}, "confirm creates a sect and enters the map")
	main.queue_free()
	await _frames()
	for issue in failures:
		push_error(issue)
	if failures.is_empty():
		print("PASS — title start/continue/cancel in four viewport sizes, guard preserves real save bytes")
	quit(0 if failures.is_empty() else 1)


func _font_has(font: Font, ch: String) -> bool:
	if font == null:
		return false
	var base: Font = font.base_font if font is FontVariation and font.base_font != null else font
	if base.has_char(ch.unicode_at(0)):
		return true
	for fb: Font in font.fallbacks:
		if _font_has(fb, ch):
			return true
	return base != font and _font_has_fallbacks(base, ch)


func _font_has_fallbacks(font: Font, ch: String) -> bool:
	for fb: Font in font.fallbacks:
		if _font_has(fb, ch):
			return true
	return false
