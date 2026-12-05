extends Control
## 出任務的競技場畫面（GDD「出任務：競技場自動戰鬥」）：全螢幕、斜 45 度等角視角。
## 一塊等角浮島空地，中間圓形石圈是戰場，四周依地點擺等角裝飾；BattleSim 的平面座標 (x, y) 投影成 (x, y/2)。
## 由 village.gd 建立：setup(sim, battle, mission) → 播放；打完按「回宗門」發出 closed 訊號。

signal closed(result: Dictionary)

const C_INK := Color("#3b2a20")
const C_GOLD := Color("#ffd45a")
const C_RED := Color("#e0503a")
const C_JADE := Color("#3f9d7b")
const FX_DIR := "res://assets/art/hand/battle/"
const BOLT_TEX := ["fx_orb_wood", "fx_orb_water", "fx_orb_fire", "fx_orb_metal", "fx_orb_earth"]

var village: Node                 ## village.gd（借用字型、樣式、按鈕小工具）
var sim: VillageSim
var battle: BattleSim
var mission: Dictionary
var finisher: Callable            ## 打完怎麼結算（預設出任務；攻山門用 sim.finish_raid）
var speed := 1
var _acc := 0.0
var _result: Dictionary = {}
var _font: Font

var _world: Node2D                ## 場地（等角投影後的座標）
var _ground: Node2D
var _units: Node2D                ## y 排序：角色、怪物、場邊裝飾
var _fx: Node2D
var _nodes: Array = []            ## 每個單位對應的節點（VillageChar 或 MonsterSprite）
var _scale := 1.0
var _center := Vector2.ZERO
var _tex: Dictionary = {}
var _flashes: Array = []          ## 命中火花 {pos, t}
var _blasts: Array = []           ## 符咒爆炸 {pos, t}

var _title: Label
var _wave_lbl: Label
var _speed_btn: Button
var _team_box: HBoxContainer
var _team_bars: Dictionary = {}   ## 單位索引 -> ProgressBar
var _end_card: Control


func setup(v: Node, s: VillageSim, b: BattleSim) -> void:
	village = v
	sim = s
	battle = b
	mission = b.mission


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = village._font
	var bg := ColorRect.new()
	bg.color = Color("#2f3b32")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	_world = Node2D.new()
	add_child(_world)
	_ground = Node2D.new()
	_ground.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	_ground.draw.connect(_draw_ground)
	_world.add_child(_ground)
	_units = Node2D.new()
	_units.y_sort_enabled = true
	_world.add_child(_units)
	_fx = Node2D.new()  # 放在角色後面加入，畫在角色上面（不要用 z_index，否則會蓋過介面）
	_fx.draw.connect(_draw_fx)
	_world.add_child(_fx)
	_build_ui()
	resized.connect(_layout)
	_layout()
	_place_scenery()


func _layout() -> void:
	var vs := size if size.x > 0 else get_viewport_rect().size
	var arena := float(battle.cfg.arena)
	_scale = minf(vs.x / (arena * 1.42), (vs.y - 230.0) / (arena * 0.8))
	_center = Vector2(vs.x / 2.0, 90.0 + (vs.y - 230.0) / 2.0 + 10.0)
	_world.position = _center
	_world.scale = Vector2.ONE * _scale
	_ground.queue_redraw()


## 平面座標 → 場地節點座標（未縮放，原點在場地中心）。
func iso(p: Vector2) -> Vector2:
	var c := Vector2.ONE * float(battle.cfg.arena) * 0.5
	var d := p - c
	return Vector2(d.x, d.y * 0.5)


func _scene() -> Dictionary:
	return battle.cfg.scenes.get(String(mission.get("scene", "meadow")), battle.cfg.scenes.meadow)


func _load(path: String) -> Texture2D:
	if not _tex.has(path):
		_tex[path] = load(path) if ResourceLoader.exists(path) else null
	return _tex[path]


# ───────────────────────── 場地 ─────────────────────────

