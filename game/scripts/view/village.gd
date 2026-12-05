extends Control
## 第 2 版「修仙村物語」主畫面（GDD「第 2 版：開羅式改版」第 ② 步）。
## 斜 45 度等角地圖（第十一批素材）、自由擺放建築與裝飾、散修與弟子走動（第十二批角色）、
## 引導式開局（一開始只有「建造」「弟子」兩顆按鈕，完成小目標才開放新東西）。
## 模擬層是 VillageSim；這裡只負責畫面、輸入與存檔（user://village_save.dat，跟舊宗門存檔分開）。

const SAVE_PATH := "user://village_save.dat"
const DAY_SECONDS := 2.0          ## 1 倍速一天幾秒（一個月約 1 分鐘）
const T := 128.0                  ## 等角格子寬
const H := 64.0                   ## 等角格子高
const ZOOM_MIN := 0.22
const ZOOM_MAX := 1.0
const UI_DIR := "res://assets/art/hand/ui/"
const C_INK := Color("#3b2a20")
const C_PAPER := Color("#f3e6c8")
const C_RED := Color("#b8432f")
const C_JADE := Color("#3f7d6b")
const C_MUTED := Color("#8a7458")
const C_GOLD := Color("#ffd45a")
const SPEEDS := [1, 2, 4, 0]

var sim: VillageSim
var speed := 1
var run_autosave := true          ## 測試可關掉
var _font: Font
var _iso: Dictionary = {}
var _looks: Dictionary = {}
var _monster_art: Dictionary = {}  ## 第十三批怪物圖（battle_view 用）
var _tex: Dictionary = {}

# 地圖
var _world: Node2D
var _ground: Node2D
var _overlay: Node2D
var _objs: Node2D
var _fx: Node2D
var _obj_nodes: Dictionary = {}   ## 建築 id -> Node2D
var _chars: Dictionary = {}       ## "v12"／"d3" -> VillageChar
var _zoom := 0.42
var _pan := Vector2.ZERO
var _origin := Vector2.ZERO
var _press_pos := Vector2.ZERO
var _dragging := false
var _pressed := false
var _touches: Dictionary = {}
var _pinch_dist := 0.0

# 擺放
var _placing := ""
var _ghost_cell := Vector2i.ZERO
var _ghost: Sprite2D

# 介面
var _styles: Dictionary = {}
var _stones_lbl: Label
var _pop_lbl: Label
var _pop_bar: ProgressBar
var _date_lbl: Label
var _speed_btn: Button
var _goal_lbl: Label
var _dock: HBoxContainer
var _place_bar: PanelContainer
var _place_name: Label
var _place_reason: Label
var _place_ok: Button
var _sheet: PanelContainer        ## 下方拉出的面板（建造、弟子、建築資訊）
var _sheet_box: VBoxContainer
var _modal: Control               ## 置中卡片（提示、拜師）
var _modal_box: VBoxContainer
var _toast: Label
var _toast_time := 0.0
var _modal_queue: Array = []
var _build_tab := "building"
var _restart_armed := false
var _month_seen := 0
var _battle: Control              ## 出任務的競技場畫面（開著時宗門時間暫停）
var _picked: Array = []           ## 任務榜挑的出戰弟子 id


func _ready() -> void:
	TranslationServer.set_locale("zh_TW")
	_font = load("res://assets/fonts/jf-openhuninn-2.1.ttf")
	FloatText.font = _font
	VillageChar.font = _font
	var art: Dictionary = GameData.get_all().get("art", {})
	if art.is_empty():
		art = JSON.parse_string(FileAccess.get_file_as_string("res://data/art.json"))
	_iso = art.iso
	_looks = art.looks
	_monster_art = art.get("monsters", {})
	theme = _make_theme()
	_load_styles()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	sim = VillageSim.new()
	_load_game()
	_build_world()
	_build_ui()
	_rebuild_objects()
	_sync_chars()
	_center_on_hall()
	_refresh_hud()
	var audio := get_node_or_null("/root/SectAudio")
	if audio != null:
		audio.play_music("sect")
	if sim.stage == 0 and sim.time < 0.01:
		_queue_modal({"type": "master"})
		_queue_modal({"type": "intro"})
	if not sim.pending_event.is_empty():
		_queue_modal({"type": "event"})  # 上次離開時事件卡還沒選
	if not sim.overlord.is_empty() and not sim.overlord.get("battle", {}).is_empty():
		_open_battle_with.call_deferred(sim.make_overlord_battle(), sim.finish_overlord_battle)
	elif not sim.raid.is_empty():
		_open_battle.call_deferred(true)  # 上次離開時妖獸正在攻山門
	elif not sim.expedition.is_empty() and sim.expedition.state == "battle":
		_open_battle.call_deferred()  # 上次離開時正要開打


# ───────────────────────── 存檔 ─────────────────────────

func _load_game() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var d = f.get_var()
	if d is Dictionary:
		sim.load_save(d)


func _save_game() -> void:
	if not run_autosave:
		return
	var tmp := SAVE_PATH + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return
	f.store_var(sim.to_save())
	f.close()
	DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(SAVE_PATH))


static func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


static func delete_save() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))


func _notification(what: int) -> void:
	if sim != null and what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_CLOSE_REQUEST]:
		_save_game()


# ───────────────────────── 時間 ─────────────────────────

func _process(delta: float) -> void:
	if _toast_time > 0.0:
		_toast_time -= delta
		_toast.modulate.a = clampf(_toast_time / 0.4, 0.0, 1.0)
		if _toast_time <= 0.0:
			_toast.hide()
	if speed == 0 or _modal.visible or _battle != null:
		return
	var dt := minf(delta, 0.1) / DAY_SECONDS * speed
	for e in sim.tick(dt):
		_on_event(e)
	_sync_chars()
	_refresh_hud()
	var month := sim.day() / 30
	if month != _month_seen:
		_month_seen = month
		_save_game()


func _on_event(e: Dictionary) -> void:
	match String(e.type):
		"fx":
			var key := ("v%d" if e.who == "visitor" else "d%d") % int(e.id)
			if not _chars.has(key):
				return
			var at: Vector2 = _chars[key].position + Vector2(0, -90)
			if e.fx == "pay":
				_spawn_float("+%d" % int(e.n), at, C_GOLD, 36)
			elif e.fx == "no_staff":
				_spawn_float(tr("V_NO_STAFF"), at, Color("#d8d0c0"), 24)
			else:
				_spawn_float("+%d %s" % [int(e.n), tr("V_ITEM_" + String(e.item).to_upper())], at, Color("#b7f0a0"), 30)
		"combo":
			_show_toast(tr("V_COMBO_MADE").format({"name": tr(String(e.name_key))}))
			_save_game()
		"popularity_up":
			_show_toast(tr("V_POP_UP").format({"n": e.level}))
		"stage":
			_queue_modal({"type": "tip", "tip": e.tip, "unlock": e.unlock})
			_rebuild_dock()
			_save_game()
		"recruit":
			_queue_modal({"type": "recruit"})
		"joined":
			_show_toast(tr("V_JOINED").format({"name": e.name}))
			_save_game()
		"month":
			_show_toast(tr("V_MONTH").format({"n": e.salary}))
		"interest":
			_show_toast(tr("V_INTEREST").format({"n": e.n}))
		"lvup":
			_show_toast(tr("V_TRAIN_LVUP").format({"name": e.name, "lv": e.lv}))
		"built", "expand":
			_rebuild_objects()
		"road":
			_ground.queue_redraw()
		"strike":
			var sk := "d%d" % int(e.id)
			if _chars.has(sk):
				_spawn_float(tr("V_STRIKE"), _chars[sk].position + Vector2(0, -100), Color("#ff8a70"), 28)
		"upgraded":
			_rebuild_objects()
			var ub := sim.get_building(int(e.id))
			if not ub.is_empty():
				_show_toast(tr("V_UPGRADED").format({"name": tr(String(sim.item_cfg(String(ub.type)).name_key)), "lv": int(e.lv)}))
		"battle_ready":
			_open_battle()
		"event_card":
			_queue_modal({"type": "event"})
		"overlord_arrive":
			_queue_modal({"type": "overlord_arrive"})
			_save_game()
		"overlord_war_warn":
			_show_toast(tr("V_OV_WAR_WARN").format({"d": int(e.days)}))
		"overlord_war_ready":
			_open_battle_with(sim.make_overlord_battle(), sim.finish_overlord_battle)
		"overlord_war_done":
			if _battle == null:
				_show_toast(tr("V_OV_WAR_LOSE"))
		"tribute":
			_show_toast(tr("V_OV_PAID").format({"n": int(e.n)}))
		"tribute_unpaid":
			_show_toast(tr("V_OV_UNPAID").format({"n": int(e.n)}))
		"independent":
			_show_toast(tr("V_OV_FREE"))
		"raid_ready":
			_open_battle(true)
		"raid_warn":
			_show_toast(tr("V_RAID_WARN").format({"d": int(e.days)}))
		"raid_done":
			if _battle == null:  # 沒人能守（全都出門了）直接失守
				_show_toast(tr("V_B_RAID_LOSE"))
		"goal":
			_show_toast(tr("V_GOAL_DONE").format({"name": tr(String(e.name_key)).format({"n": int(e.n)})}))
			_save_game()
		"class":
			_show_toast(tr("V_CLASS_DONE").format({"name": e.name, "cls": tr(String(sim.cfg.classes.list[e["class"]].name_key))}))
		"insight":
			_show_toast(tr("V_INSIGHT_DONE").format({"name": tr(String(sim.insight_cfg(String(e.id)).name_key))}))
		"ranking":
			_queue_modal({"type": "ranking", "e": e})
			_save_game()
		"mission_back":
			_show_toast(tr("V_MS_BACK"))
			_save_game()
		"mission_start":
			_save_game()


# ───────────────────────── 地圖 ─────────────────────────

func scr(x: float, y: float) -> Vector2:
	return _origin + Vector2((x - y) * T / 2.0, (x + y) * H / 2.0)


func _cell_at(screen_pos: Vector2) -> Vector2i:
	var p := (screen_pos - _pan) / _zoom - _origin
	var gx := p.x / T + p.y / H
	var gy := p.y / H - p.x / T
	return Vector2i(int(floor(gx)), int(floor(gy)))


