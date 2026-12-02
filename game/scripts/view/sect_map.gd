class_name SectMap
extends Node2D
## 宗門俯視地圖（表現層）。地形與建築位置全部來自 data/map.json。
## 座標單位：格子 (cell, 16×16)；本節點以 2~3 倍縮放顯示。

const T := 16

var map: Dictionary
var cols: int
var rows: int
var astar := AStarGrid2D.new()
var _tree_cells: Dictionary = {}
var _path_cells: Dictionary = {}
var levels: Dictionary = {}        ## 建築等級（地點 id → 0~4），由主畫面從模擬層同步
var building_loc: String = ""      ## 正在施工的地點
var label_font: Font                ## 暫代建築名牌用的字型（主畫面設定）
var placeholder_text: Callable      ## 地點 id → 名牌文字（主畫面提供，才能走翻譯表）
var _placeholder_labels: Array = []
var _front: Dictionary = {}         ## front 建築：地點 id → 跟弟子一起 y 排序的子節點
var _water_frame: int = 0
var _water_timer: float = 0.0


func setup(map_data: Dictionary) -> void:
	map = map_data
	cols = int(map.width)
	rows = int(map.height)
	for c in map.trees:
		_tree_cells[Vector2i(c[0], c[1])] = true
	for c in map.paths:
		_path_cells[Vector2i(c[0], c[1])] = true
	_build_astar()
	for loc_id in map.locations:
		if map.locations[loc_id].get("front", false):
			var n := Node2D.new()
			var r := _rect_of(map.locations[loc_id].rect)
			n.position = Vector2(0, r.end.y * T)  # y 排序看底邊
			n.draw.connect(_draw_front.bind(n, loc_id))
			add_child(n)
			_front[loc_id] = n
	# 手繪素材是高解析圖縮放顯示，要用平滑濾鏡；沒有正式素材時維持像素風的最近鄰
	if ArtLibrary.data().has("ppu"):
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	queue_redraw()


## 從模擬層同步建築狀態；有變才重畫。
func set_buildings(new_levels: Dictionary, construction_loc: String) -> void:
	if new_levels == levels and construction_loc == building_loc:
		return
	levels = new_levels.duplicate()
	building_loc = construction_loc
	queue_redraw()
	for n in _front.values():
		n.queue_redraw()


## 點擊判定用：建築在地圖上佔的範圍（單位：地圖像素），包含往上長的屋頂。
func building_hit_rect(loc_id: String) -> Rect2:
	var r := _rect_of(map.locations[loc_id].rect)
	var art: Variant = ArtLibrary.prop("buildings", _building_key(loc_id))
	var h: float = r.size.y * T
	if art != null and not (_building_key(loc_id) in ["plot", "construction"]):
		h = maxf(h, art.size.y)
	return Rect2(Vector2(r.position.x * T, r.end.y * T - h), Vector2(r.size.x * T, h))


func _building_key(loc_id: String) -> String:
	if loc_id == building_loc:
		return "construction"
	var lv := int(levels.get(loc_id, 0))
	return "plot" if lv <= 0 else "%s_%d" % [loc_id, lv]


func map_size_px() -> Vector2:
	return Vector2(cols * T, rows * T)


func _process(delta: float) -> void:
	_water_timer += delta
	if _water_timer > 0.6:
		_water_timer = 0.0
		_water_frame = 1 - _water_frame
		queue_redraw()


# ───────────────────────── 尋路 ─────────────────────────

func _build_astar() -> void:
	astar.region = Rect2i(0, 0, cols, rows)
	astar.cell_size = Vector2(T, T)
	astar.offset = Vector2(T / 2.0, T / 2.0)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	astar.update()
	for cell in _tree_cells:
		astar.set_point_solid(cell, true)
	for loc_id in map.locations:
		var loc: Dictionary = map.locations[loc_id]
		if not loc.get("solid", false):
			continue
		var r := _rect_of(loc.rect)
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				astar.set_point_solid(Vector2i(x, y), true)


