extends Control
## 開場三頁，照《摸魚修仙傳》的開場：
##   第 1 頁：健康遊戲忠告（玄墨底、淡金框、四句忠告＋隨機摸魚護眼提示＋適齡提示）
##   第 2 頁：「摸魚工作室」出品（暖宣紙、水墨遠山、工作室徽記圖 ui/studio_moyu.png）
##   第 3 頁：主標題（插圖背景：有 ui/title_bg.png 就用，沒有就程式畫水墨遠山＋等角議事大廳＋摸魚的掌門與弟子；
##            置中宣紙卷軸、毛筆標題〔有 ui/title_logo.png 就用圖〕、毛筆風選單）
## 第 1、2 頁點任一處或按「略過開場」都能跳過。訊號與按鈕文字不變（測試用文字找按鈕）。

signal continue_requested
signal new_game_requested

const BRUSH_FILE = preload("res://assets/fonts/sect-title-brush.ttf")  # 只有「摸魚掌門人」幾個字，其他字要退回粉圓
const BODY_FONT = preload("res://assets/fonts/jf-openhuninn-2.1.ttf")
const STUDIO_LOGO = preload("res://assets/art/hand/ui/studio_moyu.png")

const PAPER := Color("#F1E6D2")
const STUDIO_PAPER := Color("#E2D8C4")
const INK := Color("#1E1B18")
const INK_MUTED := Color("#5A5248")
const GOLD := Color("#C99738")
const CRIMSON := Color("#B83A2E")

const NOTICE_TIME := 3.4
const STUDIO_TIME := 3.0
const TITLE_REVEAL := 1.4

var has_save := false
var skip_intro := false
var stage := -1 # 0 忠告、1 工作室、2 標題
var _t := 0.0        # 這一頁經過的秒數
var _total := 0.0
var _canvas: Control
var _layer: Control
var _content: VBoxContainer
var _footer: Label
var _audio_tapped := false
var _settings := false
var _tip_key := ""
var _motes: Array[Dictionary] = []
var _title_bg: Texture2D
var _title_logo: Texture2D
var _redraw_acc := 0.0
var BRUSH: FontVariation      ## 毛筆字（標題用），缺字自動退回粉圓
var _menu_font: FontVariation ## 選單按鈕：粉圓加粗（毛筆字型沒有這些字，網頁版會變方框）


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	BRUSH = FontVariation.new()
	BRUSH.base_font = BRUSH_FILE
	BRUSH.fallbacks = [BODY_FONT]
	_menu_font = FontVariation.new()
	_menu_font.base_font = BODY_FONT
	_menu_font.variation_embolden = 0.9
	var tips := ["UI_START_TIP_1", "UI_START_TIP_2", "UI_START_TIP_3", "UI_START_TIP_4"]
	_tip_key = tips[randi() % tips.size()]
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261205
	for i in 22:
		_motes.append({"x": rng.randf(), "y": rng.randf(), "vx": rng.randf_range(-0.012, -0.004),
			"vy": rng.randf_range(0.008, 0.022), "r": rng.randf_range(1.6, 3.8)})
	_title_bg = _opt_tex("res://assets/art/hand/ui/title_bg.png")
	_title_logo = _opt_tex("res://assets/art/hand/ui/title_logo.png")
	for p in ["iso/hall", "chars_v2/bun_act", "chars_v2/master_old_act", "chars_v2/twinbun_act"]:
		_opt_tex("res://assets/art/hand/%s.png" % p)
	_canvas = Control.new()
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_on_draw)
	add_child(_canvas)
	resized.connect(_place_content)
	_show_stage(2 if skip_intro else 0)


func _show_stage(next: int) -> void:
	stage = next
	_t = 0.0
	if is_instance_valid(_layer):
		remove_child(_layer)
		_layer.queue_free()
	_layer = Control.new()
	_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_layer)
	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", 0)
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_footer = null
	match stage:
		0:
			_notice_skip()
		1:
			_notice_skip()
			var audio := _audio()
			if audio != null:
				audio.play_sfx("seal")
		2:
			_build_title()
	_place_content()
	_place_content.call_deferred()
	_canvas.queue_redraw()


