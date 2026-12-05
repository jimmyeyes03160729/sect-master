class_name DuelView
extends Control
## 比武畫面（表現層）：俯視演武場，逐步推進 DuelSim 並把事件畫成特效。
## 由 main.gd 建立；開打呼叫 open()，結束時呼叫 on_over(duel)（結算一次），按「回宗門」呼叫 on_close()。

const ARENA_TOP := 150.0
const BOTTOM_H := 128.0
const BRUSH_FONT := preload("res://assets/fonts/sect-duel-brush.ttf")
const SIDE_COLORS := [Color("#c0392b"), Color("#2f7f9e")]
const ELEMENT_COLORS := {
	"metal": Color("#e8d27a"), "wood": Color("#5cb85c"), "water": Color("#4a9be0"), "fire": Color("#f0622d"),
	"earth": Color("#b9864a"), "thunder": Color("#b07cff"), "ice": Color("#9fe6ff"), "": Color("#f3ead2"),
}

var duel: DuelSim
var font: Font
var _brush_font: FontVariation
var _cast_titles: Dictionary = {}
var style_button: Callable        ## main.gd 的按鈕樣式 (Button, normal, pressed)
var on_over: Callable             ## 比武結束時（只呼叫一次）
var on_close: Callable            ## 按「回宗門」
var skins: Array = ["", ""]
var appearances: Array[Dictionary] = [{}, {}]
var realm_texts: Array = ["", ""]
var spectators: Array = []        ## 圍觀弟子的外觀 id
var floor_art: Texture2D
var _spell_art: Dictionary = {}
var _weapon_art: Dictionary = {}
var _weapon_grip_y: Dictionary = {}
var _jit := Vector2.ZERO           ## 這一格畫面震動的位移（_draw_fx_tex 用）
var _pose_hit: Array[float] = [0.0, 0.0]   ## 被打中往後仰的剩餘秒數
var floor_level: int = 0          ## 演武場等級（決定地面樣子）

var _acc: float = 0.0
var _speed: int = 1
var _anim: Array = [0.0, 0.0]
var _flash: Array = [0.0, 0.0]
var _hurt_face: Array[float] = [0.0, 0.0]
var _shake: Array = [0.0, 0.0]
var _slash: Array = [0.0, 0.0]
var _melee_kind: Array[String] = ["fist", "fist"]
var _melee_said: Array = [false, false]
var _floats: Array = []           ## {pos, text, color, age, life, size}
var _blasts: Array = []           ## {pos, age}
var _bolts: Array = []            ## 落雷 {who, age}
var _bursts: Array = []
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
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	visible = false
	_brush_font = FontVariation.new()
	_brush_font.base_font = BRUSH_FONT
	_brush_font.fallbacks = [font]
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
	_audio_call("play_music", "duel")
	duel = d
	var arena_art: Variant = ArtLibrary.get_art("duel_floors", "bamboo_clearing" if duel.mode == "private" else str(floor_level))
	floor_art = arena_art.texture if arena_art != null else null
	_spell_art.clear()
	_weapon_art.clear()
	_weapon_grip_y.clear()
	var weapons: Dictionary = ArtLibrary.data().get("duel_weapons", {})
	for f in duel.fighters:
		var id := String(f.get("weapon_id", ""))
		if id != "":
			var art: Variant = ArtLibrary.get_art("duel_weapons", id)
			if art != null:
				_weapon_art[id] = art.texture
				_weapon_grip_y[id] = float(weapons[id].get("grip_y", 0.5))
	_cast_titles.clear()
	for kind in ArtLibrary.data().get("duel_fx", {}).keys():
		var art: Variant = ArtLibrary.get_art("duel_fx", String(kind))
		if art != null:
			_spell_art[kind] = art.texture
	_bursts.clear()
	_anim = [0.0, 0.0]
	_flash = [0.0, 0.0]
	_hurt_face = [0.0, 0.0]
	_pose_hit = [0.0, 0.0]
	_shake = [0.0, 0.0]
	_slash = [0.0, 0.0]
	_melee_kind = ["fist", "fist"]
	_screen_shake = 0.0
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
	var context := String(get_meta("competition_title", ""))
	if duel.mode == "private":
		_ticker.append(tr("UI_DUEL_PRIVATE_SITE"))
		var opener: Dictionary = duel.opening
		var approach := String(opener.get("approach", "challenge"))
		var approach_key := {"challenge": "GR_APPROACH_CHALLENGE", "ambush": "GR_APPROACH_AMBUSH",
			"spirit_rot": "GR_APPROACH_ROT"}.get(approach, "GR_APPROACH_CHALLENGE") as String
		var note := tr(approach_key)
		if bool(opener.get("blocked", false)):
			note += " · " + tr("UI_DUEL_PRIVATE_BLOCKED")
		elif bool(opener.get("detected", false)):
			note += " · " + tr("UI_DUEL_PRIVATE_DETECTED")
		_ticker.append(note)
		var hp_loss := roundi(float(opener.get("hp_loss", 0)))
		var mp_loss := roundi(float(opener.get("mp_loss", 0)))
		if hp_loss > 0 or mp_loss > 0:
			_ticker.append(tr("UI_DUEL_PRIVATE_LOSS").format({"hp": hp_loss, "mp": mp_loss}))
	elif context != "":
		_ticker.append(context + " · " + tr("UI_DUEL_SPAR"))
	else:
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


