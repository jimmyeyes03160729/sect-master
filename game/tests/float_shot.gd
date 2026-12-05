extends SceneTree
## 頭上跳字截圖（開發檢查用）。要在 app 名稱以 sect-shot- 開頭的隔離副本跑。
var _main
var _n := 0
var _out := "user://"

func _initialize() -> void:
	if not String(ProjectSettings.get_setting("application/config/name")).begins_with("sect-shot-"):
		quit(1)
		return
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	SaveGame.delete()
	_main = load("res://scenes/main.tscn").instantiate()
	_main.run_founder_setup = false
	_main.tips_enabled = false
	root.add_child(_main)

func _process(_d: float) -> bool:
	_n += 1
	if _n == 10:
		for loc in ["field", "alchemy", "dorm", "meditation"]:
			_main.sim.levels[loc] = 2
			_main.sim.plot_types[loc] = loc
		_main.sim.assign_job(_main.sim.disciples[0].id, "farmer")
		_main.sim.assign_job(_main.sim.disciples[1].id, "alchemist")
		_main._set_speed(3)
	if _n in [200, 260, 320]:
		root.get_texture().get_image().save_png(_out.path_join("float_%d.png" % _n))
		print("saved")
	return _n >= 320
