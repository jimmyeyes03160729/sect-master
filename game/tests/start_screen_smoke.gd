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
	var Village := load("res://scripts/view/village.gd")
	Village.delete_save()
	# 先做一份修仙村存檔（靈石 9196），確認標題頁不會動到它
	var old := VillageSim.new(2110)
	old.stones = 9196
	var f := FileAccess.open(Village.SAVE_PATH, FileAccess.WRITE)
	f.store_var(old.to_save())
	f.close()
	var old_hash := FileAccess.get_sha256(Village.SAVE_PATH)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.min_size = Vector2i.ZERO
	root.size = Vector2i(320, 480)
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	await _frames()
	var main = current_scene
	var start = main._start
	_check(start.stage == 0, "opening starts on the play reminder")
	start._show_stage(1)
	_check(start.stage == 1, "can show separate studio stamp")
	_press(start, "UI_START_SKIP")
	_check(start.stage == 2, "skip goes to title")
	# 網頁版沒有系統字型可退：按鈕與文字用的字型要真的有這些字，否則會變成方框亂碼
	for c: Control in start.find_children("*", "Control", true, false):
		if not (c is Button or c is Label):
			continue
		var font: Font = c.get_theme_font("font")
		for ch in String(c.text):
			if ch == " " or ch == "\n":
				continue
			_check(_font_has(font, ch), "字型缺字「%s」：%s" % [ch, c.text])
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
	_check(_button(start, "UI_START_NEW_CONFIRM") != null, "已有存檔時創立宗門要再按一次確認")
	_check(FileAccess.get_sha256(Village.SAVE_PATH) == old_hash, "第一次按創立宗門不動存檔")
	await _snapshot(prefix, "-replace")
	_press(start, "UI_START_CONTINUE")
	await scene_changed
	await _frames()
	_check(current_scene.sim != null and current_scene.sim.stones == 9196, "繼續會讀回原本的修仙村")
	current_scene.run_autosave = false
	Village.delete_save()
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	await _frames()
	main = current_scene
	start = main._start
	_press(start, "UI_START_SKIP")
	var cont := _button(start, "UI_START_CONTINUE")
	_check(cont != null and cont.disabled, "no-save title prevents continue")
	_press(start, "UI_START_NEW")
	await scene_changed
	await _frames()
	_check(current_scene.sim != null and current_scene.sim.buildings.size() == 1, "沒有存檔時直接開新局進修仙村")
	current_scene.run_autosave = false
	await _frames()
	for issue in failures:
		push_error(issue)
	if failures.is_empty():
		print("PASS — title start/continue/cancel in four viewport sizes, new game needs confirm over a save")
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