## 整個貼圖都留在擂台內；震動位移也預先扣掉，避免邊緣切掉筆尖或冰屑。
func _fx_bounds(jitter: Vector2 = Vector2.ZERO) -> Rect2:
	var safe := _arena_rect().grow(-5.0)
	safe.position -= jitter
	return safe


func _fit_fx_rect(bounds: Rect2, draw_rect_: Rect2) -> Rect2:
	var fitted := draw_rect_
	fitted.position.x = clampf(fitted.position.x, bounds.position.x, bounds.end.x - fitted.size.x)
	fitted.position.y = clampf(fitted.position.y, bounds.position.y, bounds.end.y - fitted.size.y)
	return fitted


func _projectile_rect(local: Rect2, anchor: Vector2, angle: float) -> Rect2:
	var corners := [local.position, Vector2(local.end.x, local.position.y), local.end,
		Vector2(local.position.x, local.end.y)]
	var first: Vector2 = anchor + (corners[0] as Vector2).rotated(angle)
	var aabb := Rect2(first, Vector2.ZERO)
	for point in corners:
		aabb = aabb.expand(anchor + (point as Vector2).rotated(angle))
	return aabb


func _lightning_rect(bottom: Vector2, tex_size: Vector2, jitter: Vector2 = Vector2.ZERO) -> Rect2:
	var safe := _fx_bounds(jitter)
	var impact := bottom.clamp(safe.position + Vector2(0.0, 1.0), safe.end)
	# 北端留不下全尺寸時等比例縮小，但保留可辨識的最低高度。
	# 極靠邊時落點稍向場內挪，不讓雷電縮成一條幾乎看不見的線。
	var h := minf(safe.size.y, clampf(impact.y - safe.position.y, 34.0 * _k(), 126.0 * _k()))
	var dims := tex_size * minf(h / tex_size.y, safe.size.x / tex_size.x)
	return _fit_fx_rect(safe, Rect2(impact - Vector2(dims.x * 0.5, dims.y), dims))


func _heal_rect(pos: Vector2, tex_size: Vector2, t: float, jitter: Vector2 = Vector2.ZERO) -> Rect2:
	var span := (46.0 + 16.0 * t) * _k()
	var dims := tex_size * (span / tex_size.x)
	return _fit_fx_rect(_fx_bounds(jitter), Rect2(pos - Vector2(dims.x * 0.5, dims.y * 0.78 + t * 8.0), dims))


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
		_hurt_face[i] = maxf(_hurt_face[i] - delta, 0.0)
		_pose_hit[i] = maxf(_pose_hit[i] - delta, 0.0)
		_shake[i] = maxf(_shake[i] - delta, 0.0)
		_slash[i] = maxf(_slash[i] - delta * 3.0, 0.0)
	for who in _cast_titles.keys():
		var title: Dictionary = _cast_titles[who]
		title.age += delta
		if float(title.age) >= 1.05:
			_cast_titles.erase(who)
	for fl in _floats:
		fl.age += delta
	_floats = _floats.filter(func(x: Dictionary) -> bool: return x.age < x.life)
	for b in _blasts:
		b.age += delta
	_blasts = _blasts.filter(func(x: Dictionary) -> bool: return x.age < 0.45)
	for b in _bolts:
		b.age += delta
	_bolts = _bolts.filter(func(x: Dictionary) -> bool: return x.age < 0.35)
	for b in _bursts:
		b.age += delta
	_bursts = _bursts.filter(func(x: Dictionary) -> bool: return x.age < x.life)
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
					_cast_titles[int(e.who)] = {"name": tr(e.spell), "age": 0.0, "element": e.get("element", "")}
					var details := tr("UI_DUEL_MANA_SPENT").format({"n": e.cost})
					_say(tr("UI_DUEL_CAST").format({"name": _name(int(e.who)), "spell": tr(e.spell)}) + "  " + details)
			"hit":
				if e.src in ["melee", "foul"] and float(e.dmg) > 0.0:
					_audio_call("play_sfx", "hit")
				var who := int(e.who)
				_flash[who] = 0.18
				_shake[who] = 0.2
				var col := Color("#ff5a4a") if e.src != "foul" else Color("#8b0000")
				if float(e.dmg) > 0.0:
					_hurt_face[who] = 0.52
					_float(who, str(maxi(1, roundi(float(e.dmg)))), col, 18 if float(e.dmg) >= 15.0 else 15)
				elif float(e.get("absorbed", 0.0)) > 0.0:
					_float(who, tr("DUEL_FX_BLOCK"), Color("#ffd978"), 14)
				if e.src in ["fireball", "ice_shard", "lightning"]:
					_burst(String(e.src), duel.fighters[who].pos, 0.48)
				if float(e.get("absorbed", 0.0)) > 0.0:
					_burst("shield", duel.fighters[who].pos, 0.32)
				if e.src == "melee" or e.src == "foul":
					_screen_shake = 0.12
					if float(e.dmg) > 0.0:
						_burst("hit_spark", duel.fighters[who].pos, 0.22)
				if float(e.dmg) > 0.0:
					_pose_hit[who] = 0.3
			"dodge":
				_float(int(e.who), tr("DUEL_FX_DODGE"), Color("#bfe9ff"), 16)
			"shield":
				_audio_call("play_sfx", "shield")
				_float(int(e.who), tr("DUEL_FX_SHIELD"), Color("#ffd75e"), 14)
				_burst("shield", duel.fighters[int(e.who)].pos, 0.50)
			"heal", "drain":
				var who := int(e.who)
				if float(e.amount) > 0.0:
					_float(who, "+%d" % roundi(float(e.amount)), Color("#a7f593"), 16)
				var from: Vector2 = duel.fighters[int(e.get("target", who))].pos
				_burst(String(e.t), duel.fighters[who].pos, 0.65, from)
			"slow":
				_float(int(e.who), tr("DUEL_FX_SLOW"), Color("#9ff5ff"), 13)
			"lightning":
				_audio_call("play_sfx", "lightning")
				_bolts.append({"pos": e.pos, "age": 0.0, "phase": float(_bolts.size()) + duel.time})
				_screen_shake = 0.2
			"ice_nova":
				_audio_call("play_sfx", "hit")
				_burst("ice_shard", e.pos, 0.7)
				_screen_shake = 0.16
			"blink":
				_audio_call("play_sfx", "shield")
				_burst("ice_shard", e.pos, 0.45)
			"feign":
				var who := int(e.who)
				_say(tr("DUEL_FEIGN").format({"name": _name(who)}))
				_float(who, "+%d" % roundi(float(e.amount)), Color("#a7f593"), 16)
				_burst("heal", duel.fighters[who].pos, 0.65)
			"slash":
				_audio_call("play_sfx", "slash")
				var who := int(e.who)
				_slash[who] = 1.0
				_melee_kind[who] = String(e.get("weapon_kind", "fist"))
				if not _melee_said[who]:
					_melee_said[who] = true
					var key := "UI_DUEL_FIST_LINE" if _melee_kind[who] == "fist" else "UI_DUEL_WEAPON_LINE"
					var weapon := tr(String(e.get("weapon_name_key", "WEAPON_FISTS")))
					_say(tr(key).format({"name": _name(who), "weapon": weapon}))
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