func _build_world() -> void:
	_origin = Vector2(float(sim.cfg.grid.h) * T / 2.0 + T, H * 2.0)
	_world = Node2D.new()
	add_child(_world)
	_ground = Node2D.new()
	_ground.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	_ground.draw.connect(_draw_ground)
	_world.add_child(_ground)
	_overlay = Node2D.new()
	_overlay.draw.connect(_draw_overlay)
	_world.add_child(_overlay)
	_objs = Node2D.new()
	_objs.y_sort_enabled = true
	_world.add_child(_objs)
	# 擺放預覽與跳字放在最後加入，畫在建築與角色上面（不用 z_index，否則會蓋過下方面板）
	_ghost = Sprite2D.new()
	_ghost.centered = false
	_ghost.modulate = Color(1, 1, 1, 0.72)
	_ghost.hide()
	_world.add_child(_ghost)
	_fx = Node2D.new()
	_world.add_child(_fx)
	var catcher := Control.new()
	catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	catcher.gui_input.connect(_on_map_input)
	add_child(catcher)


func _iso_tex(id: String) -> Texture2D:
	if _tex.has(id):
		return _tex[id]
	var it: Dictionary = _iso.items.get(id, {})
	var t: Texture2D = load(String(it.sheet)) if not it.is_empty() else null
	_tex[id] = t
	return t


func _draw_ground() -> void:
	# 地面是整片連續貼圖（tools/make_ground.py 產生），不用一格一格的等角地塊，免得格線像鱗片
	var w := float(sim.cfg.grid.w)
	var h := float(sim.cfg.grid.h)
	var gate := sim.gate()
	var hall_door := sim.door_of(sim._of_type("hall")[0]) if not sim._of_type("hall").is_empty() else gate
	var grass: Texture2D = _ground_tex("ground_grass")
	var stone: Texture2D = _ground_tex("ground_path")
	# 浮島的土層側面（右下、左下兩面）
	var depth := 56.0
	var e1 := [scr(w, 0), scr(w, h)]
	var e2 := [scr(0, h), scr(w, h)]
	_ground.draw_colored_polygon(PackedVector2Array([e1[0], e1[1], e1[1] + Vector2(0, depth), e1[0] + Vector2(0, depth)]), Color("#8a6446"))
	_ground.draw_colored_polygon(PackedVector2Array([e2[0], e2[1], e2[1] + Vector2(0, depth), e2[0] + Vector2(0, depth)]), Color("#a47a52"))
	for k in [0.35, 0.7]:
		_ground.draw_line(e1[0] + Vector2(0, depth * k), e1[1] + Vector2(0, depth * k), Color(0.35, 0.22, 0.12, 0.35), 3.0)
		_ground.draw_line(e2[0] + Vector2(0, depth * k), e2[1] + Vector2(0, depth * k), Color(0.35, 0.22, 0.12, 0.35), 3.0)
	_ground.draw_polyline(PackedVector2Array([e2[0] + Vector2(0, depth), e2[1] + Vector2(0, depth), e1[0] + Vector2(0, depth)]), Color("#4a3322"), 5.0)
	# 整片草地；地盤外稍微暗一點
	_tex_poly(_cells_poly(0, 0, w, h), grass, Color(0.82, 0.88, 0.8))
	var a := sim.area
	_tex_poly(_cells_poly(a[0], a[1], a[2], a[3]), grass, Color(1, 1, 1))
	_ground.draw_polyline(_cells_poly(0, 0, w, h, true), Color("#5c7a3c"), 4.0)
	# 道路：每格貼石板，只在旁邊不是路的那一邊畫邊線（連起來是一整條路，不會一格一格像鱗片）
	for r in sim.roads:
		_tex_poly(_cells_poly(int(r[0]), int(r[1]), 1, 1), stone, Color(1, 1, 1))
	var edge := Color(0.42, 0.36, 0.26, 0.55)
	for r in sim.roads:
		var x := int(r[0])
		var y := int(r[1])
		var t := scr(x, y)
		var rr := scr(x + 1, y)
		var bb := scr(x + 1, y + 1)
		var ll := scr(x, y + 1)
		if not sim.is_road(Vector2i(x, y - 1)):
			_ground.draw_line(t, rr, edge, 3.0)
		if not sim.is_road(Vector2i(x + 1, y)):
			_ground.draw_line(rr, bb, edge, 3.0)
		if not sim.is_road(Vector2i(x, y + 1)):
			_ground.draw_line(bb, ll, edge, 3.0)
		if not sim.is_road(Vector2i(x - 1, y)):
			_ground.draw_line(ll, t, edge, 3.0)
	# 山門：大道盡頭兩根燈籠柱
	var pole := _iso_tex("lantern_pole")
	if pole != null:
		for dx in [-0.6, 0.6]:
			var b := scr(gate.x + 0.5 + dx, gate.y + 1.0)
			var ps := Vector2(pole.get_width(), pole.get_height()) * 0.75
			_ground.draw_texture_rect(pole, Rect2(b - Vector2(ps.x / 2.0, ps.y - 8), ps), false)


func _ground_tex(id: String) -> Texture2D:
	var path := "res://assets/art/hand/iso/%s.png" % id
	if not _tex.has(path):
		_tex[path] = load(path) if ResourceLoader.exists(path) else null
	return _tex[path]


## 格子範圍 (x, y, w, h) 在畫面上的菱形四角；closed 時多接回起點（畫框線用）。
func _cells_poly(x: float, y: float, w: float, h: float, closed := false) -> PackedVector2Array:
	var pts := PackedVector2Array([scr(x, y), scr(x + w, y), scr(x + w, y + h), scr(x, y + h)])
	if closed:
		pts.append(pts[0])
	return pts


func _tex_poly(pts: PackedVector2Array, tex: Texture2D, mod: Color) -> void:
	if tex == null:
		_ground.draw_colored_polygon(pts, Color("#a2c072") * mod)
		return
	var uvs := PackedVector2Array()
	for p in pts:
		uvs.append(p / tex.get_size())
	_ground.draw_colored_polygon(pts, mod, uvs, tex)


## 地盤邊界（虛線框）與擺放中的格子顏色。
func _draw_overlay() -> void:
	var a := sim.area
	var corners := [scr(a[0], a[1]), scr(a[0] + a[2], a[1]), scr(a[0] + a[2], a[1] + a[3]), scr(a[0], a[1] + a[3])]
	for i in 4:
		_overlay.draw_dashed_line(corners[i], corners[(i + 1) % 4], Color(1, 0.97, 0.85, 0.55), 4.0, 16.0)
	if _placing == "":
		return
	for i in range(int(a[2]) + 1):  # 擺放時才淡淡顯示格線
		_overlay.draw_line(scr(a[0] + i, a[1]), scr(a[0] + i, a[1] + a[3]), Color(1, 1, 1, 0.18), 2.0)
	for i in range(int(a[3]) + 1):
		_overlay.draw_line(scr(a[0], a[1] + i), scr(a[0] + a[2], a[1] + i), Color(1, 1, 1, 0.18), 2.0)
	if _placing == "road":
		return
	var n := int(sim.item_cfg(_placing).size)
	var ok := sim.place_block_reason(_placing, _ghost_cell.x, _ghost_cell.y) == ""
	for dx in n:
		for dy in n:
			var c := Vector2i(_ghost_cell.x + dx, _ghost_cell.y + dy)
			var bad := not sim.in_area(c) or sim._occupied.has(c)
			var col := Color(0.95, 0.3, 0.25, 0.45) if bad or not ok else Color(0.4, 0.95, 0.55, 0.45)
			var t := scr(c.x, c.y)
			_overlay.draw_colored_polygon(PackedVector2Array([t, t + Vector2(T / 2, H / 2), t + Vector2(0, H), t + Vector2(-T / 2, H / 2)]), col)


func _rebuild_objects() -> void:
	for n in _obj_nodes.values():
		n.queue_free()
	_obj_nodes.clear()
	for b in sim.buildings:
		var node := _make_object(String(b.type))
		var sz := float(b.size)
		node.position = scr(float(b.x) + sz / 2.0, float(b.y) + sz / 2.0)
		if sim.building_lv(b) > 1:  # 升過級的建築在前角顯示星星
			var st := _label("★".repeat(sim.building_lv(b)), 30, Color("#ffd45a"))
			st.add_theme_color_override("font_outline_color", Color(0.25, 0.15, 0.05))
			st.add_theme_constant_override("outline_size", 8)
			st.position = Vector2(-40, sz * H / 2.0 - 30)
			st.size = Vector2(80, 36)
			st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			node.add_child(st)
		_objs.add_child(node)
		_obj_nodes[int(b.id)] = node
	_ground.queue_redraw()
	_overlay.queue_redraw()


## 建築／裝飾節點：原點在佔地中心（y 排序用），圖的底部中央對齊佔地最下面的角。
func _make_object(type: String) -> Node2D:
	var node := Node2D.new()
	var sp := Sprite2D.new()
	sp.centered = false
	var tex := _iso_tex(type)
	sp.texture = tex
	if tex != null:
		var n := float(sim.item_cfg(type).size)
		sp.offset = _object_offset(type, tex, n)
		sp.scale = Vector2.ONE * _object_scale(type, tex, n)
	node.add_child(sp)
	return node


## 平面類（靈田、煉器坊的圍欄、蓮池）圖的四個角就是佔地四角：縮到剛好等於佔地寬，底角對齊佔地底角。
## 有屋頂的建築與裝飾：圖底（含地面影子）對齊佔地底角，影子比佔地寬一點沒關係。
const FLAT_ITEMS := ["field", "training", "pond"]


func _object_scale(type: String, tex: Texture2D, n: float) -> float:
	return n * T / tex.get_width() if type in FLAT_ITEMS else 1.0


## Sprite2D 的 offset 是縮放前的座標，所以要除以縮放倍率。
func _object_offset(type: String, tex: Texture2D, n: float) -> Vector2:
	var k := _object_scale(type, tex, n)
	var pad := 0.0 if type in FLAT_ITEMS else 4.0
	return Vector2(-tex.get_width() / 2.0, (n * H / 2.0 + pad) / k - tex.get_height())


# ───────────────────────── 角色 ─────────────────────────

