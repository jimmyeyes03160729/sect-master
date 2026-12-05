extends SceneTree
## 比武第九批美術截圖（開發檢查用）：出招姿勢、被打中、跪地求饒、五行靈氣彈、符咒、奪魂、爆炸、護體光罩、擂台各級。
## 會建立遊戲主畫面；請在 app 名稱以 sect-shot- 開頭的隔離專案副本執行，避免動到真存檔。
## 執行：godot --path <副本> --rendering-driver opengl3 --resolution 360x640 --script res://tests/duel_pose_screens.gd -- <輸出資料夾>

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
			sim.levels["training"] = 1
			sim.plot_types["training"] = "training"
			for i in [1, 2]:
				var d: Disciple = sim.disciples[i]
				d.away_days = 0
				d.injured_days = 0
				d.punish_days = 0
			_main._show_duel_setup()
			_main._duel_pick = [sim.disciples[1].id, sim.disciples[2].id]
			_main._refresh_duel_setup()
		14:
			_main._on_duel_start()
		20:
			var v: DuelView = _main._duel_view
			v._speed = 0
			v.floor_art = ArtLibrary.get_art("duel_floors", "1").texture
			# 一位同套頭身、一位換了頭（測紙娃娃頭部位移）
			v.appearances[0] = {"head": "disciple_rose_f", "body": "disciple_rose_f", "expression": "natural"}
			v.appearances[1] = {"head": "disciple_ponytail", "body": "disciple_indigo_m", "expression": "natural"}
			var g := v.duel
			g.fighters[0].pos = g.center() + Vector2(-60, 20)
			g.fighters[1].pos = g.center() + Vector2(60, -10)
			g.fighters[0].cast = {"left": 1.0, "spell": {"windup": 2.0, "kind": "bolt", "element": "fire"}}
			v._pose_hit[1] = 5.0
			g.projectiles.clear()
			var els := ["metal", "wood", "water", "fire", "earth", "thunder", "ice"]
			for j in els.size():
				g.projectiles.append({"pos": g.center() + Vector2(-90 + j * 30, 70), "vel": Vector2(40, 0), "kind": "bolt", "element": els[j], "radius": 5.0})
			g.projectiles.append({"pos": g.center() + Vector2(-40, -70), "vel": Vector2(40, 0), "kind": "talisman", "element": "", "radius": 5.0})
			g.projectiles.append({"pos": g.center() + Vector2(30, -70), "vel": Vector2(-40, 0), "kind": "drain", "element": "", "radius": 6.0})
		24:
			_save("dp_1_cast_hit_orbs.png")
			var v: DuelView = _main._duel_view
			v.floor_art = ArtLibrary.get_art("duel_floors", "2").texture
			var g := v.duel
			g.projectiles.clear()
			g.fighters[0].cast = {}
			v._pose_hit = [0.0, 0.0]
			v._slash[0] = 5.0
			v._melee_kind[0] = "fist"
			g.fighters[1].shield = 30.0
			v._blasts.append({"pos": g.center() + Vector2(0, 80), "age": 0.12})
			v._bursts.append({"kind": "hit_spark", "pos": g.fighters[1].pos, "from": Vector2.ZERO, "age": 0.05, "life": 5.0})
		28:
			_save("dp_2_slash_shield_blast.png")
			var v: DuelView = _main._duel_view
			v.floor_art = ArtLibrary.get_art("duel_floors", "4").texture
			var g := v.duel
			v._slash = [0.0, 0.0]
			v._blasts.clear()
			v._bursts.clear()
			g.fighters[1].shield = 0.0
			g.paused_for = "beg"
			g.beg_by = 1
		32:
			_save("dp_3_kneel_lv4.png")
			return true
	return false


func _save(name: String) -> void:
	root.get_texture().get_image().save_png(_out.path_join(name))
	print("saved ", name)