func _burst(kind: String, pos: Vector2, life: float, from: Vector2 = Vector2.ZERO) -> void:
	_bursts.append({"kind": kind, "pos": pos, "from": from, "age": 0.0, "life": life})


func _on_speed() -> void:
	_speed = 2 if _speed == 1 else 1
	_btn_speed.text = "%dx" % _speed


func _on_skip() -> void:
	if duel == null:
		return
	var guard := 0
	while not duel.over and duel.paused_for == "" and guard < 20000:
		_handle(duel.step())
		guard += 1
	_floats.clear()
	_blasts.clear()
	_bolts.clear()
	_bursts.clear()
	_cast_titles.clear()


func _on_stop() -> void:
	_handle(duel.master_stop())


func _answer_beg(spare: bool) -> void:
	_handle(duel.answer_beg(spare))


func _audio_call(method: StringName, cue: String) -> void:
	var audio := get_node_or_null("/root/SectAudio")
	if audio != null:
		audio.call(method, cue)


func _on_back() -> void:
	visible = false
	_audio_call("play_music", "sect")
	if on_close.is_valid():
		on_close.call()


# ───────────────────────── 畫圖 ─────────────────────────

func _draw() -> void:
	if duel == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color("#2a1d14"))
	var jitter := Vector2(randf_range(-3, 3), randf_range(-3, 3)) * (_screen_shake / 0.3) if _screen_shake > 0.0 else Vector2.ZERO
	_jit = jitter
	draw_set_transform(jitter)
	_draw_floor()
	_draw_windups()
	_draw_spectators()
	# 依 y 排序畫兩位鬥士
	var order := [0, 1]
	if float(duel.fighters[0].pos.y) < float(duel.fighters[1].pos.y):
		order = [0, 1]
	else:
		order = [1, 0]
	for i in order:
		_draw_fighter(i, jitter)
	_draw_projectiles(jitter)
	_draw_effects(jitter)
	_draw_floats()
	draw_set_transform(Vector2.ZERO)
	_draw_cast_titles()
	if duel.mode in ["death", "private"] and (_low(0) or _low(1)):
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
	if floor_art != null:
		draw_rect(r.grow(5), Color("#4f3e2a"))
		draw_texture_rect(floor_art, r, false)
		return
	if duel.mode == "private":
		# 即使貼圖未載入，也不把私鬥畫成有圈線的正式擂台。
		draw_rect(r, Color("#3b5146"))
		draw_circle(r.get_center(), r.size.x * 0.37, Color("#9d9072"), true, -1.0, true)
		return
	var c := r.get_center()
	var k := _k()
	draw_rect(r.grow(4), Color("#7fa05a"))
	var outer := (duel.ring_radius() + 16.0) * k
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


