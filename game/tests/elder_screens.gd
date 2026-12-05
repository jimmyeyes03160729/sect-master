extends SceneTree
## 長老與臥底畫面截圖（開發檢查用）：長老任命面板、長老角色卡、識破的臥底、抓到臥底事件卡。
## 會建立遊戲主畫面；請在 app 名稱以 sect-shot- 開頭的隔離專案副本執行，避免動到真存檔。
## 執行：godot --path <副本> --rendering-driver opengl3 --resolution 360x640 --script res://tests/elder_screens.gd -- <輸出資料夾>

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
			sim.vassal = true
			_main._show_elder_picker(sim.disciples[0].id)
		14:
			_save("el_1_picker.png")
			_main._hide_event_panel()
			sim.appoint_elder("works", sim.disciples[0].id)
			_main._refresh_all()
			_main._select(sim.disciples[0].id)
		18:
			_save("el_2_card.png")
			var d: Disciple = sim.disciples[1]
			d.spy = "overlord"
			d.spy_known = true
			sim.trigger_card("spy_caught")
			_main._select(-1)
			_main._show_event_card()
		22:
			_save("el_3_spy_card.png")
			_main._close_event_card()
			sim.disciples[1].spy_turned = true
			sim.pending_card = {}
			_main._select(sim.disciples[1].id)
		26:
			_save("el_4_turned.png")
			return true
	return false


func _save(name: String) -> void:
	root.get_texture().get_image().save_png(_out.path_join(name))
	print("saved ", name)