func _process(delta: float) -> void:
	_t += delta
	_total += delta
	for m in _motes:
		m.x = fposmod(float(m.x) + float(m.vx) * delta, 1.0)
		m.y = fposmod(float(m.y) + float(m.vy) * delta, 1.0)
	if stage == 0 and _t >= NOTICE_TIME:
		_show_stage(1)
	elif stage == 1 and _t >= STUDIO_TIME:
		_show_stage(2)
	if stage < 2 or _t < TITLE_REVEAL + 0.6:
		_canvas.queue_redraw()
	else:
		# 標題頁靜下來後只讓雲霧和仙鶴慢慢動，約每秒 12 格，網頁版比較省電
		_redraw_acc += delta
		if _redraw_acc >= 1.0 / 12.0:
			_redraw_acc = 0.0
			_canvas.queue_redraw()


func _skip() -> void:
	_unlock()
	_show_stage(2)


func _gui_input(event: InputEvent) -> void:
	var tap: bool = (event is InputEventScreenTouch and event.pressed) or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT)
	if not tap:
		return
	_unlock()
	if stage < 2 and _t >= 0.35:
		_show_stage(stage + 1)  # 輕觸任一處進下一頁
		accept_event()


func _unhandled_key_input(event: InputEvent) -> void:
	if stage < 2 and (event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_cancel")):
		get_viewport().set_input_as_handled()
		_skip()


# ───────────────────────── 畫面 ─────────────────────────

func _on_draw() -> void:
	var sz := size
	if sz.x <= 0.0 or sz.y <= 0.0:
		return
	match stage:
		0: _draw_notice(sz)
		1: _draw_studio(sz)
		2: _draw_title(sz)


func _fade(total: float) -> float:
	return clampf(_t / 0.55, 0.0, 1.0) * clampf((total - _t) / 0.45, 0.0, 1.0)


## 第 1 頁：健康遊戲忠告。
func _draw_notice(sz: Vector2) -> void:
	var a := _fade(NOTICE_TIME)
	_canvas.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.09, 0.08, 0.07))
	var box_w := minf(sz.x - 40.0, 520.0)
	var box_h := 280.0
	var box := Rect2((sz.x - box_w) * 0.5, sz.y * 0.40 - box_h * 0.5, box_w, box_h)
	_canvas.draw_rect(box, Color(0.14, 0.12, 0.10, 0.90 * a))
	_canvas.draw_rect(box, Color(0.76, 0.65, 0.44, 0.55 * a), false, 1.8)
	_canvas.draw_rect(box.grow(-8.0), Color(0.76, 0.65, 0.44, 0.25 * a), false, 1.0)
	var corner := Color(0.86, 0.74, 0.48, 0.85 * a)
	for p in [[box.position, Vector2(1, 0), Vector2(0, 1)], [Vector2(box.end.x, box.position.y), Vector2(-1, 0), Vector2(0, 1)],
			[Vector2(box.position.x, box.end.y), Vector2(1, 0), Vector2(0, -1)], [box.end, Vector2(-1, 0), Vector2(0, -1)]]:
		var o: Vector2 = p[0]
		_canvas.draw_line(o, o + p[1] * 16.0, corner, 2.6)
		_canvas.draw_line(o, o + p[2] * 16.0, corner, 2.6)
	var title_y := box.position.y + 56.0
	_canvas.draw_string(BODY_FONT, Vector2(box.position.x, title_y), tr("UI_START_NOTICE_TITLE"), HORIZONTAL_ALIGNMENT_CENTER, box_w, 26, Color(0.95, 0.86, 0.64, a))
	_canvas.draw_line(Vector2(sz.x * 0.5 - 100.0, title_y + 16.0), Vector2(sz.x * 0.5 + 100.0, title_y + 16.0), Color(0.78, 0.66, 0.44, 0.45 * a), 1.2)
	for i in 4:
		_canvas.draw_string(BODY_FONT, Vector2(box.position.x, title_y + 58.0 + i * 36.0), tr("UI_START_NOTICE_L%d" % (i + 1)),
			HORIZONTAL_ALIGNMENT_CENTER, box_w, 18, Color(0.92, 0.89, 0.82, a))
	_canvas.draw_multiline_string(BODY_FONT, Vector2(24.0, box.end.y + 40.0), tr(_tip_key), HORIZONTAL_ALIGNMENT_CENTER,
		sz.x - 48.0, 15, 3, Color(0.84, 0.76, 0.58, 0.90 * a))
	var pulse := 0.55 + 0.45 * sin(_total * 3.2)
	_canvas.draw_multiline_string(BODY_FONT, Vector2(24.0, sz.y - 128.0), tr("UI_START_AGE"), HORIZONTAL_ALIGNMENT_CENTER,
		sz.x - 48.0, 13, 2, Color(0.68, 0.63, 0.55, 0.85 * a * pulse))


