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
var plot_types: Dictionary = {}    ## 自由地基選定的設施類型（地點 id → 設施 id）
var building_loc: String = ""      ## 正在施工的地點
var label_font: Font                ## 暫代建築名牌用的字型（主畫面設定）
var placeholder_text: Callable      ## 地點 id → 名牌文字（主畫面提供，才能走翻譯表）
var _placeholder_labels: Array = []
var _front: Dictionary = {}         ## front 建築：地點 id → 跟弟子一起 y 排序的子節點
var _water_frame: int = 0
var _water_timer: float = 0.0
var _animate_fallback_water := false
var _fx_layer: Node2D               ## 頂層氛圍層（飄落花瓣、山嵐雲霧），獨立重畫避免重畫整張地圖
var _petals: Array = []             ## [{"pos": Vector2, "vel": Vector2, "phase": float, "size": float, "col": Color}]
var _petal_timer: float = 0.0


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
	# The hand-drawn pond is a static texture. Only fallback water animates.
	_animate_fallback_water = false
	for loc_id in map.locations:
		if String(map.locations[loc_id].kind) == "water" and ArtLibrary.prop("buildings", loc_id) == null:
			_animate_fallback_water = true
			break
	# 頂層氛圍節點：飄落花瓣與山嵐邊緣（留在 SectMap 同層級，確保在 HUD 與彈窗之下）
	_init_petals()
	if _fx_layer == null:
		var layer := PetalLayer.new()
		layer.map_node = self
		_fx_layer = layer
		_fx_layer.z_index = 0
		_fx_layer.draw.connect(_draw_atmosphere)
		add_child(_fx_layer)
	if is_node_ready():
		set_process(_animate_fallback_water)
	# 手繪 2x 高清素材使用含 Mipmaps 的線性濾鏡，縮放不糊也不起鋸齒；無素材時維持像素最近鄰
	if ArtLibrary.data().has("ppu"):
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	queue_redraw()


## 從模擬層同步建築狀態；有變才重畫。
func set_buildings(new_levels: Dictionary, construction_loc: String, new_plot_types: Dictionary = {}) -> void:
	if new_levels == levels and construction_loc == building_loc and new_plot_types == plot_types:
		return
	levels = new_levels.duplicate()
	plot_types = new_plot_types.duplicate()
	building_loc = construction_loc
	queue_redraw()
	for n in _front.values():
		n.queue_redraw()


## 點擊判定用：建築在地圖上佔的範圍（單位：地圖像素），包含往上長的屋頂。
## 點擊範圍：地基本身，加上建築圖實際畫出來的範圍（跟 _draw_anchored 同一套位置），
## 圖比地基寬的部分也點得到。
func building_hit_rect(loc_id: String) -> Rect2:
	var r := _rect_of(map.locations[loc_id].rect)
	var plot := Rect2(Vector2(r.position) * T, Vector2(r.size) * T)
	var key := _building_key(loc_id)
	var art: Variant = ArtLibrary.prop("buildings", key)
	if art == null or key in ["plot", "construction"]:
		return plot
	var size: Vector2 = art.size
	var pos: Vector2 = Vector2((r.position.x + r.size.x / 2.0) * T - size.x / 2.0, r.end.y * T - size.y) + art.offset
	return plot.merge(Rect2(pos, size))


func _building_key(loc_id: String) -> String:
	if loc_id == building_loc:
		return "construction"
	var lv := int(levels.get(loc_id, 0))
	if lv <= 0:
		return "plot"
	var btype := String(plot_types.get(loc_id, loc_id))
	if btype == "":
		return "plot"
	return "%s_%d" % [btype, lv]


func map_size_px() -> Vector2:
	return Vector2(cols * T, rows * T)


func _ready() -> void:
	# 地圖本身只有在沒有手繪池塘、要畫程式水波時才每格更新；花瓣由 _fx_layer 自己更新、只重畫那一層
	set_process(_animate_fallback_water)


func _process(delta: float) -> void:
	if _animate_fallback_water:
		_water_timer += delta
		if _water_timer > 0.6:
			_water_timer = 0.0
			_water_frame = 1 - _water_frame
			queue_redraw()