func _sync_chars() -> void:
	var alive := {}
	for v in sim.visitors:
		_sync_one("v%d" % int(v.id), v, true)
		alive["v%d" % int(v.id)] = true
	for d in sim.disciples:
		_sync_one("d%d" % int(d.id), d, false)
		alive["d%d" % int(d.id)] = true
	if not sim.master.is_empty():
		var mk := "m_" + sim.master_look  # 換造型時 key 不同，會重建小人
		_sync_one(mk, {"look": sim.master_look, "name": tr("V_MASTER_NAME"), "pos": sim.master.pos, "path": sim.master.path, "state": sim.master.state}, false)
		alive[mk] = true
	for k in _chars.keys():
		if not alive.has(k):
			_chars[k].queue_free()
			_chars.erase(k)


func _sync_one(key: String, who: Dictionary, visitor: bool) -> void:
	var ch: VillageChar = _chars.get(key)
	if ch == null:
		ch = VillageChar.new()
		ch.setup(String(who.look), _looks)
		ch.label = String(who.name)
		ch.label_color = Color(1, 0.95, 0.8) if visitor else Color(0.75, 1, 0.9)
		ch.show_label = not visitor
		_objs.add_child(ch)
		_chars[key] = ch
	var np := scr(float(who.pos[0]) + 0.5, float(who.pos[1]) + 0.5)
	var mv := np - ch.position
	if mv.length() > 0.5 and ch.position != Vector2.ZERO:
		if mv.x >= 0:
			ch.dir = "down_right" if mv.y >= 0 else "up_right"
		else:
			ch.dir = "down_left" if mv.y >= 0 else "up_left"
	ch.position = np
	var st := String(who.state)
	ch.visible = st not in ["inside", "away"]
	ch.bubble = tr("V_STRIKE_BUBBLE") if st in ["strike", "walk_strike"] else ""
	match st:
		"walk", "leave", "walk_work", "walk_idle", "walk_strike":
			ch.state = "walk" if not who.path.is_empty() else "stand"
		"work":  # 站在建築上幹活（顧店的也在店前忙）
			ch.state = "work"
			ch.dir = "down_left"
		"slack", "strike":
			ch.state = "slack"
		"sleep":
			ch.state = "sleep"
		_:
			ch.state = "stand"


func _spawn_float(text: String, at: Vector2, color: Color, size: int) -> void:
	var ft := FloatText.new()
	ft.text = text
	ft.color = color
	ft.size_px = size
	ft.rise = 46.0
	ft.position = at
	_fx.add_child(ft)


# ───────────────────────── 相機與點擊 ─────────────────────────

func _center_on_hall() -> void:
	var halls := sim._of_type("hall")
	var c := scr(9, 9)
	if not halls.is_empty():
		var b: Dictionary = halls[0]
		c = scr(float(b.x) + 1.5, float(b.y) + 2.5)
	var vs := get_viewport_rect().size
	_pan = vs / 2.0 - c * _zoom
	_apply_camera()


func _apply_camera() -> void:
	_world.position = _pan
	_world.scale = Vector2(_zoom, _zoom)


func _zoom_at(pivot: Vector2, factor: float) -> void:
	var nz := clampf(_zoom * factor, ZOOM_MIN, ZOOM_MAX)
	_pan = pivot - (pivot - _pan) * (nz / _zoom)
	_zoom = nz
	_apply_camera()


func _on_map_input(ev: InputEvent) -> void:
	if ev is InputEventScreenTouch:
		if ev.pressed:
			_touches[ev.index] = ev.position
		else:
			_touches.erase(ev.index)
		_pinch_dist = 0.0
		return
	if ev is InputEventScreenDrag:
		_touches[ev.index] = ev.position
		if _touches.size() >= 2:
			var pts: Array = _touches.values()
			var d: float = (pts[0] as Vector2).distance_to(pts[1])
			if _pinch_dist > 0.0:
				_zoom_at(((pts[0] as Vector2) + pts[1]) / 2.0, d / _pinch_dist)
			_pinch_dist = d
			_dragging = true
		return
	if ev is InputEventMagnifyGesture:
		_zoom_at(ev.position, ev.factor)
		return
	if ev is InputEventMouseButton:
		if ev.button_index == MOUSE_BUTTON_WHEEL_UP and ev.pressed:
			_zoom_at(ev.position, 1.1)
		elif ev.button_index == MOUSE_BUTTON_WHEEL_DOWN and ev.pressed:
			_zoom_at(ev.position, 1.0 / 1.1)
		elif ev.button_index == MOUSE_BUTTON_LEFT:
			if ev.pressed:
				_pressed = true
				_dragging = false
				_press_pos = ev.position
			else:
				if _pressed and not _dragging and _touches.size() <= 1:
					_on_tap(ev.position)
				_pressed = false
				_dragging = false
	elif ev is InputEventMouseMotion and _pressed and _touches.size() <= 1:
		if _dragging or ev.position.distance_to(_press_pos) > 10.0:
			_dragging = true
			_pan += ev.relative
			_apply_camera()


func _on_tap(pos: Vector2) -> void:
	var c := _cell_at(pos)
	if _placing == "road":  # 鋪路：點一下鋪一格，再點一次拆掉
		if sim.is_road(c):
			sim.remove_road(c.x, c.y)
		elif sim.place_road(c.x, c.y):
			_spawn_float("-%d" % int(sim.cfg.road.cost), scr(c.x + 0.5, c.y + 0.5) + Vector2(0, -20), Color("#ffb0a0"), 22)
		for e in sim.tick(0.0):
			_on_event(e)
		_place_reason.text = tr(sim.road_block_reason(c.x, c.y)) if sim.road_block_reason(c.x, c.y) not in ["", "V_ERR_OCCUPIED"] else tr("V_ROAD_HINT")
		_refresh_hud()
		_save_game()
		return
	if _placing != "":
		var n := int(sim.item_cfg(_placing).size)
		_set_ghost(c - Vector2i(n / 2, n / 2))
		return
	var mc := sim._cell(sim.master.get("pos", [-9, -9]))
	if (c - mc).length() <= 1.0:
		var lines: Array = sim.cfg.master.lines
		_show_toast(tr(String(lines[randi() % lines.size()])))
		return
	var b := _building_at_screen(pos)
	if not b.is_empty():
		_show_building(b)
	elif _sheet.visible:
		_close_sheet()


## 點到哪一棟：先看格子，再看建築圖實際畫出的範圍（從近到遠找）。
func _building_at_screen(pos: Vector2) -> Dictionary:
	var b := sim.building_at(_cell_at(pos))
	if not b.is_empty():
		return b
	var wp := (pos - _pan) / _zoom
	var best := {}
	var best_y := -INF
	for o in sim.buildings:
		var node: Node2D = _obj_nodes.get(int(o.id))
		if node == null:
			continue
		var sp: Sprite2D = node.get_child(0)
		if sp.texture == null:
			continue
		var r := Rect2(node.position + sp.offset * sp.scale, sp.texture.get_size() * sp.scale).grow(-12)
		if r.has_point(wp) and node.position.y > best_y:
			best_y = node.position.y
			best = o
	return best


# ───────────────────────── 擺放 ─────────────────────────

## 鋪路模式：不用預覽圖，點地圖直接鋪；下方只留「完成」。
func _start_road() -> void:
	_close_sheet()
	_placing = "road"
	_ghost.hide()
	_place_name.text = tr("V_ROAD_TITLE").format({"n": int(sim.cfg.road.cost)})
	_place_reason.text = tr("V_ROAD_HINT")
	_place_reason.add_theme_color_override("font_color", C_MUTED)
	_place_ok.hide()
	_place_bar.show()
	_dock.hide()
	_overlay.queue_redraw()


func _start_placing(type: String) -> void:
	_close_sheet()
	_placing = type
	var tex := _iso_tex(type)
	_ghost.texture = tex
	var n := int(sim.item_cfg(type).size)
	if tex != null:
		_ghost.offset = _object_offset(type, tex, n)
		_ghost.scale = Vector2.ONE * _object_scale(type, tex, n)
	_ghost.show()
	# 先找畫面中央附近第一個能蓋的位置
	var center := _cell_at(get_viewport_rect().size / 2.0)
	var best := center
	var best_d := INF
	for y in range(int(sim.area[1]), int(sim.area[1]) + int(sim.area[3])):
		for x in range(int(sim.area[0]), int(sim.area[0]) + int(sim.area[2])):
			if sim.place_block_reason(type, x, y) in ["", "V_ERR_STONES"]:
				var d := Vector2(x, y).distance_squared_to(Vector2(center))
				if d < best_d:
					best_d = d
					best = Vector2i(x, y)
	_set_ghost(best)
	_place_name.text = "%s・%s" % [tr(String(sim.item_cfg(type).name_key)), tr("V_INFO_COST").format({"n": int(sim.item_cfg(type).cost)})]
	_place_bar.show()
	_dock.hide()


func _set_ghost(c: Vector2i) -> void:
	_ghost_cell = c
	var n := float(sim.item_cfg(_placing).size)
	_ghost.position = scr(c.x + n / 2.0, c.y + n / 2.0)
	var reason := sim.place_block_reason(_placing, c.x, c.y)
	_place_ok.disabled = reason != ""
	_place_reason.text = tr(reason) if reason != "" else tr("V_UI_DRAG_HINT")
	_place_reason.add_theme_color_override("font_color", C_RED if reason != "" else C_MUTED)
	_ghost.modulate = Color(1, 1, 1, 0.75) if reason == "" else Color(1, 0.6, 0.55, 0.6)
	_overlay.queue_redraw()


func _confirm_place() -> void:
	if sim.place(_placing, _ghost_cell.x, _ghost_cell.y):
		for e in sim.tick(0.0):
			_on_event(e)
		_rebuild_objects()
		_spawn_float("-%d" % int(sim.item_cfg(_placing).cost), _ghost.position + Vector2(0, -60), Color("#ffb0a0"), 24)
		_save_game()
		_set_ghost(_next_free_spot(_placing, _ghost_cell))  # 留在擺放模式，可以連續蓋
	_refresh_hud()


## 離 from 最近、可以蓋 type 的位置（沒有就回傳原位）。
func _next_free_spot(type: String, from: Vector2i) -> Vector2i:
	var best := from
	var best_d := INF
	for y in range(int(sim.area[1]), int(sim.area[1]) + int(sim.area[3])):
		for x in range(int(sim.area[0]), int(sim.area[0]) + int(sim.area[2])):
			if sim.place_block_reason(type, x, y) in ["", "V_ERR_STONES"]:
				var d := Vector2(x, y).distance_squared_to(Vector2(from))
				if d < best_d:
					best_d = d
					best = Vector2i(x, y)
	return best