func find_path(from_cell: Vector2i, to_cell: Vector2i) -> PackedVector2Array:
	from_cell = from_cell.clamp(Vector2i.ZERO, Vector2i(cols - 1, rows - 1))
	to_cell = to_cell.clamp(Vector2i.ZERO, Vector2i(cols - 1, rows - 1))
	if astar.is_point_solid(from_cell) or astar.is_point_solid(to_cell):
		return PackedVector2Array([cell_center(to_cell)])
	var path := astar.get_point_path(from_cell, to_cell)
	if path.is_empty():
		return PackedVector2Array([cell_center(to_cell)])
	return path


func cell_center(cell: Vector2i) -> Vector2:
	return Vector2(cell.x * T + T / 2.0, cell.y * T + T / 2.0)


func cell_at(px: Vector2) -> Vector2i:
	return Vector2i(int(floor(px.x / T)), int(floor(px.y / T)))


## 在某地點的站位範圍內挑一格；盡量避開已經有人的格子。
func pick_stand_cell(loc_id: String, rng: RandomNumberGenerator, taken: Dictionary) -> Vector2i:
	var loc: Dictionary = map.locations.get(loc_id, map.locations.plaza)
	var r := _rect_of(loc.stand)
	var cells: Array[Vector2i] = []
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			cells.append(Vector2i(x, y))
	cells.shuffle()
	for c in cells:
		if not taken.has(c):
			return c
	return cells[rng.randi_range(0, cells.size() - 1)]


func location_label_pos(loc_id: String) -> Vector2:
	var r := _rect_of(map.locations[loc_id].rect)
	return Vector2((r.position.x + r.size.x / 2.0) * T, r.position.y * T)


func _rect_of(a: Array) -> Rect2i:
	return Rect2i(int(a[0]), int(a[1]), int(a[2]), int(a[3]))


# ───────────────────────── 繪製 ─────────────────────────

func _draw() -> void:
	if map.is_empty():
		return
	# 1) 地面
	for y in rows:
		for x in cols:
			var cell := Vector2i(x, y)
			var v := absi(hash(cell))
			if _path_cells.has(cell):
				_draw_tile(_path_key(cell), v, Vector2(x * T, y * T))
			else:
				_draw_tile("grass", v, Vector2(x * T, y * T))
	# 2) 地點：art.json 有整張圖就直接用，否則用程式畫
	for loc_id in map.locations:
		var loc: Dictionary = map.locations[loc_id]
		var r := _rect_of(loc.rect)
		if _front.has(loc_id):
			continue
		if levels.has(loc_id):
			var key := _building_key(loc_id)
			var lv_art: Variant = ArtLibrary.prop("buildings", key)
			if lv_art != null:
				if key == "plot" or key == "construction":
					_draw_fitted(lv_art, r)
					if key == "plot":
						_placeholder_labels.append([loc_id, r])  # 空地基也標名字，才知道這塊要蓋什麼
				else:
					_draw_anchored(lv_art, r)
				continue
			# 這一級還沒有美術圖（新設施等 Gemini 交圖）：先用空地基＋名牌暫代
			var plot_art: Variant = ArtLibrary.prop("buildings", "plot")
			if plot_art != null:
				_draw_fitted(plot_art, r)
				_placeholder_labels.append([loc_id, r])
				continue
		var art: Variant = ArtLibrary.prop("buildings", loc_id)
		if art != null:
			_draw_anchored(art, r)
			continue
		match String(loc.kind):
			"plaza":
				_fill_tiles(r, "plaza")
			"field":
				_fill_tiles(r, "field")
			"water":
				_fill_tiles(r, "water", _water_frame)
				if ArtLibrary.tile("water") == null:
					draw_rect(Rect2(r.position * T, r.size * T), Color("#2c5f8a"), false, 1.0)
			"grove":
				for x in range(r.position.x, r.end.x):
					_draw_prop_or("props", "bush", Vector2i(x, r.end.y - 1), "bush")
			"building", "gate":
				if loc.kind == "gate":
					_draw_gate(r, Color(loc.get("roof", "#8e2f2f")), Color(loc.get("wall", "#b03a2e")))
				else:
					_draw_building(r, Color(loc.get("roof", "#6b5a4a")), Color(loc.get("wall", "#d8c7a0")))
	# 暫代建築的名牌：半尺寸座標畫字，放大後才清楚
	if label_font != null:
		for item in _placeholder_labels:
			var lr: Rect2i = item[1]
			var text: String = placeholder_text.call(item[0]) if placeholder_text.is_valid() else String(item[0])
			var fs := 12
			var w := label_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var center := Vector2((lr.position.x + lr.size.x / 2.0) * T, (lr.position.y + lr.size.y / 2.0) * T)
			draw_set_transform(center, 0.0, Vector2(0.5, 0.5))
			draw_rect(Rect2(Vector2(-w / 2.0 - 5.0, -fs + 1.0), Vector2(w + 10.0, fs + 7.0)), Color(0.98, 0.93, 0.8, 0.92))
			draw_rect(Rect2(Vector2(-w / 2.0 - 5.0, -fs + 1.0), Vector2(w + 10.0, fs + 7.0)), Color(0.3, 0.2, 0.12), false, 1.5)
			draw_string(label_font, Vector2(-w / 2.0, 3.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.3, 0.2, 0.12))
			draw_set_transform(Vector2.ZERO)
	_placeholder_labels.clear()
	# 3) 樹（畫在最上層，看起來比較立體）
	var cells: Array = _tree_cells.keys()
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y)
	for cell in cells:
		_draw_prop_or("props", "tree", cell, "tree", absi(hash(cell)))


