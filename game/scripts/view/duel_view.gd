class_name DuelView
extends Control
## 比武畫面（表現層）：俯視演武場，逐步推進 DuelSim 並把事件畫成特效。
## 由 main.gd 建立；開打呼叫 open()，結束時呼叫 on_over(duel)（結算一次），按「回宗門」呼叫 on_close()。

const ARENA_TOP := 112.0
const BOTTOM_H := 128.0
const SIDE_COLORS := [Color("#c0392b"), Color("#2f7f9e")]
const ELEMENT_COLORS := {
	"metal": Color("#e8d27a"), "wood": Color("#5cb85c"), "water": Color("#4a9be0"), "fire": Color("#f0622d"),
	"earth": Color("#b9864a"), "thunder": Color("#b07cff"), "ice": Color("#9fe6ff"), "": Color("#f3ead2"),
}

var duel: DuelSim
var font: Font
var style_button: Callable        ## main.gd 的按鈕樣式 (Button, normal, pressed)
var on_over: Callable             ## 比武結束時（只呼叫一次）
var on_close: Callable            ## 按「回宗門」
var skins: Array = ["", ""]
var realm_texts: Array = ["", ""]
var spectators: Array = []        ## 圍觀弟子的外觀 id
var floor_level: int = 0          ## 演武場等級（決定地面樣子）

var _acc: float = 0.0
var _speed: int = 1
var _anim: Array = [0.0, 0.0]
var _flash: Array = [0.0, 0.0]
var _shake: Array = [0.0, 0.0]
var _slash: Array = [0.0, 0.0]
var _melee_said: Array = [false, false]
var _floats: Array = []           ## {pos, text, color, age, life, size}
var _blasts: Array = []           ## {pos, age}
var _bolts: Array = []            ## 落雷 {who, age}
var _ticker: Array = []           ## 下方的戰況文字
var _over_time: float = -1.0
var _settled := false
var _screen_shake: float = 0.0
var _btn_speed: Button
var _btn_skip: Button
var _btn_stop: Button
var _btn_back: Button
var _btn_spare: Button
var _btn_go: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_btn_speed = _make_button("1x", "btn_yellow", _on_speed)
	_btn_skip = _make_button(tr("UI_DUEL_SKIP"), "btn_yellow", _on_skip)
	_btn_stop = _make_button(tr("UI_DUEL_STOP"), "btn_red", _on_stop)
	_btn_back = _make_button(tr("UI_DUEL_BACK"), "btn_green", _on_back)
	_btn_spare = _make_button(tr("UI_DUEL_SPARE"), "btn_green", func() -> void: _answer_beg(true))
	_btn_go = _make_button(tr("UI_DUEL_CONTINUE"), "btn_red", func() -> void: _answer_beg(false))


func _make_button(text: String, style: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 15)
	b.autowrap_mode = TextServer.AUTOWRAP_OFF
	if style_button.is_valid():
		style_button.call(b, style, style)
	b.pressed.connect(cb)
	add_child(b)
	return b


func open(d: DuelSim) -> void:
	duel = d
	_acc = 0.0
	_speed = 1
	_floats.clear()
	_blasts.clear()
	_bolts.clear()
	_ticker.clear()
	_over_time = -1.0
	_settled = false
	_melee_said = [false, false]
	_btn_speed.text = "1x"
	_ticker.append(tr("UI_DUEL_SPAR") if duel.mode == "spar" else tr("UI_DUEL_DEATH"))
	visible = true
	_layout_buttons()
	queue_redraw()


# ───────────────────────── 版面 ─────────────────────────

func _arena_rect() -> Rect2:
	var side := minf(size.x - 16.0, size.y - ARENA_TOP - BOTTOM_H)
	return Rect2(Vector2((size.x - side) / 2.0, ARENA_TOP), Vector2(side, side))


func _to_screen(p: Vector2) -> Vector2:
	var r := _arena_rect()
	return r.position + p * (r.size.x / float(duel.cfg.arena))


func _k() -> float:
	return _arena_rect().size.x / float(duel.cfg.arena)