func _draw_ground() -> void:
	var a := float(battle.cfg.arena)
	var isl := a * 0.68  # 圓形浮島（壓扁成橢圓），石圈在中間
	var top_pts := PackedVector2Array()
	for i in 64:
		var t := TAU * i / 64.0
		top_pts.append(Vector2(cos(t) * isl, sin(t) * isl * 0.5))
	# 浮島土層：下半圈往下長一截
	var depth := 34.0
	var side := PackedVector2Array()
	for i in 33:
		var t := PI * i / 32.0
		side.append(Vector2(cos(t) * isl, sin(t) * isl * 0.5 + depth))
	for i in 33:
		var t := PI - PI * i / 32.0
		side.append(Vector2(cos(t) * isl, sin(t) * isl * 0.5))
	_ground.draw_colored_polygon(side, Color("#946c4a"))
	_ground.draw_polyline(side, Color("#4a3322"), 3.0)
	# 草地
	var grass := _load("res://assets/art/hand/iso/ground_grass.png")
	var tint := Color(String(_scene().ground)) / Color("#a2c072")
	if grass != null:
		var uvs := PackedVector2Array()
		for p in top_pts:
			uvs.append(p / grass.get_size() * 2.0)
		_ground.draw_colored_polygon(top_pts, Color(minf(tint.r, 1.3), minf(tint.g, 1.3), minf(tint.b, 1.3)), uvs, grass)
	else:
		_ground.draw_colored_polygon(top_pts, Color(String(_scene().ground)))
	var closed := top_pts.duplicate()
	closed.append(top_pts[0])
	_ground.draw_polyline(closed, Color("#4f6a34"), 3.0)
	# 圓形石圈（壓扁成橢圓）
	var r := a * 0.5
	var ring := PackedVector2Array()
	for i in 49:
		var t := TAU * i / 48.0
		ring.append(Vector2(cos(t) * r, sin(t) * r * 0.5))
	var stone := _load("res://assets/art/hand/iso/ground_path.png")
	if stone != null:
		var uvs2 := PackedVector2Array()
		for p in ring:
			uvs2.append(p / stone.get_size() * 2.0)
		_ground.draw_colored_polygon(ring, Color(1, 1, 1, 0.9), uvs2, stone)
	_ground.draw_polyline(ring, Color("#6b5a44"), 4.0)
	var inner := PackedVector2Array()
	for p in ring:
		inner.append(p * 0.93)
	_ground.draw_polyline(inner, Color(1, 1, 1, 0.35), 2.0)


## 場邊裝飾：沿著石圈外圍擺幾個等角裝飾（依地點換種類），加進 y 排序層。
func _place_scenery() -> void:
	var decor: Array = _scene().decor
	var a := float(battle.cfg.arena)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(mission.id))
	for i in 9:
		var t := TAU * (i + 0.5) / 9.0 + rng.randf() * 0.2
		if sin(t) > 0.55:
			continue  # 前面（畫面下方）不要擋到我方
		var rr := a * (0.57 + rng.randf() * 0.05)
		var id := String(decor[i % decor.size()])
		var tex := _load("res://assets/art/hand/iso/%s.png" % id)
		if tex == null:
			continue
		var sp := Sprite2D.new()
		sp.texture = tex
		sp.centered = false
		sp.offset = Vector2(-tex.get_width() / 2.0, -tex.get_height() + 6.0)
		sp.scale = Vector2.ONE * 0.55
		sp.position = Vector2(cos(t) * rr, sin(t) * rr * 0.5)
		_units.add_child(sp)


# ───────────────────────── 單位 ─────────────────────────