## 石板路自動拼接：依上下左右有沒有路（或廣場、山門），挑 path_<方向> 的圖，方向依 n e s w 排列。
func _path_key(cell: Vector2i) -> String:
	var dirs := ""
	for pair in [["n", Vector2i.UP], ["e", Vector2i.RIGHT], ["s", Vector2i.DOWN], ["w", Vector2i.LEFT]]:
		if _connects(cell + pair[1]):
			dirs += pair[0]
	return "path_" + (dirs if dirs != "" else "single")


func _connects(cell: Vector2i) -> bool:
	if _path_cells.has(cell):
		return true
	for loc_id in ["plaza", "gate"]:
		if map.locations.has(loc_id) and _rect_of(map.locations[loc_id].rect).has_point(cell):
			return true
	return false


## 地塊：優先用 art.json 的正式素材，沒有就用程式畫的佔位圖。
func _draw_tile(key: String, variant: int, pos: Vector2) -> void:
	var tex := ArtLibrary.tile(key, variant)
	if tex != null:
		draw_texture_rect(tex, Rect2(pos, Vector2(T, T)), false)
		return
	if tex == null:
		var fallback := key
		if key == "grass":
			fallback = "grass_%d" % (variant % 3)
		elif key.begins_with("path"):
			fallback = "path"
		elif key == "water":
			fallback = "water_%d" % (variant % 2)
		tex = PixelArt.tex(fallback)
	draw_texture(tex, pos)


## 大物件（樹、草叢）：底部中央對齊格子底部中央，可以比 16×16 大。
func _draw_prop_or(group: String, key: String, cell: Vector2i, fallback: String, variant: int = 0) -> void:
	var art: Variant = ArtLibrary.prop(group, key, variant)
	if art == null:
		draw_texture(PixelArt.tex(fallback), Vector2(cell.x * T, cell.y * T))
		return
	var size: Vector2 = art.size
	var pos: Vector2 = Vector2(cell.x * T + T / 2.0 - size.x / 2.0, (cell.y + 1) * T - size.y) + art.offset
	draw_texture_rect(art.texture, Rect2(pos, size), false)


## 建築圖：底部中央對齊地點範圍的底部中央。
func _draw_anchored(art: Dictionary, r: Rect2i) -> void:
	var size: Vector2 = art.size
	var pos: Vector2 = Vector2((r.position.x + r.size.x / 2.0) * T - size.x / 2.0, r.end.y * T - size.y) + art.offset
	draw_texture_rect(art.texture, Rect2(pos, size), false)