## 花瓣飄落（由 PetalLayer 每格呼叫，只重畫氛圍層，不重畫整張地圖）。
func _tick_petals(delta: float) -> void:
	if _fx_layer != null and not _petals.is_empty():
		_petal_timer += delta
		if _petal_timer >= 0.05:  # 約 20fps 更新花瓣即可，省 Web CPU
			var dt := _petal_timer
			_petal_timer = 0.0
			var sz := map_size_px()
			for p in _petals:
				p.phase = float(p.phase) + dt * 1.9
				var pos: Vector2 = p.pos
				var vel: Vector2 = p.vel
				pos.x += (vel.x + sin(float(p.phase)) * 4.5) * dt
				pos.y += vel.y * dt
				if pos.y > sz.y + 8.0 or pos.x < -8.0 or pos.x > sz.x + 8.0:
					pos = Vector2(fposmod(pos.x + 53.0, sz.x), -6.0)
				p.pos = pos
			_fx_layer.queue_redraw()


func _init_petals() -> void:
	_petals.clear()
	var sz := map_size_px()
	if sz.x <= 0.0 or sz.y <= 0.0:
		return
	var r := RandomNumberGenerator.new()
	r.seed = 20261205
	var palette := [
		Color(1.0, 0.86, 0.89, 0.72),
		Color(0.99, 0.93, 0.94, 0.65),
		Color(0.96, 0.78, 0.84, 0.68),
	]
	for i in 14:
		_petals.append({
			"pos": Vector2(r.randf_range(0.0, sz.x), r.randf_range(0.0, sz.y)),
			"vel": Vector2(r.randf_range(-5.0, -1.5), r.randf_range(5.0, 9.5)),
			"phase": r.randf_range(0.0, TAU),
			"size": r.randf_range(1.6, 2.5),
			"col": palette[i % palette.size()],
		})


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
	# 1.5) 分區地景（仙臺石基、工坊院落、靈谷溪流與木橋、擴建平臺）
	_draw_zones()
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
					_draw_building_shadow(r)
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
			if String(loc.kind) in ["building", "gate"]:
				_draw_building_shadow(r)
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
	# 3) 樹（畫在最上層，看起來比較立體，先畫樹下柔和陰影）
	var cells: Array = _tree_cells.keys()
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y)
	for cell in cells:
		_draw_ellipse(Vector2((cell.x + 0.5) * T, (cell.y + 0.88) * T), Vector2(8.5, 4.0), Color(0.11, 0.19, 0.10, 0.24))
		_draw_prop_or("props", "tree", cell, "tree", absi(hash(cell)))


## 分區地景：讓仙臺、工坊院落、靈田溪谷與擴建區有明確的地形層次感。
func _zone_rect(val: Variant) -> Rect2i:
	if val is Dictionary:
		return _rect_of(val.rect)
	return _rect_of(val as Array)


func _draw_zones() -> void:
	var zones: Dictionary = map.get("zones", {})
	if zones.is_empty():
		return
	# 上院仙臺：淡青白玉台基＋南緣石階與矮石欄
	if zones.has("summit_terrace"):
		var tr_rect := _zone_rect(zones.summit_terrace)
		var rp := Rect2(Vector2(tr_rect.position) * T - Vector2(2, 2), Vector2(tr_rect.size) * T + Vector2(4, 4))
		draw_rect(rp, Color(0.93, 0.91, 0.83, 0.28))
		draw_rect(Rect2(rp.position, Vector2(rp.size.x, 3.0)), Color(0.98, 0.96, 0.89, 0.35))
		# 南緣矮石牆與陰影（留出中間 9..10 兩格階梯口）
		var wall_y := rp.end.y - 2.0
		var gap_l := 8.8 * T
		var gap_r := 11.2 * T
		draw_rect(Rect2(rp.position.x, wall_y, gap_l - rp.position.x, 3.5), Color(0.76, 0.74, 0.67, 0.72))
		draw_rect(Rect2(rp.position.x, wall_y + 3.5, gap_l - rp.position.x, 2.5), Color(0.22, 0.28, 0.18, 0.28))
		draw_rect(Rect2(gap_r, wall_y, rp.end.x - gap_r, 3.5), Color(0.76, 0.74, 0.67, 0.72))
		draw_rect(Rect2(gap_r, wall_y + 3.5, rp.end.x - gap_r, 2.5), Color(0.22, 0.28, 0.18, 0.28))
		# 漢白玉石階（四階）
		for i in 4:
			var sy := wall_y - 1.5 + i * 2.2
			var col := Color(0.92, 0.90, 0.84, 0.72) if i % 2 == 0 else Color(0.82, 0.80, 0.74, 0.68)
			draw_rect(Rect2(gap_l + 2.0, sy, gap_r - gap_l - 4.0, 1.8), col)
	# 西側工坊院落：暖黃夯土庭院＋木質圍邊
	if zones.has("workshop_yard"):
		var wr := _zone_rect(zones.workshop_yard)
		var rp := Rect2(Vector2(wr.position) * T + Vector2(2, 2), Vector2(wr.size) * T - Vector2(4, 4))
		draw_rect(rp, Color(0.76, 0.64, 0.44, 0.20))
		draw_rect(rp, Color(0.55, 0.43, 0.28, 0.26), false, 1.2)
	# 東側靈田谷地：濕潤靈土與蓮池周邊苔石水氣
	if zones.has("agro_valley"):
		var ar := _zone_rect(zones.agro_valley)
		var rp := Rect2(Vector2(ar.position) * T + Vector2(2, 2), Vector2(ar.size) * T - Vector2(4, 4))
		draw_rect(rp, Color(0.32, 0.56, 0.34, 0.16))
		if map.locations.has("pond"):
			var pr := _rect_of(map.locations.pond.rect)
			var pc := Vector2((pr.position.x + pr.size.x / 2.0) * T, (pr.position.y + pr.size.y / 2.0) * T + 2.0)
			_draw_ellipse(pc, Vector2(pr.size.x * T * 0.62, pr.size.y * T * 0.62), Color(0.24, 0.48, 0.42, 0.18))
	# 南側自由擴建平臺：淡青石框線分隔工坊擴建（西）與靈田擴建（東）
	if zones.has("south_expansion"):
		var sr := _zone_rect(zones.south_expansion)
		var rp := Rect2(Vector2(sr.position) * T + Vector2(2, 2), Vector2(sr.size) * T - Vector2(4, 4))
		draw_rect(rp, Color(0.82, 0.78, 0.66, 0.14))
		draw_rect(rp, Color(0.56, 0.50, 0.38, 0.22), false, 1.0)


