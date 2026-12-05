class_name ArtLibrary
extends RefCounted
## 正式美術素材的索引（data/art.json）。
## 某個 key 在 art.json 找不到時回傳 null，呼叫端就退回 PixelArt 的程式佔位圖，
## 所以素材可以一張一張慢慢換，遊戲隨時都能跑。
##
## 每筆素材可以寫：
##   "sheet": 圖檔路徑, "rect": [x,y,w,h]（省略 = 整張圖）
##   "rects": [[...], ...] 或 "sheets": [路徑, ...]   多個變化，依 variant 挑
##   "ppu": 每個遊戲單位幾個像素（預設用 art.json 最上層的 "ppu"，再沒有就是 1）
##   "offset": [x,y] 畫的時候再位移（遊戲單位）

const ART_PATH := "res://data/art.json"

static var _data: Dictionary = {}
static var _loaded := false
static var _sheets: Dictionary = {}
static var _cache: Dictionary = {}


static func data() -> Dictionary:
	if not _loaded:
		_loaded = true
		if FileAccess.file_exists(ART_PATH):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ART_PATH))
			if typeof(parsed) == TYPE_DICTIONARY:
				_data = parsed
			else:
				push_error("ArtLibrary: art.json 格式錯誤")
	return _data


## 回傳 {"texture", "size"(遊戲單位), "offset"}，找不到回傳 null。
static func get_art(group: String, key: String, variant: int = 0) -> Variant:
	var entry: Variant = data().get(group, {}).get(key)
	if entry == null:
		return null
	var sheet: String = ""
	var rect: Variant = null
	if entry.has("sheets"):
		var arr: Array = entry.sheets
		sheet = arr[absi(variant) % arr.size()]
	else:
		sheet = entry.sheet
		if entry.has("rects"):
			var rs: Array = entry.rects
			rect = rs[absi(variant) % rs.size()]
		elif entry.has("rect"):
			rect = entry.rect
	var tex := _region(sheet, rect)
	if tex == null:
		return null
	var ppu := float(entry.get("ppu", data().get("ppu", 1)))
	var off: Array = entry.get("offset", [0, 0])
	return {"texture": tex, "size": tex.get_size() / ppu, "offset": Vector2(off[0], off[1])}


## 地塊（佔滿一格）。
static func tile(key: String, variant: int = 0) -> Texture2D:
	var a: Variant = get_art("tiles", key, variant)
	return a.texture if a != null else null


## 建築、樹木等大物件。
static func prop(group: String, key: String, variant: int = 0) -> Variant:
	return get_art(group, key, variant)


## 角色某方向、某姿勢的一幀。pose：walk / idle / sit / sleep。回傳 get_art 同格式。
static func character_frame(skin: String, dir: String, frame: int, pose: String) -> Variant:
	var entry: Variant = data().get("characters", {}).get(skin)
	if entry == null:
		return null
	return _character_frame_entry(entry, dir, frame, pose)


static func _character_frame_entry(entry: Dictionary, dir: String, frame: int, pose: String) -> Variant:
	var cell := int(entry.get("cell", 16))
	var col := int(entry.dirs.get(dir, 0))
	var row := int(entry.get("idle_row", 0))
	match pose:
		"walk":
			var rows: Array = entry.walk_rows
			row = int(rows[absi(frame) % rows.size()])
		"sit":
			row = int(entry.get("sit_row", row))
		"sleep":
			row = int(entry.get("sleep_row", row))
	var tex := _region(entry.sheet, [col * cell, row * cell, cell, cell])
	if tex == null:
		return null
	var ppu := float(entry.get("ppu", data().get("ppu", 1)))
	return {"texture": tex, "size": Vector2(cell, cell) / ppu, "offset": Vector2.ZERO}


## 以既有完整角色表當缺件備援；正式紙娃娃圖層沿用相同格子與腳底原點。
static func member_skin(d: Disciple) -> String:
	return "sect_master" if d.id < 0 else skin_for_job(d.job, d.look_index())