func _draw_char(skin: String, feet: Vector2, dir: String, frame: int, pose: String, scale_f: float, mod: Color, parts: Dictionary = {}) -> void:
	var layers := ArtLibrary.paper_doll_frames(parts, skin, dir, frame, pose)
	if layers.is_empty():
		draw_circle(feet + Vector2(0, -12) * scale_f, 7.0 * scale_f, mod * Color("#e9d8b4"))
		return
	for art in layers:
		var sz: Vector2 = art.size * scale_f
		var canvas: Vector2 = art.get("canvas_size", art.size) * scale_f
		draw_texture_rect(art.texture, Rect2(feet - Vector2(canvas.x / 2.0, canvas.y - 8.0 * scale_f) + art.offset * scale_f, sz), false, mod)


func _draw_fighter(i: int, jitter: Vector2) -> void:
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
	if not f.cast.is_empty():
		look = foe.pos - f.pos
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
		pose = "kneel"
		dir = "down"
	elif _pose_hit[i] > 0.0:
		pose = "hit"  # 第九批：被打中往後仰
	elif _slash[i] > 0.0:
		pose = "slash"
	elif not f.cast.is_empty():
		pose = "cast"
	var mod := Color.WHITE
	if _flash[i] > 0.0:
		mod = Color(1.6, 0.6, 0.6)
	if duel.over and int(duel.result.loser) == i and duel.result.outcome == "ko":
		mod = Color(0.6, 0.6, 0.6, 0.9)
	var parts := _fighter_expression_parts(i)
	if pose in ArtLibrary.DUEL_POSES and ArtLibrary.duel_pose_frames(parts, skins[i], dir, pose).is_empty():
		pose = "sit" if pose == "kneel" else "idle"  # 這套身體還沒有姿勢圖
	_draw_char(skins[i], feet, dir, frame, pose, 2.3 * k, mod, parts)
	# 護盾
	if float(f.slow) > 0.0:
		draw_arc(feet, 18.0 * k, 0, TAU, 28, Color(0.50, 0.91, 1.0, 0.85), 2.5, true)
	if float(f.shield) > 0.0 and _spell_art.has("shield"):
		var sa := clampf(float(f.shield) / 30.0, 0.35, 0.8)
		_draw_fx_tex(_spell_art["shield"], feet + Vector2(0, -22 * k), 52.0 * k, 0.0, 0.5, sa)
	elif float(f.shield) > 0.0:
		var a := clampf(float(f.shield) / 30.0, 0.25, 0.6)
		draw_circle(feet + Vector2(0, -24 * k), 26.0 * k, Color(1, 0.85, 0.3, a * 0.35))
		draw_arc(feet + Vector2(0, -24 * k), 26.0 * k, 0, TAU, 32, Color(1, 0.85, 0.3, a), 2.0)
	# 武器與手勢跟著角色繪製；空手時不會多畫一件裝備。
	if pose not in ["sleep", "sit", "kneel"]:
		var to: Vector2 = (foe.pos - f.pos).normalized()
		if to == Vector2.ZERO:
			to = Vector2.RIGHT
		var hand := feet + Vector2(0, -17 * k) + Vector2(to.x * 6.0, to.y * 4.0) * k
		var swing := float(_slash[i])
		var kind := _melee_kind[i] if swing > 0.0 else String(f.get("weapon_kind", "fist"))
		if kind != "fist" or swing > 0.0:
			_draw_melee(hand, to, kind, String(f.get("weapon_id", "")), swing, k, jitter)


