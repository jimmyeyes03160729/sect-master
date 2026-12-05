class_name MonsterSprite
extends Node2D
## 競技場裡的怪物。有第十三批圖（art.json 的 monsters）就畫圖：一張 4 格（站、移動、攻擊、被打中），
## 原圖面向左下；沒有圖時退回程式畫的替代圖。原點在腳底；shape：slime、boar、wolf、fox、snake。

const LINE := Color("#3b2a20")

var shape := "slime"
var color := Color.WHITE
var radius := 12.0
var boss := false
var flip := false
var hp_ratio := 1.0
var act := ""
var ko := false
var moving := false
var sheet: Texture2D = null   ## 有圖就用圖
var cell := 192
var top_px := 120.0  ## 圖裡最高那格的高度
var _t := 0.0
var _fade := 1.0
var _hit_t := 0.0


func _process(delta: float) -> void:
	_t += delta
	if ko:
		_fade = maxf(_fade - delta * 1.5, 0.0)
		if _fade <= 0.0:
			visible = false
	modulate.a = _fade
	queue_redraw()


func _draw() -> void:
	if sheet != null:
		_draw_sheet()
		return
	var k := radius / 12.0 * 2.2  # 跟角色差不多大；頭目比較大
	# 影子
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.4))
	draw_circle(Vector2.ZERO, 16.0 * k, Color(0.1, 0.07, 0.04, 0.25))
	var lunge := 6.0 * k if act == "slash" else 0.0
	var bob := sin(_t * 6.0) * 1.5 * k
	var squash := 1.0
	if act == "hit":
		squash = 0.85
	if ko:
		squash = 0.5
	var sx := (-1.0 if flip else 1.0) * k
	draw_set_transform(Vector2(lunge * (1 if flip else -1), bob * 0.3), 0.0, Vector2(sx, k * squash))
	match shape:
		"slime": _slime()
		"boar": _boar()
		"wolf": _wolf()
		"fox": _fox()
		"snake": _snake()
		_: _slime()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if act == "hit":
		draw_circle(Vector2(0, -14 * k), 14 * k, Color(1, 1, 1, 0.25))
	if not ko:
		var bw := 26.0 * k * (1.4 if boss else 1.0)
		var by := -38.0 * k - (10.0 if boss else 0.0)
		draw_rect(Rect2(-bw / 2.0 - 1, by - 1, bw + 2, 8), Color(0.15, 0.1, 0.06, 0.85))
		draw_rect(Rect2(-bw / 2.0, by, bw * clampf(hp_ratio, 0.0, 1.0), 6), Color("#e0503a") if not boss else Color("#d040a0"))


func _outline_poly(pts: PackedVector2Array, fill: Color) -> void:
	draw_colored_polygon(pts, fill)
	var closed := pts.duplicate()
	closed.append(pts[0])
	draw_polyline(closed, LINE, 1.6, true)


func _ellipse(c: Vector2, rx: float, ry: float, n := 24) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var t := TAU * i / n
		pts.append(c + Vector2(cos(t) * rx, sin(t) * ry))
	return pts


func _eyes(c: Vector2, gap: float, r: float) -> void:
	for dx in [-gap, gap]:
		draw_circle(c + Vector2(dx, 0), r, Color.WHITE)
		draw_circle(c + Vector2(dx + r * 0.25, r * 0.1), r * 0.6, LINE)
	if boss:  # 頭目有怒眉
		draw_line(c + Vector2(-gap - r, -r * 1.6), c + Vector2(-gap + r, -r * 0.9), LINE, 1.6)
		draw_line(c + Vector2(gap + r, -r * 1.6), c + Vector2(gap - r, -r * 0.9), LINE, 1.6)


func _slime() -> void:
	var pts := PackedVector2Array()
	for i in 28:
		var t := PI + PI * i / 27.0
		pts.append(Vector2(cos(t) * 13, sin(t) * 15 - 1))
	pts.append(Vector2(13, 0))
	pts.append(Vector2(-13, 0))
	_outline_poly(pts, color)
	draw_circle(Vector2(-5, -11), 2.5, Color(1, 1, 1, 0.6))
	_eyes(Vector2(2, -7), 3.6, 2.2)
	if boss:
		_outline_poly(PackedVector2Array([Vector2(-6, -15), Vector2(-4, -21), Vector2(0, -17), Vector2(4, -21), Vector2(6, -15)]), Color("#ffd45a"))


func _boar() -> void:
	for x in [-8.0, -2.0, 5.0, 10.0]:
		_outline_poly(PackedVector2Array([Vector2(x - 2, -6), Vector2(x + 2, -6), Vector2(x + 2, 0), Vector2(x - 2, 0)]), color.darkened(0.2))
	_outline_poly(_ellipse(Vector2(0, -11), 15, 9), color)
	_outline_poly(_ellipse(Vector2(13, -12), 7, 6), color.lightened(0.05))
	_outline_poly(_ellipse(Vector2(19, -11), 3, 3), Color("#e8a090"))
	draw_line(Vector2(15, -8), Vector2(19, -4), Color.WHITE, 2.2)
	_outline_poly(PackedVector2Array([Vector2(8, -17), Vector2(10, -23), Vector2(13, -17)]), color.darkened(0.15))
	draw_circle(Vector2(14, -14), 1.8, LINE)
	if boss:
		for x in [-8.0, -3.0, 2.0]:
			_outline_poly(PackedVector2Array([Vector2(x - 2, -19), Vector2(x, -25), Vector2(x + 2, -19)]), color.darkened(0.35))


