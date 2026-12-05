extends SceneTree
## 上級宗門畫面截圖（開發檢查用）：議事大廳摘要與頂端警示、上級宗門面板、備戰畫面、戰報、新手提示卡。
## 會建立遊戲主畫面；請在 app 名稱以 sect-shot- 開頭的隔離專案副本執行，避免動到真存檔。
## 執行：godot --path <副本> --rendering-driver opengl3 --resolution 360x640 --script res://tests/overlord_screens.gd -- <輸出資料夾>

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
			sim.displeasure = 72.0
			sim.tribute_debt = 45
			sim.tribute_now = 40
			sim.stones = 260
			OverlordRules.start_war(sim, "punish", [] as Array[Dictionary])
			_main._refresh_all()
			_main._select_building("hall")
		14:
			_save("ov_1_hall_card.png")
			_main._show_overlord_panel()
		18:
			_save("ov_2_panel.png")
			_main._hide_event_panel()
			sim.overlord_war.arrive_day = sim.total_days
			sim.overlord_war.ready = true
			sim.stock["talisman"] = 4.0
			_main._show_war_prep()
		22:
			_save("ov_3_war_prep.png")
			_main._on_war_fight()
		26:
			_save("ov_4_report.png")
			_main._hide_event_panel()
			_main.tips_enabled = true
			_main._tip("overlord")
		30:
			_save("ov_5_tip.png")
			return true
	return false


func _save(name: String) -> void:
	root.get_texture().get_image().save_png(_out.path_join(name))
	print("saved ", name)
