class_name FloatText
extends Node2D
## 開羅式頭上跳字：「+1 丹藥」「+3 靈石」「突破！」，往上飄、慢慢淡掉後自己刪掉。
## 加在地圖節點底下（跟弟子小人同一個座標系），由 main_hud.gd 的 _spawn_float 產生。

static var font: Font

var text := ""
var color := Color.WHITE
var size_px := 9
var life := 1.3
var rise := 14.0
var _age := 0.0
var _start := Vector2.ZERO


func _ready() -> void:
	_start = position
	z_index = 50


func _process(delta: float) -> void:
	_age += delta
	if _age >= life:
		queue_free()
		return
	var t := _age / life
	position = _start + Vector2(0, -rise * ease(t, 0.4))
	modulate.a = 1.0 if t < 0.6 else 1.0 - (t - 0.6) / 0.4
	scale = Vector2.ONE * (0.7 + 0.3 * minf(_age / 0.12, 1.0))  # 一開始「啵」地彈出來
	queue_redraw()


func _draw() -> void:
	if font == null:
		return
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	draw_string_outline(font, Vector2(-w / 2.0, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, 5, Color(0.18, 0.11, 0.06, 0.95))
	draw_string(font, Vector2(-w / 2.0, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, color)