## 第 2 頁：摸魚工作室出品。
func _draw_studio(sz: Vector2) -> void:
	var a := _fade(STUDIO_TIME)
	var rect := Rect2(Vector2.ZERO, sz)
	_draw_paper(rect, STUDIO_PAPER, 27)
	_draw_mountains(rect, 17, 0.68)
	_draw_mountain_fade(rect, 0.68, STUDIO_PAPER, 0.16)
	_draw_mist(rect, sz.y * 0.74, _total * 0.45, 0.28 * a)
	for m in _motes:
		_canvas.draw_circle(Vector2(float(m.x) * sz.x, float(m.y) * sz.y), float(m.r), Color(0.18, 0.16, 0.14, 0.10 * a))
	var prog := ease(clampf(_t / 0.85, 0.0, 1.0), 0.55)
	var w := minf(sz.x * 1.05, 520.0) * lerpf(0.94, 1.0, prog)
	var center := Vector2(sz.x * 0.5, sz.y * 0.44)
	_canvas.draw_texture_rect(STUDIO_LOGO, Rect2(center - Vector2(w, w) * 0.5, Vector2(w, w)), false, Color(1, 1, 1, a * prog))
	var sub_a := clampf((_t - 0.9) / 0.55, 0.0, 1.0) * a
	_canvas.draw_string(BODY_FONT, Vector2(0, center.y + w * 0.43), tr("UI_START_PRODUCTION"), HORIZONTAL_ALIGNMENT_CENTER,
		sz.x, 14, Color(0.38, 0.33, 0.27, 0.90 * sub_a))
	if a < 0.999:
		_canvas.draw_rect(rect, Color(0.08, 0.07, 0.06, (1.0 - a) * 0.85))


## 第 3 頁：主標題。上方毛筆標題直接寫在宣紙上、中間是宗門、下方卷軸放選單。
func _draw_title(sz: Vector2) -> void:
	var rect := Rect2(Vector2.ZERO, sz)
	if _title_bg != null:
		_draw_cover(_title_bg, rect)
	else:
		_draw_title_scene(sz)
	_draw_logo(sz)
	# 選單卷軸（上淡下深的暖宣紙＋上下兩根軸）
	if not is_instance_valid(_content):
		return
	var scroll_w := minf(sz.x - 44.0, 420.0)
	var scroll_x := (sz.x - scroll_w) * 0.5
	var top := _content.position.y - 14.0
	var bot := _content.position.y + _content.size.y + 12.0
	var bands := 10
	var band_h := (bot - top) / bands
	for i in bands:
		var f := float(i) / float(bands - 1)
		var shade := lerpf(0.99, 0.93, f)
		_canvas.draw_rect(Rect2(scroll_x, top + i * band_h, scroll_w, band_h + 1.0), Color(shade, shade * 0.965, shade * 0.895, lerpf(0.78, 0.90, f)))
	_canvas.draw_rect(Rect2(scroll_x, top, scroll_w, bot - top), Color(0.14, 0.11, 0.09, 0.30), false, 2.0)
	for y in [top, bot]:
		_canvas.draw_rect(Rect2(scroll_x - 10.0, y - 5.0, scroll_w + 20.0, 10.0), Color(0.33, 0.22, 0.14, 0.95))
		_canvas.draw_rect(Rect2(scroll_x - 15.0, y - 7.0, 8.0, 14.0), Color(0.62, 0.48, 0.24))
		_canvas.draw_rect(Rect2(scroll_x + scroll_w + 7.0, y - 7.0, 8.0, 14.0), Color(0.62, 0.48, 0.24))


