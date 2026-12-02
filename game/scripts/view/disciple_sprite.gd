class_name DiscipleSprite
extends Node2D
## 地圖上的弟子小人（表現層）。只負責走路與畫圖，狀態都從 Disciple 讀。

const WALK_SPEED := 40.0  ## 地圖像素／秒（1 倍速）

var disciple_id: int = -1
var robe: Color = Color.WHITE
var skin: String = ""           ## art.json 的角色外觀 id；空字串 = 用程式畫的佔位小人
var facing: String = "down"
var cell: Vector2i = Vector2i.ZERO
var path: PackedVector2Array = PackedVector2Array()
var sitting: bool = false      ## 到達後是否坐下（摸魚、睡覺、打坐）
var pose: String = "idle"      ## 到達後的姿勢：idle / sit / sleep
var time_scale: float = 1.0
var shake: float = 0.0         ## 被抓到時發抖剩下的秒數（用真實時間，不受倍速影響）
var _anim: float = 0.0
var _flip: bool = false


func walk_to(new_path: PackedVector2Array, target_cell: Vector2i, sit_on_arrival: bool) -> void:
	path = new_path
	cell = target_cell
	sitting = sit_on_arrival
	if not path.is_empty() and path[0].distance_to(position) < 1.0:
		path.remove_at(0)
	queue_redraw()


func is_walking() -> bool:
	return not path.is_empty()


func _process(delta: float) -> void:
	if shake > 0.0:
		shake = maxf(shake - delta, 0.0)
		queue_redraw()
	if path.is_empty():
		return
	var step := WALK_SPEED * time_scale * delta
	var target := path[0]
	var to := target - position
	if absf(to.x) > 0.5:
		_flip = to.x < 0.0
	if absf(to.x) > absf(to.y):
		facing = "left" if to.x < 0.0 else "right"
	elif absf(to.y) > 0.5:
		facing = "up" if to.y < 0.0 else "down"
	if to.length() <= step:
		position = target
		path.remove_at(0)
	else:
		position += to.normalized() * step
	_anim += delta * time_scale * 6.0
	queue_redraw()


func _draw() -> void:
	if shake > 0.0:
		draw_set_transform(Vector2(sin(shake * 70.0) * 1.3, 0.0))
	var walking := not path.is_empty()
	var resting := sitting and not walking
	if skin != "":
		# 正式素材：四方向走路；到達後依姿勢坐下或躺平（面朝下）
		var p := "walk" if walking else pose
		var dir := facing if walking else "down"
		var art: Variant = ArtLibrary.character_frame(skin, dir, int(_anim), p)
		if art != null:
			var size: Vector2 = art.size
			draw_texture_rect(art.texture, Rect2(Vector2(-size.x / 2.0, 8.0 - size.y), size), false)
			return
	# 影子
	draw_rect(Rect2(Vector2(-5, 5), Vector2(10, 2)), Color(0, 0, 0, 0.25))
	var frame := 2 if resting else (int(_anim) % 2 if walking else 0)
	var tex := PixelArt.character(robe, frame)
	var rect := Rect2(Vector2(-8, -9), Vector2(16, 16))
	if _flip:
		rect.size.x = -rect.size.x
		rect.position.x = 8
	draw_texture_rect(tex, rect, false)
