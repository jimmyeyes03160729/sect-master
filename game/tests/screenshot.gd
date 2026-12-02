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
		return true
	return false


func _save(file_name: String) -> void:
	var img := root.get_texture().get_image()
	img.save_png(_out_dir.path_join(file_name))
	print("saved ", file_name)