## 毛筆標題：一筆一筆寫出來；有 ui.title_logo 圖就用圖。
func _draw_logo(sz: Vector2) -> void:
	var reveal := ease(clampf(_t / TITLE_REVEAL, 0.0, 1.0), 0.78)
	var logo_y := sz.y * 0.045
	var max_w := minf(sz.x - 36.0, 460.0)
	if _title_logo != null:
		var lh := max_w * _title_logo.get_height() / maxf(_title_logo.get_width(), 1.0)
		var src := Rect2(0, 0, _title_logo.get_width() * reveal, _title_logo.get_height())
		_canvas.draw_texture_rect_region(_title_logo, Rect2((sz.x - max_w) * 0.5, logo_y, max_w * reveal, lh), src)
		return
	var title := tr("UI_START_GAME")
	var fs := clampi(int(max_w / (title.length() + 0.5)), 40, 80)
	var x0 := sz.x * 0.5 - fs * title.length() * 0.5 - fs * 0.15
	for i in title.length():
		var cp := clampf((reveal - i * 0.14) / 0.3, 0.0, 1.0)
		if cp <= 0.0:
			continue
		var pos := Vector2(x0 + i * fs, logo_y + fs * 1.0 - (1.0 - cp) * 8.0)
		_canvas.draw_string_outline(BRUSH, pos, title.substr(i, 1), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 10, Color(0.97, 0.93, 0.85, 0.85 * cp))
		_canvas.draw_string(BRUSH, pos + Vector2(2, 3), title.substr(i, 1), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.28, 0.24, 0.20, 0.25 * cp))
		_canvas.draw_string(BRUSH, pos, title.substr(i, 1), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(INK.r, INK.g, INK.b, cp))
	if reveal >= 0.98:
		# 朱砂印「掌門」
		var seal := Rect2(x0 + fs * title.length() + 2.0, logo_y + fs * 0.35, 30.0, 30.0)
		_canvas.draw_rect(seal, CRIMSON)
		_canvas.draw_rect(seal.grow(-3.0), Color("#F6E3C8"), false, 1.2)
		var st := tr("UI_START_SEAL")
		_canvas.draw_string(BRUSH, Vector2(seal.position.x, seal.position.y + 14.0), st.substr(0, 1), HORIZONTAL_ALIGNMENT_CENTER, 30, 13, Color("#F6E3C8"))
		_canvas.draw_string(BRUSH, Vector2(seal.position.x, seal.position.y + 28.0), st.substr(1, 1), HORIZONTAL_ALIGNMENT_CENTER, 30, 13, Color("#F6E3C8"))
	var sub_a := clampf((_t - TITLE_REVEAL * 0.8) / 0.6, 0.0, 1.0)
	_canvas.draw_string(BODY_FONT, Vector2(0, logo_y + fs * 1.0 + 34.0), tr("UI_START_TAGLINE"), HORIZONTAL_ALIGNMENT_CENTER, sz.x, 16,
		Color(INK_MUTED.r, INK_MUTED.g, INK_MUTED.b, sub_a))