func _stop_placing() -> void:
	_placing = ""
	_place_ok.show()
	_ghost.hide()
	_place_bar.hide()
	_dock.show()
	_overlay.queue_redraw()


# ───────────────────────── 介面 ─────────────────────────

func _make_theme() -> Theme:
	var th := Theme.new()
	th.default_font = _font
	th.default_font_size = 15
	th.set_color("font_color", "Label", C_INK)
	th.set_color("font_color", "Button", C_INK)
	th.set_color("font_hover_color", "Button", C_INK)
	th.set_color("font_pressed_color", "Button", C_INK)
	th.set_color("font_disabled_color", "Button", C_MUTED)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.35, 0.25, 0.15, 0.3)
	bg.set_corner_radius_all(5)
	th.set_stylebox("background", "ProgressBar", bg)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("#e98a3a")
	fill.set_corner_radius_all(5)
	th.set_stylebox("fill", "ProgressBar", fill)
	return th


func _load_styles() -> void:
	var tex := func(n: String) -> Texture2D:
		var p := UI_DIR + n + ".png"
		return load(p) if ResourceLoader.exists(p) else null
	var scroll: Texture2D = tex.call("panel_scroll")
	var pill: Texture2D = tex.call("bar_pill")
	_styles.scroll = NineStyle.make(scroll, Vector4(30, 30, 30, 30), 0.55, Vector4(10, 8, 10, 8)) if scroll else _flat(C_PAPER, 10)
	_styles.pill = NineStyle.make(pill, Vector4(28, 26, 28, 26), 0.5, Vector4(4, -2, 4, -2)) if pill else _flat(C_PAPER, 16)
	for n in ["btn_red", "btn_yellow", "btn_green"]:
		var b: Texture2D = tex.call(n)
		_styles[n] = NineStyle.make(b, Vector4(26, 22, 26, 26), 0.5, Vector4(4, -2, 4, -2)) if b else _flat(C_PAPER, 12)
	_styles.card = _flat(Color(1, 0.98, 0.9, 0.55), 10)
	_styles.card_hover = _flat(Color(1, 1, 1, 0.8), 10)


func _flat(c: Color, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(6)
	return sb


func _label(text: String, size := 15, color := C_INK) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _button(text: String, cb: Callable, style := "btn_yellow", size := 16) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	for s in ["normal", "hover", "pressed", "focus", "disabled"]:
		b.add_theme_stylebox_override(s, _styles[style])
	b.pressed.connect(cb)
	b.custom_minimum_size = Vector2(0, 42)
	return b


func _icon(path: String, px: float) -> TextureRect:
	var t := TextureRect.new()
	t.texture = load(path) if ResourceLoader.exists(path) else null
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.custom_minimum_size = Vector2(px, px)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t


func _build_ui() -> void:
	# 上方資源列
	var top := PanelContainer.new()
	top.add_theme_stylebox_override("panel", _styles.pill)
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 6
	top.offset_right = -6
	top.offset_top = 6
	add_child(top)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	top.add_child(row)
	row.add_child(_icon("res://assets/art/hand/icons/res_stone.png", 24))
	_stones_lbl = _label("", 16)
	_stones_lbl.custom_minimum_size = Vector2(46, 0)
	row.add_child(_stones_lbl)
	row.add_child(_icon("res://assets/art/hand/icons/res_fortune.png", 22))
	var pop := VBoxContainer.new()
	pop.add_theme_constant_override("separation", 0)
	_pop_lbl = _label("", 12)
	pop.add_child(_pop_lbl)
	_pop_bar = ProgressBar.new()
	_pop_bar.show_percentage = false
	_pop_bar.max_value = 1.0
	_pop_bar.custom_minimum_size = Vector2(50, 7)
	pop.add_child(_pop_bar)
	row.add_child(pop)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	_date_lbl = _label("", 11, C_MUTED)
	row.add_child(_date_lbl)
	_speed_btn = _button("", _cycle_speed, "btn_green", 14)
	_speed_btn.custom_minimum_size = Vector2(40, 32)
	row.add_child(_speed_btn)
	var menu_btn := _button("☰", _show_menu, "btn_yellow", 14)
	menu_btn.custom_minimum_size = Vector2(32, 32)
	row.add_child(menu_btn)

	# 目標條
	var goal := PanelContainer.new()
	goal.add_theme_stylebox_override("panel", _flat(Color(0.18, 0.11, 0.06, 0.62), 12))
	goal.set_anchors_preset(Control.PRESET_TOP_WIDE)
	goal.offset_left = 14
	goal.offset_right = -14
	goal.offset_top = 58
	goal.mouse_filter = Control.MOUSE_FILTER_STOP
	goal.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT and sim.current_goal_key().is_empty():
			_show_goals())
	add_child(goal)
	_goal_lbl = _label("", 13, Color(1, 0.94, 0.78))
	_goal_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	goal.add_child(_goal_lbl)

	# 提示字（組合成立、人氣升級……）
	_toast = _label("", 17, Color(1, 0.95, 0.7))
	_toast.add_theme_color_override("font_outline_color", Color(0.18, 0.11, 0.06))
	_toast.add_theme_constant_override("outline_size", 8)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_toast.offset_top = 96
	_toast.offset_left = 20
	_toast.offset_right = -20
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.hide()
	add_child(_toast)

	# 下方按鈕（引導式：先只有建造、弟子）
	_dock = HBoxContainer.new()
	_dock.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_dock.offset_left = 10
	_dock.offset_right = -10
	_dock.offset_top = -70
	_dock.offset_bottom = -10
	_dock.add_theme_constant_override("separation", 10)
	add_child(_dock)
	_rebuild_dock()

	# 擺放中的下方列
	_place_bar = PanelContainer.new()
	_place_bar.add_theme_stylebox_override("panel", _styles.scroll)
	_place_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_place_bar.offset_left = 6
	_place_bar.offset_right = -6
	_place_bar.offset_top = -122
	_place_bar.offset_bottom = -6
	_place_bar.hide()
	add_child(_place_bar)
	var pv := VBoxContainer.new()
	_place_bar.add_child(pv)
	_place_name = _label("", 16)
	_place_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pv.add_child(_place_name)
	_place_reason = _label("", 12, C_MUTED)
	_place_reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pv.add_child(_place_reason)
	var pb := HBoxContainer.new()
	pb.add_theme_constant_override("separation", 10)
	pv.add_child(pb)
	var cancel := _button(tr("V_UI_DONE"), _stop_placing, "btn_red")
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pb.add_child(cancel)
	_place_ok = _button(tr("V_UI_PLACE"), _confirm_place, "btn_green")
	_place_ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pb.add_child(_place_ok)

	# 下方拉出的面板
	_sheet = PanelContainer.new()
	_sheet.add_theme_stylebox_override("panel", _styles.scroll)
	_sheet.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_sheet.offset_left = 4
	_sheet.offset_right = -4
	_sheet.offset_top = -380
	_sheet.offset_bottom = -4
	_sheet.hide()
	add_child(_sheet)
	_sheet_box = VBoxContainer.new()
	_sheet_box.add_theme_constant_override("separation", 6)
	_sheet.add_child(_sheet_box)

	# 置中卡片
	_modal = ColorRect.new()
	(_modal as ColorRect).color = Color(0.08, 0.05, 0.03, 0.5)
	_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal.hide()
	add_child(_modal)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal.add_child(center)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _styles.scroll)
	card.custom_minimum_size = Vector2(300, 0)
	center.add_child(card)
	_modal_box = VBoxContainer.new()
	_modal_box.add_theme_constant_override("separation", 10)
	card.add_child(_modal_box)


## 下方按鈕跟著引導開放：一開始只有建造、弟子；收第一位弟子後多「任務」。
func _rebuild_dock() -> void:
	for c in _dock.get_children():
		_dock.remove_child(c)
		c.queue_free()
	_dock.add_child(_dock_button(tr("V_UI_BUILD"), "res://assets/art/hand/icons/res_wood.png", _show_build_menu))
	_dock.add_child(_dock_button(tr("V_UI_DISCIPLES"), "res://assets/art/hand/icons/dock_disciples.png", _show_disciples))
	if sim.is_unlocked("missions"):
		_dock.add_child(_dock_button(tr("V_UI_MISSIONS"), "res://assets/art/hand/icons/res_fortune.png", _show_missions))
	if sim.is_unlocked("insight"):
		_dock.add_child(_dock_button(tr("V_UI_INSIGHT"), "res://assets/art/hand/icons/res_stone.png", _show_insights))
	var small := _dock.get_child_count() >= 4
	for b in _dock.get_children():
		for c in b.get_child(0).get_children():
			if c is Label:
				c.add_theme_font_size_override("font_size", 15 if small else 18)
			elif c is TextureRect:
				c.custom_minimum_size = Vector2(26, 26) if small else Vector2(34, 34)


func _dock_button(text: String, icon: String, cb: Callable) -> Button:
	var b := _button("", cb, "btn_yellow", 17)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 58)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.set_anchors_preset(Control.PRESET_FULL_RECT)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(_icon(icon, 34))
	h.add_child(_label(text, 18))
	b.add_child(h)
	return b


func _refresh_hud() -> void:
	_stones_lbl.text = str(sim.stones)
	_stones_lbl.add_theme_color_override("font_color", C_RED if sim.stones < 0 else C_INK)
	_pop_lbl.text = tr("V_UI_POP").format({"n": int(sim.popularity_level())})
	_pop_bar.value = sim.popularity_progress()
	var d := sim.day()
	_date_lbl.text = tr("V_UI_DATE").format({"y": d / 360 + 1, "m": (d % 360) / 30 + 1, "d": d % 30 + 1})
	_speed_btn.text = "Ⅱ" if speed == 0 else "%dx" % speed
	_goal_lbl.text = _goal_text()


