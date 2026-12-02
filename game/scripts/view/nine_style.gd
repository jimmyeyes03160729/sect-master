class_name NineStyle
extends StyleBox
## 九宮格貼圖樣式：用手繪 UI 圖當面板／按鈕底。
## 跟 StyleBoxTexture 不同的是可以「縮放邊框」：src_margin 是原圖的像素，畫出來乘上 draw_scale，
## 所以可以用 2 倍解析度的圖，邊框粗細仍然合理，手機上也清楚。

var texture: Texture2D
var src_margin := Vector4(20, 20, 20, 20)   ## 左、上、右、下（原圖像素）
var draw_scale := 0.5
var modulate := Color.WHITE


static func make(tex: Texture2D, margins: Vector4, scale: float = 0.5, pad := Vector4(6, 4, 6, 4), tint := Color.WHITE) -> NineStyle:
	var s := NineStyle.new()
	s.texture = tex
	s.src_margin = margins
	s.draw_scale = scale
	s.modulate = tint
	s.content_margin_left = margins.x * scale + pad.x
	s.content_margin_top = margins.y * scale + pad.y
	s.content_margin_right = margins.z * scale + pad.z
	s.content_margin_bottom = margins.w * scale + pad.w
	return s


func tinted(tint: Color) -> NineStyle:
	# 不能用 duplicate()：腳本裡沒 export 的變數不會被複製
	var s := NineStyle.new()
	s.texture = texture
	s.src_margin = src_margin
	s.draw_scale = draw_scale
	s.modulate = tint
	s.content_margin_left = content_margin_left
	s.content_margin_top = content_margin_top
	s.content_margin_right = content_margin_right
	s.content_margin_bottom = content_margin_bottom
	return s


func _draw(to_canvas_item: RID, rect: Rect2) -> void:
	if texture == null:
		return
	var ts := texture.get_size()
	var rid := texture.get_rid()
	var sl := src_margin.x
	var st := src_margin.y
	var sr := src_margin.z
	var sb := src_margin.w
	var dl := minf(sl * draw_scale, rect.size.x / 2.0)
	var dt := minf(st * draw_scale, rect.size.y / 2.0)
	var dr := minf(sr * draw_scale, rect.size.x / 2.0)
	var db := minf(sb * draw_scale, rect.size.y / 2.0)
	var sx := [0.0, sl, ts.x - sr, ts.x]
	var sy := [0.0, st, ts.y - sb, ts.y]
	var dx := [rect.position.x, rect.position.x + dl, rect.end.x - dr, rect.end.x]
	var dy := [rect.position.y, rect.position.y + dt, rect.end.y - db, rect.end.y]
	for j in 3:
		for i in 3:
			var src := Rect2(sx[i], sy[j], sx[i + 1] - sx[i], sy[j + 1] - sy[j])
			var dst := Rect2(dx[i], dy[j], dx[i + 1] - dx[i], dy[j + 1] - dy[j])
			if dst.size.x <= 0.0 or dst.size.y <= 0.0 or src.size.x <= 0.0 or src.size.y <= 0.0:
				continue
			RenderingServer.canvas_item_add_texture_rect_region(to_canvas_item, dst, rid, src, modulate)