## 沒有標題插圖時，程式畫一張：宣紙、紅日、遠山、雲霧、宗門大殿、仙鶴，殿前摸魚的掌門與弟子。
func _draw_title_scene(sz: Vector2) -> void:
	var rect := Rect2(Vector2.ZERO, sz)
	_draw_paper(rect, PAPER, 3)
	_canvas.draw_circle(Vector2(sz.x * 0.78, sz.y * 0.30), sz.x * 0.10, Color(0.85, 0.30, 0.20, 0.72))
	_draw_mountains(rect, 13, 0.36)
	_draw_mountain_fade(rect, 0.36, PAPER, 0.30)
	_draw_mist(rect, sz.y * 0.44, _total, 0.7)
	for k in 3:
		var p := Vector2(fmod(sz.x * 0.4 + _total * (26.0 + k * 7.0) + k * 120.0, sz.x + 100.0) - 50.0,
			sz.y * (0.23 + 0.035 * k) + sin(_total * 2.0 + k) * 6.0)
		var flap := sin(_total * 6.0 + k) * 6.0
		_canvas.draw_line(p, p + Vector2(-14, -5 - flap), INK, 2.2)
		_canvas.draw_line(p, p + Vector2(14, -5 - flap), INK, 2.2)
	var base_y := sz.y * 0.63
	if is_instance_valid(_content) and _content.position.y > 0.0:
		base_y = minf(base_y, _content.position.y - 26.0)  # 殿前的人不要被選單卷軸擋住
	var tex := _opt_tex("res://assets/art/hand/iso/hall.png")
	if tex != null:
		var aspect := tex.get_height() / maxf(tex.get_width(), 1.0)
		var room := base_y - sz.y * 0.215  # 不要蓋到標題與副標
		var w := minf(minf(sz.x * 0.78, 400.0), room / aspect)
		var h := w * aspect
		_canvas.draw_texture_rect(tex, Rect2(Vector2(sz.x * 0.5 - w * 0.5, base_y - h), Vector2(w, h)), false)
	# 殿前：掌門坐在台階上發呆，一個弟子睡覺、一個弟子摸魚
	_draw_char("bun", 1, Vector2(sz.x * 0.14, base_y + 2.0), 0.62, false)      # 睡覺
	_draw_char("master_old", 0, Vector2(sz.x * 0.50, base_y + 8.0), 0.68, false)  # 掌門坐著摸魚
	_draw_char("twinbun", 0, Vector2(sz.x * 0.87, base_y + 2.0), 0.62, true)     # 摸魚


var _tex_cache: Dictionary = {}


## 圖要在 _ready 先載好：在 _draw 裡才 load 的話，相容模式（網頁版）第一次畫出來會是白色方塊。
func _opt_tex(path: String) -> Texture2D:
	if not _tex_cache.has(path):
		_tex_cache[path] = load(path) if ResourceLoader.exists(path) else null
	return _tex_cache[path]


## 第十二批角色動作圖（chars_v2/<外觀>_act.png，4×2 格、每格 128）第一列的第 col 格。
func _draw_char(look: String, col: int, feet: Vector2, scale_px: float, flip: bool) -> void:
	var tex := _opt_tex("res://assets/art/hand/chars_v2/%s_act.png" % look)
	if tex == null:
		return
	var cell := 128.0
	var s := Vector2(cell, cell) * scale_px
	if flip:  # 動作圖面向左下，往右看就左右翻轉
		_canvas.draw_set_transform(feet, 0.0, Vector2(-1, 1))
	else:
		_canvas.draw_set_transform(feet, 0.0, Vector2.ONE)
	_canvas.draw_texture_rect_region(tex, Rect2(Vector2(-s.x * 0.5, -s.y), s), Rect2(col * cell, 0, cell, cell))
	_canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_cover(tex: Texture2D, rect: Rect2) -> void:
	var ts := tex.get_size()
	var k := maxf(rect.size.x / ts.x, rect.size.y / ts.y)
	var src_size := rect.size / k
	_canvas.draw_texture_rect_region(tex, rect, Rect2((ts - src_size) * 0.5, src_size))


func _draw_paper(rect: Rect2, base: Color, seed_i: int) -> void:
	_canvas.draw_rect(rect, base)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_i
	for i in 140:
		var p := rect.position + Vector2(rng.randf() * rect.size.x, rng.randf() * rect.size.y)
		var l := rng.randf_range(6, 26)
		var ang := rng.randf() * TAU
		_canvas.draw_line(p, p + Vector2(cos(ang), sin(ang)) * l, Color(0.45, 0.35, 0.22, 0.05), 1.0)
	for k in 4:
		var c := rect.position + Vector2(rect.size.x * (k % 2), rect.size.y * (k / 2))
		for r in range(6, 0, -1):
			_canvas.draw_circle(c, rect.size.y * 0.09 * r, Color(0.42, 0.30, 0.18, 0.018))


func _mountain_poly(rect: Rect2, base_y: float, height: float, seed_i: int, peaks: int) -> PackedVector2Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_i
	var pts := PackedVector2Array([Vector2(rect.position.x, rect.end.y)])
	var phase := rng.randf() * 10.0
	for i in 49:
		var t := i / 48.0
		var y := base_y - height * (0.55 + 0.45 * sin(t * PI * peaks + phase)) * (0.6 + 0.4 * sin(t * 7.1 + phase * 2.0)) - rng.randf() * height * 0.08
		pts.append(Vector2(rect.position.x + rect.size.x * t, y))
	pts.append(rect.end)
	return pts