func _goal_text() -> String:
	var g := sim.current_goal_key()
	if g.is_empty():  # 引導走完：改顯示小目標
		var cg := sim.current_goal()
		if cg.is_empty():
			return tr("V_UI_GOAL_ALL")
		return "%s ▸ %s（%d/%d）" % [tr("V_UI_GOALS"), tr(String(cg.name_key)).format({"n": int(cg.n)}), mini(sim.goal_progress(cg), int(cg.n)), int(cg.n)]
	var s := ""
	if g.has("build"):
		s = tr("V_GOAL_BUILD").format({"name": tr(String(sim.item_cfg(String(g.build)).name_key))})
	elif g.has("visitors_paid"):
		s = tr("V_GOAL_VISITORS").format({"n": int(g.visitors_paid)}) + "（%d/%d）" % [int(sim.stats.visitors_paid), int(g.visitors_paid)]
	elif g.has("stones_earned"):
		s = tr("V_GOAL_STONES").format({"n": int(g.stones_earned)}) + "（%d/%d）" % [int(sim.stats.stones_earned), int(g.stones_earned)]
	elif g.has("recruits"):
		s = tr("V_GOAL_RECRUITS").format({"n": int(g.recruits)})
	elif g.has("popularity_level"):
		s = tr("V_GOAL_POP").format({"n": int(g.popularity_level)})
	return tr("V_UI_GOAL").format({"goal": s})


func _cycle_speed() -> void:
	speed = SPEEDS[(SPEEDS.find(speed) + 1) % SPEEDS.size()]
	_refresh_hud()


func _show_toast(text: String) -> void:
	_toast.text = text
	_toast.show()
	_toast.modulate.a = 1.0
	_toast_time = 2.6


# ───────────────────────── 下方面板 ─────────────────────────

func _open_sheet(title: String, height := 380) -> void:
	_sheet.offset_top = -height
	for c in _sheet_box.get_children():
		c.queue_free()
	var head := HBoxContainer.new()
	var t := _label(title, 18)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var close := _button("✕", _close_sheet, "btn_red", 14)
	close.custom_minimum_size = Vector2(40, 34)
	head.add_child(close)
	_sheet_box.add_child(head)
	_sheet.show()
	_dock.hide()


func _close_sheet() -> void:
	_sheet.hide()
	if _placing == "":
		_dock.show()


func _show_build_menu() -> void:
	_open_sheet(tr("V_UI_BUILD"))
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	for tab in ["building", "decor"]:
		var b := _button(tr("V_UI_TAB_BUILD" if tab == "building" else "V_UI_TAB_DECOR"),
			func() -> void: _build_tab = tab; _show_build_menu(), "btn_green" if _build_tab == tab else "btn_yellow", 15)
		b.custom_minimum_size = Vector2(70, 36)
		tabs.add_child(b)
	if sim.is_unlocked("road"):
		var rb := _button(tr("V_UI_TAB_ROAD"), _start_road, "btn_yellow", 15)
		rb.custom_minimum_size = Vector2(70, 36)
		tabs.add_child(rb)
	if sim.is_unlocked("expand") and sim.expand_cost() > 0:
		var ex := _button(tr("V_UI_EXPAND").format({"n": sim.expand_cost()}), _do_expand, "btn_yellow", 13)
		ex.custom_minimum_size = Vector2(0, 36)
		ex.disabled = sim.stones < sim.expand_cost()
		tabs.add_child(ex)
	_sheet_box.add_child(tabs)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_sheet_box.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	scroll.add_child(grid)
	var table: Dictionary = sim.cfg.buildings if _build_tab == "building" else sim.cfg.decor
	for id in table:
		if id == "hall" or not sim.is_unlocked(id):
			continue  # 引導式：還沒開放的不顯示
		grid.add_child(_build_card(id))


func _build_card(id: String) -> Control:
	var c := sim.item_cfg(id)
	var b := Button.new()
	b.custom_minimum_size = Vector2(104, 128)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_stylebox_override("normal", _styles.card)
	b.add_theme_stylebox_override("hover", _styles.card_hover)
	b.add_theme_stylebox_override("pressed", _styles.card_hover)
	b.add_theme_stylebox_override("disabled", _styles.card)
	b.pressed.connect(func() -> void: _start_placing(id))
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 0)
	b.add_child(v)
	var it: Dictionary = _iso.items.get(id, {})
	var ic := _icon(String(it.get("sheet", "")), 68)
	v.add_child(ic)
	var name := _label(tr(String(c.name_key)), 14)
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(name)
	var price := _label(tr("V_INFO_COST").format({"n": int(c.cost)}), 12, C_RED if sim.stones < int(c.cost) else C_MUTED)
	price.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(price)
	var info := _label(_short_info(id), 11, C_JADE)
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(info)
	return b


func _short_info(id: String) -> String:
	var c := sim.item_cfg(id)
	match String(c.get("kind", "")):
		"shop":
			match String(c.get("service", "")):
				"bath":
					return tr("V_INFO_BATH").format({"n": int(c.price)})
				"fun":
					return tr("V_INFO_FUN").format({"n": int(c.price)})
			return tr("V_INFO_SHOP").format({"n": int(c.price)})
		"produce":
			if String(c.product) == "exp":
				return tr("V_INFO_EXP")
			return tr("V_INFO_PRODUCE").format({"item": tr("V_ITEM_" + String(c.product).to_upper())})
		"dorm":
			return tr("V_INFO_BEDS").format({"n": int(c.beds)})
		"train":
			return tr("V_INFO_TRAIN")
		"core":
			return tr("V_INFO_CORE")
		"func":
			var e: Dictionary = c.effect
			if e.has("regen"):
				return tr("V_INFO_REGEN").format({"n": int(float(e.regen) * 100)})
			if e.has("aura_produce"):
				return tr("V_INFO_AURA").format({"r": int(e.range), "n": int(float(e.aura_produce) * 100)})
			if e.has("interest"):
				return tr("V_INFO_INTEREST").format({"n": int(float(e.interest) * 100), "cap": int(e.interest_cap)})
	if c.get("effect", {}).has("visitors"):
		return tr("V_INFO_VISITORS").format({"n": int(float(c.effect.visitors) * 100)})
	return tr("V_INFO_APPEAL").format({"n": int(c.get("appeal", 0))})


func item_has_staff_exp(c: Dictionary) -> bool:
	return c.has("staff_exp")


func _do_expand() -> void:
	if sim.expand():
		_rebuild_objects()
		_save_game()
	_show_build_menu()
	_refresh_hud()


func _show_building(b: Dictionary) -> void:
	var c := sim.item_cfg(String(b.type))
	_open_sheet(tr(String(c.name_key)), 320)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	_sheet_box.add_child(h)
	h.add_child(_icon(String(_iso.items.get(String(b.type), {}).get("sheet", "")), 96))
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(v)
	v.add_child(_label(_short_info(String(b.type)), 14, C_JADE))
	if item_has_staff_exp(c):
		v.add_child(_label(tr("V_INFO_STAFF_EXP"), 12, C_MUTED))
	if String(c.get("kind", "")) == "shop":
		v.add_child(_label(tr("V_INFO_STAFF"), 12, C_JADE if sim.shop_staffed(b) else C_RED))
	if c.has("uses"):
		v.add_child(_label(tr("V_INFO_NEEDS").format({"item": tr("V_ITEM_" + String(c.uses).to_upper())}), 13, C_MUTED))
	if c.has("stock"):
		v.add_child(_label(tr("V_INFO_NEEDS").format({"item": tr("V_ITEM_" + String(c.stock).to_upper())}), 13, C_MUTED))
	v.add_child(_label(tr("V_INFO_APPEAL").format({"n": int(c.get("appeal", 0))}), 13, C_MUTED))
	for cid in sim.active_combos:
		var combo := sim._combo(cid)
		if String(b.type) in combo.needs:
			var cl := _label("✦ " + tr(String(combo.name_key)), 12, Color("#a0522d"))
			cl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			v.add_child(cl)
	var stock := _label(tr("V_INFO_STOCK").format({"herb": int(sim.stock.herb), "pill": int(sim.stock.pill), "weapon": int(sim.stock.weapon),
		"tea": int(sim.stock.get("tea", 0)), "talisman": int(sim.stock.get("talisman", 0)), "pet": int(sim.stock.get("pet", 0))}), 12, C_MUTED)
	stock.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sheet_box.add_child(stock)
	if String(b.cat) != "decor":
		var lv := sim.building_lv(b)
		v.add_child(_label(tr("V_UI_BLD_LV").format({"lv": lv, "max": int(sim.cfg.upgrade.max)}), 13, C_INK))
		var ur := sim.upgrade_block_reason(b)
		var ut := tr("V_UI_UPGRADE_MAX") if ur == "V_ERR_MAX" else tr("V_UI_UPGRADE").format({"lv": lv + 1, "n": sim.upgrade_cost(b)})
		if ur == "V_ERR_POP":
			ut += "（%s）" % tr("V_ERR_POP").format({"n": int(sim.cfg.upgrade.need_pop[lv])})
		elif ur == "V_ERR_STONES":
			ut += "（%s）" % tr("V_ERR_STONES")
		var ub := _button(ut, func() -> void:
			if sim.upgrade_building(int(b.id)):
				for e in sim.tick(0.0):
					_on_event(e)
				_save_game()
				_refresh_hud()
			_show_building(sim.get_building(int(b.id))), "btn_green", 14)
		ub.disabled = ur != ""
		_sheet_box.add_child(ub)
	if String(b.type) != "hall":
		var rm := _button(tr("V_UI_REMOVE").format({"n": int(c.cost) / 2}), func() -> void:
			sim.remove(int(b.id))
			_rebuild_objects()
			_save_game()
			_close_sheet()
			_refresh_hud(), "btn_red", 14)
		_sheet_box.add_child(rm)


