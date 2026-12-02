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
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 5:
		_main.speed = 3  # 4 倍速，讓弟子跑起來
		for i in 20:  # 先快轉 20 天，讓日誌和狀態有東西可看
			_main._advance_day()
	if _frames == 200:
		_save("01_map.png")
	if _frames == 360:
		_save("02_map_later.png")
		_main._set_tab(1)
	if _frames == 380:
		_save("03_log.png")
		_main._set_tab(0)
	if _frames == 395:
		_save("05_list.png")
		_main._select(0)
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
		return true
	return false


func _save(file_name: String) -> void:
	var img := root.get_texture().get_image()
	img.save_png(_out_dir.path_join(file_name))
	print("saved ", file_name)
