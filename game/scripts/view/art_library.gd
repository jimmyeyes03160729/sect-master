class_name ArtLibrary
extends RefCounted
## 正式美術素材的索引（data/art.json）。
## 某個 key 在 art.json 找不到時回傳 null，呼叫端就退回 PixelArt 的程式佔位圖，
## 所以素材可以一張一張慢慢換，遊戲隨時都能跑。

const ART_PATH := "res://data/art.json"
const DIRS := ["down", "up", "left", "right"]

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


## 地塊（16×16）。可以給多個變化，用 variant 挑。
static func tile(key: String, variant: int = 0) -> Texture2D:
	var entry: Variant = data().get("tiles", {}).get(key)
	if entry == null:
		return null
	var rects: Array = entry.rects if entry.has("rects") else [entry.rect]
	var r: Array = rects[absi(variant) % rects.size()]
	return _region(entry.sheet, r)


## 建築、樹木等大物件：回傳 {"texture": Texture2D, "size": Vector2}，沒有則 null。
static func prop(group: String, key: String, variant: int = 0) -> Variant:
	var entry: Variant = data().get(group, {}).get(key)
	if entry == null:
		return null
	var rects: Array = entry.rects if entry.has("rects") else [entry.rect]
	var r: Array = rects[absi(variant) % rects.size()]
	var tex := _region(entry.sheet, r)
	if tex == null:
		return null
	var off: Array = entry.get("offset", [0, 0])
	return {"texture": tex, "size": Vector2(r[2], r[3]), "offset": Vector2(off[0], off[1])}


## 角色某方向、某一幀的圖。frame 0..n-1 是走路；idle=true 時回傳站立幀。
static func character_frame(skin: String, dir: String, frame: int, idle: bool) -> Texture2D:
	var entry: Variant = data().get("characters", {}).get(skin)
	if entry == null:
		return null
	var cell := int(entry.get("cell", 16))
	var col := int(entry.dirs.get(dir, 0))
	var rows: Array = entry.walk_rows
	var row := int(entry.get("idle_row", 0)) if idle else int(rows[absi(frame) % rows.size()])
	return _region(entry.sheet, [col * cell, row * cell, cell, cell])


static func skins() -> Array:
	return data().get("disciple_skins", [])


static func has_characters() -> bool:
	return not skins().is_empty()


static func _region(sheet_path: String, r: Array) -> Texture2D:
	var key := "%s|%s" % [sheet_path, str(r)]
	if _cache.has(key):
		return _cache[key]
	if not _sheets.has(sheet_path):
		var tex: Texture2D = load(sheet_path) if ResourceLoader.exists(sheet_path) else null
		if tex == null:
			push_warning("ArtLibrary: 找不到圖 %s" % sheet_path)
		_sheets[sheet_path] = tex
	var sheet: Texture2D = _sheets[sheet_path]
	if sheet == null:
		_cache[key] = null
		return null
	var atlas := AtlasTexture.new()
	atlas.atlas = sheet
	atlas.region = Rect2(r[0], r[1], r[2], r[3])
	_cache[key] = atlas
	return atlas