func _show_disciples() -> void:
	_open_sheet(tr("V_UI_DISC_LIST").format({"n": sim.disciples.size(), "beds": maxi(sim.free_beds(), 0)}), 340)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_sheet_box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for d in sim.disciples:
		var r := Button.new()
		r.custom_minimum_size = Vector2(0, 58)
		r.add_theme_stylebox_override("normal", _styles.card)
		r.add_theme_stylebox_override("hover", _styles.card_hover)
		r.add_theme_stylebox_override("pressed", _styles.card_hover)
		r.pressed.connect(func() -> void: _show_disciple_card(int(d.id)))
		list.add_child(r)
		var h := HBoxContainer.new()
		h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.add_child(h)
		h.add_child(_portrait(String(d.look), 46))
		var nv := VBoxContainer.new()
		nv.add_theme_constant_override("separation", 0)
		nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		nv.add_child(_label("%s・%s" % [String(d.name), _class_name(d)], 16))
		nv.add_child(_label(tr("V_UI_LV_HP").format({"lv": int(d.get("lv", 1)), "hp": int(d.get("hp", 0)), "max": int(sim.max_hp(d))}), 12, C_MUTED))
		h.add_child(nv)
		var st := String(d.state)
		var key: String = {"work": "V_ST_WORK", "slack": "V_ST_SLACK", "sleep": "V_ST_SLEEP", "walk_work": "V_ST_WALK", "walk_idle": "V_ST_WALK", "away": "V_ST_AWAY"}.get(st, "V_ST_IDLE")
		var where := ""
		if st in ["work", "walk_work"]:
			var b := sim.get_building(int(d.target))
			if not b.is_empty():
				where = "・" + tr(String(sim.item_cfg(String(b.type)).name_key))
		h.add_child(_label(tr(key) + where, 13, C_MUTED))
	list.add_child(_label(tr("V_UI_VISITORS").format({"n": int(sim.visitors.size())}), 13, C_MUTED))


## 角色頭像：取走路圖「站著、面向左下」那一格的上半身。
func _portrait(look: String, px: float) -> TextureRect:
	var t := TextureRect.new()
	var cfg: Dictionary = _looks.get(look, {})
	if not cfg.is_empty():
		var at := AtlasTexture.new()
		at.atlas = load(String(cfg.walk))
		var cell := float(cfg.cell)
		at.region = Rect2(int(cfg.walk_dirs.down_left) * cell + cell * 0.2, int(cfg.walk_rows.stand) * cell + cell * 0.05, cell * 0.6, cell * 0.6)
		t.texture = at
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.custom_minimum_size = Vector2(px, px)
	return t


func _show_menu() -> void:
	_open_sheet(tr("V_UI_MENU"), 200)
	_sheet_box.add_child(_button(tr("V_UI_BACK_TITLE"), func() -> void:
		_save_game()
		get_tree().change_scene_to_file("res://scenes/main.tscn"), "btn_yellow"))
	_restart_armed = false
	var rs := _button(tr("V_UI_RESTART"), Callable(), "btn_red")
	rs.pressed.connect(func() -> void:
		if not _restart_armed:
			_restart_armed = true
			rs.text = tr("V_UI_RESTART_CONFIRM")
			return
		delete_save()
		get_tree().reload_current_scene())
	_sheet_box.add_child(rs)


# ───────────────────────── 任務榜與競技場 ─────────────────────────

var _mission_tab := "missions"


func _mission_tabs() -> void:
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	var list := [["missions", "V_UI_TAB_MISSIONS"], ["duel", "V_UI_TAB_DUEL"]]
	if not sim.overlord.is_empty():
		list.append(["overlord", "V_UI_TAB_OVERLORD"])
	for t in list:
		var b := _button(tr(String(t[1])), func() -> void:
			_mission_tab = String(t[0])
			_show_missions(), "btn_green" if _mission_tab == t[0] else "btn_yellow", 14)
		b.custom_minimum_size = Vector2(0, 34)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tabs.add_child(b)
	_sheet_box.add_child(tabs)


func _show_missions() -> void:
	_open_sheet(tr("V_UI_MISSIONS"), 440)
	_mission_tabs()
	if _mission_tab == "duel":
		_fill_duel()
		return
	if _mission_tab == "overlord" and not sim.overlord.is_empty():
		_fill_overlord()
		return
	var ex := sim.expedition
	if not ex.is_empty():
		var m := sim.mission_cfg(String(ex.mission))
		var key := "V_MS_TRAVEL" if ex.state == "travel" else ("V_MS_RETURN" if ex.state == "return" else "V_MS_FIGHTING")
		var l := _label(tr(key).format({"name": tr(String(m.name_key)), "d": maxi(int(ceil(float(ex.at) - sim.time)), 0)}), 15, C_JADE)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_sheet_box.add_child(l)
		if ex.state == "battle":
			_sheet_box.add_child(_button(tr("V_MS_WATCH"), _open_battle, "btn_green"))
		return
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_sheet_box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)
	for m in sim.cfg.missions:
		list.add_child(_mission_row(m))


func _mission_row(m: Dictionary) -> Control:
	var r := PanelContainer.new()
	r.add_theme_stylebox_override("panel", _styles.card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	r.add_child(v)
	var h := HBoxContainer.new()
	v.add_child(h)
	var nm := _label(tr(String(m.name_key)), 16)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(nm)
	h.add_child(_label(tr("V_MS_REC").format({"lv": int(m.rec_lv)}), 12, C_MUTED))
	if not sim.mission_open(m):
		v.add_child(_label(tr("V_MS_LOCKED").format({"n": int(m.need_pop)}), 13, C_RED))
		r.modulate = Color(1, 1, 1, 0.6)
		return r
	var d := _label(tr(String(m.desc_key)), 12, C_INK)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(d)
	var rw: Array = [tr("V_INFO_COST").format({"n": int(m.reward.get("stones", 0))})]
	for k in m.reward:
		if k != "stones":
			rw.append("%s ×%d" % [tr("V_ITEM_" + String(k).to_upper()), int(m.reward[k])])
	v.add_child(_label(tr("V_MS_REWARD").format({"list": "、".join(rw), "d": int(m.travel)}), 12, C_JADE))
	var go := _button(tr("V_MS_PICK"), func() -> void: _show_team_picker(String(m.id)), "btn_yellow", 14)
	go.custom_minimum_size = Vector2(0, 36)
	v.add_child(go)
	return r


func _show_team_picker(mid: String) -> void:
	var m := sim.mission_cfg(mid)
	_open_sheet(tr(String(m.name_key)), 430)
	var hint := _label(tr("V_MS_TEAM_HINT"), 13, C_MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(200, 0)
	_sheet_box.add_child(hint)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_sheet_box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	_picked = _picked.filter(func(id) -> bool: return not sim.get_disciple(int(id)).is_empty())
	for d in sim.disciples:
		var on := int(d.id) in _picked
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 56)
		b.add_theme_stylebox_override("normal", _flat(Color("#cfe8c8") if on else Color(1, 0.98, 0.9, 0.55), 10))
		b.add_theme_stylebox_override("hover", _flat(Color("#cfe8c8") if on else Color(1, 1, 1, 0.8), 10))
		b.add_theme_stylebox_override("pressed", _styles.card_hover)
		b.pressed.connect(func() -> void:
			if int(d.id) in _picked:
				_picked.erase(int(d.id))
			elif _picked.size() < 4:
				_picked.append(int(d.id))
			_show_team_picker(mid))
		var h := HBoxContainer.new()
		h.set_anchors_preset(Control.PRESET_FULL_RECT)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(h)
		h.add_child(_portrait(String(d.look), 46))
		var nv := VBoxContainer.new()
		nv.add_theme_constant_override("separation", 0)
		nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		nv.add_child(_label(("✔ " if on else "") + String(d.name), 15))
		var style := tr("V_STYLE_MELEE") if String(d.look) in sim.cfg.combat.melee_looks else tr("V_STYLE_CASTER")
		nv.add_child(_label("%s・%s" % [style, tr("V_UI_LV_HP").format({"lv": int(d.get("lv", 1)), "hp": int(d.get("hp", 0)), "max": int(sim.max_hp(d))})], 12, C_MUTED))
		h.add_child(nv)
		list.add_child(b)
	var reason := sim.mission_block_reason(mid, _picked)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var back := _button(tr("V_UI_CANCEL"), _show_missions, "btn_red")
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(back)
	var go := _button(tr("V_MS_GO").format({"n": _picked.size()}) if reason == "" else tr(reason), func() -> void:
		if sim.start_mission(mid, _picked):
			_picked = []
			for e in sim.tick(0.0):
				_on_event(e)
			_sync_chars()
			_close_sheet()
			_show_toast(tr("V_MS_LEFT").format({"name": tr(String(m.name_key))})), "btn_green")
	go.disabled = reason != ""
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(go)
	_sheet_box.add_child(row)


func _open_battle(is_raid := false) -> void:
	if _battle != null:
		return
	if is_raid and sim.raid.is_empty():
		return
	if not is_raid and (sim.expedition.is_empty() or sim.expedition.state != "battle"):
		return
	_close_sheet()
	if _placing != "":
		_stop_placing()
	var bv := preload("res://scripts/view/battle_view.gd").new()
	if is_raid:
		bv.setup(self, sim, sim.make_raid_battle())
		bv.finisher = sim.finish_raid
	else:
		bv.setup(self, sim, sim.make_battle())
	bv.closed.connect(_close_battle)
	_battle = bv
	add_child(bv)


## 開任意一場競技場戰鬥（上級宗門、切磋、比武大會）；finisher 打完時被呼叫並回傳結算。
func _open_battle_with(b: BattleSim, finisher: Callable, after := Callable()) -> void:
	if _battle != null:
		return
	_close_sheet()
	if _placing != "":
		_stop_placing()
	var bv := preload("res://scripts/view/battle_view.gd").new()
	bv.setup(self, sim, b)
	bv.finisher = finisher
	bv.closed.connect(func(res: Dictionary) -> void:
		_close_battle(res)
		if after.is_valid():
			after.call(res))
	_battle = bv
	add_child(bv)


func _close_battle(_result: Dictionary) -> void:
	if _battle != null:
		_battle.queue_free()
		_battle = null
	for e in sim.tick(0.0):
		_on_event(e)
	_sync_chars()
	_refresh_hud()
	_save_game()


# ───────────────────────── 弟子卡（轉職、法器、丹藥）─────────────────────────

func _class_name(d: Dictionary) -> String:
	var c := sim.class_cfg(d)
	return tr(String(c.name_key)) if not c.is_empty() else tr("V_CL_NONE")


func _show_disciple_card(id: int) -> void:
	var d := sim.get_disciple(id)
	if d.is_empty():
		return
	_open_sheet("%s・%s" % [String(d.name), _class_name(d)], 400)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	_sheet_box.add_child(h)
	h.add_child(_portrait(String(d.look), 84))
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(v)
	v.add_child(_label(tr("V_UI_LV_HP").format({"lv": int(d.get("lv", 1)), "hp": int(d.get("hp", 0)), "max": int(sim.max_hp(d))}), 15))
	v.add_child(_label(tr("V_UI_CARD_STATS").format({"atk": int(round(sim.attack(d))), "exp": int(d.get("exp", 0)), "next": sim.exp_to_next(d)}), 13, C_MUTED))
	var style := tr("V_STYLE_MELEE") if sim.is_melee(d) else tr("V_STYLE_CASTER")
	v.add_child(_label("%s・%s" % [style, tr("V_UI_WEAPON_LV").format({"n": int(d.get("weapon", 0))})], 13, C_MUTED))
	var c := sim.class_cfg(d)
	if not c.is_empty():
		var cd := _label(tr(String(c.desc_key)), 12, C_JADE)
		cd.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cd.custom_minimum_size = Vector2(200, 0)
		v.add_child(cd)
	# 轉職
	var reason := sim.class_block_reason(d)
	if reason != "V_ERR_HAS_CLASS":
		var cb := _button(tr("V_UI_CLASS").format({"n": int(sim.cfg.classes.class_cost)}) if reason == "" else "%s（%s）" % [tr("V_UI_CLASS").format({"n": int(sim.cfg.classes.class_cost)}), tr(reason)],
			func() -> void: _show_class_picker(id), "btn_green", 14)
		cb.disabled = reason != ""
		_sheet_box.add_child(cb)
	# 法器
	var wr := sim.weapon_block_reason(d)
	var wb := _button(tr("V_UI_WEAPON").format({"n": sim.weapon_cost(d)}) + ("" if wr == "" else "（%s）" % tr(wr)), func() -> void:
		sim.upgrade_weapon(id)
		_save_game()
		_show_disciple_card(id), "btn_yellow", 14)
	wb.disabled = wr != ""
	_sheet_box.add_child(wb)
	# 丹藥
	var pr := sim.pill_block_reason(d)
	var pb := _button(tr("V_UI_PILL").format({"n": int(sim.stock.get("pill", 0))}) + ("" if pr == "" else "（%s）" % tr(pr)), func() -> void:
		sim.give_pill(id)
		_save_game()
		_show_disciple_card(id), "btn_yellow", 14)
	pb.disabled = pr != ""
	_sheet_box.add_child(pb)
	_sheet_box.add_child(_button(tr("V_UI_BACK"), _show_disciples, "btn_red", 14))


func _show_class_picker(id: int) -> void:
	var d := sim.get_disciple(id)
	_open_sheet(tr("V_UI_CLASS_PICK"), 470)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_sheet_box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for cls in sim.cfg.classes.list:
		var c: Dictionary = sim.cfg.classes.list[cls]
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 62)
		b.add_theme_stylebox_override("normal", _styles.card)
		b.add_theme_stylebox_override("hover", _styles.card_hover)
		b.add_theme_stylebox_override("pressed", _styles.card_hover)
		b.pressed.connect(func() -> void:
			if sim.change_class(id, cls):
				for e in sim.tick(0.0):
					_on_event(e)
				_save_game()
				_refresh_hud()
			_show_disciple_card(id))
		var v := VBoxContainer.new()
		v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		v.offset_left = 10
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_theme_constant_override("separation", 0)
		b.add_child(v)
		v.add_child(_label(tr(String(c.name_key)), 16))
		var dl := _label(tr(String(c.desc_key)), 12, C_MUTED)
		dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		dl.custom_minimum_size = Vector2(250, 0)
		v.add_child(dl)
		list.add_child(b)
	_sheet_box.add_child(_button(tr("V_UI_BACK"), func() -> void: _show_disciple_card(id), "btn_red", 14))


