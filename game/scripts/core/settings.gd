class_name Settings
extends RefCounted
## 玩家的顯示設定（跟遊戲存檔分開，放棄宗門重開也不會清掉）。

const PATH := "user://settings.cfg"
const DEFAULTS := {"show_names": true, "show_tips": true, "tips_seen": []}

static var _cfg: ConfigFile


static func _load() -> void:
	if _cfg != null:
		return
	_cfg = ConfigFile.new()
	_cfg.load(PATH)  # 沒有檔案就用預設值


static func get_value(key: String) -> Variant:
	_load()
	return _cfg.get_value("display", key, DEFAULTS.get(key))


static func set_value(key: String, value: Variant) -> void:
	_load()
	_cfg.set_value("display", key, value)
	_cfg.save(PATH)
