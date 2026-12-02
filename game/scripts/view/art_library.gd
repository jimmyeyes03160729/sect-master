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
	_cache[key] = atlas
	return atlas