# ───────────────────────── 參悟與小目標 ─────────────────────────

func _show_insights() -> void:
	_open_sheet(tr("V_UI_INSIGHT_PTS").format({"n": int(sim.insight)}), 440)
	var hint := _label(tr("V_UI_INSIGHT_HINT"), 12, C_MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(200, 0)
	_sheet_box.add_child(hint)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_sheet_box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	scroll.add_child(list)
	for it in sim.cfg.insights.list:
		var iid := String(it.id)
		var r := PanelContainer.new()
		r.add_theme_stylebox_override("panel", _styles.card)
		list.add_child(r)
		var h := HBoxContainer.new()
		r.add_child(h)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 0)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(v)
		v.add_child(_label(tr(String(it.name_key)), 15))
		var d := _label(tr(String(it.name_key) + "_D"), 12, C_MUTED)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		d.custom_minimum_size = Vector2(170, 0)
		v.add_child(d)
		var reason := sim.insight_block_reason(iid)
		if reason == "V_ERR_DONE":
			h.add_child(_label(tr("V_UI_LEARNED"), 13, C_JADE))
			continue
		if reason == "V_ERR_NEED":
			v.add_child(_label(tr("V_UI_NEED").format({"name": tr(String(sim.insight_cfg(String(it.need)).name_key))}), 12, C_RED))
		var b := _button(tr("V_UI_LEARN").format({"n": int(it.cost)}), func() -> void:
			if sim.learn_insight(iid):
				for e in sim.tick(0.0):
					_on_event(e)
				_save_game()
			_show_insights(), "btn_green", 13)
		b.custom_minimum_size = Vector2(96, 36)
		b.disabled = reason != ""
		h.add_child(b)


func _show_goals() -> void:
	_open_sheet(tr("V_UI_GOALS"), 420)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_sheet_box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	scroll.add_child(list)
	for g in sim.cfg.goals:
		var done := String(g.id) in sim.goals_done
		var r := PanelContainer.new()
		r.add_theme_stylebox_override("panel", _flat(Color("#cfe8c8"), 10) if done else _styles.card)
		list.add_child(r)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 0)
		r.add_child(v)
		var name := tr(String(g.name_key)).format({"n": int(g.n)})
		v.add_child(_label(("✔ " if done else "") + "%s（%d/%d）" % [name, mini(sim.goal_progress(g), int(g.n)), int(g.n)], 15))
		v.add_child(_label(tr("V_UI_GOAL_REWARD").format({"s": int(g.reward.get("stones", 0)), "i": int(g.reward.get("insight", 0))}), 12, C_MUTED))


# ───────────────────────── 比武與上級宗門 ─────────────────────────

var _duel_pick: Array = []


func _fill_duel() -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_sheet_box.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 4)
	scroll.add_child(box)
	# 比武大會
	var season := sim.tourney_season()
	var open := season >= 0 and season > sim.tourney_done
	var tl := _label(tr("V_DUEL_TOURNEY_OPEN") if open else tr("V_DUEL_TOURNEY_CLOSED").format({"d": _days_to_next_tourney()}), 14, C_JADE if open else C_MUTED)
	tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tl.custom_minimum_size = Vector2(200, 0)
	box.add_child(tl)
	box.add_child(_label(tr("V_DUEL_HINT"), 12, C_MUTED))
	_duel_pick = _duel_pick.filter(func(id) -> bool: return not sim.get_disciple(int(id)).is_empty())
	for d in sim.disciples:
		var on := int(d.id) in _duel_pick
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 50)
		b.add_theme_stylebox_override("normal", _flat(Color("#cfe8c8") if on else Color(1, 0.98, 0.9, 0.55), 10))
		b.add_theme_stylebox_override("hover", _flat(Color("#cfe8c8") if on else Color(1, 1, 1, 0.8), 10))
		b.add_theme_stylebox_override("pressed", _styles.card_hover)
		b.pressed.connect(func() -> void:
			if int(d.id) in _duel_pick:
				_duel_pick.erase(int(d.id))
			elif _duel_pick.size() < 2:
				_duel_pick.append(int(d.id))
			_show_missions())
		var h := HBoxContainer.new()
		h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(h)
		h.add_child(_portrait(String(d.look), 40))
		var nv := VBoxContainer.new()
		nv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		nv.add_theme_constant_override("separation", 0)
		nv.add_child(_label(("✔ " if on else "") + "%s・%s" % [String(d.name), _class_name(d)], 14))
		nv.add_child(_label(tr("V_UI_LV_HP").format({"lv": int(d.get("lv", 1)), "hp": int(d.get("hp", 0)), "max": int(sim.max_hp(d))}), 11, C_MUTED))
		h.add_child(nv)
		box.add_child(b)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_sheet_box.add_child(row)
	var a := sim.get_disciple(int(_duel_pick[0])) if _duel_pick.size() > 0 else {}
	var o := sim.get_disciple(int(_duel_pick[1])) if _duel_pick.size() > 1 else {}
	var sr := sim.spar_block_reason(a, o)
	var sb := _button(tr("V_DUEL_SPAR_GO") if sr == "" else tr(sr), func() -> void:
		var ai := int(_duel_pick[0])
		var oi := int(_duel_pick[1])
		_duel_pick = []
		_open_battle_with(sim.make_spar_battle(ai, oi), func(bt: BattleSim) -> Dictionary: return sim.finish_spar(bt, ai, oi)), "btn_green", 14)
	sb.disabled = sr != ""
	sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sb)
	var tr_reason := sim.tourney_block_reason(a if _duel_pick.size() == 1 else {})
	var tb := _button(tr("V_DUEL_TOURNEY_GO") if tr_reason == "" else tr(tr_reason), func() -> void:
		var ti := int(_duel_pick[0])
		_duel_pick = []
		if sim.start_tourney(ti):
			_tourney_round(), "btn_yellow", 14)
	tb.disabled = tr_reason != ""
	tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(tb)


func _days_to_next_tourney() -> int:
	var dc: Dictionary = sim.cfg.duel
	var nxt := int(dc.tourney_first) + (maxi(sim.tourney_season(), sim.tourney_done) + 1) * int(dc.tourney_every)
	if sim.tourney_season() < 0:
		nxt = int(dc.tourney_first)
	return maxi(nxt - sim.day(), 0)


## 比武大會一場一場打：結算卡按「下一場」接著開下一場。
func _tourney_round() -> void:
	if sim.tourney.is_empty():
		return
	_open_battle_with(sim.make_tourney_battle(), sim.finish_tourney_round, func(res: Dictionary) -> void:
		if bool(res.get("more", false)):
			_tourney_round.call_deferred())