func _draw_mountains(rect: Rect2, seed_i: int, horizon: float) -> void:
	var layers := [[0.30, Color(0.50, 0.55, 0.55, 0.22), 3], [0.22, Color(0.32, 0.36, 0.36, 0.30), 4], [0.15, Color(0.18, 0.20, 0.20, 0.42), 5]]
	for i in layers.size():
		var by := rect.position.y + rect.size.y * (horizon + 0.05 * i)
		_canvas.draw_colored_polygon(_mountain_poly(rect, by, rect.size.y * float(layers[i][0]), seed_i + i * 17, int(layers[i][2])), layers[i][1])
		_canvas.draw_rect(Rect2(rect.position.x, by - rect.size.y * 0.02, rect.size.x, rect.size.y * 0.05), Color(0.96, 0.93, 0.87, 0.35))


func _draw_mountain_fade(rect: Rect2, horizon: float, paper: Color, fade_len: float = 0.22) -> void:
	var y0 := rect.position.y + rect.size.y * (horizon + 0.06)
	var y1 := minf(rect.end.y, y0 + rect.size.y * fade_len)
	var clear := Color(paper.r, paper.g, paper.b, 0.0)
	var solid := Color(paper.r, paper.g, paper.b, 1.0)
	_canvas.draw_polygon(PackedVector2Array([Vector2(rect.position.x, y0), Vector2(rect.end.x, y0), Vector2(rect.end.x, y1), Vector2(rect.position.x, y1)]),
		PackedColorArray([clear, clear, solid, solid]))
	if y1 < rect.end.y:
		_canvas.draw_rect(Rect2(rect.position.x, y1, rect.size.x, rect.end.y - y1), solid)


func _draw_mist(rect: Rect2, y: float, t: float, alpha: float) -> void:
	for i in 6:
		var x := fmod(i * rect.size.x * 0.21 + t * 12.0, rect.size.x * 1.3) - rect.size.x * 0.15
		var c := Vector2(rect.position.x + x, y + sin(t * 0.6 + i) * 5.0)
		var pts := PackedVector2Array()
		for k in 24:
			var ang := TAU * k / 24.0
			pts.append(c + Vector2(cos(ang) * rect.size.x * 0.20, sin(ang) * rect.size.y * 0.022))
		_canvas.draw_colored_polygon(pts, Color(0.97, 0.95, 0.9, alpha * 0.32))


# ───────────────────────── 選單 ─────────────────────────

func _notice_skip() -> void:
	var skip := Button.new()
	skip.text = tr("UI_START_SKIP")
	skip.focus_mode = Control.FOCUS_NONE
	skip.add_theme_font_override("font", BODY_FONT)
	skip.add_theme_font_size_override("font_size", 13)
	var clear := StyleBoxEmpty.new()
	for st in ["normal", "hover", "pressed", "focus"]:
		skip.add_theme_stylebox_override(st, clear)
	var col := Color(0.68, 0.63, 0.55, 0.85) if stage == 0 else Color(0.38, 0.33, 0.27, 0.85)
	skip.add_theme_color_override("font_color", col)
	skip.add_theme_color_override("font_hover_color", col.lightened(0.2))
	skip.pressed.connect(_skip)
	_layer.add_child(skip)
	skip.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	skip.offset_left = -120
	skip.offset_right = -12
	skip.offset_top = -48
	skip.offset_bottom = -12


