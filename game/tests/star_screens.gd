extends SceneTree
## 宗門升星截圖（開發檢查用）：議事大廳卡、升星條件面板（未達成／達成）、升星大典卡。
## 會建立遊戲主畫面；請在 app 名稱以 sect-shot- 開頭的隔離專案副本執行，避免動到真存檔。
## 執行：godot --path <副本> --rendering-driver opengl3 --resolution 360x640 --script res://tests/star_screens.gd -- <輸出資料夾>

var _main
var _n := 0
var _out := "user://"


func _initialize() -> void:
	if not String(ProjectSettings.get_setting("application/config/name")).begins_with("sect-shot-"):
		push_error("Run in an isolated project copy with an app name beginning sect-shot-.")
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
	var sim: SectSim = _main.sim if _main != null else null
	match _n:
		10:
			_main._show_star_panel()
		14:
			_save("star_1_panel.png")
			_main._hide_event_panel()
			var n: Dictionary = sim.data.stars.levels["2"].need
			sim.vassal = false
			sim.master.realm = int(n.master_realm)
			for b in n.buildings:
				sim.levels[b] = int(n.buildings[b])
				sim.plot_types[b] = b
			sim.levels["dorm"] = 4
			sim.plot_types["dorm"] = "dorm"
			while sim.disciples.size() < int(n.disciples):
				sim.recruit(sim.make_candidate("orphan"), 0.0)
			for i in 2:
				sim.disciples[i].realm = 8
			sim.stones = 900
			_main._sync_disciples()
			_main._refresh_all()
			_main._show_star_panel()
		18:
			_save("star_2_ready.png")
			sim.promote_star()
			_main._hide_event_panel()
			_main._refresh_all()
			_main._show_event_card()
		22:
			_save("star_3_ceremony.png")
			return true
	return false


func _save(name: String) -> void:
	root.get_texture().get_image().save_png(_out.path_join(name))
	print("saved ", name)