func _fill_overlord() -> void:
	var ov := sim.overlord
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_sheet_box.add_child(box)
	if not sim.is_vassal():
		var fl := _label(tr("V_OV_STATUS_FREE"), 15, C_JADE)
		fl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		fl.custom_minimum_size = Vector2(200, 0)
		box.add_child(fl)
		return
	var st := _label(tr("V_OV_STATUS").format({"t": sim.tribute_now(), "debt": int(ov.debt)}), 14)
	st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	st.custom_minimum_size = Vector2(200, 0)
	box.add_child(st)
	box.add_child(_label(tr("V_OV_DISPLEASURE").format({"n": int(ov.displeasure)}), 14, C_RED if int(ov.displeasure) >= 60 else C_INK))
	var bar := ProgressBar.new()
	bar.max_value = 100
	bar.value = int(ov.displeasure)
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 10)
	box.add_child(bar)
	if int(ov.war_day) >= 0:
		box.add_child(_label(tr("V_OV_WAR_WARN").format({"d": maxi(int(ov.war_day) - sim.day(), 0)}), 14, C_RED))
	var acts := [
		[tr("V_OV_GIFT").format({"n": sim.gift_cost()}), sim.stones >= sim.gift_cost(), sim.overlord_gift],
		[tr("V_OV_PAY_DEBT").format({"n": int(ov.debt)}), int(ov.debt) > 0 and sim.stones >= int(ov.debt), sim.overlord_pay_debt],
		[tr("V_OV_RANSOM").format({"n": sim.ransom_cost()}) + ("" if sim.ransom_block_reason() == "" else "（%s）" % tr(sim.ransom_block_reason())), sim.ransom_block_reason() == "", sim.overlord_ransom],
		[tr("V_OV_DEFY"), int(ov.war_day) < 0, sim.overlord_defy]]
	for a in acts:
		var b := _button(String(a[0]), func() -> void:
			if a[2].call():
				for e in sim.tick(0.0):
					_on_event(e)
				_save_game()
				_refresh_hud()
			_show_missions(), "btn_red" if a[2] == sim.overlord_defy else "btn_yellow", 14)
		b.disabled = not bool(a[1])
		box.add_child(b)


# ───────────────────────── 置中卡片 ─────────────────────────

func _queue_modal(m: Dictionary) -> void:
	_modal_queue.append(m)
	if not _modal.visible:
		_next_modal()


func _next_modal() -> void:
	for c in _modal_box.get_children():
		c.queue_free()
	if _modal_queue.is_empty():
		_modal.hide()
		return
	var m: Dictionary = _modal_queue.pop_front()
	_modal.show()
	match String(m.type):
		"master":
			_modal_card(tr("V_MASTER_PICK_T"), tr("V_MASTER_PICK_B"), "")
			var row := HBoxContainer.new()
			row.alignment = BoxContainer.ALIGNMENT_CENTER
			row.add_theme_constant_override("separation", 6)
			_modal_box.add_child(row)
			for look in sim.cfg.start.master_looks:
				var b := Button.new()
				b.custom_minimum_size = Vector2(90, 150)
				b.add_theme_stylebox_override("normal", _styles.card)
				b.add_theme_stylebox_override("hover", _styles.card_hover)
				b.add_theme_stylebox_override("pressed", _styles.card_hover)
				b.pressed.connect(func() -> void:
					sim.choose_master(String(look))
					_sync_chars()
					_save_game()
					_next_modal())
				var v := VBoxContainer.new()
				v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				v.mouse_filter = Control.MOUSE_FILTER_IGNORE
				b.add_child(v)
				var p := _portrait(String(look), 70)
				p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
				v.add_child(p)
				var l := _label(tr(String(_looks.get(look, {}).get("name_key", ""))), 12)
				l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				v.add_child(l)
				var sk: Dictionary = sim.cfg.master.skills.get(look, {})
				if not sk.is_empty():
					var sl := _label("%s\n%s" % [tr(String(sk.name_key)), tr(String(sk.desc_key))], 11, C_JADE)
					sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
					v.add_child(sl)
				row.add_child(b)
		"intro":
			_modal_card(tr("V_INTRO_T"), tr("V_INTRO_B"), "")
			_modal_box.add_child(_button(tr("V_UI_OK"), _next_modal, "btn_green"))
		"tip":
			var names: Array = []
			for u in m.unlock:
				if u == "expand":
					names.append(tr("V_UI_EXPAND").format({"n": sim.expand_cost()}))
				else:
					names.append(tr(String(sim.item_cfg(String(u)).name_key)))
			_modal_card(tr(String(m.tip) + "_T"), tr(String(m.tip) + "_B"), tr("V_UNLOCK").format({"list": "、".join(names)}))
			_modal_box.add_child(_button(tr("V_UI_OK"), _next_modal, "btn_green"))
		"event":
			if sim.pending_event.is_empty():
				_next_modal()
				return
			var ev := sim.event_cfg(String(sim.pending_event.id))
			var who := sim.get_disciple(int(sim.pending_event.target))
			var nm := String(who.get("name", ""))
			_modal_card(tr(String(ev.title)), tr(String(ev.body)).format({"name": nm}), "")
			for i in ev.options.size():
				var o: Dictionary = ev.options[i]
				var ob := _button(tr(String(o.text)).format({"name": nm}) + ("（%d%%）" % int(float(o.chance) * 100) if o.has("chance") else ""), func() -> void:
					var res := sim.resolve_event(i)
					for e2 in sim.tick(0.0):
						_on_event(e2)
					_sync_chars()
					_rebuild_objects()
					_refresh_hud()
					_save_game()
					_modal_queue.push_front({"type": "event_result", "res": res})
					_next_modal(), "btn_green" if i == 0 else "btn_yellow", 15)
				_modal_box.add_child(ob)
		"event_result":
			var r: Dictionary = m.res
			_modal_card(tr("V_EV_RESULT_T") if bool(r.ok) else tr("V_EV_FAIL_T"), tr(String(r.text)).format({"name": r.name}), "\n".join(_effect_lines(r)))
			_modal_box.add_child(_button(tr("V_UI_OK"), _next_modal, "btn_green"))
		"overlord_arrive":
			_modal_card(tr("V_OV_ARRIVE_T"), tr("V_OV_ARRIVE_B").format({"t": sim.tribute_now()}), "")
			_modal_box.add_child(_button(tr("V_UI_OK"), _next_modal, "btn_green"))
		"ranking":
			var e: Dictionary = m.e
			_modal_card(tr("V_RANK_T").format({"y": int(e.year)}), "", "")
			for i in e.rows.size():
				var row: Dictionary = e.rows[i]
				var me := bool(row.get("me", false))
				var l := _label("%d. %s　%d" % [i + 1, tr("V_RANK_ME") if me else tr(String(row.name_key)), int(row.score)], 16 if me else 14, C_RED if me else C_INK)
				_modal_box.add_child(l)
			var rw := _label(tr("V_RANK_REWARD").format({"rank": int(e.rank), "s": int(e.reward.stones), "p": int(e.reward.pop)}), 15, C_JADE)
			rw.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			rw.custom_minimum_size = Vector2(270, 0)
			_modal_box.add_child(rw)
			_modal_box.add_child(_button(tr("V_UI_OK"), _next_modal, "btn_green"))
		"recruit":
			if sim.pending_recruit.is_empty():
				_next_modal()
				return
			var r := sim.pending_recruit
			_modal_card(tr("V_RECRUIT_T").format({"name": r.name}), tr("V_RECRUIT_B"), "")
			var p := _portrait(String(r.look), 96)
			p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			_modal_box.add_child(p)
			_modal_box.move_child(p, 1)
			var h := HBoxContainer.new()
			h.add_theme_constant_override("separation", 10)
			var no := _button(tr("V_RECRUIT_NO"), func() -> void: sim.accept_recruit(false); _next_modal(), "btn_red")
			no.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h.add_child(no)
			var yes := _button(tr("V_RECRUIT_YES"), func() -> void:
				sim.accept_recruit(true)
				for e in sim.tick(0.0):
					_on_event(e)
				_sync_chars()
				_next_modal(), "btn_green")
			yes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h.add_child(yes)
			_modal_box.add_child(h)


## 事件結果列成「靈石 -350」「全體弟子 +1 級」這種清單。
func _effect_lines(r: Dictionary) -> Array:
	var out: Array = []
	if int(r.stones) != 0:
		out.append(tr("V_FX_STONES").format({"n": "%+d" % int(r.stones)}))
	if int(r.pop) != 0:
		out.append(tr("V_FX_POP").format({"n": "%+d" % int(r.pop)}))
	if int(r.insight) != 0:
		out.append(tr("V_FX_INSIGHT").format({"n": "%+d" % int(r.insight)}))
	for k in r.stock:
		out.append(tr("V_B_GOT_ITEM").format({"item": tr("V_ITEM_" + String(k).to_upper()), "n": int(r.stock[k])}))
	for l in r.lv:
		out.append(tr("V_FX_LV_ALL").format({"n": int(l.n)}) if String(l.name) == "*" else tr("V_FX_LV").format({"name": l.name, "n": int(l.n)}))
	for n in r.recruit:
		out.append(tr("V_JOINED").format({"name": n}))
	if String(r.lost) != "":
		out.append(tr("V_FX_LOST").format({"name": r.lost}))
	for k in r.upgraded:
		out.append(tr("V_FX_UPGRADED").format({"name": tr(String(k))}))
	if float(r.hurt) >= 0.0:
		out.append(tr("V_FX_HURT").format({"n": int(float(r.hurt) * 100)}))
	if bool(r.healed):
		out.append(tr("V_FX_HEALED"))
	if not r.buff.is_empty():
		out.append(tr("V_FX_BUFF_" + String(r.buff.key).to_upper()).format({"n": int(round(float(r.buff.mult) * 100)), "d": int(r.buff.days)}))
	if int(r.displeasure) != 0:
		out.append(tr("V_FX_DISPLEASURE").format({"n": "%+d" % int(r.displeasure)}))
	return out


func _modal_card(title: String, body: String, extra: String) -> void:
	var t := _label(title, 20)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_modal_box.add_child(t)
	var b := _label(body, 15)
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.custom_minimum_size = Vector2(270, 0)
	_modal_box.add_child(b)
	if extra != "":
		var e := _label(extra, 14, C_JADE)
		e.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		e.custom_minimum_size = Vector2(270, 0)
		_modal_box.add_child(e)