func _draw_melee(hand: Vector2, to: Vector2, kind: String, id: String, swing: float, k: float, jitter: Vector2) -> void:
	var attacking := swing > 0.0
	var t := 1.0 - swing
	var motion := sin(t * PI * 0.9) if attacking else 0.0
	var side := to.orthogonal()
	if kind == "fist":
		var fist := hand + to * (6.0 + 20.0 * motion) * k
		draw_line(hand, fist, Color(0.91, 0.73, 0.51, swing), 5.0 * k, true)
		draw_circle(fist, 5.0 * k, Color(0.98, 0.79, 0.60, swing), true, -1.0, true)
		for i in [-1, 1]:
			draw_line(fist + side * i * 5.0 * k, fist + (to * 6.0 + side * i * 9.0) * k,
				Color(1, 0.94, 0.75, swing), 1.5, true)
		return

	var long_weapon := kind in ["spear", "staff"]
	var ready := to.rotated(-0.35 if long_weapon else -0.65)
	var aim := ready
	if attacking:
		aim = to if kind == "spear" else to.rotated(lerpf(-1.10, 1.02, t))
	var grip := hand + (to * 10.0 * motion * k if kind == "spear" else Vector2.ZERO)
	var far := (32.0 if long_weapon else 24.0) * k
	var rear := (14.0 if long_weapon else 5.0) * k
	var weapon_tex := _weapon_art.get(id) as Texture2D
	if weapon_tex != null:
		var dims := Vector2(far + rear, (far + rear) * weapon_tex.get_height() / float(weapon_tex.get_width()))
		draw_set_transform(grip + jitter, aim.angle())
		draw_texture_rect(weapon_tex, Rect2(Vector2(-rear, -dims.y * float(_weapon_grip_y.get(id, 0.5))), dims), false)
		draw_set_transform(jitter)
	else:
		var edge := aim.orthogonal()
		var tip := grip + aim * far
		var shaft := Color("#98633e") if id != "copper_staff" else Color("#be834d")
		var metal := Color("#d6eeef")
		if id == "jade_sword":
			metal = Color("#8ce8b2")
		elif id == "moon_spear":
			metal = Color("#b7c7ff")
		elif id == "crescent_saber":
			metal = Color("#f1cf91")
		draw_line(grip - aim * rear, tip, Color("#3d281c"), 6.0 * k, true)
		if long_weapon:
			draw_line(grip - aim * rear, tip, shaft, 3.5 * k, true)
			if kind == "spear":
				draw_colored_polygon(PackedVector2Array([tip + aim * 5.0 * k, tip + edge * 4.0 * k,
					tip - aim * 6.0 * k, tip - edge * 4.0 * k]), metal)
		else:
			var blade := grip + aim * 4.0 * k
			var width := (5.0 if kind == "saber" else 3.2) * k
			draw_colored_polygon(PackedVector2Array([blade + edge * width, tip,
				blade + aim * far * 0.5 - edge * width * 0.63, blade - edge * width]), metal)
			draw_line(grip - edge * 5.0 * k, grip + edge * 5.0 * k, Color("#e4b161"), 2.8 * k, true)
	if attacking and kind != "spear":
		draw_arc(hand, (36.0 if long_weapon else 29.0) * k, aim.angle() - 0.73, aim.angle() + 0.06, 12,
			Color(1, 0.94, 0.77, swing * 0.9), 2.8 * k, true)


func _draw_projectiles(jitter: Vector2) -> void:
	var k := _k()
	for p in duel.projectiles:
		var pos := _to_screen(p.pos) + Vector2(0, -22 * k)
		var vel: Vector2 = p.get("vel", Vector2.ZERO)
		var back := -vel.normalized() if vel.length() > 0.1 else Vector2.ZERO
		var facing := -back if back != Vector2.ZERO else Vector2.RIGHT
		if p.kind in ["fireball", "ice_shard"] and _spell_art.has(p.kind):
			var tex: Texture2D = _spell_art[p.kind]
			var span := (53.0 if p.kind == "fireball" else 48.0) * k
			var dims := tex.get_size() * (span / tex.get_width())
			var halo: Color = Color("#ef8d44") if p.kind == "fireball" else Color("#9ce8ef")
			draw_circle(pos - facing * 5.0 * k, 11.0 * k, Color(halo, 0.21), true, -1.0, true)
			var angle := facing.angle()
			var local := Rect2(Vector2(-dims.x * 0.69, -dims.y * 0.5), dims)
			var aabb := _projectile_rect(local, pos, angle)
			var fitted := _fit_fx_rect(_fx_bounds(jitter), aabb)
			var shift := fitted.position - aabb.position
			var opacity := 1.0 - smoothstep(15.0 * k, 55.0 * k, shift.length())
			draw_set_transform(pos + jitter + shift, angle)
			draw_texture_rect(tex, local, false, Color(1, 1, 1, opacity))
			draw_set_transform(jitter)
			continue
		if p.kind == "talisman" and _spell_art.has("talisman"):
			_draw_fx_tex(_spell_art["talisman"], pos, 15.0 * k, Time.get_ticks_msec() / 80.0)
			continue
		if p.kind == "drain" and _spell_art.has("drain"):
			_draw_fx_tex(_spell_art["drain"], pos, float(p.radius) * 4.2 * k, -duel.time * 6.0)
			continue
		var orb_key := "orb_" + (String(p.element) if String(p.element) != "" else "metal")
		if p.kind not in ["sword_wave", "ice_shard", "fireball", "drain", "talisman"] and _spell_art.has(orb_key):
			# 一般靈氣彈：五行顏色的手繪光球，尾巴朝後
			_draw_fx_tex(_spell_art[orb_key], pos, float(p.radius) * 5.0 * k, facing.angle() + PI, 0.62)
			continue
		if p.kind == "talisman":
			var spin := Time.get_ticks_msec() / 80.0
			draw_set_transform(pos + jitter, spin, Vector2.ONE)
			draw_rect(Rect2(Vector2(-6, -9) * k, Vector2(12, 18) * k), Color("#f5d76e"))
			draw_rect(Rect2(Vector2(-6, -9) * k, Vector2(12, 18) * k), Color("#b8432f"), false, 2.0)
			draw_line(Vector2(0, -6) * k, Vector2(0, 6) * k, Color("#b8432f"), 2.0)
			draw_set_transform(jitter)
			continue
		var col: Color = ELEMENT_COLORS.get(String(p.element), ELEMENT_COLORS[""])
		if p.kind == "drain":
			col = Color("#a152c5")
		var r := float(p.radius) * k
		var dir := -back if back != Vector2.ZERO else Vector2.RIGHT
		var side := dir.orthogonal()
		if p.kind == "sword_wave":
			draw_line(pos - dir * r * 3.8, pos, Color(0.75, 0.96, 1.0, 0.55), 3.5, true)
			var tip := pos + dir * r * 2.1
			var left := pos + side * r * 0.55
			var right := pos - side * r * 0.55
			var tail := pos - dir * r * 1.3
			draw_colored_polygon(PackedVector2Array([tip, left, tail, right]), Color("#8be8ff"))
			draw_colored_polygon(PackedVector2Array([tip, left, tail]), Color("#fff8d6"))
			continue
		if p.kind == "ice_shard":
			draw_line(pos - dir * r * 3.5, pos, Color(col, 0.50), 4.0, true)
			var tip := pos + dir * r * 1.65
			var left := pos + side * r * 0.65
			var right := pos - side * r * 0.65
			var tail := pos - dir * r * 1.1
			draw_colored_polygon(PackedVector2Array([tip, left, tail, right]), Color("#65cde8"))
			draw_colored_polygon(PackedVector2Array([tip, left, tail]), Color("#d2faff"))
			continue
		if p.kind == "fireball":
			var flame := PackedVector2Array([pos + dir * r, pos + side * r * 0.8, pos + back * r * 3.0, pos - side * r * 0.84])
			draw_colored_polygon(flame, Color("#de582a"))
			draw_circle(pos, r * 1.1, Color("#ffad4f"), true, -1.0, true)
			draw_circle(pos + dir * r * 0.25, r * 0.49, Color("#fff1a3"), true, -1.0, true)
			continue
		if p.kind == "drain":
			draw_arc(pos, r * 1.3, duel.time * 8.0, duel.time * 8.0 + 4.5, 20, col, 3.0, true)
			draw_arc(pos + back * r, r * 0.8, -duel.time * 8.0, -duel.time * 8.0 + TAU, 16, Color(col, 0.55), 2.0, true)
			draw_circle(pos, r * 0.53, Color("#392449"), true, -1.0, true)
			continue
		for j in 3:
			draw_circle(pos + back * (j + 1) * r * 0.9, r * (0.8 - j * 0.2), Color(col, 0.35 - j * 0.1))
		draw_circle(pos, r * 1.5, Color(col, 0.25))
		draw_circle(pos, r, col)
		draw_circle(pos, r * 0.45, Color(1, 1, 1, 0.8))