func _sync_units() -> void:
	while _nodes.size() < battle.units.size():
		var u: Dictionary = battle.units[_nodes.size()]
		var n: Node2D
		if int(u.side) == 0 or String(u.get("shape", "")) == "human":
			var ch := VillageChar.new()
			ch.setup(String(u.look), village._looks)
			ch.label = unit_name(u)
			ch.show_label = int(u.side) == 0 or bool(u.get("named", false))
			ch.label_color = Color(0.8, 1, 0.9) if int(u.side) == 0 else Color(1, 0.8, 0.75)
			if int(u.side) == 1 and not bool(u.get("named", false)):
				ch.modulate = Color(String(u.tint)) if String(u.tint) != "" else Color(1, 0.8, 0.8)
				if bool(u.boss):
					ch.scale = Vector2.ONE * 1.35
			n = ch
		else:
			var ms := MonsterSprite.new()
			ms.shape = String(u.shape)
			ms.color = Color(String(u.color))
			ms.radius = float(u.r)
			ms.boss = bool(u.boss)
			var mart: Dictionary = village._monster_art.get(String(u.kind), {})
			if not mart.is_empty() and ResourceLoader.exists(String(mart.sheet)):
				ms.sheet = load(String(mart.sheet))
				ms.cell = int(mart.cell)
				ms.top_px = float(mart.get("top", 120))
			n = ms
		_units.add_child(n)
		_nodes.append(n)
		if int(u.side) == 0:
			_add_team_bar(_nodes.size() - 1, u)
	for i in battle.units.size():
		var u: Dictionary = battle.units[i]
		var n: Node2D = _nodes[i]
		var np := iso(u.pos)
		var mv := np - n.position
		n.position = np
		n.visible = not u.gone
		var face := "up_right" if int(u.side) == 0 else "down_left"
		var tgt := _target_of(u)
		if not tgt.is_empty():
			var to := iso(tgt.pos) - np
			face = ("down_right" if to.x >= 0 else "down_left") if to.y >= 0 else ("up_right" if to.x >= 0 else "up_left")
		if n is VillageChar:
			var ch := n as VillageChar
			ch.dir = face
			if u.ko:
				ch.state = "kneel"
			elif float(u.slack_t) > 0.0:
				ch.state = "slack"
			elif String(u.act) != "":
				ch.state = String(u.act)
			elif mv.length() > 0.3:
				ch.state = "walk"
			else:
				ch.state = "stand"
			ch.hp_ratio = float(u.hp) / float(u.max_hp)
			if u.ko and int(u.side) == 1:
				ch.visible = false  # 打倒的山賊直接退場
		else:
			var ms := n as MonsterSprite
			ms.flip = face.ends_with("right")
			ms.hp_ratio = float(u.hp) / float(u.max_hp)
			ms.act = String(u.act)
			ms.moving = mv.length() > 0.3
			ms.ko = bool(u.ko)
		if _team_bars.has(i):
			var bar: ProgressBar = _team_bars[i]
			bar.value = float(u.hp) / float(u.max_hp)


## 單位名稱：怪物名是翻譯 key；對手宗門的人是「宗門 key|名字」。
func unit_name(u: Dictionary) -> String:
	var n := String(u.name)
	if int(u.side) == 0:
		return n
	if "|" in n:
		var parts := n.split("|")
		return "%s・%s" % [tr(parts[0]), parts[1]]
	return tr(n)


func _target_of(u: Dictionary) -> Dictionary:
	var best := {}
	var bd := INF
	for o in battle.units:
		if int(o.side) == int(u.side) or o.ko or o.gone:
			continue
		var d: float = (o.pos - u.pos).length_squared()
		if d < bd:
			bd = d
			best = o
	return best


# ───────────────────────── 播放 ─────────────────────────

func _process(delta: float) -> void:
	if _end_card != null:
		_sync_units()
		_fx.queue_redraw()
		return
	if speed > 0:
		_acc += delta * speed
		var step := float(battle.cfg.step)
		while _acc >= step and not battle.over:
			_acc -= step
			for e in battle.step():
				_on_event(e)
	for f in _flashes.duplicate():
		f.t = float(f.t) - delta
		if float(f.t) <= 0.0:
			_flashes.erase(f)
	for f in _blasts.duplicate():
		f.t = float(f.t) - delta
		if float(f.t) <= 0.0:
			_blasts.erase(f)
	_sync_units()
	_fx.queue_redraw()
	if battle.over and _end_card == null:
		_finish()


func _on_event(e: Dictionary) -> void:
	match String(e.t):
		"hit":
			var u: Dictionary = battle.units[int(e.who)]
			var at := iso(u.pos) + Vector2(0, -float(u.r) * 2.6 - 30.0)
			var col := C_RED if int(u.side) == 0 else (C_GOLD if bool(e.crit) else Color.WHITE)
			_float(("%d!" if bool(e.crit) else "%d") % int(e.dmg), at, col, 30 if bool(e.crit) else 24)
			_flashes.append({"pos": iso(u.pos) + Vector2(0, -float(u.r) * 1.6), "t": 0.22, "big": bool(e.crit)})
		"heal":
			var uh: Dictionary = battle.units[int(e.who)]
			_float("+%d" % int(e.amount), iso(uh.pos) + Vector2(0, -80), Color("#8ef09a"), 24)
		"blast":
			_blasts.append({"pos": iso(e.pos) + Vector2(0, -20), "t": 0.35})
		"slack":
			var u2: Dictionary = battle.units[int(e.who)]
			_float(tr("V_B_SLACK"), iso(u2.pos) + Vector2(0, -70), Color("#bfe4ff"), 22)
		"ko":
			var u3: Dictionary = battle.units[int(e.who)]
			if int(u3.side) == 1:
				_float(tr("V_B_KO"), iso(u3.pos) + Vector2(0, -50), C_GOLD, 22)
		"wave":
			_wave_lbl.text = tr("V_B_BOSS") if bool(e.boss) else tr("V_B_WAVE").format({"n": int(e.n), "total": battle.wave_count})
			_flash_title(_wave_lbl.text)


