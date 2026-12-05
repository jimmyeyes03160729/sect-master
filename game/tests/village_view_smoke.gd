extends SceneTree
## 修仙村物語主畫面（village.gd）的無畫面測試；有給輸出資料夾參數且有顯示時順便截圖。
## 要在 app 名稱以 sect-village- 開頭的隔離副本跑（不會碰真存檔）。
## 截圖：godot --path <副本> --rendering-driver opengl3 --resolution 360x640 --script res://tests/village_view_smoke.gd -- <輸出前綴>

var failures: Array[String] = []
var prefix := ""


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, msg: String) -> void:
	if not ok:
		failures.append(msg)


func _frames(n := 5) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	if prefix.is_empty() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(prefix + name + ".png")


func _run() -> void:
	if not String(ProjectSettings.get_setting("application/config/name")).begins_with("sect-village-"):
		push_error("Refusing to touch a non-fixture save")
		quit(1)
		return
	var args := OS.get_cmdline_user_args()
	prefix = args[0] if not args.is_empty() else ""
	load("res://scripts/view/village.gd").delete_save()
	change_scene_to_file("res://scenes/village.tscn")
	await scene_changed
	await _frames()
	var v = current_scene
	v.run_autosave = false
	_check(v.sim != null and v.sim.buildings.size() == 1, "新開局只有議事大廳")
	_check(v._modal.visible, "新開局先跳開場說明")
	_check(v._dock.get_child_count() == 2, "一開始下方只有建造、弟子兩顆按鈕")
	await _shot("1_intro")
	v._next_modal()
	_check(not v._modal.visible, "開場說明可以關掉")

	# 建造選單只列出已開放的
	v._show_build_menu()
	await _frames()
	var cards := 0
	for b: Button in v._sheet.find_children("*", "Button", true, false):
		if b.custom_minimum_size.y >= 120:
			cards += 1
	_check(cards == 1, "引導開局建造選單只有靈田（%d 張）" % cards)
	await _shot("2_build_menu")

	# 擺放靈田
	v._start_placing("field")
	await _frames()
	_check(v._place_bar.visible and not v._place_ok.disabled, "擺放模式自動找到能蓋的位置")
	await _shot("3_placing")
	v._confirm_place()
	await _frames()
	_check(v.sim._of_type("field").size() == 1, "靈田蓋好了")
	_check(v.sim.stage >= 1, "蓋好靈田完成引導第 1 步")
	_check(v._modal.visible, "完成引導跳提示卡")
	v._next_modal()

	# 用模擬層直接多蓋幾座、跑一陣子，看地圖熱鬧起來的樣子
	v.sim.stones += 2000
	for t in ["restaurant", "inn"]:
		v._start_placing(t)
		v._confirm_place()
		while v._modal.visible:
			v._next_modal()
	for i in 600:
		for e in v.sim.tick(0.01):
			v._on_event(e)
		if v._modal.visible:
			if not v.sim.pending_recruit.is_empty():
				v.sim.accept_recruit(true)
			v._modal_queue.clear()
			v._modal.hide()
		if i == 300:
			for t in ["tea_house", "alchemy", "pill_shop", "flowerbed", "bench", "lantern"]:
				if v.sim.is_unlocked(t):
					v._start_placing(t)
					if not v._place_ok.disabled:
						v._confirm_place()
					else:
						v._stop_placing()
	v._sync_chars()
	v._refresh_hud()
	await _frames(20)
	_check(v.sim.stats.visitors_paid > 0, "散修有消費")
	_check(v._chars.size() >= v.sim.disciples.size(), "每個弟子都有小人")
	await _shot("4_village")

	# 點建築開資訊
	var hall: Dictionary = v.sim._of_type("hall")[0]
	v._show_building(hall)
	await _frames()
	_check(v._sheet.visible, "點議事大廳開資訊面板")
	await _shot("5_building")
	v._close_sheet()
	v._show_disciples()
	await _frames()
	await _shot("6_disciples")
	v._close_sheet()
	# 縮放
	var z: float = v._zoom
	v._zoom_at(Vector2(180, 320), 0.5)
	_check(v._zoom < z, "可以縮小地圖")
	await _frames()
	await _shot("7_zoom_out")

	if failures.is_empty():
		print("PASS village_view_smoke")
		quit(0)
	else:
		for f in failures:
			print("FAIL ", f)
		quit(1)