func _draw_windups() -> void:
	if duel.over:
		return
	var k := _k()
	for i in 2:
		var cast: Dictionary = duel.fighters[i].cast
		if cast.is_empty():
			continue
		var sp: Dictionary = cast.spell
		var pct := clampf(1.0 - float(cast.left) / float(sp.windup), 0.0, 1.0)
		var target := 1 - i if sp.kind == "lightning" else i
		var p := _to_screen(duel.fighters[target].pos)
		var col: Color = ELEMENT_COLORS.get(String(sp.element), Color("#b37ce6"))
		draw_circle(p, (13.0 + pct * 15.0) * k, Color(col, 0.20), true, -1.0, true)
		draw_arc(p, 23.0 * k, -PI / 2.0, -PI / 2.0 + TAU * maxf(pct, 0.03), 32, Color(col.lightened(0.3), 0.94), 3.0, true)
		if sp.kind == "lightning":
			draw_arc(p, 16.0 * k, 0.0, TAU, 24, Color("#eedaff"), 1.5, true)


func _draw_effects(jitter: Vector2) -> void:
	var k := _k()
	for b in _bursts:
		var t := float(b.age) / float(b.life)
		var pos := _to_screen(b.pos) + Vector2(0, -15 * k)
		var color: Color = {"fireball": Color("#ffa13e"), "ice_shard": Color("#b5ecff"),
			"lightning": Color("#cfadff"), "shield": Color("#ffe57b"), "heal": Color("#b5f575"),
			"drain": Color("#cb8bf1")}.get(String(b.kind), Color.WHITE)
		var a := 1.0 - t
		if b.kind in ["hit_spark", "shield"] and _spell_art.has(String(b.kind)):
			var w := (26.0 + 18.0 * t) * k if b.kind == "hit_spark" else 50.0 * k
			_draw_fx_tex(_spell_art[String(b.kind)], pos + (Vector2(0, -8 * k) if b.kind == "shield" else Vector2.ZERO), w, 0.0, 0.5, a)
			continue
		if b.kind == "heal" and _spell_art.has("heal"):
			var tex: Texture2D = _spell_art["heal"]
			draw_texture_rect(tex, _heal_rect(pos, tex.get_size(), t, jitter), false, Color(1, 1, 1, a))
			continue
		draw_arc(pos, (9.0 + 26.0 * t) * k, 0.0, TAU, 36, Color(color, a * 0.85), 2.5, true)
		if b.kind == "drain":
			var from := _to_screen(b.from) + Vector2(0, -15 * k)
			for j in 3:
				var pt := from.lerp(pos, clampf(t * 1.22 - j * 0.14, 0.0, 1.0))
				draw_circle(pt, (5.0 - j) * k, Color(color, a), true, -1.0, true)
		else:
			for j in 8:
				var d := Vector2.from_angle(TAU * j / 8.0 + t * 0.37)
				var drift := Vector2(0, -19 * t) if b.kind == "heal" else Vector2.ZERO
				var pt := pos + d * (8.0 + 30.0 * t) * k + drift
				if b.kind == "ice_shard":
					draw_line(pt, pt + d * 7.0 * k, Color(color, a), 2.5, true)
				else:
					draw_circle(pt, (3.5 - 2.0 * t) * k, Color(color, a), true, -1.0, true)
	for b in _blasts:
		var t := float(b.age) / 0.45
		var pos := _to_screen(b.pos) + Vector2(0, -16 * k)
		if _spell_art.has("explosion"):
			_draw_fx_tex(_spell_art["explosion"], pos, (34.0 + 40.0 * t) * k, 0.0, 0.5, 1.0 - t * t)
			continue
		draw_circle(pos, (10.0 + 30.0 * t) * k, Color(1, 0.55, 0.15, 0.6 * (1.0 - t)))
		draw_circle(pos, (6.0 + 16.0 * t) * k, Color(1, 0.9, 0.5, 0.8 * (1.0 - t)))
	for b in _bolts:
		var bottom := _to_screen(b.pos) + Vector2(0, -2 * k)
		if _spell_art.has("lightning"):
			var tex: Texture2D = _spell_art["lightning"]
			draw_texture_rect(tex, _lightning_rect(bottom, tex.get_size(), jitter), false,
				Color(1, 1, 1, 1.0 - float(b.age) / 0.35))
			continue
		var safe := _fx_bounds(jitter)
		bottom = bottom.clamp(safe.position + Vector2(0, 2.0), safe.end)
		var top := Vector2(clampf(bottom.x + 10.0, safe.position.x, safe.end.x),
			maxf(safe.position.y, bottom.y - 126.0 * k))
		var pts := PackedVector2Array()
		var n := 7
		for j in n + 1:
			var t := float(j) / n
			var p := top.lerp(bottom, t)
			if j > 0 and j < n:
				p.x += sin(float(b.phase) * 2.3 + j * 8.74) * 13.0
			pts.append(p.clamp(safe.position, safe.end))
		var a := 1.0 - float(b.age) / 0.35
		draw_polyline(pts, Color(0.8, 0.7, 1.0, a), 6.0)
		draw_polyline(pts, Color(1, 1, 1, a), 2.0)
		draw_circle(bottom, 18.0 * k, Color(0.8, 0.7, 1.0, 0.4 * a))