func _draw_building_shadow(r: Rect2i) -> void:
	var cx := (r.position.x + r.size.x / 2.0) * T
	var cy := r.end.y * T - 2.0
	var rx := r.size.x * T * 0.48
	var ry := maxf(4.5, r.size.y * T * 0.16)
	_draw_ellipse(Vector2(cx, cy), Vector2(rx, ry), Color(0.10, 0.16, 0.09, 0.24))


func _draw_ellipse(center: Vector2, radii: Vector2, col: Color) -> void:
	var pts := PackedVector2Array()
	var segs := 14
	pts.resize(segs)
	for i in segs:
		var a := TAU * float(i) / float(segs)
		pts[i] = center + Vector2(cos(a) * radii.x, sin(a) * radii.y)
	draw_colored_polygon(pts, col)


## 頂層氛圍：柔和山嵐雲氣邊緣＋飄落桃花瓣。
func _draw_atmosphere() -> void:
	if _fx_layer == null or map.is_empty():
		return
	var sz := map_size_px()
	# 山峰四周柔和雲嵐（極淡暖白青，不遮住操作）
	var mist := Color(0.95, 0.97, 0.94, 0.14)
	for i in 4:
		var w := 14.0 - i * 3.0
		var c := Color(mist.r, mist.g, mist.b, mist.a * (1.0 - i * 0.22))
		_fx_layer.draw_rect(Rect2(0, 0, sz.x, w), c)
		_fx_layer.draw_rect(Rect2(0, 0, w * 0.85, sz.y), c)
		_fx_layer.draw_rect(Rect2(sz.x - w * 0.85, 0, w * 0.85, sz.y), c)
	# 飄落花瓣
	for p in _petals:
		var pos: Vector2 = p.pos
		var s: float = p.size
		var ang: float = float(p.phase) * 0.7
		var dir := Vector2(cos(ang), sin(ang))
		var perp := Vector2(-dir.y, dir.x)
		var pts := PackedVector2Array([
			pos + dir * s,
			pos + perp * (s * 0.55),
			pos - dir * s,
			pos - perp * (s * 0.55),
		])
		_fx_layer.draw_colored_polygon(pts, p.col)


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
	if map.locations.has("plaza"):
		var pr := _rect_of(map.locations.plaza.rect)
		if pr.has_point(cell):
			var cx := pr.position.x + int(pr.size.x / 2)
			var cy := pr.position.y + int(pr.size.y / 2)
			if cell.x == cx or cell.y == cy:
				return true
	if map.locations.has("gate") and _rect_of(map.locations.gate.rect).has_point(cell):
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


## 氛圍層：自己每格更新花瓣，地圖本身可以保持靜止（網頁版省電）。
class PetalLayer extends Node2D:
	var map_node: Node2D

	func _process(delta: float) -> void:
		if map_node != null:
			map_node._tick_petals(delta)
