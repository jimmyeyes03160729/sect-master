extends Control
## 遊戲入口（scenes/main.tscn）：先放開場三頁（StartScreen），
## 「繼續」進修仙村（讀 user://village_save.dat），「創立宗門」開新局（已有存檔時要再按一次確認才覆蓋）。

const VILLAGE_SCENE := "res://scenes/village.tscn"
const Village := preload("res://scripts/view/village.gd")
const StartScreen := preload("res://scripts/view/start_screen.gd")

var skip_intro := false     ## 測試可直接跳到主標題
var _start: Control
var _new_armed := false


func _ready() -> void:
	TranslationServer.set_locale("zh_TW")
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_start = StartScreen.new()
	_start.has_save = Village.has_save()
	_start.skip_intro = skip_intro
	_start.continue_requested.connect(_on_continue)
	_start.new_game_requested.connect(_on_new_game)
	add_child(_start)


func _on_continue() -> void:
	get_tree().change_scene_to_file(VILLAGE_SCENE)


func _on_new_game() -> void:
	if Village.has_save() and not _new_armed:
		_new_armed = true
		for b: Button in _start.find_children("NewGame", "Button", true, false):
			b.text = tr("UI_START_NEW_CONFIRM")
		return
	Village.delete_save()
	get_tree().change_scene_to_file(VILLAGE_SCENE)