func _draw_cast_titles() -> void:
	if duel.over or _brush_font == null:
		return
	# 題字占用獨立的一列，絕不蓋住落雷、人物或傷害數字。
	var lane_width := (size.x - 42.0) * 0.5
	for who in 2:
		if not _cast_titles.has(who):
			continue
		var title: Dictionary = _cast_titles[who]
		var label := String(title.name)
		var t := float(title.age)
		var opacity := 1.0 - smoothstep(0.72, 1.05, t)
		var fs := 25 + roundi(4.0 * (1.0 - smoothstep(0.0, 0.14, t)))
		while fs > 12 and _brush_font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > lane_width - 18.0:
			fs -= 1
		var span := _brush_font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var center := 12.0 + lane_width * 0.5 + who * (lane_width + 18.0)
		var box := Rect2(Vector2(center - (span + 18.0) * 0.5, 106.0), Vector2(span + 18.0, fs + 10.0))
		var ink := Color(0.12, 0.07, 0.06, opacity * 0.80)
		var p := box.position
		var e := box.end
		draw_colored_polygon(PackedVector2Array([p + Vector2(3, 13), p + Vector2(0, 8),
			Vector2(e.x - 6, p.y + 2), Vector2(e.x, p.y + 8), e - Vector2(0, 8),
			Vector2(p.x + 6, e.y - 1), Vector2(p.x + 2, e.y - 5)]), ink)
		var color: Color = ELEMENT_COLORS.get(String(title.element), Color("#f6d482"))
		var baseline := p + Vector2(9.0, 4.0 + _brush_font.get_ascent(fs))
		draw_string_outline(_brush_font, baseline, label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0.18, 0.09, 0.07, opacity))
		draw_string(_brush_font, baseline, label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(color.lerp(Color("#fff0b8"), 0.68), opacity))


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


