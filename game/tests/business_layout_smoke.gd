extends SceneTree
## Run against an isolated game project, not a user's live save.

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		_failures += 1
		push_error(label)


func _settle() -> void:
	for i in 5:
		await process_frame


func _run() -> void:
	if not String(ProjectSettings.get_setting("application/config/name")).begins_with("sect-business-layout-"):
		quit(1)
		return
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.min_size = Vector2i.ZERO
	root.size = Vector2i(320, 470)
	var main = load("res://scenes/main.tscn").instantiate()
	main.run_founder_setup = false
	root.add_child(main)
	main.speed = 0
	for id in main.sim.data.market.products:
		main.sim.stock[id] = 123456
	main.sim.stones = 999999
	main.sim.disciples[0].job = "merchant"
	main.sim.disciples[0].name = "abcdefghijklmno"
	main.sim.mission_board.assign(main.sim.data.missions.missions.keys())
	main.sim.book_offers.assign(main.sim.data.techniques.techniques.keys())
	main._dock_buttons[1].pressed.emit()
	await _settle()
	_check(main._biz_scroll.is_visible_in_tree(), "the dock opens the business sheet")
	for width in [320, 360, 390]:
		var height := 390 if width == 320 else 640
		root.size = Vector2i(width, height)
		await _settle()
		var sheet: Rect2 = main._sheet.get_global_rect()
		var scroller: ScrollContainer = main._biz_scroll
		var scroll_rect := scroller.get_global_rect()
		_check(sheet.position.x >= -0.5 and sheet.end.x <= main.size.x + 0.5, "sheet horizontal bounds at %s; %s; main %s" % [width, sheet, main.size])
		_check(sheet.position.y >= -0.5 and sheet.end.y <= main.size.y + 0.5, "sheet vertical bounds at %s; %s; main %s" % [width, sheet, main.size])
		_check(scroller.get_v_scroll_bar().max_value > scroller.get_v_scroll_bar().page, "content overflows vertically only")
		for button: Button in main._biz_box.find_children("*", "Button", true, false):
			var rect := button.get_global_rect()
			_check(rect.position.x >= scroll_rect.position.x - 0.5 and rect.end.x <= scroll_rect.end.x + 0.5, "button remains within scroll width: " + button.text)
			if _failures > 9:
				quit(1)
				return
		var buttons: Array[Node] = main._biz_box.find_children("*", "Button", true, false)
		var last: Button = buttons.back()
		scroller.ensure_control_visible(last)
		await _settle()
		var last_rect := last.get_global_rect()
		_check(last_rect.position.y >= scroll_rect.position.y - 1.0 and last_rect.end.y <= scroll_rect.end.y + 1.0, "bottom task button can be fully scrolled into view")
		last.pressed.emit()
		await _settle()
		var picker: Rect2 = main._event_panel.get_global_rect()
		_check(main._event_panel.visible and picker.position.x >= 0 and picker.end.x <= main.size.x and picker.position.y >= 0 and picker.end.y <= main.size.y, "mission fits %s rect=%s viewport=%s visible=%s" % [width, picker, main.size, main._event_panel.visible])
		main._hide_event_panel()
		var weapon: Button
		for button: Button in buttons:
			if button.text == tr("UI_WEAPON_MASTER_SHOP"):
				weapon = button
				break
		_check(weapon != null, "weapon shop exists")
		if weapon != null:
			scroller.ensure_control_visible(weapon)
			await _settle()
			weapon.pressed.emit()
			await _settle()
			var shop: Rect2 = main._event_panel.get_global_rect()
			_check(main._event_panel.visible and shop.position.x >= 0 and shop.end.x <= main.size.x and shop.position.y >= 0 and shop.end.y <= main.size.y, "shop fits %s rect=%s viewport=%s visible=%s" % [width, shop, main.size, main._event_panel.visible])
			main._hide_event_panel()
		if width == 320 and DisplayServer.get_name() != "headless" and not OS.get_cmdline_user_args().is_empty():
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0])
	if _failures == 0:
		print("PASS — business sheet opens, wraps rows, and scrolls to the last task at 320/360/390px")
	quit(0 if _failures == 0 else 1)
