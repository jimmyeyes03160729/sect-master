extends SceneTree
## 開場三頁截圖（開發檢查用，不碰存檔）：
## godot --path game --rendering-driver opengl3 --resolution 360x640 --script res://tests/start_screens_shot.gd -- <輸出資料夾>

var _s
var _n := 0
var _out := "user://"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	TranslationServer.set_locale("zh_TW")
	_s = load("res://scripts/view/start_screen.gd").new()
	_s.has_save = true
	root.add_child(_s)


func _process(_d: float) -> bool:
	_n += 1
	match _n:
		90:
			_save("st_0_notice.png")
		95:
			_s._show_stage(1)
		170:
			_save("st_1_studio.png")
		175:
			_s._show_stage(2)
		300:
			_save("st_2_title.png")
			return true
	return false


func _save(name: String) -> void:
	root.get_texture().get_image().save_png(_out.path_join(name))
	print("saved ", name)