func _layout_buttons() -> void:
	var y := size.y - 56.0
	var ended := duel != null and duel.over
	var begging := duel != null and duel.paused_for == "beg"
	_btn_speed.visible = not ended and not begging
	_btn_skip.visible = not ended and not begging
	_btn_stop.visible = not ended and not begging and duel != null and duel.mode == "death"
	_btn_back.visible = ended and _over_time >= 0.0 and _over_time > 1.0
	_btn_spare.visible = begging
	_btn_go.visible = begging
	_btn_speed.position = Vector2(12, y)
	_btn_speed.size = Vector2(60, 40)
	var w := 120.0 if _btn_stop.visible else 150.0
	_btn_skip.position = Vector2(82, y)
	_btn_skip.size = Vector2(w, 40)
	_btn_stop.position = Vector2(82 + w + 10, y)
	_btn_stop.size = Vector2(size.x - (82 + w + 10) - 12, 40)
	_btn_back.position = Vector2(size.x / 2.0 - 90, size.y / 2.0 + 60)
	_btn_back.size = Vector2(180, 44)
	_btn_spare.position = Vector2(size.x / 2.0 - 150, size.y / 2.0 + 40)
	_btn_spare.size = Vector2(140, 44)
	_btn_go.position = Vector2(size.x / 2.0 + 10, size.y / 2.0 + 40)
	_btn_go.size = Vector2(140, 44)


# ───────────────────────── 推進 ─────────────────────────

func _process(delta: float) -> void:
	if not visible or duel == null:
		return
	if not duel.over and duel.paused_for == "":
		_acc += delta * _speed
		var dt := float(duel.cfg.step)
		while _acc >= dt and not duel.over and duel.paused_for == "":
			_acc -= dt
			_handle(duel.step())
	for i in 2:
		var f: Dictionary = duel.fighters[i]
		if (f.vel as Vector2).length() > 1.0:
			_anim[i] += delta * 8.0 * _speed
		_flash[i] = maxf(_flash[i] - delta, 0.0)
		_shake[i] = maxf(_shake[i] - delta, 0.0)
		_slash[i] = maxf(_slash[i] - delta * 3.0, 0.0)
	for fl in _floats:
		fl.age += delta
	_floats = _floats.filter(func(x: Dictionary) -> bool: return x.age < x.life)
	for b in _blasts:
		b.age += delta
	_blasts = _blasts.filter(func(x: Dictionary) -> bool: return x.age < 0.45)
	for b in _bolts:
		b.age += delta
	_bolts = _bolts.filter(func(x: Dictionary) -> bool: return x.age < 0.35)
	_screen_shake = maxf(_screen_shake - delta, 0.0)
	if duel.over:
		if not _settled:
			_settled = true
			if on_over.is_valid():
				on_over.call(duel)
		if _over_time < 0.0:
			_over_time = 0.0
		_over_time += delta
	_layout_buttons()
	queue_redraw()


func _name(i: int) -> String:
	return String(duel.fighters[i].name)


func _say(text: String) -> void:
	_ticker.append(text)
	if _ticker.size() > 3:
		_ticker.pop_front()


func _float(who: int, text: String, color: Color, fsize: int = 16, life: float = 0.9) -> void:
	var f: Dictionary = duel.fighters[who]
	_floats.append({"pos": f.pos + Vector2(randf_range(-8, 8), -30), "text": text, "color": color, "age": 0.0, "life": life, "size": fsize})