func _float(text: String, at: Vector2, color: Color, size_px: int) -> void:
	var ft := FloatText.new()
	ft.text = text
	ft.color = color
	ft.size_px = size_px
	ft.rise = 36.0
	ft.life = 0.9
	ft.position = at
	_fx.add_child(ft)


func _draw_fx() -> void:
	var i := 0
	for b in battle.bolts:
		var tex := _load(FX_DIR + BOLT_TEX[i % BOLT_TEX.size()] + ".png") if int(b.side) == 0 else _load(FX_DIR + "fx_orb_fire.png")
		var p := iso(b.pos) + Vector2(0, -26)
		if tex != null:
			var s := Vector2(tex.get_width(), tex.get_height()) * 0.16
			_fx.draw_texture_rect(tex, Rect2(p - s / 2.0, s), false)
		else:
			_fx.draw_circle(p, 6.0, Color(0.7, 1, 0.8))
		i += 1
	var boom := _load(FX_DIR + "fx_explosion.png")
	for f in _blasts:
		var k2 := 1.0 - float(f.t) / 0.35
		if boom != null:
			var s3 := Vector2(boom.get_width(), boom.get_height()) * (0.2 + 0.25 * k2)
			_fx.draw_texture_rect(boom, Rect2(f.pos - s3 / 2.0, s3), false, Color(1, 1, 1, 1.0 - k2))
	var spark := _load(FX_DIR + "fx_hit_spark.png")
	for f in _flashes:
		var k := float(f.t) / 0.22
		if spark != null:
			var s2 := Vector2(spark.get_width(), spark.get_height()) * (0.32 if bool(f.big) else 0.22) * (1.2 - k * 0.3)
			_fx.draw_texture_rect(spark, Rect2(f.pos - s2 / 2.0, s2), false, Color(1, 1, 1, k))
		else:
			_fx.draw_circle(f.pos, 10.0 * k, Color(1, 0.9, 0.5, k))


# ───────────────────────── 介面 ─────────────────────────

func _build_ui() -> void:
	var top := PanelContainer.new()
	top.add_theme_stylebox_override("panel", village._styles.pill)
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 6
	top.offset_right = -6
	top.offset_top = 6
	add_child(top)
	var row := HBoxContainer.new()
	top.add_child(row)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(v)
	_title = village._label(tr(String(mission.name_key)), 16)
	if String(mission.get("id", "")) == "raid":
		_title.add_theme_color_override("font_color", C_RED)
	v.add_child(_title)
	_wave_lbl = village._label(tr("V_B_READY"), 12, Color("#8a7458"))
	v.add_child(_wave_lbl)
	_speed_btn = village._button("1x", _cycle_speed, "btn_green", 14)
	_speed_btn.custom_minimum_size = Vector2(44, 34)
	row.add_child(_speed_btn)
	var skip: Button = village._button(tr("V_B_SKIP"), _skip, "btn_yellow", 13)
	skip.custom_minimum_size = Vector2(78, 34)
	row.add_child(skip)
	# 下方：我方血條
	var bottom := PanelContainer.new()
	bottom.add_theme_stylebox_override("panel", village._styles.scroll)
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_left = 6
	bottom.offset_right = -6
	bottom.offset_top = -112
	bottom.offset_bottom = -6
	add_child(bottom)
	_team_box = HBoxContainer.new()
	_team_box.add_theme_constant_override("separation", 6)
	_team_box.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom.add_child(_team_box)


func _add_team_bar(idx: int, u: Dictionary) -> void:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	v.custom_minimum_size = Vector2(76, 0)
	var p: TextureRect = village._portrait(String(u.look), 38)
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(p)
	var n: Label = village._label(String(u.name), 12)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	n.clip_text = true
	v.add_child(n)
	var bar := ProgressBar.new()
	bar.max_value = 1.0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(70, 8)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("#5bbf6a")
	fill.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("fill", fill)
	v.add_child(bar)
	_team_box.add_child(v)
	_team_bars[idx] = bar