## front 建築：畫在自己的子節點上（原點在建築底邊），讓弟子能走到它後面。
func _draw_front(n: Node2D, loc_id: String) -> void:
	var r := _rect_of(map.locations[loc_id].rect)
	var key := _building_key(loc_id) if levels.has(loc_id) else loc_id
	var art: Variant = ArtLibrary.prop("buildings", key)
	if art == null:
		return
	var w: float = art.size.x
	var size: Vector2 = art.size
	if key == "plot" or key == "construction":
		size = art.size * ((r.size.x * T + 4.0) / w)
	var pos := Vector2((r.position.x + r.size.x / 2.0) * T - size.x / 2.0, -size.y)
	if key != "plot" and key != "construction":
		pos += art.offset
	n.draw_texture_rect(art.texture, Rect2(pos, size), false)


## 空地基、鷹架：縮放到跟地點一樣寬，底部對齊。
func _draw_fitted(art: Dictionary, r: Rect2i) -> void:
	var w: float = r.size.x * T + 4.0
	var size: Vector2 = art.size * (w / art.size.x)
	var pos := Vector2((r.position.x + r.size.x / 2.0) * T - size.x / 2.0, r.end.y * T - size.y + 2.0)
	draw_texture_rect(art.texture, Rect2(pos, size), false)


func _fill_tiles(r: Rect2i, key: String, variant: int = 0) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			_draw_tile(key, variant, Vector2(x * T, y * T))


func _draw_building(r: Rect2i, roof: Color, wall: Color) -> void:
	var p := Vector2(r.position * T)
	var s := Vector2(r.size * T)
	var roof_h := maxf(6.0, s.y * 0.45)
	# 牆
	draw_rect(Rect2(p + Vector2(1, roof_h - 2), Vector2(s.x - 2, s.y - roof_h + 2)), wall)
	draw_rect(Rect2(p + Vector2(1, s.y - 2), Vector2(s.x - 2, 2)), wall.darkened(0.35))
	# 柱子
	for i in range(int(r.size.x) + 1):
		var x := clampf(p.x + i * T - 1.0, p.x + 1.0, p.x + s.x - 3.0)
		draw_rect(Rect2(Vector2(x, p.y + roof_h), Vector2(2, s.y - roof_h - 2)), Color("#7a3b2a"))
	# 門
	var door_w := 6.0
	draw_rect(Rect2(Vector2(p.x + s.x / 2.0 - door_w / 2.0, p.y + s.y - 9.0), Vector2(door_w, 7.0)), Color("#3a2618"))
	# 屋頂（翹角）
	draw_rect(Rect2(p + Vector2(-1, 2), Vector2(s.x + 2, roof_h - 2)), roof)
	draw_rect(Rect2(p + Vector2(-2, roof_h - 2), Vector2(s.x + 4, 2)), roof.darkened(0.3))
	draw_rect(Rect2(p + Vector2(2, 0), Vector2(s.x - 4, 3)), roof.lightened(0.15))
	draw_rect(Rect2(p + Vector2(-3, roof_h - 4), Vector2(2, 2)), roof.darkened(0.3))
	draw_rect(Rect2(p + Vector2(s.x + 1, roof_h - 4), Vector2(2, 2)), roof.darkened(0.3))


func _draw_gate(r: Rect2i, roof: Color, pillar: Color) -> void:
	var p := Vector2(r.position * T)
	var s := Vector2(r.size * T)
	draw_rect(Rect2(p + Vector2(3, 4), Vector2(3, s.y - 4)), pillar)
	draw_rect(Rect2(p + Vector2(s.x - 6, 4), Vector2(3, s.y - 4)), pillar)
	draw_rect(Rect2(p + Vector2(0, 1), Vector2(s.x, 4)), roof)
	draw_rect(Rect2(p + Vector2(-1, 4), Vector2(s.x + 2, 1)), roof.darkened(0.3))