func _handle(events: Array) -> void:
	for e in events:
		match String(e.t):
			"cast":
				if e.kind != "bolt" or e.spell != "DUEL_BASIC":
					_float(int(e.who), "《%s》" % tr(e.spell), Color("#ffe28a"), 14, 1.1)
					_say(tr("UI_DUEL_CAST").format({"name": _name(int(e.who)), "spell": tr(e.spell)}))
			"hit":
				var who := int(e.who)
				_flash[who] = 0.18
				_shake[who] = 0.2
				var col := Color("#ff5a4a") if e.src != "foul" else Color("#8b0000")
				_float(who, str(int(round(float(e.dmg)))), col, 18 if float(e.dmg) >= 15.0 else 15)
				if e.src == "melee" or e.src == "foul":
					_screen_shake = 0.12
			"dodge":
				_float(int(e.who), tr("DUEL_FX_DODGE"), Color("#bfe9ff"), 16)
			"shield":
				_float(int(e.who), tr("DUEL_FX_SHIELD"), Color("#ffd75e"), 14)
			"lightning":
				_bolts.append({"who": int(e.who), "age": 0.0})
				_screen_shake = 0.2
			"slash":
				_slash[int(e.who)] = 1.0
				if not _melee_said[int(e.who)]:
					_melee_said[int(e.who)] = true
					_float(int(e.who), tr("DUEL_FX_MELEE"), Color("#ffffff"), 14, 1.2)
					_say(tr("UI_DUEL_MELEE_LINE").format({"name": _name(int(e.who))}))
			"talisman":
				_float(int(e.who), tr("DUEL_TALISMAN"), Color("#ffb347"), 14)
				_say(tr("UI_DUEL_TAL_LINE").format({"name": _name(int(e.who))}))
			"blast":
				_blasts.append({"pos": e.pos, "age": 0.0})
				_screen_shake = 0.18
			"desperate":
				_float(int(e.who), tr("DUEL_FX_DESPERATE"), Color("#ff3030"), 18, 1.4)
				_say(tr("UI_DUEL_DESPERATE_LINE").format({"name": _name(int(e.who))}))
			"surrender":
				_float(int(e.who), tr("DUEL_FX_SURRENDER"), Color("#ffffff"), 18, 1.6)
			"foul":
				_float(int(e.who), tr("DUEL_FX_FOUL"), Color("#ff3030"), 20, 1.8)
				_screen_shake = 0.3
			"beg":
				_say(tr("UI_DUEL_BEG").format({"name": _name(int(e.who))}))
			"ko":
				_screen_shake = 0.4


func _on_speed() -> void:
	_speed = 2 if _speed == 1 else 1
	_btn_speed.text = "%dx" % _speed


func _on_skip() -> void:
	var guard := 0
	while not duel.over and duel.paused_for == "" and guard < 20000:
		_handle(duel.step())
		guard += 1
	_floats.clear()
	_blasts.clear()
	_bolts.clear()


func _on_stop() -> void:
	_handle(duel.master_stop())


func _answer_beg(spare: bool) -> void:
	_handle(duel.answer_beg(spare))


func _on_back() -> void:
	visible = false
	if on_close.is_valid():
		on_close.call()


# ───────────────────────── 畫圖 ─────────────────────────

func _draw() -> void:
	if duel == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color("#2a1d14"))
	var jitter := Vector2(randf_range(-3, 3), randf_range(-3, 3)) * (_screen_shake / 0.3) if _screen_shake > 0.0 else Vector2.ZERO
	draw_set_transform(jitter)
	_draw_floor()
	_draw_spectators()
	# 依 y 排序畫兩位鬥士
	var order := [0, 1]
	if float(duel.fighters[0].pos.y) < float(duel.fighters[1].pos.y):
		order = [0, 1]
	else:
		order = [1, 0]
	for i in order:
		_draw_fighter(i)
	_draw_projectiles()
	_draw_effects()
	_draw_floats()
	draw_set_transform(Vector2.ZERO)
	if duel.mode == "death" and _low(0) or duel.mode == "death" and _low(1):
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.4, 0, 0, 0.12))
	_draw_header()
	_draw_ticker()
	if duel.paused_for == "beg":
		_draw_banner(tr("UI_DUEL_BEG").format({"name": _name(duel.beg_by)}), Color("#ffe28a"), "")
	elif duel.over and _over_time > 0.6:
		_draw_result()


func _low(i: int) -> bool:
	var f: Dictionary = duel.fighters[i]
	return float(f.hp) / float(f.max_hp) <= float(duel.mcfg.get("desperate_at", 0.0)) and float(f.hp) > 0.0


func _draw_floor() -> void:
	var r := _arena_rect()
	var c := r.get_center()
	var k := _k()
	draw_rect(r.grow(4), Color("#7fa05a"))
	var outer := (float(duel.cfg.arena) * 0.5 - 4.0) * k
	var ring := duel.ring_radius() * k
	var stone := Color("#b8ad9a") if floor_level >= 1 else Color("#a88a5c")
	var stone_dark := stone.darkened(0.25)
	draw_circle(c, outer + 3.0, Color("#3b2a20"))
	draw_circle(c, outer, stone)
	if floor_level >= 1:
		var n := 16 + floor_level * 4
		for i in n:
			var a := TAU * i / n
			draw_line(c + Vector2.from_angle(a) * (ring + 2.0), c + Vector2.from_angle(a) * outer, stone_dark, 2.0)
	draw_circle(c, ring + 2.0, stone_dark)
	draw_circle(c, ring, Color("#e6d3a3") if floor_level >= 1 else Color("#cdb383"))
	# 地上的太極圖案（等級高一點才有）
	if floor_level >= 2:
		draw_arc(c, ring * 0.45, 0, TAU, 48, Color(0.55, 0.42, 0.25, 0.35), 3.0)
		draw_arc(c, ring * 0.2, 0, TAU, 32, Color(0.55, 0.42, 0.25, 0.25), 2.0)
	# 四角旗竿
	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var p: Vector2 = c + corner * (outer * 0.78)
		draw_line(p, p + Vector2(0, -26), Color("#5a3a22"), 3.0)
		var flag := PackedVector2Array([p + Vector2(0, -26), p + Vector2(16, -21), p + Vector2(0, -16)])
		draw_colored_polygon(flag, SIDE_COLORS[0] if corner.y > 0 else SIDE_COLORS[1])


