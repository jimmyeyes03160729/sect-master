class_name GameData
extends RefCounted
## 讀取 res://data/ 底下所有 JSON 資料檔。
## 用 static 快取，模擬層（無畫面測試）和表現層共用同一份。

const DATA_FILES := {
	"names": "res://data/names.json",
	"economy": "res://data/economy.json",
	"jobs": "res://data/jobs.json",
	"activities": "res://data/activities.json",
	"traits": "res://data/traits.json",
	"events": "res://data/events.json",
	"map": "res://data/map.json",
	"buildings": "res://data/buildings.json",
	"stories": "res://data/stories.json",
	"market": "res://data/market.json",
	"missions": "res://data/missions.json",
	"talents": "res://data/talents.json",
	"techniques": "res://data/techniques.json",
	"duel": "res://data/duel.json",
	"overlord": "res://data/overlord.json",
	"war": "res://data/war.json",
	"tips": "res://data/tips.json",
	"elders": "res://data/elders.json",
	"spies": "res://data/spies.json",
	"stars": "res://data/stars.json",
	"grievances": "res://data/grievances.json",
	"weapons": "res://data/weapons.json",
	"tournament": "res://data/tournament.json",
	"appearances": "res://data/appearances.json",
	"village": "res://data/village.json",
}

static var _cache: Dictionary = {}


static func get_all() -> Dictionary:
	if _cache.is_empty():
		for key in DATA_FILES:
			_cache[key] = _load_json(DATA_FILES[key])
		_cache.stories.events.merge(_cache.grievances.stories)
		# Legacy story reused as a warning; even this formal arena encounter is now a spar.
		var pact: Dictionary = _cache.stories.events.death_pact
		pact.options[0] = {"text": "GR_PACT_SPARRING", "result": "GR_PACT_SPARRING_R", "effects": {"duel": "spar"}}
		var tour: Dictionary = _cache.tournament
		if not tour.is_empty():
			_cache.stories.events.brawl.options.append(tour.extra_brawl_option)
			_cache.stories.events["foundation_scarce"] = tour.foundation_card
	return _cache


static func get_table(name: String) -> Dictionary:
	return get_all().get(name, {})


## 回傳資料表裡真正的項目（略過 "_說明" 這類以底線開頭的註解欄位）。
static func entries(table: Dictionary) -> Array:
	var out: Array = []
	for key in table.keys():
		if not String(key).begins_with("_"):
			out.append(key)
	return out


static func _load_json(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("GameData: 讀不到 %s（%s）" % [path, error_string(FileAccess.get_open_error())])
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("GameData: %s 不是合法的 JSON 物件" % path)
		return {}
	return parsed