func _build_title() -> void:
	_layer.add_child(_content)
	if _settings:
		_build_settings()
	else:
		var resume := _button(tr("UI_START_CONTINUE"), func() -> void: _click(); continue_requested.emit())
		resume.name = "Continue"
		resume.disabled = not has_save
		_content.add_child(resume)
		var new_game := _button(tr("UI_START_NEW"), func() -> void: _click(); new_game_requested.emit())
		new_game.name = "NewGame"
		_content.add_child(new_game)
		if _audio() != null:
			_content.add_child(_button(tr("UI_START_AUDIO"), func() -> void: _click(); _settings = true; _show_stage(2)))
		_content.add_child(_label(tr("UI_START_EXISTING" if has_save else "UI_START_NO_SAVE"), 11, INK_MUTED))
	_footer = _label(tr("UI_START_TAP_AUDIO") if OS.has_feature("web") and not _audio_tapped and _audio() != null else tr("UI_START_FOOTER"), 12, INK_MUTED)
	_layer.add_child(_footer)
	_footer.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_footer.offset_left = 16
	_footer.offset_right = -16
	_footer.offset_top = -30
	_footer.offset_bottom = -10
	var audio := _audio()
	if audio != null:
		audio.play_music("title")


func _build_settings() -> void:
	var audio := _audio()
	if audio != null:
		for config in [["UI_START_MUSIC", "music"], ["UI_START_SFX", "sfx"]]:
			var cue: String = config[1]
			var toggle := CheckButton.new()
			toggle.text = tr(config[0])
			toggle.custom_minimum_size.y = 44
			toggle.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			toggle.add_theme_font_override("font", BODY_FONT)
			toggle.add_theme_font_size_override("font_size", 18)
			toggle.button_pressed = bool(audio.call("get_%s_enabled" % cue))
			toggle.add_theme_color_override("font_color", INK)
			toggle.add_theme_color_override("font_hover_color", INK)
			toggle.add_theme_color_override("font_pressed_color", INK)
			toggle.toggled.connect(func(on: bool) -> void:
				_unlock()
				audio.call("set_%s_enabled" % cue, on)
				if cue == "music" and on:
					audio.play_music("title")
				audio.play_sfx("click"))
			_content.add_child(toggle)
	_content.add_child(_button(tr("UI_START_BACK"), func() -> void: _click(); _settings = false; _show_stage(2)))


func _place_content() -> void:
	if not is_instance_valid(_content) or stage != 2:
		return
	var width := minf(size.x - 80.0, 380.0)
	_content.size = Vector2(width, 0)
	var h := _content.get_combined_minimum_size().y
	var y := minf(maxf(size.y * 0.675, size.y - 56.0 - h), size.y - 56.0 - h)
	_content.position = Vector2((size.x - width) * 0.5, y).floor()
	_canvas.queue_redraw()


func _spacer(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _label(value: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", BODY_FONT)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


## 毛筆風選單按鈕：平常只有墨字，按下或滑過時墨色斜底、字變白（同《摸魚修仙傳》）。
func _button(value: String, callback: Callable, font_size: int = 22) -> Button:
	var button := Button.new()
	button.text = value
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(0, 40 if font_size >= 22 else 32)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_override("font", _menu_font)
	button.add_theme_font_size_override("font_size", font_size)
	var clear := StyleBoxFlat.new()
	clear.bg_color = Color(0, 0, 0, 0)
	clear.content_margin_left = 22
	clear.content_margin_right = 22
	var ink := clear.duplicate()
	ink.bg_color = Color(0.12, 0.10, 0.09, 0.85)
	ink.skew = Vector2(0.18, 0)
	ink.set_corner_radius_all(4)
	button.add_theme_stylebox_override("normal", clear)
	button.add_theme_stylebox_override("focus", clear)
	button.add_theme_stylebox_override("disabled", clear)
	button.add_theme_stylebox_override("hover", ink)
	button.add_theme_stylebox_override("pressed", ink)
	button.add_theme_color_override("font_color", INK)
	button.add_theme_color_override("font_hover_color", Color("#F4ECE0"))
	button.add_theme_color_override("font_pressed_color", GOLD)
	button.add_theme_color_override("font_disabled_color", Color(0.3, 0.27, 0.24, 0.35))
	button.pressed.connect(callback)
	return button


func _audio() -> Node:
	return get_node_or_null("/root/SectAudio")


func _unlock() -> void:
	var audio := _audio()
	if audio != null:
		audio.unlock_audio()
		if not _audio_tapped and is_instance_valid(_footer):
			_footer.text = tr("UI_START_FOOTER")
		_audio_tapped = true


func _click() -> void:
	_unlock()
	var audio := _audio()
	if audio != null:
		audio.play_sfx("click")