func _draw_spectators() -> void:
	if spectators.is_empty():
		return
	var r := _arena_rect()
	var spots := [Vector2(0.06, 0.45), Vector2(0.94, 0.45), Vector2(0.06, 0.62), Vector2(0.94, 0.62),
		Vector2(0.18, 0.95), Vector2(0.82, 0.95), Vector2(0.18, 0.06), Vector2(0.82, 0.06)]
	for i in mini(spectators.size(), spots.size()):
		var p: Vector2 = r.position + r.size * (spots[i] as Vector2)
		var dir := "right" if (spots[i] as Vector2).x < 0.5 else "left"
		if (spots[i] as Vector2).y < 0.2:
			dir = "down"
		elif (spots[i] as Vector2).y > 0.9:
			dir = "up"
		_draw_char(String(spectators[i]), p, dir, 0, "idle", 1.7, Color(1, 1, 1, 0.95))


func _draw_char(skin: String, feet: Vector2, dir: String, frame: int, pose: String, scale_f: float, mod: Color) -> void:
	var art: Variant = ArtLibrary.character_frame(skin, dir, frame, pose) if skin != "" else null
	if art == null:
		draw_circle(feet + Vector2(0, -12) * scale_f, 7.0 * scale_f, mod * Color("#e9d8b4"))
		return
	var sz: Vector2 = (art.size as Vector2) * scale_f
	draw_texture_rect(art.texture, Rect2(feet - Vector2(sz.x / 2.0, sz.y - 8.0 * scale_f), sz), false, mod)


func _draw_fighter(i: int) -> void:
	var f: Dictionary = duel.fighters[i]
	var foe: Dictionary = duel.fighters[1 - i]
	var feet := _to_screen(f.pos)
	if _shake[i] > 0.0:
		feet.x += sin(_shake[i] * 80.0) * 2.5
	var k := _k()
	# 腳下的紅／青圈
	draw_arc(feet + Vector2(0, -2), 15.0 * k, 0, TAU, 24, SIDE_COLORS[i], 3.0)
	if _low(i):
		draw_circle(feet + Vector2(0, -20 * k), 22.0 * k, Color(1, 0.1, 0.05, 0.18 + 0.08 * sin(Time.get_ticks_msec() / 90.0)))
	var vel: Vector2 = f.vel
	var dir := "down"
	var look: Vector2 = vel if vel.length() > 1.0 else (foe.pos - f.pos)
	if absf(look.x) > absf(look.y):
		dir = "left" if look.x < 0 else "right"
	else:
		dir = "up" if look.y < 0 else "down"
	var pose := "walk" if vel.length() > 1.0 else "idle"
	var frame := int(_anim[i]) if pose == "walk" else 0
	if duel.over and int(duel.result.loser) == i:
		pose = "sleep" if (duel.result.outcome == "ko") else "sit"
		dir = "down"
	elif duel.paused_for == "beg" and duel.beg_by == i:
		pose = "sit"
		dir = "down"
	var mod := Color.WHITE
	if _flash[i] > 0.0:
		mod = Color(1.6, 0.6, 0.6)
	if duel.over and int(duel.result.loser) == i and duel.result.outcome == "ko":
		mod = Color(0.6, 0.6, 0.6, 0.9)
	_draw_char(skins[i], feet, dir, frame, pose, 2.3 * k, mod)
	# 護盾
	if float(f.shield) > 0.0:
		var a := clampf(float(f.shield) / 30.0, 0.25, 0.6)
		draw_circle(feet + Vector2(0, -24 * k), 26.0 * k, Color(1, 0.85, 0.3, a * 0.35))
		draw_arc(feet + Vector2(0, -24 * k), 26.0 * k, 0, TAU, 32, Color(1, 0.85, 0.3, a), 2.0)
	# 近戰刀光
	if _slash[i] > 0.0:
		var to: Vector2 = (foe.pos - f.pos).normalized()
		var ang := to.angle()
		var c := feet + Vector2(0, -20 * k) + to * 10.0 * k
		var sweep: float = (1.0 - float(_slash[i])) * 2.0
		draw_arc(c, 22.0 * k, ang - 1.2 + sweep * 0.3, ang - 0.2 + sweep, 12, Color(1, 1, 1, _slash[i]), 4.0)


