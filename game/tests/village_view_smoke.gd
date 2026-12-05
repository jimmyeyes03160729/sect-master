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
	await _shot("0_master")
	# 選掌門：按第三個造型
	var picks: Array = []
	for b: Button in v._modal_box.find_children("*", "Button", true, false):
		picks.append(b)
	_check(picks.size() == 3, "掌門有三個造型可選")
	if picks.size() == 3:
		picks[2].pressed.emit()
	await _frames()
	_check(v.sim.master_look == "master_f", "選了女掌門")
	_check(v._chars.has("m_master_f"), "地圖上有掌門")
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
	# 建築升級：人氣 2 級以上、錢夠才能升
	var fld: Dictionary = v.sim._of_type("field")[0]
	v.sim.popularity = 200.0
	v.sim.stones += 1000
	_check(v.sim.upgrade_building(int(fld.id)) and v.sim.building_lv(fld) == 2, "靈田升到 2 級")
	v._rebuild_objects()
	v._show_building(fld)
	await _frames()
	await _shot("5b_upgrade")
	v._close_sheet()
	v._show_disciples()
	await _frames()
	await _shot("6_disciples")
	v._close_sheet()
	# 出任務：任務榜 → 挑人 → 出發 → 到了自動開競技場 → 跳到結果 → 回宗門
	if not v.sim.is_unlocked("missions"):
		v.sim.unlocked.append("missions")
	v._rebuild_dock()
	await _frames()
	_check(v._dock.get_child_count() == 3, "開放任務後下方多一顆任務按鈕")
	v._show_missions()
	await _frames()
	await _shot("8_missions")
	v._picked = []
	for d in v.sim.disciples.slice(0, 3):
		v._picked.append(int(d.id))
	v._show_team_picker("herb_slope")
	await _frames()
	await _shot("9_team")
	_check(v.sim.start_mission("herb_slope", v._picked), "出發")
	for i in 400:
		for e in v.sim.tick(0.02):
			v._on_event(e)
		if v._battle != null:
			break
	_check(v._battle != null, "到了要自動開競技場")
	await _frames(3)
	var bv = v._battle
	for i in 60:
		bv._process(0.1)
		if bv.battle.wave >= 0 and bv.battle.alive(1).size() > 0 and i > 25:
			break
	await _frames(5)
	await _shot("10_battle")
	bv._skip()
	bv._process(0.1)
	await _frames(5)
	_check(bv._end_card != null, "跳到結果要出結算卡")
	await _shot("11_result")
	bv.closed.emit(bv._result)
	await _frames()
	_check(v._battle == null and v.sim.expedition.get("state", "") == "return", "回宗門後隊伍在回程")
	# 第 ⑤ 步：弟子卡、轉職、參悟、小目標、排行榜、攻山門
	for i in 400:  # 等出任務的人回來
		if v.sim.expedition.is_empty():
			break
		for e in v.sim.tick(0.05):
			v._on_event(e)
	while v._modal.visible:
		v._next_modal()
	var d0: Dictionary = v.sim.disciples[0]
	d0.lv = 5
	v.sim.stones += 500
	v.sim.stock.weapon = 5.0
	v._show_disciple_card(int(d0.id))
	await _frames()
	await _shot("12_card")
	v._show_class_picker(int(d0.id))
	await _frames()
	await _shot("13_class")
	_check(v.sim.change_class(int(d0.id), "sword"), "轉職劍修")
	v.sim.unlocked.append("insight")
	v.sim.insight = 60.0
	v._rebuild_dock()
	await _frames()
	_check(v._dock.get_child_count() == 4, "開放參悟後下方四顆按鈕")
	v._show_insights()
	await _frames()
	await _shot("14_insight")
	v.sim.stage = v.sim.cfg.stages.size()
	v._refresh_hud()
	v._show_goals()
	await _frames()
	await _shot("15_goals")
	v._close_sheet()
	v._queue_modal({"type": "ranking", "e": {"year": 1, "rows": v.sim.ranking_table(1), "rank": 3, "reward": v.sim.cfg.ranking.rewards[2]}})
	await _frames()
	await _shot("16_ranking")
	while v._modal.visible:
		v._next_modal()
	v.sim.next_raid = v.sim.day() + 1
	for i in 200:
		for e in v.sim.tick(0.02):
			v._on_event(e)
		if v._battle != null:
			break
	_check(v._battle != null, "妖獸攻山門要開競技場")
	if v._battle == null:
		for f in failures:
			print("FAIL ", f)
		quit(1)
		return
	await _frames(3)
	for i in 30:
		v._battle._process(0.1)
	await _frames(3)
	await _shot("17_raid")
	v._battle._skip()
	v._battle._process(0.1)
	await _frames(3)
	await _shot("18_raid_result")
	v._battle.closed.emit(v._battle._result)
	await _frames()
	_check(v._battle == null and v.sim.raid.is_empty(), "攻山門結束")
	# 鋪路
	v._start_road()
	var roads0: int = v.sim.roads.size()
	var hd: Vector2i = v.sim.door_of(v.sim._of_type("hall")[0])
	for k in range(1, 4):
		var cell := Vector2i(hd.x - k, hd.y)
		v._on_tap(v._world.position + v.scr(cell.x + 0.5, cell.y + 0.5) * v._zoom)
	_check(v.sim.roads.size() > roads0, "點地圖可以鋪路")
	await _frames()
	await _shot("24_road")
	v._stop_placing()
	# 罷工：讓一名上工的弟子罷工
	for i in 200:
		for e in v.sim.tick(0.02):
			v._on_event(e)
	var striker: Dictionary = {}
	for d in v.sim.disciples:
		if d.state == "work":
			striker = d
			break
	if not striker.is_empty():
		striker.state = "strike"
		striker.timer = 1.0
		v._sync_chars()
		await _frames(5)
		await _shot("25_strike")
	# 事件卡（先清掉前面排隊的拜師卡之類，免得按到別張卡的按鈕）
	v._modal_queue.clear()
	v._next_modal()
	v.sim.pending_recruit = {}
	v.sim.pending_event = {}
	_check(v.sim.trigger_event("old_master"), "觸發事件卡")
	for e in v.sim.tick(0.0):
		v._on_event(e)
	await _frames()
	_check(v._modal.visible, "事件卡要跳出來")
	await _shot("19_event")
	var opts: Array = []
	for b: Button in v._modal_box.find_children("*", "Button", true, false):
		opts.append(b)
	if opts.size() > 0:
		opts[0].pressed.emit()
	await _frames()
	await _shot("20_event_result")
	while v._modal.visible:
		v._next_modal()
	_check("old_master" in v.sim.events_seen, "事件卡選完記錄起來")
	# 上級宗門分頁
	v.sim.overlord = {"vassal": true, "independent": false, "displeasure": 45, "debt": 80, "mult": 1.0, "war_day": -1, "battle": {}}
	v._mission_tab = "overlord"
	v._show_missions()
	await _frames()
	await _shot("21_overlord")
	# 比武分頁與切磋
	for d in v.sim.disciples:
		d.hp = v.sim.max_hp(d)
	v._mission_tab = "duel"
	v._duel_pick = [int(v.sim.disciples[0].id), int(v.sim.disciples[1].id)]
	v._show_missions()
	await _frames()
	await _shot("22_duel")
	var ai := int(v.sim.disciples[0].id)
	var oi := int(v.sim.disciples[1].id)
	v._open_battle_with(v.sim.make_spar_battle(ai, oi), func(bt: BattleSim) -> Dictionary: return v.sim.finish_spar(bt, ai, oi))
	await _frames(3)
	for i in 25:
		v._battle._process(0.1)
	await _frames(3)
	await _shot("23_spar")
	v._battle._skip()
	v._battle._process(0.1)
	await _frames(2)
	v._battle.closed.emit(v._battle._result)
	await _frames()
	v._mission_tab = "missions"
	# 連續擺放
	v._start_placing("flowerbed") if v.sim.is_unlocked("flowerbed") else v._start_placing("field")
	var n0: int = v.sim.buildings.size()
	v._confirm_place()
	v._confirm_place()
	_check(v.sim.buildings.size() == n0 + 2 and v._placing != "", "可以連續擺放")
	v._stop_placing()
	# 縮放
	var z: float = v._zoom
	v._zoom_at(Vector2(180, 320), 0.5)
	_check(v._zoom < z, "可以縮小地圖")
	await _frames()
	await _shot("7_zoom_out")
	# 第十四批新建築
	v.sim.stones = 99999
	for k in 3:
		v.sim.expand()
	var placed := 0
	for t in ["tea_garden", "tavern", "general_store", "talisman_workshop", "talisman_stall", "beast_pen", "pet_shop", "bathhouse",
			"storyteller", "arena", "dojo", "clinic", "spirit_array", "vault", "gate_arch", "stone_lantern"]:
		if not v.sim.is_unlocked(t):
			v.sim.unlocked.append(t)
		var done := false
		for y in range(int(v.sim.area[1]), int(v.sim.area[1]) + int(v.sim.area[3])):
			for x in range(int(v.sim.area[0]), int(v.sim.area[0]) + int(v.sim.area[2])):
				if not done and v.sim.place(t, x, y):
					done = true
		if done:
			placed += 1
	_check(placed >= 6, "新建築大多擺得下：%d" % placed)
	v._rebuild_objects()
	v._ground.queue_redraw()
	v._zoom = 0.3
	v._center_on_hall()
	await _frames(3)
	await _shot("26_b14")

	if failures.is_empty():
		print("PASS village_view_smoke")
		quit(0)
	else:
		for f in failures:
			print("FAIL ", f)
		quit(1)