var _banner: Label
var _banner_t := 0.0


func _flash_title(text: String) -> void:
	if _banner == null:
		_banner = village._label("", 30, Color("#fff2c0"))
		_banner.add_theme_color_override("font_outline_color", Color(0.2, 0.1, 0.05))
		_banner.add_theme_constant_override("outline_size", 10)
		_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_banner.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
		_banner.offset_top = 66
		_banner.offset_bottom = 110
		_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_banner)
	_banner.text = text
	_banner.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(0.9)
	tw.tween_property(_banner, "modulate:a", 0.0, 0.4)


func _cycle_speed() -> void:
	speed = 2 if speed == 1 else 1
	_speed_btn.text = "%dx" % speed


## 跳到結果：直接把戰鬥算完。
func _skip() -> void:
	if not battle.over:
		battle.run_to_end()


func _finish() -> void:
	_result = finisher.call(battle) if finisher.is_valid() else sim.finish_battle(battle)
	_end_card = ColorRect.new()
	(_end_card as ColorRect).color = Color(0.05, 0.03, 0.02, 0.55)
	_end_card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_end_card)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_end_card.add_child(center)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", village._styles.scroll)
	card.custom_minimum_size = Vector2(290, 0)
	center.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)
	var win := bool(_result.get("win", false))
	var raid := bool(_result.get("raid", false))
	var title := (tr("V_B_RAID_WIN") if win else tr("V_B_RAID_LOSE")) if raid else (tr("V_B_WIN") if win else tr("V_B_LOSE"))
	if bool(_result.get("overlord", false)):
		title = tr("V_OV_WAR_WIN") if win else tr("V_OV_WAR_LOSE")
	elif bool(_result.get("spar", false)):
		title = tr("V_DUEL_SPAR_WIN").format({"name": _result.winner})
	elif bool(_result.get("tourney", false)):
		title = tr("V_DUEL_CHAMPION") if bool(_result.champion) else (tr("V_DUEL_ROUND_WIN").format({"n": int(_result.round)}) if win else tr("V_DUEL_ROUND_LOSE").format({"n": int(_result.round)}))
	var t: Label = village._label(title, 24, C_JADE if win else C_RED)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	var lines: Array = []
	if int(_result.get("stones", 0)) >= 0:
		lines.append(tr("V_B_GOT_STONES").format({"n": int(_result.get("stones", 0))}))
	else:
		lines.append(tr("V_B_LOST_STONES").format({"n": -int(_result.stones)}))
	if int(_result.get("insight", 0)) > 0:
		lines.append(tr("V_B_GOT_INSIGHT").format({"n": int(_result.insight)}))
	for k in _result.get("items", {}):
		lines.append(tr("V_B_GOT_ITEM").format({"item": tr("V_ITEM_" + String(k).to_upper()), "n": int(_result.items[k])}))
	if int(_result.get("pop", 0)) > 0:
		lines.append(tr("V_B_GOT_POP").format({"n": int(_result.pop)}))
	elif int(_result.get("pop", 0)) < 0:
		lines.append(tr("V_B_LOST_POP").format({"n": -int(_result.pop)}))
	lines.append(tr("V_B_GOT_EXP").format({"n": int(_result.get("exp", 0))}))
	for l in _result.get("lvups", []):
		lines.append(tr("V_B_LVUP").format({"name": l.name, "lv": int(l.lv)}))
	if not win and not raid and String(_result.get("mission", "")) not in ["spar", "tourney", "overlord"]:
		lines.append(tr("V_B_LOSE_NOTE"))
	if bool(_result.get("overlord", false)):
		lines.append(tr("V_OV_WAR_WIN_NOTE") if win else tr("V_OV_WAR_LOSE_NOTE"))
	for l in lines:
		var lb: Label = village._label(String(l), 15)
		lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lb.custom_minimum_size = Vector2(260, 0)
		box.add_child(lb)
	box.add_child(village._button(tr("V_DUEL_NEXT") if bool(_result.get("more", false)) else tr("V_B_BACK"), func() -> void: closed.emit(_result), "btn_green"))