func _draw_projectiles() -> void:
	var k := _k()
	for p in duel.projectiles:
		var pos := _to_screen(p.pos) + Vector2(0, -22 * k)
		var vel: Vector2 = p.get("vel", Vector2.ZERO)
		var back := -vel.normalized() if vel.length() > 0.1 else Vector2.ZERO
		if p.kind == "talisman":
			var spin := Time.get_ticks_msec() / 80.0
			draw_set_transform(pos, spin, Vector2.ONE)
			draw_rect(Rect2(Vector2(-6, -9) * k, Vector2(12, 18) * k), Color("#f5d76e"))
			draw_rect(Rect2(Vector2(-6, -9) * k, Vector2(12, 18) * k), Color("#b8432f"), false, 2.0)
			draw_line(Vector2(0, -6) * k, Vector2(0, 6) * k, Color("#b8432f"), 2.0)
			draw_set_transform(Vector2.ZERO)
			continue
		var col: Color = ELEMENT_COLORS.get(String(p.element), ELEMENT_COLORS[""])
		if p.kind == "drain":
			col = Color("#7a2a8a")
		var r := float(p.radius) * k
		for j in 3:
			draw_circle(pos + back * (j + 1) * r * 0.9, r * (0.8 - j * 0.2), Color(col, 0.35 - j * 0.1))
		draw_circle(pos, r * 1.5, Color(col, 0.25))
		draw_circle(pos, r, col)
		draw_circle(pos, r * 0.45, Color(1, 1, 1, 0.8))


func _draw_effects() -> void:
	var k := _k()
	for b in _blasts:
		var t := float(b.age) / 0.45
		var pos := _to_screen(b.pos) + Vector2(0, -16 * k)
		draw_circle(pos, (10.0 + 30.0 * t) * k, Color(1, 0.55, 0.15, 0.6 * (1.0 - t)))
		draw_circle(pos, (6.0 + 16.0 * t) * k, Color(1, 0.9, 0.5, 0.8 * (1.0 - t)))
	for b in _bolts:
		var f: Dictionary = duel.fighters[int(b.who)]
		var bottom := _to_screen(f.pos) + Vector2(0, -20 * k)
		var top := Vector2(bottom.x + 10.0, _arena_rect().position.y - 10.0)
		var pts := PackedVector2Array()
		var n := 7
		for j in n + 1:
			var t := float(j) / n
			var p := top.lerp(bottom, t)
			if j > 0 and j < n:
				p.x += randf_range(-10, 10)
			pts.append(p)
		var a := 1.0 - float(b.age) / 0.35
		draw_polyline(pts, Color(0.8, 0.7, 1.0, a), 6.0)
		draw_polyline(pts, Color(1, 1, 1, a), 2.0)
		draw_circle(bottom, 18.0 * k, Color(0.8, 0.7, 1.0, 0.4 * a))


func _draw_floats() -> void:
	for fl in _floats:
		var t := float(fl.age) / float(fl.life)
		var pos := _to_screen(fl.pos) + Vector2(0, -24.0 * t) * _k()
		var a := 1.0 - maxf(t - 0.6, 0.0) / 0.4
		var fs := int(fl.size)
		var w := font.get_string_size(fl.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var p := pos - Vector2(w / 2.0, 0)
		draw_string_outline(font, p, fl.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0.15, 0.08, 0.04, a))
		draw_string(font, p, fl.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(fl.color, a))