static func paper_doll_frames(parts: Dictionary, fallback: String, dir: String, frame: int, pose: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if pose in DUEL_POSES:
		return duel_pose_frames(parts, fallback, dir, pose)
	if parts.is_empty():
		var legacy: Variant = character_frame(fallback, dir, frame, pose)
		if legacy != null:
			out.append(legacy)
		return out
	var cfg: Dictionary = GameData.get_table("appearances")
	var head := String(parts.get("head", fallback))
	var body := String(parts.get("body", head))
	var expression := String(parts.get("expression", "natural"))
	var head_art: Variant = _paper_layer(cfg, "head", head, dir, frame, pose)
	var body_art: Variant = _paper_layer(cfg, "body", body, dir, frame, pose)
	var expression_art: Variant = _paper_layer(cfg, "expression", expression, dir, frame, pose, head)
	var base: Variant = character_frame(head, dir, frame, pose)
	if base == null:
		base = character_frame(fallback, dir, frame, pose)
	if head_art == null and body_art == null and (head == body or pose == "sleep"):
		if base != null:
			out.append(base)
	else:
		var dir_index := maxi(0, ["down", "up", "left", "right"].find(dir))
		var cuts: Dictionary = cfg.legacy_cut
		if body_art == null:
			body_art = _cut_paper_frame(character_frame(body, dir, frame, pose), int(cuts.get(body, [51, 49, 51, 51])[dir_index]), false)
		if head_art == null:
			head_art = _cut_paper_frame(base, int(cuts.get(head, [51, 49, 51, 51])[dir_index]), true)
		if body_art != null and head_art != null:
			out.assign([body_art, head_art])
		elif base != null:
			out.append(base)
	if expression_art != null:
		if out.size() == 2 and base != null and head_art != null:
			var cropped_head: AtlasTexture = head_art.texture
			var original_head: AtlasTexture = base.texture
			if cropped_head.atlas == original_head.atlas and cropped_head.region.size.y < original_head.region.size.y:
				var y_scale: float = head_art.size.y * original_head.region.size.y / (cropped_head.region.size.y * base.size.y)
				expression_art.canvas_size = base.size
				expression_art.size.y *= y_scale
		out.append(expression_art)
	return out


## Front-facing close-up; uses the same layer offsets and mixed heads as the map.
static func paper_portrait_frames(parts: Dictionary, fallback: String) -> Array[Dictionary]:
	var clipped: Array[Dictionary] = []
	for art in paper_doll_frames(parts, fallback, "down", 0, "idle"):
		var canvas: Vector2 = art.get("canvas_size", art.size)
		var window := Rect2(canvas * Vector2(0.16, 0.02), canvas * Vector2(0.68, 0.60))
		var original := Rect2(art.offset, art.size)
		var crop := original.intersection(window)
		if not crop.has_area():
			continue
		var atlas: AtlasTexture = art.texture
		var ratio: Vector2 = atlas.region.size / original.size
		var source := Rect2(atlas.region.position + (crop.position - original.position) * ratio, crop.size * ratio)
		var tex := _region(atlas.atlas.resource_path, [source.position.x, source.position.y, source.size.x, source.size.y])
		clipped.append({"texture": tex, "size": crop.size, "offset": crop.position - window.position, "canvas_size": window.size})
	return clipped


## Reactions are view-only. The player's chosen resting expression never changes in the save.
static func member_portrait_parts(d: Disciple) -> Dictionary:
	var parts := d.appearance.duplicate()
	var skin := member_skin(d)
	if parts.is_empty():
		parts = {"head": skin, "body": skin, "expression": "natural"}
	if d.injured_days > 0:
		parts.expression = "hurt"
	elif d.punish_days > 0:
		parts.expression = "nervous"
	elif d.mood <= 30.0:
		parts.expression = "angry"
	elif d.mood >= 90.0:
		parts.expression = "happy"
	return parts


static func _paper_entry(cfg: Dictionary, slot: String, id: String, head: String = "") -> Variant:
	var entry: Variant = cfg.layers.get(slot, {}).get(id)
	if entry is Dictionary and entry.has("by_head"):
		return entry.by_head.get(head)
	return entry


static func expression_choices(head: String) -> Array[String]:
	var cfg := GameData.get_table("appearances")
	var choices: Array[String] = ["natural"]
	for id in cfg.expression_labels:
		var entry: Variant = _paper_entry(cfg, "expression", id, head)
		if id != "natural" and entry != null and ResourceLoader.exists(String(entry.sheet)):
			choices.append(String(id))
	return choices


static func _paper_layer(cfg: Dictionary, slot: String, id: String, dir: String, frame: int, pose: String, head: String = "") -> Variant:
	var entry: Variant = _paper_entry(cfg, slot, id, head)
	if entry == null or not ResourceLoader.exists(String(entry.sheet)):
		return null
	if entry.has("front_rect"):
		if dir != "down" or pose != "idle":
			return null
		var rect: Array = entry.front_rect
		var tex := _region(String(entry.sheet), rect)
		var bounds := Vector2(float(rect[2]), float(rect[3])) / float(entry.ppu)
		return {"texture": tex, "size": bounds, "offset": Vector2.ZERO}
	return _character_frame_entry(entry, dir, frame, pose)


static func _cut_paper_frame(art: Variant, neck: int, top: bool) -> Variant:
	if art == null:
		return null
	var atlas: AtlasTexture = art.texture
	# Both pieces meet at the standard preview neck line (48), regardless of source.
	var region := atlas.region
	var sy: float = art.size.y / region.size.y
	var target_neck := 48.0 * sy
	if not top:
		region.position.y += neck
	region.size.y = neck if top else region.size.y - neck
	var tex := _region(atlas.atlas.resource_path, [region.position.x, region.position.y, region.size.x, region.size.y])
	return {
		"texture": tex, "size": Vector2(art.size.x, target_neck if top else art.size.y - target_neck),
		"offset": Vector2(0, 0.0 if top else target_neck),
		"canvas_size": art.size,
	}


## 依職司挑弟子外觀；同一職司有多款（例如男女）時依弟子編號輪流。
static func skin_for_job(job: String, index: int) -> String:
	var by_job: Dictionary = data().get("job_skins", {})
	if by_job.has(job):
		var v: Variant = by_job[job]
		if v is Array:
			return v[index % v.size()]
		return v
	var skins: Array = data().get("disciple_skins", [])
	return "" if skins.is_empty() else skins[index % skins.size()]


static func status_icon(activity: String) -> Variant:
	var key: String = data().get("status_icons", {}).get(activity, "")
	return null if key == "" else get_art("icons", key)


static func _region(sheet_path: String, r: Variant) -> Texture2D:
	var key := "%s|%s" % [sheet_path, str(r)]
	if _cache.has(key):
		return _cache[key]
	if not _sheets.has(sheet_path):
		var tex: Texture2D = load(sheet_path) if ResourceLoader.exists(sheet_path) else null
		if tex == null:
			push_warning("ArtLibrary: 找不到圖 %s" % sheet_path)
		_sheets[sheet_path] = tex
	var sheet: Texture2D = _sheets[sheet_path]
	if sheet == null or r == null:
		_cache[key] = sheet
		return sheet
	var atlas := AtlasTexture.new()
	atlas.atlas = sheet
	atlas.region = Rect2(r[0], r[1], r[2], r[3])
	atlas.filter_clip = true
	_cache[key] = atlas
	return atlas


const DUEL_POSES := ["cast", "slash", "hit", "kneel"]


## 比武姿勢（第九批 9-A／9-C，art.json 的 duel_poses，依身體選表）。
## 頭跟身體同一套時直接用整格；換了髮型時用姿勢表的身體＋原本的頭，頭依 head_shift 跟著位移。
## 這個身體沒有姿勢表時回傳空陣列，呼叫端改用站姿。
static func duel_pose_frames(parts: Dictionary, fallback: String, dir: String, pose: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var head := String(parts.get("head", fallback))
	var body := String(parts.get("body", head))
	var entry: Variant = data().get("duel_poses", {}).get(body)
	if entry == null:
		return out
	var cell := int(entry.cell)
	var ppu := float(entry.ppu)
	var col := 0 if pose == "kneel" else int(entry.dirs.get(dir, 0))
	var row := int(entry.rows[pose])
	var size := Vector2(cell, cell) / ppu
	if head == body:
		out.append({"texture": _region(entry.sheet, [col * cell, row * cell, cell, cell]), "size": size, "offset": Vector2.ZERO})
		return out
	var dir_index := 0 if pose == "kneel" else maxi(0, ["down", "up", "left", "right"].find(dir))
	var cuts: Dictionary = GameData.get_table("appearances").get("legacy_cut", {})
	var shift: Array = entry.head_shift[row][col]
	var dy := int(shift[1])
	var neck := clampi(int(cuts.get(body, [51, 49, 51, 51])[dir_index]) + dy, 8, cell - 8)
	out.append({
		"texture": _region(entry.sheet, [col * cell, row * cell + neck, cell, cell - neck]),
		"size": Vector2(cell, cell - neck) / ppu, "offset": Vector2(0, neck) / ppu, "canvas_size": size,
	})
	var base: Variant = character_frame(head, "down" if pose == "kneel" else dir, 0, "idle")
	if base == null:
		return out
	var atlas: AtlasTexture = base.texture
	var hcell: float = atlas.region.size.y
	var hneck := float(cuts.get(head, [51, 49, 51, 51])[dir_index]) * hcell / cell
	var r := atlas.region
	out.append({
		"texture": _region(atlas.atlas.resource_path, [r.position.x, r.position.y, r.size.x, hneck]),
		"size": Vector2(base.size.x, base.size.y * hneck / hcell),
		"offset": Vector2(float(shift[0]), float(dy)) / ppu, "canvas_size": size,
	})
	return out
