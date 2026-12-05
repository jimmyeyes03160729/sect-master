extends SceneTree
## 截圖檢查用：跑主畫面一段時間後存 PNG。需要有顯示環境（例如 xvfb-run）。
## 執行：xvfb-run godot --path game --rendering-driver opengl3 --script res://tests/screenshot.gd -- <輸出資料夾>

var _main: Control
var _frames := 0
var _out_dir := "user://"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out_dir = args[0]
	SaveGame.delete()  # 截圖一律從新開局開始
	_main = load("res://scenes/main.tscn").instantiate()
	_main.run_founder_setup = false
	_main.tips_enabled = false
	root.add_child(_main)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 5:
		_main._refresh_all()
	if _frames == 30:
		_save("00_new_game.png")  # 新開局：只有破議事大廳和空地基
		_main._select_building("alchemy")
	if _frames == 40:
		_save("08_build_card.png")
		_main._on_build("alchemy")
		_main._select_building("alchemy")
	if _frames == 50:
		_save("09_constructing.png")
		_main._select(-1)
		# 模擬中期宗門：各建築不同等級，方便一張圖看到很多等級
		var lv := {"hall": 4, "dorm": 3, "alchemy": 2, "meditation": 4, "field": 3, "gate": 4,
			"library": 3, "temple": 4, "forge": 2, "beast": 4, "talisman": 1, "training": 3, "array": 4}
		for loc in lv:
			_main.sim.levels[loc] = lv[loc]
		_main.sim.construction = {}
		_main._refresh_all()
		_main.speed = 3  # 4 倍速，讓弟子跑起來
		for i in 20:  # 先快轉 20 天，讓日誌和狀態有東西可看
			_main._advance_day()
	if _frames == 200:
		_save("01_map.png")
	if _frames == 300:
		_main.sim.pending_card = {"id": "fish_spirit", "target": 1, "other": 2}
		_main._show_event_card()
	if _frames == 310:
		_save("11_event_card.png")
		_main._on_card_option(1)
	if _frames == 320:
		_save("12_event_result.png")
		_main._close_event_card()
	if _frames == 322:
		_main.sim.pending_card = {"id": "walk_in", "target": 1, "other": 2, "cand": _main.sim.make_candidate("walkin")}
		_main._show_event_card()
	if _frames == 328:
		_save("14_walk_in.png")
		_main._on_card_option(0)
		_main._close_event_card()
		_main.sim.stones = 300
		_main.sim.last_fair_day = -999
		_main._on_hold_fair()
	if _frames == 334:
		_save("15_fair.png")
		_main._on_fair_pick(0)
		_main._on_fair_done()
	if _frames == 340:
		_main._select_building("hall")
	if _frames == 350:
		_save("10_hall_card.png")
		_main._select(-1)
	if _frames == 360:
		_save("02_map_later.png")
		_main._set_tab(1)
	if _frames == 380:
		_save("03_log.png")
		_main._set_tab(0)
	if _frames == 380:
		_main.sim.pending_card = {}
		_main._close_event_card()
		_main.speed = 0
		_main.sim.assign_job(4, "merchant")
		_main.sim.stock["pill"] = 14.0
		_main.sim.stock["herb"] = 23.0
		_main._set_tab(3)
	if _frames == 384:
		_save("16_business.png")
		_main._show_mission_picker(0)
	if _frames == 387:
		_save("17_mission_pick.png")
		_main._close_event_card()
	if _frames == 388:
		_main._set_tab(-1)
		_main.sim.faith = 48.0
		_main.sim.library.append("qingmu")
		_main.sim.library.append("lieyan")
		_main._open_master()
	if _frames == 389:
		_save("18_master.png")
		_main._select(-1)
	if _frames == 390:
		_main._set_tab(2)
	if _frames == 393:
		_save("13_settings.png")
		_main._set_tab(0)
	if _frames == 395:
		_save("05_list.png")
		_main._select(0)
	if _frames == 405:
		_main._select(-1)
		_main.sim.levels["library"] = 2
		_main.sim.levels["temple"] = 1
		_main._refresh_all()
		_main._select_building("temple")
	if _frames == 407:
		_save("19_temple.png")
		_main._select(1)
	if _frames == 410:
		_save("04_card.png")
		_main._on_appoint(0)
		_main._refresh_card()
	if _frames == 425:
		_save("06_elder_card.png")
		_main._select(-1)
		_main._set_tab(-1)
		_main.speed = 0
		_main._set_speed(0)
		_main._fx.append({"target": 3, "catcher": 0, "age": 0.0, "stamp_at": -1.0})
	if _frames == 437:
		_save("07_caught_a.png")
	if _frames == 470:
		_save("07_caught_b.png")
		_main._zoom_at(Vector2(180, 320), 0.1)
	if _frames == 474:
		_save("20_zoomed_out.png")
		_main._zoom_at(Vector2(180, 320), 2.0)
		_main.sim.levels["training"] = 3
		_main.sim.stock["talisman"] = 6.0
		_main._select_building("training")
	if _frames == 478:
		_save("21_training_card.png")
		_main._show_duel_setup()
		_main._duel_pick = [_ready_for_duel(1), _ready_for_duel(2)]
		_main.sim.disciples[1].tech_levels["lieyan"] = 2
		_main.sim.disciples[2].tech_levels["hanshuang"] = 2
		_main.sim.disciples[2].tech_levels["qingteng"] = 2
		var armed: Disciple = _main.sim.disciples[1]
		if not armed.weapon_inventory.has("iron_saber"):
			armed.weapon_inventory.append("iron_saber")
		_main.sim.equip_weapon(armed, "iron_saber")
		_main.sim.equip_weapon(_main.sim.disciples[2], "")
		_main._duel_tal = 2
		_main._refresh_duel_setup()
	if _frames == 482:
		_save("22_duel_setup.png")
		_main._on_duel_start()
		var weapons: Dictionary = GameData.get_table("weapons").get("weapons", {})
		for id in weapons:
			if ArtLibrary.get_art("duel_weapons", id) == null:
				push_error("兵器沒有載入 Gemini 貼圖：" + String(id))
				quit(1)
				return true
		if not _main._duel_view._weapon_art.has("iron_saber") or _main._duel_view._weapon_art.size() != 1:
			push_error("戰鬥沒有顯示正確的單件裝備（或誤替空手者裝備）")
			quit(1)
			return true
		if not _main._duel_view.visible or _main._duel_view.floor_art == null or _main._duel_view._spell_art.size() != 4:
			push_error("比武截圖：無法開啟點到為止或擂台／法術貼圖沒有載入")
			quit(1)
			return true
	if _frames == 560:
		_save("23_duel_fight.png")
	if _frames == 620:
		var v: DuelView = _main._duel_view
		var arena := v._arena_rect()
		var light: Texture2D = v._spell_art["lightning"]
		var heal: Texture2D = v._spell_art["heal"]
		var jitter := Vector2(-3, 4)
		var safe := v._fx_bounds(jitter).grow(0.1)
		for edge in [arena.position, arena.end, Vector2(arena.end.x, arena.position.y), Vector2(arena.position.x, arena.end.y)]:
			if not safe.encloses(v._lightning_rect(edge, light.get_size(), jitter)) or not safe.encloses(v._heal_rect(edge, heal.get_size(), 1.0, jitter)):
				push_error("擂台邊緣的落雷或回春貼圖被截斷")
				quit(1)
				return true
			for turn in [0.0, PI / 4.0, PI, -PI / 2.0]:
				var extents := v._projectile_rect(Rect2(-35, -15, 53, 30), edge, turn)
				if not safe.encloses(v._fit_fx_rect(v._fx_bounds(jitter), extents)):
					push_error("擂台邊緣的飛行法術被截斷")
					quit(1)
					return true
		for title in ["TQ_LEITING", "TQ_QINGTENG", "TQ_JINGANG", "TQ_DUOHUN"]:
			for c in tr(title):
				if not v.BRUSH_FONT.has_char(c.unicode_at(0)):
					push_error("毛筆繁中字型缺字：" + c)
					quit(1)
					return true
		v._speed = 0
		var game := v.duel
		game.fighters[0].pos = game.center() + Vector2(53, -90)
		game.fighters[1].pos = game.center() + Vector2(-78, 45)
		v._handle([{"t": "cast", "who": 1, "kind": "lightning", "spell": "TQ_LEITING", "cost": 25, "element": "thunder"},
			{"t": "cast", "who": 0, "kind": "heal", "spell": "TQ_QINGTENG", "cost": 19, "element": "wood"},
			{"t": "lightning", "who": 0, "pos": game.fighters[0].pos},
			{"t": "heal", "who": 1, "amount": 18.0}])
	if _frames == 624:
		_save("28_duel_lightning_heal.png")
		var v: DuelView = _main._duel_view
		var game := v.duel
		v._bolts.clear()
		v._bursts.clear()
		game.projectiles.clear()
		game.fighters[0].pos = game.center() + Vector2(60, 48)
		game.fighters[1].pos = game.center() + Vector2(-69, -10)
		v._handle([{"t": "lightning", "who": 0, "pos": game.fighters[0].pos},
			{"t": "heal", "who": 1, "amount": 18.0}])
	if _frames == 628:
		_save("29_duel_spell_titles.png")
		_main._duel_view._speed = 1
	if _frames == 640:
		var v: DuelView = _main._duel_view
		var game := v.duel
		v._speed = 0
		v._cast_titles.clear()
		v._bolts.clear()
		v._bursts.clear()
		game.projectiles.clear()
		game.fighters[0].pos = game.center() + Vector2(-8, 6)
		game.fighters[1].pos = game.center() + Vector2(8, -4)
		for fighter in game.fighters:
			fighter.mp = 0.0
			fighter.talismans = 0
			fighter.cast = {}
			fighter.act_cd = 0.0
			fighter.melee_cd = 0.0
		var events: Array = []
		game._act(game.fighters[0], game.fighters[1], events)
		game._act(game.fighters[1], game.fighters[0], events)
		v._handle(events)
		if v._melee_kind != ["saber", "fist"]:
			push_error("畫面沒有辨識裝備近戰和赤手空拳")
			quit(1)
			return true
	if _frames == 643:
		_save("30_duel_weapon_and_fists.png")
		_main._duel_view._speed = 1
	if _frames == 700:
		_save("24_duel_fight2.png")
		_main._duel_view._on_skip()
	if _frames == 790:
		_save("25_duel_result.png")
		_main._duel_view._on_back()
		var duel: DuelSim = _main.sim.start_duel(_ready_for_duel(3), _ready_for_duel(4), "death")
		if duel == null:
			push_error("比武截圖：無法開啟生死格鬥")
			quit(1)
			return true
		_main._open_duel(duel)
		_main._duel_view._speed = 2
	if _frames == 1100:
		_save("26_death_match.png")
		_main._duel_view._on_skip()
		if _main._duel_view.duel.paused_for == "beg":
			_main._duel_view._answer_beg(true)
	if _frames == 1180:
		if not _main._duel_view.duel.over:
			push_error("比武截圖：生死格鬥沒有到達結算畫面")
			quit(1)
			return true
		_save("27_death_result.png")
		return true
	return false


## 前面的測試推進了宗門時間；參賽者不能因隨機外出或受罰而沒上台。
func _ready_for_duel(index: int) -> int:
	var d: Disciple = _main.sim.disciples[index]
	d.away_days = 0
	d.injured_days = 0
	d.punish_days = 0
	_main.sim.last_duel.erase(d.id)
	return d.id


func _save(file_name: String) -> void:
	var img := root.get_texture().get_image()
	img.save_png(_out_dir.path_join(file_name))
	print("saved ", file_name)