func _draw_header() -> void:
	var w := (size.x - 56.0) / 2.0
	for i in 2:
		var f: Dictionary = duel.fighters[i]
		var x := 12.0 + i * (w + 32.0)
		var box := Rect2(Vector2(x, 10), Vector2(w, 92))
		draw_rect(box, Color("#f3e6c8"))
		draw_rect(Rect2(box.position, Vector2(w, 5)), SIDE_COLORS[i])
		draw_rect(box, Color("#3b2a20"), false, 2.0)
		draw_string(font, box.position + Vector2(8, 26), String(f.name), HORIZONTAL_ALIGNMENT_LEFT, w - 16, 16, Color("#3b2a20"))
		draw_string(font, box.position + Vector2(8, 43), String(realm_texts[i]), HORIZONTAL_ALIGNMENT_LEFT, w - 16, 12, Color("#8a7458"))
		_bar(Rect2(box.position + Vector2(8, 50), Vector2(w - 16, 11)), float(f.hp) / float(f.max_hp), Color("#c0392b"), "%d" % int(ceil(float(f.hp))))
		_bar(Rect2(box.position + Vector2(8, 65), Vector2(w - 16, 9)), float(f.mp) / float(f.max_mp), Color("#3a78c2"), "")
		var tal := tr("UI_DUEL_TAL_LEFT").format({"n": int(f.talismans)})
		draw_string(font, box.position + Vector2(8, 88), tal, HORIZONTAL_ALIGNMENT_LEFT, w - 16, 11, Color("#9a5a2a"))
	var vs := tr("DUEL_VS")
	var vw := font.get_string_size(vs, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	draw_string_outline(font, Vector2(size.x / 2.0 - vw / 2.0, 60), vs, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color("#3b2a20"))
	draw_string(font, Vector2(size.x / 2.0 - vw / 2.0, 60), vs, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("#ffe28a"))


func _bar(r: Rect2, v: float, col: Color, text: String) -> void:
	draw_rect(r, Color(0.2, 0.13, 0.08, 0.35))
	draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(v, 0.0, 1.0), r.size.y)), col)
	draw_rect(r, Color("#3b2a20"), false, 1.0)
	if text != "":
		draw_string(font, r.position + Vector2(r.size.x - 30, r.size.y - 1), text, HORIZONTAL_ALIGNMENT_RIGHT, 28, 10, Color.WHITE)


func _draw_ticker() -> void:
	var r := _arena_rect()
	var y := r.end.y + 20.0
	for j in _ticker.size():
		var a := 0.55 + 0.45 * float(j + 1) / _ticker.size()
		draw_string(font, Vector2(14, y + j * 19), String(_ticker[j]), HORIZONTAL_ALIGNMENT_LEFT, size.x - 28, 14, Color(0.96, 0.9, 0.78, a))


func _draw_banner(title: String, color: Color, sub: String) -> void:
	var h := 110.0 if sub != "" else 80.0
	var box := Rect2(Vector2(20, size.y / 2.0 - 70), Vector2(size.x - 40, h))
	draw_rect(box, Color(0.12, 0.08, 0.05, 0.88))
	draw_rect(box, color, false, 3.0)
	var tw := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
	draw_string(font, Vector2(size.x / 2.0 - tw / 2.0, box.position.y + 42), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, color)
	if sub != "":
		var lines := _wrap(sub, size.x - 70, 14)
		for j in lines.size():
			var lw := font.get_string_size(lines[j], HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
			draw_string(font, Vector2(size.x / 2.0 - lw / 2.0, box.position.y + 70 + j * 18), lines[j], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("#f3e6c8"))


func _wrap(text: String, width: float, fs: int) -> Array:
	var out: Array = []
	var cur := ""
	for ch in text:
		if font.get_string_size(cur + ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > width:
			out.append(cur)
			cur = ""
		cur += ch
	if cur != "":
		out.append(cur)
	return out


func _draw_result() -> void:
	var r: Dictionary = duel.result
	var p := {"winner": _name(int(r.winner)), "loser": _name(int(r.loser))}
	var key := "DUEL_RES_SURRENDER"
	var col := Color("#ffe28a")
	match String(r.outcome):
		"ko":
			key = "DUEL_RES_KO"
			col = Color("#ff6b5a")
		"spared":
			key = "DUEL_RES_SPARED"
		"stopped":
			key = "DUEL_RES_STOPPED"
		"timeout":
			key = "DUEL_RES_TIMEOUT"
	if bool(r.get("foul", false)):
		key = "DUEL_RES_FOUL"
		col = Color("#ff6b5a")
	_draw_banner(tr(key).format(p), col, String(get_meta("result_line", "")))
