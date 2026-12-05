class_name VillageChar
extends Node2D
## 修仙村物語地圖上的一個角色（散修或弟子），用第十二批新風格角色圖（art.json 的 looks）。
## 位置由 village.gd 每格依模擬層的浮點格座標設定；這裡只負責選幀與畫圖。

const SCALE := 0.62
const FOOT := 6.0              ## 腳底離格子底邊幾像素（角色圖腳底對齊格子底）

var look := ""
var state := "stand"           ## stand / walk / slack / sleep / meditate / work
var dir := "down_left"         ## down_left / down_right / up_left / up_right
var label := ""
var label_color := Color(1, 1, 1)
var show_label := false
var bubble := ""                ## 頭上的對話泡泡（例如「罷工！」）
var hp_ratio := -1.0            ## 0～1 時頭上畫血條（競技場用）

var _walk: Texture2D
var _act: Texture2D
var _cfg: Dictionary = {}
var _anim := 0.0
static var font: Font


func setup(look_id: String, looks: Dictionary) -> void:
	look = look_id
	_cfg = looks.get(look_id, {})
	if _cfg.is_empty():
		return
	_walk = load(String(_cfg.walk))
	_act = load(String(_cfg.act))


func _process(delta: float) -> void:
	_anim += delta
	queue_redraw()


func _draw() -> void:
	# 影子
	draw_set_transform(Vector2(0, -1), 0.0, Vector2(1.0, 0.45))
	draw_circle(Vector2.ZERO, 22.0, Color(0.1, 0.07, 0.04, 0.22))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if _cfg.is_empty():
		draw_circle(Vector2(0, -30), 14.0, Color(0.9, 0.8, 0.6))
		return
	var cell := float(_cfg.cell)
	var tex: Texture2D = _walk
	var col := int(_cfg.walk_dirs.get(dir, 0))
	var row := int(_cfg.walk_rows.stand)
	var flip := false
	if state == "walk":
		var f := int(_anim * 6.0) % 4
		row = [int(_cfg.walk_rows.walk1), int(_cfg.walk_rows.stand), int(_cfg.walk_rows.walk2), int(_cfg.walk_rows.stand)][f]
	elif _cfg.acts.has(state):
		tex = _act
		var a: Array = _cfg.acts[state]
		col = int(a[0])
		row = int(a[1])
		flip = dir in ["down_right", "up_right"]  # 動作圖面向左下，往右時左右翻轉
	var src := Rect2(col * cell, row * cell, cell, cell)
	var w := cell * SCALE
	var bob := 0.0
	if state == "work":
		bob = -absf(sin(_anim * 7.0)) * 3.0
	var dst := Rect2(-w / 2.0, -w + FOOT * SCALE + bob, w, w)
	if flip:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(-1, 1))
	draw_texture_rect_region(tex, dst, src)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if state == "sleep":
		var z := fmod(_anim, 1.6) / 1.6
		_text("z", Vector2(14, -w * 0.7 - z * 14), Color(1, 1, 1, 1.0 - z), 16)
	if hp_ratio >= 0.0 and state != "kneel":
		var bw := 46.0
		var by := -w + FOOT * SCALE - 10.0
		draw_rect(Rect2(-bw / 2.0 - 1, by - 1, bw + 2, 8), Color(0.15, 0.1, 0.06, 0.8))
		draw_rect(Rect2(-bw / 2.0, by, bw * clampf(hp_ratio, 0.0, 1.0), 6), Color("#5bbf6a") if hp_ratio > 0.3 else Color("#e0503a"))
	if bubble != "" and font != null:
		var bw2 := font.get_string_size(bubble, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 14.0
		var by2 := -w + FOOT * SCALE - 26.0 - absf(sin(_anim * 4.0)) * 3.0
		draw_rect(Rect2(-bw2 / 2.0, by2 - 16, bw2, 22), Color("#fff4e8"))
		draw_rect(Rect2(-bw2 / 2.0, by2 - 16, bw2, 22), Color("#b8432f"), false, 2.0)
		draw_string(font, Vector2(-bw2 / 2.0 + 7, by2), bubble, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color("#b8432f"))
	if show_label and label != "":
		_text(label, Vector2(0, 14), label_color, 13, true)


func _text(s: String, at: Vector2, c: Color, size: int, center := false) -> void:
	if font == null:
		return
	var x := at.x
	if center:
		x -= font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x / 2.0
	draw_string_outline(font, Vector2(x, at.y), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, Color(0.18, 0.11, 0.06, 0.85))
	draw_string(font, Vector2(x, at.y), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, c)