func _fighter_expression_parts(i: int) -> Dictionary:
	var parts := appearances[i].duplicate()
	if parts.is_empty():
		parts = {"head": skins[i], "body": skins[i], "expression": "natural"}
	var fighter: Dictionary = duel.fighters[i]
	if duel.over:
		var outcome := String(duel.result.get("outcome", ""))
		if outcome in ["stopped", "timeout"]:
			parts.expression = "confused"
		else:
			parts.expression = "defeated" if int(duel.result.loser) == i else "smug"
	elif _hurt_face[i] > 0.0:
		parts.expression = "hurt"
	elif (duel.paused_for == "beg" and duel.beg_by == i) or float(fighter.hp) <= float(fighter.max_hp) * 0.3:
		parts.expression = "nervous"
	elif not fighter.cast.is_empty() or _slash[i] > 0.45:
		parts.expression = "angry"
	return parts


func _draw_fighter_portrait(i: int, r: Rect2) -> void:
	var layers := ArtLibrary.paper_portrait_frames(_fighter_expression_parts(i), skins[i])
	if layers.is_empty():
		return
	draw_rect(r, SIDE_COLORS[i].lerp(Color("#f3e6c8"), 0.78))
	for art in layers:
		var base: Vector2 = art.canvas_size
		draw_texture_rect(art.texture, Rect2(r.position + art.offset / base * r.size, art.size / base * r.size), false)


func _draw_header() -> void:
	var w := (size.x - 56.0) / 2.0
	for i in 2:
		var f: Dictionary = duel.fighters[i]
		var x := 12.0 + i * (w + 32.0)
		var box := Rect2(Vector2(x, 10), Vector2(w, 92))
		draw_rect(box, Color("#f3e6c8"))
		draw_rect(Rect2(box.position, Vector2(w, 5)), SIDE_COLORS[i])
		draw_rect(box, Color("#3b2a20"), false, 2.0)
		var show_portrait: bool = w >= 112 and skins[i] != ""
		var label_x := 42.0 if show_portrait else 8.0
		if show_portrait:
			_draw_fighter_portrait(i, Rect2(box.position + Vector2(7, 11), Vector2(32, 30)))
		draw_string(font, box.position + Vector2(label_x, 26), String(f.name), HORIZONTAL_ALIGNMENT_LEFT, w - label_x - 8.0, 15, Color("#3b2a20"))
		draw_string(font, box.position + Vector2(label_x, 43), String(realm_texts[i]), HORIZONTAL_ALIGNMENT_LEFT, w - label_x - 8.0, 12, Color("#8a7458"))
		_bar(Rect2(box.position + Vector2(8, 50), Vector2(w - 16, 11)), float(f.hp) / float(f.max_hp), Color("#c0392b"), "%d" % int(ceil(float(f.hp))))
		var mana := tr("UI_DUEL_MP").format({"cur": int(floor(float(f.mp))), "max": int(floor(float(f.max_mp)))})
		_bar(Rect2(box.position + Vector2(8, 64), Vector2(w - 16, 12)), float(f.mp) / float(f.max_mp), Color("#3a78c2"), mana)
		var tal := tr("UI_DUEL_TAL_LEFT").format({"n": int(f.talismans)})
		draw_string(font, box.position + Vector2(8, 88), tal, HORIZONTAL_ALIGNMENT_LEFT, 38, 11, Color("#9a5a2a"))
		var weapon := tr(String(f.get("weapon_name_key", "")))
		draw_string(font, box.position + Vector2(47, 88), weapon, HORIZONTAL_ALIGNMENT_RIGHT, w - 55, 11, Color("#5b472b"))
	var vs := tr("DUEL_VS")
	var vw := font.get_string_size(vs, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	draw_string_outline(font, Vector2(size.x / 2.0 - vw / 2.0, 60), vs, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color("#3b2a20"))
	draw_string(font, Vector2(size.x / 2.0 - vw / 2.0, 60), vs, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("#ffe28a"))


func _bar(r: Rect2, v: float, col: Color, text: String) -> void:
	draw_rect(r, Color(0.2, 0.13, 0.08, 0.35))
	draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(v, 0.0, 1.0), r.size.y)), col)
	draw_rect(r, Color("#3b2a20"), false, 1.0)
	if text != "":
		var p := r.position + Vector2(2, r.size.y - 1)
		draw_string_outline(font, p, text, HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 4, 10, 2, Color("#273144"))
		draw_string(font, p, text, HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 4, 10, Color.WHITE)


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


## 以中心點畫一張特效圖（寬度 width，旋轉 angle；anchor_x＝圖的哪個水平比例對準中心，光球用 0.62 讓球心在前、尾巴在後）。
func _draw_fx_tex(tex: Texture2D, center: Vector2, width: float, angle: float, anchor_x: float = 0.5, alpha: float = 1.0) -> void:
	var dims := tex.get_size() * (width / maxf(tex.get_width(), 1.0))
	draw_set_transform(center + _jit, angle)
	draw_texture_rect(tex, Rect2(Vector2(-dims.x * anchor_x, -dims.y * 0.5), dims), false, Color(1, 1, 1, alpha))
	draw_set_transform(_jit)