func _wolf() -> void:
	for x in [-9.0, -4.0, 5.0, 10.0]:
		_outline_poly(PackedVector2Array([Vector2(x - 1.6, -7), Vector2(x + 1.6, -7), Vector2(x + 1.6, 0), Vector2(x - 1.6, 0)]), color.darkened(0.2))
	_outline_poly(PackedVector2Array([Vector2(-14, -12), Vector2(-22, -18), Vector2(-17, -10)]), color)
	_outline_poly(_ellipse(Vector2(0, -12), 13, 7), color)
	_outline_poly(PackedVector2Array([Vector2(8, -18), Vector2(20, -13), Vector2(9, -8)]), color.lightened(0.08))
	_outline_poly(PackedVector2Array([Vector2(9, -18), Vector2(10, -25), Vector2(14, -17)]), color.darkened(0.15))
	draw_circle(Vector2(13, -15), 1.6, Color("#ffd45a"))


func _fox() -> void:
	var tails := 3 if boss else 1
	for i in tails:
		var a := -0.5 + i * 0.5
		_outline_poly(_ellipse(Vector2(-14, -16) + Vector2(cos(a + PI), sin(a + PI)) * 4, 6, 11), color.lightened(0.1))
	_outline_poly(_ellipse(Vector2(0, -10), 10, 9), color)
	_outline_poly(_ellipse(Vector2(4, -22), 8, 7), color)
	_outline_poly(PackedVector2Array([Vector2(-2, -27), Vector2(-1, -34), Vector2(3, -28)]), color)
	_outline_poly(PackedVector2Array([Vector2(6, -28), Vector2(10, -34), Vector2(10, -26)]), color)
	draw_circle(Vector2(1, -22), 1.6, LINE)
	draw_circle(Vector2(7, -22), 1.6, LINE)
	draw_circle(Vector2(4, -6), 3.0, Color(1, 1, 1, 0.8))
	if boss:
		draw_circle(Vector2(4, -30), 2.2, Color("#ff7aa8"))


func _snake() -> void:
	var pts := PackedVector2Array()
	for i in 9:
		pts.append(Vector2(-16 + i * 3.5, sin(i * 0.9 + _t * 4.0) * 2.5 - 3))
	draw_polyline(pts, LINE, 9.0, true)
	draw_polyline(pts, color, 6.5, true)
	var head := Vector2(14, -16)
	draw_line(pts[pts.size() - 1], head + Vector2(-3, 4), LINE, 9.0)
	draw_line(pts[pts.size() - 1], head + Vector2(-3, 4), color, 6.5)
	_outline_poly(_ellipse(head, 7, 5), color.lightened(0.05))
	draw_circle(head + Vector2(2, -1), 1.5, Color("#ffd45a"))
	draw_line(head + Vector2(7, 1), head + Vector2(11, 2), Color("#e0503a"), 1.4)
	if boss:
		_outline_poly(PackedVector2Array([head + Vector2(-5, -4), head + Vector2(-3, -10), head + Vector2(0, -5), head + Vector2(3, -10), head + Vector2(4, -4)]), Color("#ffd45a"))


func _draw_sheet() -> void:
	var sc := 0.62  # 192 格縮成跟弟子差不多大（頭目圖本身就比較大）
	var half := cell * sc / 2.0
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.4))
	draw_circle(Vector2.ZERO, half * (0.55 if boss else 0.4), Color(0.1, 0.07, 0.04, 0.25))
	var frame := 0
	if act == "hit" or ko:
		frame = 3
	elif act != "":
		frame = 2
	elif moving:
		frame = 1 if int(_t * 5.0) % 2 == 0 else 0
	var bob := 0.0 if frame != 0 else sin(_t * 4.0) * 1.5
	var lunge := (10.0 if flip else -10.0) if frame == 2 else 0.0
	var squash := 0.55 if ko else 1.0
	draw_set_transform(Vector2(lunge, bob), 0.0, Vector2(-1.0 if flip else 1.0, squash))
	draw_texture_rect_region(sheet, Rect2(-half, -cell * sc, cell * sc, cell * sc), Rect2(frame * cell, 0, cell, cell),
		Color(1, 0.7, 0.7) if act == "hit" else Color.WHITE)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if not ko:
		var bw := 52.0 * (1.4 if boss else 1.0)
		var by := -_top() - 10.0
		draw_rect(Rect2(-bw / 2.0 - 1, by - 1, bw + 2, 8), Color(0.15, 0.1, 0.06, 0.85))
		draw_rect(Rect2(-bw / 2.0, by, bw * clampf(hp_ratio, 0.0, 1.0), 6), Color("#e0503a") if not boss else Color("#d040a0"))


## 圖中怪物頭頂的高度（血條放在上面；art.json 的 top）。
func _top() -> float:
	return top_px * 0.62
