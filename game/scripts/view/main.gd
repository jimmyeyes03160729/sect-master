extends Control
## 主畫面（表現層）：豎屏 360×640 起跳，長螢幕自動延伸。
## 地圖鋪滿全畫面；上方是浮動的資源條與時間控制，下方是「弟子／日誌」大按鈕與最新一句日誌。
## 點按鈕從下方拉出卷軸面板；點弟子跳出角色卡。UI 外框都用 Gemini 畫的手繪 UI 套件（九宮格縮放）。
## 所有遊戲規則都在 SectSim（模擬層），這裡只負責顯示與把玩家操作轉給模擬層。

const MAP_SCALE := 2.0          ## 預設縮放
const ZOOM_MAX := 3.2
const TAP_SLOP := 10.0          ## 手指移動超過這麼多像素就算拖曳，不算點擊
const HUD_H := 56.0
const DOCK_H := 70.0
const SHEET_H := 330.0
const DAY_SECONDS := 3.0          ## 1 倍速下一天幾秒（原型先放慢，讓弟子走得到目的地）
const SPEEDS := [0, 1, 2, 4]
const SIT_ACTIVITIES := ["slack", "sleep", "self_cultivate", "rest"]
const UI_DIR := "res://assets/art/hand/ui/"
const StartScreen = preload("res://scripts/view/start_screen.gd")

# 配色：宣紙 + 墨色 + 朱紅 + 青玉
const C_INK := Color("#3b2a20")
const C_PAPER := Color("#f3e6c8")
const C_RED := Color("#b8432f")
const C_JADE := Color("#3f7d6b")
const C_MUTED := Color("#8a7458")
const C_SHADE := Color(0.12, 0.08, 0.05, 0.45)

var sim: SectSim
var rng := RandomNumberGenerator.new()
var speed: int = 1
var _day_acc: float = 0.0
var _selected_id: int = -1
var _selected_building: String = ""   ## 正在看哪棟建築的卡（空 = 沒有）
var _tab: int = -1                 ## -1 = 面板收起；0 = 弟子；1 = 日誌
var _sprites: Dictionary = {}      ## disciple id -> DiscipleSprite
var _last_location: Dictionary = {}  ## disciple id -> location id
var _font: Font
var _styles: Dictionary = {}       ## 名稱 -> StyleBox

# 節點
var _stones_label: Label
var _faith_label: Label
var _master_sprite: DiscipleSprite
var _master_open := false
var _master_last_loc := ""
var _date_label: Label
var _warn_btn: Button               ## 頂端警示：上級宗門震怒、戰事倒數、暫緩納貢
var tips_enabled := DisplayServer.get_name() != "headless"  ## 新手提示卡；無畫面測試時自動關掉，截圖腳本也可以關
var _tip_queue: Array = []          ## 新手提示卡：觸發時剛好有別的面板開著，就排隊等
var _tip_showing := false
var _speed_buttons: Array[Button] = []
var _map_holder: Control
var _map: SectMap
var _overlay: Control
var _dock_buttons: Array[Button] = []
var _ticker: PanelContainer
var _ticker_label: Label
var _sheet: PanelContainer
var _sheet_title: Label
var _list_box: VBoxContainer
var _list_scroll: ScrollContainer
var _log_view: RichTextLabel
var _dim: ColorRect
var _card: PanelContainer
var _card_box: VBoxContainer
var _toast: PanelContainer
var _toast_label: Label
var _toast_time: float = 0.0
var _fx: Array[Dictionary] = []    ## 進行中的「抓到了」演出
var _map_base := Vector2.ZERO      ## 地圖沒震動時的位置
var _shake: float = 0.0            ## 畫面震動剩下的秒數
var _zoom: float = MAP_SCALE       ## 目前地圖縮放
var _pan := Vector2.ZERO           ## 地圖左上角在畫面上的位置（拖曳後）
var _pan_ready := false
var _touches: Dictionary = {}      ## 觸控點 index → 位置（雙指縮放用）
var _press_pos := Vector2.ZERO
var _dragged := false
var _mouse_down := false
var _pinch_dist := 0.0
var _restart_btn: Button
var _settings_view: VBoxContainer
var _biz_scroll: ScrollContainer
var _biz_box: VBoxContainer
var _biz_sig := ""   ## 經營頁內容摘要，有變才重建（避免每天整頁重畫）
var _event_dim: ColorRect
var _event_panel: PanelContainer
var _event_box: VBoxContainer
var _restart_armed := false
var _duel_view: DuelView
var _duel_pick: Array = []        ## 比武設定：選了哪兩位弟子
var _duel_mode := "spar"
var _duel_tal := 0
var _tournament_match_open := false
var _tournament_after_card := false
var _picked_tournament: Array = []
var run_title_screen := true
var skip_boot_splash := false
var _start_screen: Control
var _start_has_save := false
var _gameplay_started := false
static var _resume_after_new_sect := false
var run_founder_setup := true ## 測試可略過首次開局介面；正式遊戲預設開啟。
var _choosing_founder := false
var _founder_restart := false
var _founder_parts: Dictionary = {}
var _gm_duel_active := false
var _ov_confirm := false            ## 上級宗門面板：翻臉獨立要按第二次確認
var _war_master_join := true        ## 備戰畫面：掌門要不要親自出戰
var _gm_duel_from_title := false
var _gm_duel_fighters: Array[Disciple] = []
var _gm_cfg := {
	"mode": "spar",
	"a": {"realm": 4, "weapon": "jade_sword", "basic": "jichu_jian", "atk": "yujian", "def": "qingteng", "lv": 3, "tal": 2},
	"b": {"realm": 4, "weapon": "crescent_saber", "basic": "jichu_dao", "atk": "bawangzhan", "def": "xuanguijia", "lv": 3, "tal": 2},
}


var _web_document: JavaScriptObject
var _web_visibility_callback: JavaScriptObject
var _web_background_pause := false
var _overlay_was_active := false
var _web_render_gate := false
var _web_next_draw_usec: int = 0
const WEB_FRAME_USEC := 33333
const WEB_FRAME_TOLERANCE_USEC := 1000


func _attach_web_visibility() -> void:
	if not OS.has_feature("web"):
		return
	_web_render_gate = true
	_web_document = JavaScriptBridge.get_interface("document")
	if _web_document == null:
		return
	_web_visibility_callback = JavaScriptBridge.create_callback(_on_web_visibility_changed)
	_web_document.addEventListener("visibilitychange", _web_visibility_callback)
	_on_web_visibility_changed([])


func _exit_tree() -> void:
	if _web_render_gate:
		RenderingServer.render_loop_enabled = true
	if _web_document != null and _web_visibility_callback != null:
		_web_document.removeEventListener("visibilitychange", _web_visibility_callback)
	if _web_background_pause:
		get_tree().paused = false
		_web_background_pause = false


func _on_web_visibility_changed(_args: Array) -> void:
	_set_web_hidden(bool(_web_document.hidden))


func _set_web_hidden(hidden: bool) -> void:
	# Pause only what's owned by this handler, not an existing gameplay pause.
	if hidden and not _web_background_pause and not get_tree().paused:
		_autosave()
		_web_background_pause = true
		if _web_render_gate:
			RenderingServer.render_loop_enabled = false
		get_tree().paused = true
	elif not hidden and _web_background_pause:
		get_tree().paused = false
		_web_background_pause = false
		_web_next_draw_usec = 0


## Web's non-threaded build is paced by requestAnimationFrame, not OS sleeping.
func _web_draw_due(now_usec: int) -> bool:
	if now_usec + WEB_FRAME_TOLERANCE_USEC < _web_next_draw_usec:
		return false
	# Keep an even cadence when browser callbacks arrive slightly early; don't burst after a stall.
	_web_next_draw_usec = maxi(_web_next_draw_usec + WEB_FRAME_USEC, now_usec + WEB_FRAME_USEC - WEB_FRAME_TOLERANCE_USEC)
	return true


func _ready() -> void:
	TranslationServer.set_locale("zh_TW")
	_font = load("res://assets/fonts/jf-openhuninn-2.1.ttf")
	_load_styles()
	theme = _make_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	rng.randomize()
	sim = SectSim.new()
	var loaded := SectSim.new()
	var has_save := SaveGame.load_into(loaded)
	if has_save:
		sim = loaded
		sim._add_log("LOG_LOADED", {})
	_build_ui()
	_spawn_sprites()
	for ev in sim.history:
		_append_log(ev)
	_refresh_all()
	_start_has_save = has_save
	if run_title_screen and run_founder_setup and not _resume_after_new_sect:
		_open_start_screen()
	else:
		_resume_after_new_sect = false
		_enter_sect()
	_attach_web_visibility()


func _open_start_screen() -> void:
	_start_screen = StartScreen.new()
	_start_screen.has_save = _start_has_save
	_start_screen.skip_intro = skip_boot_splash
	_start_screen.continue_requested.connect(_enter_sect)
	_start_screen.new_game_requested.connect(_begin_from_title)
	_start_screen.gm_duel_requested.connect(_open_gm_duel_from_title)
	add_child(_start_screen)


func _open_gm_duel_from_title() -> void:
	if is_instance_valid(_start_screen):
		_start_screen.hide()
	_show_gm_duel_setup(true)


func _begin_from_title() -> void:
	_start_screen.hide()
	_open_founder_setup(_start_has_save or SaveGame.exists())


func _enter_sect() -> void:
	_gameplay_started = true
	if is_instance_valid(_start_screen):
		_start_screen.hide()
		_start_screen.queue_free()
		_start_screen = null
	var audio := get_node_or_null("/root/SectAudio")
	if audio != null:
		audio.play_music("sect")
	if not _start_has_save and run_founder_setup and not SaveGame.exists():
		_open_founder_setup(false)
	elif sim.war_ready():
		_show_war_prep()  # 上次離開時敵軍已經兵臨山門
	elif not sim.pending_card.is_empty():
		_show_event_card()  # 上次離開時卡片還沒選
	elif not sim.fair_candidates.is_empty():
		_show_fair()
	elif not sim.pending_duel.is_empty():
		_close_event_card()  # 上次事件卡選了上演武場，還沒開打
	elif not _poll_grievances() and not sim.tournament.is_empty():
		_show_tournament()


# ───────────────────────── 存檔 ─────────────────────────

## 單一存檔、自動覆寫：月結、重大事件、玩家下指令、App 切到背景時都存。
func _autosave() -> void:
	if _gameplay_started and not _choosing_founder:
		SaveGame.save(sim)


func _notification(what: int) -> void:
	if sim == null:
		return
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_CLOSE_REQUEST:
		_autosave()


func _on_show_names(on: bool) -> void:
	Settings.set_value("show_names", on)
	if _master_sprite != null:
		_master_sprite.show_name = on
		_master_sprite.queue_redraw()
	for sp in _sprites.values():
		sp.show_name = on
		sp.queue_redraw()


## 連按兩次進入新局造型選擇；確認開宗前不碰舊存檔。
func _on_restart_pressed() -> void:
	if not _restart_armed:
		_restart_armed = true
		_restart_btn.text = tr("UI_RESTART_CONFIRM")
		return
	_open_founder_setup(true)


func _open_founder_setup(restart: bool) -> void:
	_choosing_founder = true
	_founder_restart = restart
	_founder_parts = GameData.get_table("appearances").presets.jade.duplicate()
	_render_founder_setup()


func _render_founder_setup() -> void:
	var cfg := GameData.get_table("appearances")
	_clear_event_box()
	_event_box.add_child(_label(tr("UI_FOUNDER_TITLE"), C_INK, 21))
	var hint := "UI_FOUNDER_RESTART_HINT" if _founder_restart else "UI_FOUNDER_HINT"
	if _founder_restart and is_instance_valid(_start_screen):
		hint = "UI_START_OVERWRITE"
	_event_box.add_child(_wrap_label(tr(hint), C_MUTED, 13))
	var preview := _avatar("sect_master", 86, _founder_parts)
	preview.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_event_box.add_child(preview)
	var preset_strip := HBoxContainer.new()
	var presets: Dictionary = cfg.presets
	for preset_id in presets:
		var preset: Dictionary = presets[preset_id]
		var btn := _card_button(tr(preset.name_key), "btn_yellow", func() -> void:
			_founder_parts = preset.duplicate()
			_render_founder_setup())
		btn.autowrap_mode = TextServer.AUTOWRAP_OFF
		btn.add_theme_font_size_override("font_size", 12)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		preset_strip.add_child(btn)
	_event_box.add_child(preset_strip)
	for slot: String in ["head", "body", "expression"]:
		_event_box.add_child(_founder_slot(slot, cfg[slot + "_labels"]))
	var actions := HBoxContainer.new()
	if _founder_restart or is_instance_valid(_start_screen):
		var cancel := _card_button(tr("UI_START_BACK" if is_instance_valid(_start_screen) else "UI_RENAME_CANCEL"), "btn_yellow", _cancel_founder_restart)
		cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		actions.add_child(cancel)
	var confirm_key := "UI_START_REPLACE" if _founder_restart else "UI_FOUNDER_BEGIN"
	var begin := _card_button(tr(confirm_key), "btn_red" if _founder_restart else "btn_green", _finish_founder_setup)
	begin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(begin)
	_event_box.add_child(actions)
	_place_event_panel()


func _founder_slot(slot: String, labels: Dictionary) -> HBoxContainer:
	var row := HBoxContainer.new()
	var field := _label(tr("UI_FOUNDER_" + slot.to_upper()), C_INK, 14)
	field.custom_minimum_size.x = 46
	row.add_child(field)
	var value := _label(tr(labels.get(_founder_parts[slot], "")), C_JADE, 14)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var ids: Array = ArtLibrary.expression_choices(_founder_parts.head) if slot == "expression" else labels.keys()
	for direction in [-1, 1]:
		if direction > 0:
			row.add_child(value)
		var arrow := _card_button("‹" if direction < 0 else "›", "btn_yellow", func() -> void:
			_founder_parts[slot] = ids[posmod(ids.find(_founder_parts[slot]) + direction, ids.size())]
			if slot == "head" and not ArtLibrary.expression_choices(_founder_parts.head).has(_founder_parts.expression):
				_founder_parts.expression = "natural"
			_render_founder_setup(), ids.size() < 2)
		arrow.custom_minimum_size.x = 45
		row.add_child(arrow)
	return row


func _cancel_founder_restart() -> void:
	_choosing_founder = false
	_restart_armed = false
	_restart_btn.text = tr("UI_RESTART")
	_hide_event_panel()
	if is_instance_valid(_start_screen):
		_start_screen.show()


func _finish_founder_setup() -> void:
	var target := SectSim.new() if _founder_restart else sim
	if not target.set_founder_appearance(_founder_parts) or not SaveGame.save(target):
		_event_box.add_child(_wrap_label(tr("UI_FOUNDER_SAVE_FAILED"), C_RED, 13))
		_place_event_panel()
		return
	if _founder_restart:
		_resume_after_new_sect = true
		get_tree().reload_current_scene()
		return
	_choosing_founder = false
	_master_sprite.appearance = sim.master.appearance
	_master_sprite.queue_redraw()
	_hide_event_panel()
	if is_instance_valid(_start_screen):
		_enter_sect()


# ───────────────────────── 時間推進 ─────────────────────────

func _process(delta: float) -> void:
	if _web_render_gate:
		RenderingServer.render_loop_enabled = _web_draw_due(Time.get_ticks_usec())
	if not _gameplay_started:
		return
	var mult: int = SPEEDS[speed]
	for s in _sprites.values():
		s.time_scale = maxf(float(mult), 0.0)
	if mult > 0 and not _event_panel.visible and not _duel_view.visible:  # 事件卡、收徒大會、派人選單、比武時時間暫停
		_day_acc += delta * mult
		while _day_acc >= DAY_SECONDS and not _event_panel.visible and not _duel_view.visible:
			_day_acc -= DAY_SECONDS
			_advance_day()
	_update_away_visibility()
	var overlay_active := not _fx.is_empty() or _shake > 0.0
	if not overlay_active:
		for s in _sprites.values():
			if s.visible and s.is_walking():
				overlay_active = true
				break
	if overlay_active or _overlay_was_active:
		_overlay.queue_redraw()
	_overlay_was_active = overlay_active
	if not _fx.is_empty() or _shake > 0.0 or _map.position != _map_base:
		_update_fx(delta)
	if _toast_time > 0.0:
		_toast_time -= delta
		_toast.modulate.a = clampf(_toast_time, 0.0, 1.0)
		_toast.visible = _toast_time > 0.0


func _advance_day() -> void:
	var events := sim.tick_day()
	for ev in events:
		if ev.type == "log":
			_append_log(ev)
		elif ev.type == "month":
			_show_month_toast(ev)
			_autosave()
		elif ev.type == "building":
			_autosave()
		elif ev.type == "card":
			_show_event_card()
		elif ev.type == "war":
			_autosave()
			if not _event_panel.visible and not _duel_view.visible:
				_show_war_prep()
	for ev in events:
		if ev.type == "log" and String(ev.key) in ["OV_LOG_WARN", "OV_LOG_ARRIVE"]:
			_show_toast(render_event(ev))
	_move_sprites()
	for ev in events:
		if ev.type == "fx" and ev.fx == "caught":
			_fx.append({"target": ev.target, "catcher": ev.catcher, "age": 0.0, "stamp_at": -1.0})
	_refresh_all()
	if not _event_panel.visible and not _duel_view.visible:
		_poll_grievances()


# ───────────────────────── 弟子小人 ─────────────────────────

func _spawn_sprites() -> void:
	var taken := {}
	DiscipleSprite.name_font = _font
	var names_on: bool = Settings.get_value("show_names")
	for d in sim.disciples:
		_spawn_one(d, taken, names_on)
	_spawn_master()


## 新弟子入門：補上地圖小人與名冊列。
func _sync_disciples() -> void:
	for id in _sprites.keys():
		if sim.get_disciple(int(id)) == null:
			_remove_disciple_view(int(id))  # 戰死、被押去當人質……已經不在宗門的人
	var taken := {}
	var names_on: bool = Settings.get_value("show_names")
	for d in sim.disciples:
		if not _sprites.has(d.id):
			_spawn_one(d, taken, names_on)
			_list_box.add_child(_make_row(d))


func _spawn_master() -> void:
	var s := DiscipleSprite.new()
	s.disciple_id = -1
	s.display_name = _member_name(sim.master)
	s.show_name = Settings.get_value("show_names")
	s.skin = ArtLibrary.member_skin(sim.master)
	s.appearance = sim.master.appearance
	s.pose = "idle"
	var c := _map.pick_stand_cell(sim.master.location, rng, {})
	s.cell = c
	s.position = _map.cell_center(c)
	_map.add_child(s)
	_master_sprite = s
	_master_last_loc = sim.master.location


func _spawn_one(d: Disciple, taken: Dictionary, names_on: bool) -> void:
	var s := DiscipleSprite.new()
	s.disciple_id = d.id
	s.display_name = d.name
	s.show_name = names_on
	s.robe = _robe_color(d)
	s.skin = ArtLibrary.member_skin(d)
	s.appearance = d.appearance
	s.pose = _pose_for(d.activity)
	var dest_loc := _resolve_sprite_loc(d)
	var c := _map.pick_stand_cell(dest_loc, rng, taken)
	taken[c] = true
	s.cell = c
	s.position = _map.cell_center(c)
	s.sitting = SIT_ACTIVITIES.has(d.activity)
	_map.add_child(s)
	_sprites[d.id] = s
	_last_location[d.id] = dest_loc


## 同類設施蓋了多座時，把弟子分散到各座已蓋好的地塊上，避免全部擠在原本那一座。
func _resolve_sprite_loc(d: Disciple) -> String:
	return sim.stand_location(d)  # 設施類型／施工地基的換算在模擬層（SectSim.stand_location）


func _move_sprites() -> void:
	var taken := {}
	for s in _sprites.values():
		taken[s.cell] = true
	for d in sim.disciples:
		var s: DiscipleSprite = _sprites[d.id]
		s.robe = _robe_color(d)
		s.skin = ArtLibrary.member_skin(d)
		s.appearance = d.appearance
		s.pose = _pose_for(d.activity)
		var sit := SIT_ACTIVITIES.has(d.activity)
		var dest_loc := _resolve_sprite_loc(d)
		if _last_location.get(d.id, "") == dest_loc:
			s.sitting = sit
			s.queue_redraw()
			continue
		_last_location[d.id] = dest_loc
		taken.erase(s.cell)
		var target := _map.pick_stand_cell(dest_loc, rng, taken)
		taken[target] = true
		var from_cell := _map.cell_at(s.position)
		if not s.visible:
			# 從山下回來：從山門出現
			var gate: Array = sim.data.map.locations.away.rect
			from_cell = Vector2i(int(gate[0]), int(gate[1]))
			s.position = _map.cell_center(from_cell)
			s.visible = true
		s.walk_to(_map.find_path(from_cell, target), target, sit)
	_move_master()


func _move_master() -> void:
	if _master_sprite == null or sim.master.location == _master_last_loc:
		return
	_master_last_loc = sim.master.location
	var target := _map.pick_stand_cell(sim.master.location, rng, {})
	_master_sprite.walk_to(_map.find_path(_map.cell_at(_master_sprite.position), target), target, false)


func _update_away_visibility() -> void:
	for d in sim.disciples:
		var s: DiscipleSprite = _sprites[d.id]
		if d.is_away() and not s.is_walking() and s.visible:
			s.visible = false
			_overlay.queue_redraw()
			if _selected_id == d.id:
				_refresh_card()


func _pose_for(activity: String) -> String:
	match activity:
		"sleep", "rest":
			return "sleep"
		"slack", "self_cultivate":
			return "sit"
	return "idle"


func _robe_color(d: Disciple) -> Color:
	if d.job == "":
		return Color("#8a8a8a")
	return Color(sim.data.jobs[d.job].robe)


# ───────────────────────── 文字 ─────────────────────────

func t(key: String, params: Dictionary = {}) -> String:
	return tr(key).format(params)


func _member_name(d: Disciple) -> String:
	return tr("UI_MASTER") if d == sim.master and d.name.is_empty() else d.name


func _master_title() -> String:
	return tr("UI_MASTER") if sim.master.name.is_empty() else t("UI_MASTER_NAMED", {"name": sim.master.name})


func render_event(ev: Dictionary) -> String:
	var p: Dictionary = ev.params.duplicate()
	for k in ev.tparams:
		p[k] = tr(ev.tparams[k])
	if p.has("loc") and p.has("loc_idx") and String(p.loc_idx) != "":
		p["loc"] = t("BLD_NAMED_SLOT", {"name": p.loc, "idx": p.loc_idx})
	for k in ev.nested:
		var n: Dictionary = ev.nested[k]
		var np: Dictionary = n.params.duplicate()
		for tk in n.get("tparams", {}):
			np[tk] = tr(n.tparams[tk])
		p[k] = t(n.key, np)
	return t(ev.key, p)


func _realm_text(d: Disciple) -> String:
	var r: Dictionary = sim.realm_label(d).realm
	return t(r.key, r.params)


func _activity_text(d: Disciple, short: bool) -> String:
	if d.is_away():
		return tr("UI_WEAPON_ON_TRIP") if d.errand.get("kind", "") == "weapon_shop" else t("UI_AWAY")
	if d.injured_days > 0 and not short:
		return t("UI_INJURED", {"n": d.injured_days})
	var a: Dictionary = sim.data.activities[d.activity]
	return tr(a.short_key if short else a.name_key)


func _job_text(d: Disciple) -> String:
	return tr(sim.data.jobs[d.job].name_key) if d.job != "" else tr("UI_NO_JOB")




# ───────────────────────── 介面建構 ─────────────────────────

func _build_ui() -> void:
	_build_map()
	_build_hud()
	_build_dock()
	_build_sheet()
	_build_card()
	_build_toast()
	_build_event_panel()
	_duel_view = DuelView.new()
	_duel_view.font = _font
	_duel_view.style_button = _style_button
	_duel_view.on_over = _on_duel_over
	_duel_view.on_close = _on_duel_close
	add_child(_duel_view)


## 地圖鋪滿全畫面，空白處用草地貼圖補滿。
func _build_map() -> void:
	_map_holder = Control.new()
	_map_holder.clip_contents = true
	_map_holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	_map_holder.mouse_filter = Control.MOUSE_FILTER_STOP
	_map_holder.gui_input.connect(_on_map_input)
	_map_holder.resized.connect(_layout_map)
	add_child(_map_holder)

	var grass_tex := ArtLibrary.tile("grass", 0)
	if grass_tex != null:
		var grass := TextureRect.new()
		grass.texture = grass_tex
		grass.stretch_mode = TextureRect.STRETCH_TILE
		grass.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		grass.set_anchors_preset(Control.PRESET_FULL_RECT)
		grass.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_map_holder.add_child(grass)
	else:
		var bg := ColorRect.new()
		bg.color = Color("#7f9f64")
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_map_holder.add_child(bg)

	_map = SectMap.new()
	_map.scale = Vector2(_zoom, _zoom)
	_map.label_font = _font
	_map.placeholder_text = func(loc: String) -> String:
		var lv := sim.building_level(loc)
		var nm := _plot_display_name(loc)
		return nm if lv <= 0 else t("BLD_LV_LABEL", {"name": nm, "lv": tr(sim.data.buildings.level_keys[lv])})
	_map.y_sort_enabled = true  # 弟子依 y 座標前後遮擋
	_map.setup(sim.data.map)
	_map_holder.add_child(_map)

	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_overlay.draw.connect(_draw_overlay)
	_map_holder.add_child(_overlay)
	_layout_map()


## 地圖放在 HUD 與底部按鈕之間置中。
func _layout_map() -> void:
	if _map == null:
		return
	if not _pan_ready and _map_holder.size.x > 0.0:
		# 一開始把議事大廳附近放在畫面上方中間
		var hall: Array = sim.data.map.locations.hall.rect
		var focus := Vector2((hall[0] + hall[2] / 2.0) * 16.0, (hall[1] + 6.0) * 16.0) * _zoom
		_pan = Vector2(_map_holder.size.x / 2.0, HUD_H + (_map_holder.size.y - HUD_H - DOCK_H) / 2.0) - focus
		_pan_ready = true
	_apply_camera()


## 地圖縮放的下限：至少塞滿畫面寬度。
func _zoom_min() -> float:
	var w := _map.map_size_px().x
	return maxf(_map_holder.size.x / w, 0.6) if w > 0.0 else 1.0


## 把拖曳位置限制在地圖範圍內，套用到地圖節點。
func _apply_camera() -> void:
	if _overlay != null:
		_overlay.queue_redraw()
	var size_px := _map.map_size_px() * _zoom
	var view := _map_holder.size
	var top := HUD_H - 40.0          # 上方留一點，讓豪華大殿的屋頂露出來
	var bottom := view.y - DOCK_H - 30.0
	if size_px.x <= view.x:
		_pan.x = (view.x - size_px.x) / 2.0
	else:
		_pan.x = clampf(_pan.x, view.x - size_px.x, 0.0)
	if size_px.y <= bottom - top:
		_pan.y = top + (bottom - top - size_px.y) / 2.0
	else:
		_pan.y = clampf(_pan.y, bottom - size_px.y, top)
	_map.scale = Vector2(_zoom, _zoom)
	_map_base = _pan.floor()
	_map.position = _map_base
	DiscipleSprite.text_scale = 1.0 / _zoom


## 以畫面上某一點為中心縮放。
func _zoom_at(screen_pos: Vector2, new_zoom: float) -> void:
	new_zoom = clampf(new_zoom, _zoom_min(), ZOOM_MAX)
	var map_pt := (screen_pos - _pan) / _zoom
	_zoom = new_zoom
	_pan = screen_pos - map_pt * _zoom
	_apply_camera()


## 上方浮動 HUD：靈石、日期與正魔傾向、時間速度。
func _build_hud() -> void:
	var hud := HBoxContainer.new()
	hud.set_anchors_preset(Control.PRESET_TOP_WIDE)
	hud.offset_left = 8
	hud.offset_right = -8
	hud.offset_top = 8
	hud.add_theme_constant_override("separation", 6)
	add_child(hud)

	var stones := _pill()
	stones.custom_minimum_size.x = 104
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 4)
	stones.add_child(srow)
	srow.add_child(_icon("res_stone", 22))
	_stones_label = _label("", C_INK, 18)
	srow.add_child(_stones_label)
	srow.add_child(_icon("res_faith", 20))
	_faith_label = _label("", Color("#9a5a2a"), 15)
	srow.add_child(_faith_label)
	hud.add_child(stones)

	var date := _pill()
	_date_label = _label("", C_INK, 13)
	_date_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	date.add_child(_date_label)
	date.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hud.add_child(date)

	# 時間速度：一顆按鈕循環切換 停 → 1x → 2x → 4x
	var sp := Button.new()
	sp.focus_mode = Control.FOCUS_NONE
	sp.custom_minimum_size = Vector2(52, 36)
	sp.add_theme_font_size_override("font_size", 15)
	_style_button(sp, "btn_yellow", "btn_yellow")
	sp.pressed.connect(func() -> void: _set_speed((speed + 1) % SPEEDS.size()))
	hud.add_child(sp)
	_speed_buttons.append(sp)
	_set_speed(speed)

	# 資源列下方的紅色警示條（平常隱藏），點了打開上級宗門面板
	_warn_btn = Button.new()
	_warn_btn.focus_mode = Control.FOCUS_NONE
	_warn_btn.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_warn_btn.offset_left = -140
	_warn_btn.offset_right = 140
	_warn_btn.offset_top = 54
	_warn_btn.offset_bottom = 82
	_warn_btn.add_theme_font_size_override("font_size", 13)
	for st in ["normal", "hover", "pressed", "focus"]:
		_warn_btn.add_theme_stylebox_override(st, _flat(Color(0.72, 0.26, 0.18, 0.93), 12))
	for c in ["font_color", "font_hover_color", "font_pressed_color"]:
		_warn_btn.add_theme_color_override(c, Color.WHITE)
	_warn_btn.visible = false
	_warn_btn.pressed.connect(_show_overlord_panel)
	add_child(_warn_btn)


## 底部：最新一句日誌＋兩顆大按鈕。
func _build_dock() -> void:
	_ticker = PanelContainer.new()
	_ticker.add_theme_stylebox_override("panel", _styles.ticker)
	_ticker.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_ticker.offset_left = 10
	_ticker.offset_right = -10
	_ticker.offset_bottom = -DOCK_H - 2
	_ticker.offset_top = -DOCK_H - 46
	_ticker.mouse_filter = Control.MOUSE_FILTER_STOP
	_ticker.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed:
			_set_tab(1))
	add_child(_ticker)
	_ticker_label = _label("", C_INK, 13)
	_ticker_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ticker_label.max_lines_visible = 2
	_ticker_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_ticker.add_child(_ticker_label)

	var dock := HBoxContainer.new()
	dock.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	dock.offset_left = 10
	dock.offset_right = -10
	dock.offset_top = -DOCK_H + 6
	dock.offset_bottom = -10
	dock.add_theme_constant_override("separation", 6)
	add_child(dock)
	# [文字, 樣式, 圖示, 對應的面板分頁]
	var defs := [["UI_TAB_DISCIPLES", "btn_green", "dock_disciples", 0], ["UI_TAB_BUSINESS", "btn_green", "", 3], ["UI_TAB_LOG", "btn_yellow", "dock_log", 1]]
	for i in defs.size():
		var b := Button.new()
		b.text = tr(defs[i][0])
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 16)
		_style_button(b, defs[i][1], defs[i][1])
		var ic: Variant = ArtLibrary.get_art("icons", defs[i][2])
		if ic != null:
			b.icon = ic.texture
			b.expand_icon = false
			b.add_theme_constant_override("icon_max_width", 28)
		var tab_i: int = defs[i][3]
		b.pressed.connect(func() -> void: _set_tab(-1 if _tab == tab_i else tab_i))
		dock.add_child(b)
		_dock_buttons.append(b)
	var gear := Button.new()
	gear.text = tr("UI_TAB_SETTINGS")
	gear.focus_mode = Control.FOCUS_NONE
	gear.custom_minimum_size = Vector2(56, 0)
	gear.add_theme_font_size_override("font_size", 15)
	_style_button(gear, "btn_yellow", "btn_yellow")
	gear.pressed.connect(func() -> void: _set_tab(-1 if _tab == 2 else 2))
	dock.add_child(gear)


## 從下方拉出的卷軸面板：弟子名冊或日誌。
func _build_sheet() -> void:
	_sheet = PanelContainer.new()
	_sheet.add_theme_stylebox_override("panel", _styles.scroll)
	_sheet.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_sheet.offset_left = 6
	_sheet.offset_right = -6
	_sheet.offset_bottom = -DOCK_H + 2
	_sheet.visible = false
	add_child(_sheet)
	resized.connect(_layout_sheet)
	_layout_sheet()

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_sheet.add_child(box)
	var head := HBoxContainer.new()
	box.add_child(head)
	_sheet_title = _label("", C_INK, 20)
	_sheet_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_sheet_title)
	head.add_child(_close_button(func() -> void: _set_tab(-1)))

	_list_scroll = ScrollContainer.new()
	_list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(_list_scroll)
	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 6)
	_list_scroll.add_child(_list_box)
	var mrow := _card_button(_master_title(), "btn_red", _open_master)
	mrow.set_meta("master", true)
	mrow.custom_minimum_size = Vector2(0, 40)
	mrow.add_theme_font_size_override("font_size", 16)
	_list_box.add_child(mrow)
	for d in sim.disciples:
		_list_box.add_child(_make_row(d))

	_log_view = RichTextLabel.new()
	_log_view.bbcode_enabled = true
	_log_view.scroll_following = true
	_log_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_view.add_theme_font_size_override("normal_font_size", 14)
	_log_view.add_theme_constant_override("line_separation", 4)
	box.add_child(_log_view)
	_biz_scroll = ScrollContainer.new()
	_biz_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_biz_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(_biz_scroll)
	_biz_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	_biz_box = VBoxContainer.new()
	_biz_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_biz_box.add_theme_constant_override("separation", 6)
	_biz_scroll.add_child(_biz_box)

	_settings_view = VBoxContainer.new()
	_settings_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_settings_view.add_theme_constant_override("separation", 12)
	box.add_child(_settings_view)
	var names_toggle := CheckButton.new()
	names_toggle.text = tr("UI_SHOW_NAMES")
	names_toggle.button_pressed = Settings.get_value("show_names")
	names_toggle.focus_mode = Control.FOCUS_NONE
	names_toggle.add_theme_font_size_override("font_size", 17)
	names_toggle.add_theme_color_override("font_color", C_INK)
	names_toggle.add_theme_color_override("font_pressed_color", C_INK)
	names_toggle.add_theme_color_override("font_hover_color", C_INK)
	names_toggle.add_theme_color_override("font_hover_pressed_color", C_INK)
	names_toggle.toggled.connect(_on_show_names)
	_settings_view.add_child(names_toggle)
	var tips_toggle := CheckButton.new()
	tips_toggle.text = tr("UI_SHOW_TIPS")
	tips_toggle.button_pressed = Settings.get_value("show_tips")
	tips_toggle.focus_mode = Control.FOCUS_NONE
	tips_toggle.add_theme_font_size_override("font_size", 17)
	for c in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]:
		tips_toggle.add_theme_color_override(c, C_INK)
	tips_toggle.toggled.connect(func(on: bool) -> void: Settings.set_value("show_tips", on))
	_settings_view.add_child(tips_toggle)
	var reset_tips := _card_button(tr("UI_RESET_TIPS"), "btn_yellow", func() -> void:
		Settings.set_value("tips_seen", [])
		_show_toast(tr("UI_TIPS_RESET_DONE")))
	reset_tips.custom_minimum_size = Vector2(0, 40)
	_settings_view.add_child(reset_tips)
	var gm_btn := _card_button(tr("UI_GM_DUEL"), "btn_yellow", func() -> void:
		_set_tab(-1)
		_show_gm_duel_setup(false)
	)
	gm_btn.custom_minimum_size = Vector2(0, 44)
	_settings_view.add_child(gm_btn)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_settings_view.add_child(spacer)
	_restart_btn = Button.new()
	_restart_btn.text = tr("UI_RESTART")
	_restart_btn.focus_mode = Control.FOCUS_NONE
	_restart_btn.flat = true
	_restart_btn.add_theme_font_size_override("font_size", 13)
	_restart_btn.add_theme_color_override("font_color", C_MUTED)
	_restart_btn.add_theme_color_override("font_hover_color", C_RED)
	_restart_btn.pressed.connect(_on_restart_pressed)
	_settings_view.add_child(_restart_btn)


## 名冊的一行：頭像、名字與職司、正在做什麼、心情。
func _make_row(d: Disciple) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 56)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_stylebox_override("normal", _styles.row)
	b.add_theme_stylebox_override("hover", _styles.row_hover)
	b.add_theme_stylebox_override("pressed", _styles.row_hover)
	b.pressed.connect(_select.bind(d.id))
	b.set_meta("id", d.id)
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 6
	row.offset_right = -10
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)
	var av := _avatar(ArtLibrary.member_skin(d), 46, ArtLibrary.member_portrait_parts(d))
	av.name = "Avatar"
	av.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(av)
	var names := VBoxContainer.new()
	names.add_theme_constant_override("separation", 0)
	names.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	names.custom_minimum_size.x = 92
	row.add_child(names)
	var n := _label(d.name, C_INK, 16)
	n.name = "Name"
	n.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	n.clip_text = true
	n.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	names.add_child(n)
	var j := _label("", C_MUTED, 12)
	j.name = "Job"
	names.add_child(j)
	var doing := HBoxContainer.new()
	doing.name = "Doing"
	doing.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	doing.add_theme_constant_override("separation", 4)
	row.add_child(doing)
	var mood := ProgressBar.new()
	mood.name = "Mood"
	mood.show_percentage = false
	mood.custom_minimum_size = Vector2(44, 8)
	mood.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(mood)
	return b


func _build_card() -> void:
	_dim = ColorRect.new()
	_dim.color = C_SHADE
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.visible = false
	_dim.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed:
			_select(-1))
	add_child(_dim)
	_card = PanelContainer.new()
	_card.add_theme_stylebox_override("panel", _styles.scroll)
	_card.visible = false
	_card.custom_minimum_size = Vector2(330, 0)
	add_child(_card)
	_card_box = VBoxContainer.new()
	_card_box.add_theme_constant_override("separation", 7)
	_card.add_child(_card_box)


func _build_toast() -> void:
	_toast = PanelContainer.new()
	_toast.add_theme_stylebox_override("panel", _styles.scroll)
	_toast.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_toast.offset_left = 20
	_toast.offset_right = -20
	_toast.offset_top = HUD_H + 4
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.visible = false
	add_child(_toast)
	_toast_label = _label("", C_INK, 15)
	_toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.add_child(_toast_label)


# ───────────────────────── 更新顯示 ─────────────────────────

func _refresh_all() -> void:
	if _overlay != null:
		_overlay.queue_redraw()
	_stones_label.text = str(sim.stones)
	_faith_label.text = str(int(sim.faith))
	_stones_label.add_theme_color_override("font_color", C_RED if sim.stones < 0 else C_INK)
	var a := sim.sect_alignment()
	var akey := "ALIGN_RIGHTEOUS" if a >= 25 else ("ALIGN_DEMONIC" if a <= -25 else "ALIGN_NEUTRAL")
	_date_label.text = "%s · %s" % [t("UI_DATE", {"y": sim.year, "m": sim.month, "d": sim.day}), tr(akey)]
	_refresh_warning()
	_check_tips()
	for b in _list_box.get_children():
		if b.has_meta("master"):
			b.text = _master_title()
			continue
		var d := sim.get_disciple(b.get_meta("id"))
		var row: HBoxContainer = b.get_child(0)
		var name_label := row.find_child("Name", true, false) as Label
		name_label.text = d.name
		b.tooltip_text = d.name
		var skin := ArtLibrary.member_skin(d)
		var display_parts := ArtLibrary.member_portrait_parts(d)
		var appearance_key := [skin, display_parts]
		if b.get_meta("skin", []) != appearance_key:
			b.set_meta("skin", appearance_key.duplicate(true))
			var old_av := row.get_node_or_null("Avatar")
			if old_av != null:
				row.remove_child(old_av)
				old_av.queue_free()
			var av := _avatar(skin, 46, display_parts)
			av.name = "Avatar"
			av.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(av)
			row.move_child(av, 0)
		(row.find_child("Job", true, false) as Label).text = "%s · %s" % [_job_text(d), _realm_text(d)]
		var doing := row.get_node("Doing") as HBoxContainer
		for c in doing.get_children():
			doing.remove_child(c)
			c.queue_free()
		var lazy := d.activity != "work" and d.job != "" and not d.is_away()
		var ic: Variant = ArtLibrary.status_icon(d.activity) if lazy else null
		if ic != null:
			doing.add_child(_icon_tex(ic.texture, 22))
		var l := _label(_activity_text(d, lazy), C_RED if lazy else C_JADE, 14)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.clip_text = true
		doing.add_child(l)
		(row.get_node("Mood") as ProgressBar).value = d.mood
	_map.set_buildings(sim.levels, String(sim.construction.get("loc", "")), sim.plot_types)
	if _tab == 3:
		_refresh_business()
	if _card.visible:
		_refresh_card()


func _append_log(ev: Dictionary) -> void:
	var text := render_event(ev)
	_log_view.push_color(Color("#a08a68"))
	_log_view.add_text("%d/%d  " % [ev.m, ev.d])
	_log_view.pop()
	var highlight: bool = String(ev.key).begins_with("LOG_MONTH") or ev.key == "LOG_UNPAID"
	if highlight:
		_log_view.push_color(Color("#b8432f"))
	_log_view.add_text(text + "\n")
	if highlight:
		_log_view.pop()
	_ticker_label.text = text


func _show_month_toast(ev: Dictionary) -> void:
	var text := t("UI_MONTH_TOAST", {"income": ev.income, "cost": ev.cost, "stones": ev.stones})
	if ev.unpaid:
		text += "\n" + tr("UI_UNPAID")
	_toast_label.text = text
	_toast.visible = true
	_toast.modulate.a = 1.0
	_toast_time = 3.5


func _show_toast(text: String) -> void:
	_toast_label.text = text
	_toast.visible = true
	_toast.modulate.a = 1.0
	_toast_time = 3.0


func _set_speed(i: int) -> void:
	speed = i
	for b in _speed_buttons:
		b.text = tr("UI_PAUSE") if SPEEDS[i] == 0 else "%dx" % SPEEDS[i]
		_style_button(b, "btn_red" if SPEEDS[i] == 0 else "btn_yellow", "btn_yellow")
		b.add_theme_color_override("font_color", C_PAPER if SPEEDS[i] == 0 else C_INK)


func _layout_sheet() -> void:
	var top_in_view := clampf(size.y - DOCK_H - SHEET_H, 8.0, maxf(8.0, size.y - DOCK_H - 84.0))
	_sheet.offset_top = top_in_view - size.y


## i = -1 收起面板；0 = 弟子名冊；1 = 日誌。
func _set_tab(i: int) -> void:
	_tab = i
	_sheet.visible = i >= 0
	_ticker.visible = i < 0
	if i < 0:
		return
	_sheet_title.text = tr(["UI_TAB_DISCIPLES", "UI_TAB_LOG", "UI_TAB_SETTINGS", "UI_TAB_BUSINESS"][i])
	_list_scroll.visible = i == 0
	_log_view.visible = i == 1
	_settings_view.visible = i == 2
	_biz_scroll.visible = i == 3
	if i == 3:
		_biz_sig = ""
		_refresh_business()
		_tip("business")
	_restart_armed = false
	_restart_btn.text = tr("UI_RESTART")


# ───────────────────────── 角色卡 ─────────────────────────

func _select(disciple_id: int) -> void:
	if _overlay != null:
		_overlay.queue_redraw()
	_selected_id = disciple_id
	_master_open = false
	for id in _sprites:
		var sp: DiscipleSprite = _sprites[id]
		if sp.highlight != (id == disciple_id):
			sp.highlight = id == disciple_id
			sp.queue_redraw()
	_selected_building = ""
	_card.visible = disciple_id >= 0
	_dim.visible = _card.visible
	if _card.visible:
		_refresh_card()


func _select_building(loc: String) -> void:
	_selected_id = -1
	_master_open = false
	_selected_building = loc
	_card.visible = true
	_dim.visible = true
	_refresh_card()


func _refresh_card() -> void:
	if _master_open:
		_refresh_master_card()
		return
	if _selected_building != "":
		_refresh_building_card()
		return
	var d := sim.get_disciple(_selected_id)
	if d == null:
		_select(-1)
		return
	for c in _card_box.get_children():
		_card_box.remove_child(c)
		c.queue_free()

	# 頭像＋名字＋境界
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	head.add_child(_avatar(ArtLibrary.member_skin(d), 68, ArtLibrary.member_portrait_parts(d)))
	var nb := VBoxContainer.new()
	nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nb.add_theme_constant_override("separation", 2)
	nb.add_child(_character_name_label(d.name, 24))
	nb.add_child(_label("%s · %s" % [_realm_text(d), _job_text(d)], C_JADE, 14))
	var traits: Array[String] = []
	for tr_id in d.traits:
		traits.append(tr(sim.data.traits[tr_id].name_key))
	var trait_line := "、".join(traits)
	if d.id == sim.enforcer_id:
		var st: String = sim.data.economy.enforcer.styles[sim.enforcer_style(d)].name_key
		trait_line += "　" + t("UI_ELDER_STYLE", {"s": tr(st)})
	nb.add_child(_label(trait_line, C_MUTED, 13))
	head.add_child(nb)
	head.add_child(_character_card_actions(d.id))
	_card_box.add_child(head)
	if d.spy != "" and d.spy_known:
		var side := tr(SpyRules.side_key(d))
		_card_box.add_child(_label(t("UI_SPY_TURNED_TAG" if d.spy_turned else "UI_SPY_TAG", {"side": side}), C_JADE if d.spy_turned else C_RED, 14))
	# 工務／傳功／外務長老：職位、作風、效果倍率
	var post := sim.elder_post_of(d)
	if post != "" and post != "enforcer":
		_card_box.add_child(_label(_elder_line(post, d), C_JADE, 14))
		if not ElderRules.on_duty(sim, post):
			_card_box.add_child(_label(tr("UI_ELDER_OFF_DUTY"), C_RED, 13))

	# 正在做什麼
	var doing := HBoxContainer.new()
	doing.add_theme_constant_override("separation", 6)
	var lazy := d.activity != "work" and not d.is_away()
	var ic: Variant = ArtLibrary.status_icon(d.activity) if lazy else null
	if ic != null:
		doing.add_child(_icon_tex(ic.texture, 26))
	doing.add_child(_label(t("UI_DOING", {"a": _activity_text(d, false)}), C_RED if lazy else C_JADE, 16))
	_card_box.add_child(doing)
	if d.job != "" and not sim._job_location_ready(d.job):
		_card_box.add_child(_label(tr(sim.data.map.locations[sim.data.jobs[d.job].location].name_key) + "：" + tr("BLD_NOT_BUILT"), C_RED, 13))

	# 數值
	_card_box.add_child(_bar_row(tr("UI_MOOD"), d.mood, C_JADE))
	_card_box.add_child(_bar_row(tr("UI_LOYALTY"), d.loyalty, Color("#c08a3e")))
	var thr := sim.breakthrough_threshold(d)
	_card_box.add_child(_bar_row(tr("UI_CULT").split(" ")[0], 100.0 * d.cultivation / thr, Color("#5b7fb5"), "%d/%d" % [int(d.cultivation), int(thr)]))
	_card_box.add_child(_label("%s %d　%s %d　%s %s" % [
		tr("UI_ROOT"), d.root, tr("UI_COMP"), d.comprehension, tr("UI_ALIGN"), tr(d.alignment_key())], C_MUTED, 13))
	var amb: String = sim.data.talents.ambitions[d.ambition].name_key if d.ambition != "" else "UI_NO_JOB"
	_card_box.add_child(_label(t("UI_STAT_LINE", {"con": d.constitution, "el": tr(sim.data.talents.elements[d.element].name_key), "amb": tr(amb)}), C_MUTED, 13))
	var sk: Array = d.skills.keys()
	sk.sort_custom(func(a: String, b: String) -> bool: return d.skill(a) > d.skill(b))
	var sk_text: Array = []
	for k in sk.slice(0, 3):
		sk_text.append("%s %d" % [tr(sim.data.talents.skills[k].name_key), int(d.skill(k))])
	if not sk_text.is_empty():
		_card_box.add_child(_label(t("UI_SKILL_LINE", {"list": "・".join(sk_text)}), C_MUTED, 13))
	var trow := HBoxContainer.new()
	var tlabel := _label(t("UI_TECH_ACTIVE_COUNT", {"n": sim.active_techniques(d).size()}), Color("#5b4fa0"), 13)
	tlabel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	trow.add_child(tlabel)
	var tb := Button.new()
	tb.text = tr("UI_TECH_MANAGE")
	tb.focus_mode = Control.FOCUS_NONE
	tb.custom_minimum_size = Vector2(64, 28)
	tb.add_theme_font_size_override("font_size", 12)
	_style_button(tb, "btn_yellow", "btn_yellow")
	tb.pressed.connect(_show_tech_picker.bind(d.id))
	trow.add_child(tb)
	_card_box.add_child(trow)
	_card_box.add_child(_weapon_card_row(d))
	var grudges := sim.grievance_rows(d.id)
	var grievance_button := _card_button(t("UI_GRIEVANCE_PERSON", {"n": grudges.size()}),
		"btn_red" if not grudges.is_empty() else "btn_yellow", _show_grievances.bind(d.id))
	grievance_button.custom_minimum_size.y = 29
	_card_box.add_child(grievance_button)

	# 職司
	_card_box.add_child(_label(tr("UI_JOB"), C_INK, 15))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 5)
	grid.add_theme_constant_override("v_separation", 5)
	var job_ids: Array = GameData.entries(sim.data.jobs).filter(func(j: String) -> bool: return not sim.data.jobs[j].get("elder", false))
	job_ids.append("")
	for job_id in job_ids:
		var b := Button.new()
		b.text = tr(sim.data.jobs[job_id].name_key) if job_id != "" else tr("UI_NO_JOB")
		b.toggle_mode = true
		b.button_pressed = d.job == job_id
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(96, 30)
		if job_id != "" and not sim._job_location_ready(job_id):
			b.modulate = Color(1, 1, 1, 0.5)  # 還沒蓋上班的地方
		b.add_theme_font_size_override("font_size", 14)
		_style_button(b, "btn_yellow", "btn_green")
		b.add_theme_color_override("font_pressed_color", Color.WHITE)
		b.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
		b.add_theme_constant_override("outline_size", 0)
		b.pressed.connect(_on_assign.bind(d.id, job_id))
		grid.add_child(b)
	_card_box.add_child(grid)

	# 執法長老：門規罰法（全宗通用）
	if d.id == sim.enforcer_id:
		_card_box.add_child(_label(tr("UI_RULES"), C_INK, 15))
		var rules := GridContainer.new()
		rules.columns = 2
		rules.add_theme_constant_override("h_separation", 5)
		rules.add_theme_constant_override("v_separation", 5)
		var puns: Dictionary = sim.data.economy.enforcer.punishments
		for pid in GameData.entries(puns):
			var pb := Button.new()
			pb.text = tr(puns[pid].name_key)
			pb.toggle_mode = true
			pb.button_pressed = sim.punishment == pid
			pb.focus_mode = Control.FOCUS_NONE
			pb.custom_minimum_size = Vector2(146, 36)
			pb.add_theme_font_size_override("font_size", 14)
			_style_button(pb, "btn_yellow", "btn_green")
			pb.add_theme_color_override("font_pressed_color", Color.WHITE)
			pb.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
			pb.pressed.connect(_on_punishment.bind(pid))
			rules.add_child(pb)
		_card_box.add_child(rules)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 6)
	if d.id != sim.enforcer_id:
		var watch := Button.new()
		watch.focus_mode = Control.FOCUS_NONE
		watch.custom_minimum_size = Vector2(0, 44)
		watch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		watch.add_theme_font_size_override("font_size", 17)
		_style_button(watch, "btn_red", "btn_red")
		watch.add_theme_color_override("font_color", C_PAPER)
		watch.add_theme_color_override("font_disabled_color", Color(C_PAPER, 0.7))
		if d.watched_days > 0:
			watch.text = t("UI_WATCHING", {"n": d.watched_days})
			watch.disabled = true
		else:
			watch.text = tr("UI_WATCH")
			watch.disabled = d.is_away()
		watch.pressed.connect(_on_watch.bind(d.id))
		actions.add_child(watch)
	var elder := Button.new()
	elder.focus_mode = Control.FOCUS_NONE
	elder.custom_minimum_size = Vector2(0, 44)
	elder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	elder.add_theme_font_size_override("font_size", 15)
	var held := sim.elder_post_of(d)
	var is_elder := held != ""
	if held == "enforcer":
		elder.text = tr("UI_DISMISS_ENFORCER")
	elif is_elder:
		elder.text = tr("UI_ELDER_UNDO") + tr(sim.data.elders.posts[held].name_key)
	else:
		elder.text = tr("UI_APPOINT_ELDER")
	_style_button(elder, "btn_yellow" if is_elder else "btn_green", "btn_green")
	if not is_elder:
		elder.add_theme_color_override("font_color", Color.WHITE)
		elder.add_theme_color_override("font_hover_color", Color.WHITE)
	elder.pressed.connect(func() -> void:
		if held == "enforcer":
			_on_appoint(d.id)
		elif is_elder:
			_on_appoint_elder(held, d.id)
		else:
			_show_elder_picker(d.id))
	actions.add_child(elder)
	_card_box.add_child(actions)

	_card.size = Vector2.ZERO
	_card.reset_size()
	_card.position = ((size - _card.size) / 2.0).floor()
	_card.position.y = maxf(_card.position.y - 20.0, HUD_H)


# ───────────────────────── 事件卡 ─────────────────────────

func _build_event_panel() -> void:
	_event_dim = ColorRect.new()
	_event_dim.color = Color(0.1, 0.06, 0.03, 0.55)
	_event_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_event_dim.mouse_filter = Control.MOUSE_FILTER_STOP  # 擋住後面的點擊，一定要選
	_event_dim.visible = false
	add_child(_event_dim)
	_event_panel = PanelContainer.new()
	_event_panel.add_theme_stylebox_override("panel", _styles.scroll)
	_event_panel.custom_minimum_size = Vector2(330, 0)
	_event_panel.visible = false
	add_child(_event_panel)
	_event_box = VBoxContainer.new()
	_event_box.add_theme_constant_override("separation", 8)
	_event_panel.add_child(_event_box)


func _card_text(key: String) -> String:
	var p := sim.card_params()
	var tp := sim.card_tparams()
	for k in tp:
		p[k] = tr(tp[k])
	return t(key, p)


func _clear_event_box() -> void:
	_event_panel.custom_minimum_size.x = 330
	_event_panel.set_meta("business_popup", false)
	for c in _event_box.get_children():
		_event_box.remove_child(c)
		c.queue_free()


func _wrap_label(text: String, color: Color, font_size: int) -> Label:
	var l := _label(text, color, font_size)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 290
	return l


func _show_event_card() -> void:
	if sim.pending_card.is_empty():
		return
	_tip("event_card")  # 排隊，等這張卡關掉再出現
	_select(-1)
	_set_tab(-1)
	var card: Dictionary = sim.data.stories.events[sim.pending_card.id]
	_clear_event_box()
	_add_event_art(sim.pending_card.id)
	_event_box.add_child(_label(tr(card.title), C_RED, 22))
	_event_box.add_child(_wrap_label(_card_text(card.body), C_INK, 16))
	if sim.pending_card.has("cand"):
		_event_box.add_child(_candidate_box(sim.pending_card.cand))
	for i in card.options.size():
		var o: Dictionary = card.options[i]
		var b := Button.new()
		var text := _card_text(o.text)
		var opt_cost := sim.card_option_cost(i)
		if opt_cost > 0:
			text += t("UI_COST", {"s": opt_cost})
		if o.has("need_stock"):
			text += tr("UI_NEED_STOCK")
		b.text = text
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.custom_minimum_size = Vector2(290, 42)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 15)
		_style_button(b, "btn_yellow", "btn_yellow")
		b.disabled = not sim.card_option_ok(i)
		b.pressed.connect(_on_card_option.bind(i))
		_event_box.add_child(b)
	_place_event_panel()


## 事件卡最上面的橫幅插圖（art.json 的 events 群組有登記才放）。
func _add_event_art(event_id: String) -> void:
	var art: Variant = ArtLibrary.get_art("events", event_id)
	if art == null:
		return
	var pic := TextureRect.new()
	pic.texture = art.texture
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic.custom_minimum_size = Vector2(290, 145)
	_event_box.add_child(pic)


func _on_card_option(i: int) -> void:
	var card_id: String = sim.pending_card.id
	var before := sim.history.size()
	var tournament_was_empty := sim.tournament.is_empty()
	var res := sim.resolve_card(i)
	_tournament_after_card = tournament_was_empty and not sim.tournament.is_empty()
	for j in range(before, sim.history.size()):
		_append_log(sim.history[j])
	_autosave()
	# 換成結果畫面（這時 pending_card 已清掉，參數用剛剛那張的）
	var last: Dictionary = sim.history[-1]
	_clear_event_box()
	_add_event_art(card_id)
	_event_box.add_child(_label(tr(last.tparams.title), C_RED, 22))
	_event_box.add_child(_wrap_label(t(last.nested.result.key, last.nested.result.params.merged(_tr_dict(last.nested.result.get("tparams", {})))), C_INK, 16))
	var ok := Button.new()
	ok.text = tr("UI_CARD_OK")
	ok.custom_minimum_size = Vector2(290, 44)
	ok.focus_mode = Control.FOCUS_NONE
	ok.add_theme_font_size_override("font_size", 17)
	_style_button(ok, "btn_green", "btn_green")
	ok.add_theme_color_override("font_color", Color.WHITE)
	ok.add_theme_color_override("font_hover_color", Color.WHITE)
	ok.pressed.connect(_close_event_card)
	_event_box.add_child(ok)
	_place_event_panel()
	_sync_disciples()
	_move_sprites()
	_refresh_all()


## 候選人資料：外觀、名字、個性、靈根、悟性、正魔。
func _candidate_box(c: Dictionary, text_w: float = 230.0) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var skin := ArtLibrary.skin_for_job(String(sim.data.economy.recruit.new_job), int(c.look) if int(c.get("look", -1)) >= 0 else int(c.id))
	row.add_child(_avatar(skin, 46, c.get("appearance", {})))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	col.add_child(_label(String(c.name), C_INK, 17))
	var traits: Array = []
	for tid in c.traits:
		traits.append(tr(sim.data.traits[tid].name_key))
	var root := int(c.root)
	var grade := "GRADE_HIGH" if root >= 75 else ("GRADE_MID" if root >= 45 else "GRADE_LOW")
	var probe := Disciple.new()
	probe.alignment = int(c.alignment)
	var line := _label(t("UI_CAND_LINE", {"traits": "、".join(traits), "root": root, "grade": tr(grade), "comp": int(c.comprehension), "align": tr(probe.alignment_key())}), C_MUTED, 13)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.custom_minimum_size.x = text_w
	col.add_child(line)
	row.add_child(col)
	return row


## 收徒大會：列出候選人，一個一個收；按散會結束。
func _show_fair() -> void:
	_select(-1)
	_set_tab(-1)
	_clear_event_box()
	_event_box.add_child(_label(tr("UI_FAIR_TITLE"), C_RED, 22))
	_event_box.add_child(_label(t("UI_FAIR_HINT", {"n": sim.capacity() - sim.disciples.size()}), C_MUTED, 14))
	for i in sim.fair_candidates.size():
		var c: Dictionary = sim.fair_candidates[i]
		var row := HBoxContainer.new()
		var box := _candidate_box(c, 170.0)
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(box)
		var b := Button.new()
		b.text = tr("UI_FAIR_PICK")
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(60, 40)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_style_button(b, "btn_green", "btn_green")
		b.add_theme_color_override("font_color", Color.WHITE)
		b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.5))
		b.disabled = not sim.has_room()
		b.pressed.connect(_on_fair_pick.bind(i))
		row.add_child(b)
		_event_box.add_child(row)
	var done := Button.new()
	done.text = tr("UI_FAIR_DONE")
	done.focus_mode = Control.FOCUS_NONE
	done.custom_minimum_size = Vector2(290, 42)
	_style_button(done, "btn_yellow", "btn_yellow")
	done.pressed.connect(_on_fair_done)
	_event_box.add_child(done)
	_place_event_panel()


func _on_fair_pick(i: int) -> void:
	_run_command(func() -> void: sim.fair_pick(i))
	_sync_disciples()
	_move_sprites()
	if sim.fair_candidates.is_empty():
		_on_fair_done()
	else:
		_show_fair()


func _on_fair_done() -> void:
	sim.fair_close()
	_autosave()
	_close_event_card()


func _on_hold_fair() -> void:
	_run_command(func() -> void: sim.hold_fair())
	if not sim.fair_candidates.is_empty():
		_show_fair()


func _tr_dict(d: Dictionary) -> Dictionary:
	var out := {}
	for k in d:
		out[k] = tr(d[k])
	return out


func _hide_event_panel() -> void:
	_event_panel.visible = false
	_event_dim.visible = false


func _close_event_card() -> void:
	_hide_event_panel()
	if _flush_tips():
		return
	if sim.war_ready():
		_show_war_prep()
		return
	# 事件卡選了「上演武場」
	if not sim.pending_duel.is_empty():
		var pd: Dictionary = sim.pending_duel
		sim.pending_duel = {}
		var duel := sim.start_duel(int(pd.a), int(pd.b), "spar", 0, 0, true)
		if duel == null:
			var why := sim.duel_block_reason(sim.get_disciple(int(pd.a)), sim.get_disciple(int(pd.b)), "spar", true)
			_show_toast(t("UI_DUEL_FAILED", {"why": tr(why)}))
		else:
			_open_duel(duel)
			return
	if _poll_grievances():
		return
	if _tournament_after_card:
		_tournament_after_card = false
		_show_tournament()


func _place_event_panel() -> void:
	_event_dim.visible = true
	_event_panel.visible = true
	_event_panel.size = Vector2.ZERO
	_event_panel.reset_size()
	_event_panel.position = ((size - _event_panel.size) / 2.0).floor()


# ───────────────────────── 經營頁：倉庫、市集、任務榜 ─────────────────────────

func _biz_signature() -> String:
	var parts := [sim.sellable_stock(), sim.mission_board, sim.month, sim.stones, sim.book_offers, sim.library.size()]
	for d in sim.disciples:
		parts.append([d.id, d.name, d.job, d.away_days, d.errand.get("kind", ""), d.injured_days])
	return var_to_str(parts)


func _refresh_business() -> void:
	var sig := _biz_signature()
	if sig == _biz_sig:
		return
	_biz_sig = sig
	for c in _biz_box.get_children():
		_biz_box.remove_child(c)
		c.queue_free()
	var m: Dictionary = sim.data.market

	# 倉庫
	_biz_box.add_child(_biz_label(tr("UI_WAREHOUSE"), C_INK, 18))
	var goods := sim.sellable_stock()
	if goods.is_empty():
		_biz_box.add_child(_biz_label(tr("UI_EMPTY_STOCK"), C_MUTED, 14))
	else:
		var parts: Array = []
		for p in goods:
			parts.append(t("UI_STOCK_LINE", {"p": tr(m.products[p].name_key), "n": goods[p]}))
		_biz_box.add_child(_biz_label("　".join(parts), C_INK, 15))
	var towns: Array = GameData.entries(m.towns)
	_biz_box.add_child(_biz_label(t("UI_PRICE_HEAD", {"t1": tr(m.towns[towns[0]].name_key), "t2": tr(m.towns[towns[1]].name_key)}), C_MUTED, 12))
	for p in m.products:
		_biz_box.add_child(_biz_label(t("UI_PRICE_LINE", {"p": tr(m.products[p].name_key), "a": "%.1f" % sim.trader_price(p), "b": "%.1f" % sim.price(towns[0], p), "c": "%.1f" % sim.price(towns[1], p)}), C_MUTED, 13))
	if not goods.is_empty():
		var est := 0.0
		for p in goods:
			est += sim.trader_price(p) * int(goods[p])
		_biz_box.add_child(_biz_button(t("UI_SELL_TRADER", {"s": int(est)}), "btn_yellow", _on_sell_trader))
		var merchants := sim.available_merchants()
		if merchants.is_empty():
			_biz_box.add_child(_biz_label(tr("UI_NO_MERCHANT"), C_MUTED, 13))
		else:
			var mer: Disciple = merchants[0]
			for town in towns:
				var tv := 0.0
				for p in goods:
					tv += sim.price(town, p) * int(goods[p])
				_biz_box.add_child(_biz_button(t("UI_SEND_CARAVAN", {"name": mer.name, "town": tr(m.towns[town].name_key), "s": int(tv), "d": int(m.towns[town].days)}), "btn_green", _on_send_caravan.bind(mer.id, town)))

	# 在外面的人
	for d in sim.disciples:
		if not d.is_away() or d.errand.is_empty():
			continue
		var what := ""
		match String(d.errand.kind):
			"caravan":
				what = t("UI_ON_CARAVAN", {"town": tr(m.towns[d.errand.town].name_key)})
			"mission":
				what = t("UI_ON_MISSION", {"title": tr(sim.data.missions.missions[d.errand.id].title)})
			"weapon_shop":
				what = t("UI_WEAPON_SHOP_TOWN", {"town": tr(m.towns[d.errand.town].name_key)})
			_:
				continue
		_biz_box.add_child(_biz_label(t("UI_ON_ROAD", {"name": d.name, "what": what, "d": d.away_days}), C_JADE, 13))

	_biz_box.add_child(HSeparator.new())
	_biz_box.add_child(_biz_button(tr("UI_WEAPON_MASTER_SHOP"), "btn_yellow", _show_weapon_shop.bind(sim.master)))

	# 書鋪
	_biz_box.add_child(HSeparator.new())
	_biz_box.add_child(_biz_label(tr("UI_BOOKSHOP"), C_INK, 18))
	if sim.book_offers.is_empty():
		_biz_box.add_child(_biz_label(tr("UI_BOOK_EMPTY"), C_MUTED, 14))
	for i in sim.book_offers.size():
		var bid: String = sim.book_offers[i]
		var book := VBoxContainer.new()
		var header := HBoxContainer.new()
		var icon := _book_tex(bid)
		if icon != null:
			header.add_child(_icon_tex(icon, 23))
		header.add_child(_biz_label(_tech_item_text(bid), _grade_color(bid).darkened(0.35), 15))
		book.add_child(header)
		book.add_child(_biz_label(_tech_description(bid), C_MUTED, 12))
		var why_b := sim.library_block_reason(bid)
		if why_b != "":
			book.add_child(_biz_label(tr(why_b), C_RED, 12))
		var bb := _card_button(t("UI_BOOK_BUY", {"s": sim.book_price(bid)}), "btn_green", _on_buy_book.bind(i), why_b != "" or sim.stones < sim.book_price(bid))
		bb.custom_minimum_size.y = 38
		book.add_child(bb)
		_biz_box.add_child(book)

	# 任務榜
	var sep := HSeparator.new()
	_biz_box.add_child(sep)
	_biz_box.add_child(_biz_label(tr("UI_MISSIONS"), C_INK, 18))
	if sim.mission_board.is_empty():
		_biz_box.add_child(_biz_label(tr("UI_MISSION_EMPTY"), C_MUTED, 14))
	for i in sim.mission_board.size():
		var ms: Dictionary = sim.data.missions.missions[sim.mission_board[i]]
		var row := VBoxContainer.new()
		var title := tr(ms.title)
		if ms.kind == "dark":
			title += "（" + tr("UI_MISSION_DARK") + "）"
		row.add_child(_biz_label(title, C_RED if ms.kind == "dark" else C_INK, 16))
		row.add_child(_biz_label(tr(ms.desc), C_MUTED, 12))
		var reward := str(int(ms.reward)) if int(ms.reward) > 0 else tr("UI_MISSION_REWARD_GOODS")
		row.add_child(_biz_label(t("UI_MISSION_LINE", {"diff": int(ms.difficulty), "d": int(ms.days), "r": reward}), C_JADE, 12))
		row.add_child(_biz_button(tr("UI_MISSION_SEND"), "btn_green", _show_mission_picker.bind(i)))
		_biz_box.add_child(row)


func _on_buy_book(i: int) -> void:
	_run_command(func() -> void: sim.buy_book(i))
	_biz_sig = ""
	_refresh_business()


## Unlike event copy, business lines must never set a minimum width on the shared sheet.
func _biz_label(text: String, color: Color, font_size: int) -> Label:
	var label := _label(text, color, font_size)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


func _place_business_popup() -> void:
	_event_panel.set_meta("business_popup", true)
	_event_dim.visible = true
	_event_panel.visible = true
	var width := minf(330.0, size.x - 12.0)
	# Give wrapped children a real width before measuring height; otherwise first layout
	# measures words in a near-zero-width column and permanently enlarges the panel.
	_event_panel.size = Vector2(width, minf(size.y - 16.0, 360.0))
	_event_panel.position = ((size - _event_panel.size) / 2.0).floor()
	await get_tree().process_frame
	await get_tree().process_frame
	if _event_panel.visible and bool(_event_panel.get_meta("business_popup", false)):
		_event_panel.size = Vector2(width, 0)
		_event_panel.position = ((size - _event_panel.size) / 2.0).floor()


func _biz_button(text: String, style: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.custom_minimum_size = Vector2(0, 38)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 14)
	_style_button(b, style, style)
	if style == "btn_green":
		b.add_theme_color_override("font_color", Color.WHITE)
		b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.pressed.connect(cb)
	return b


func _on_sell_trader() -> void:
	_run_command(func() -> void: sim.sell_to_trader())
	_biz_sig = ""
	_refresh_business()


func _on_send_caravan(id: int, town: String) -> void:
	_run_command(func() -> void: sim.send_caravan(id, town))
	_move_sprites()
	_biz_sig = ""
	_refresh_business()


## 派人選單：列出能出門的弟子與成功率，最有把握的排前面。
func _show_mission_picker(board_i: int) -> void:
	var mid: String = sim.mission_board[board_i]
	var ms: Dictionary = sim.data.missions.missions[mid]
	_clear_event_box()
	_event_panel.custom_minimum_size.x = minf(330.0, size.x - 12.0)
	_event_box.add_child(_biz_label(tr("UI_PICK_TITLE"), C_RED, 22))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = clampf(size.y - 155.0, 100.0, 320.0)
	_event_box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	list.add_child(_biz_label(tr(ms.title) + "：" + tr(ms.desc), C_INK, 14))
	var people := sim.available_for_mission()
	people.sort_custom(func(a: Disciple, b: Disciple) -> bool: return sim.mission_chance(a, mid) > sim.mission_chance(b, mid))
	for d in people:
		var job_text := tr(sim.data.jobs[d.job].name_key) if d.job != "" else tr("UI_NO_JOB")
		list.add_child(_biz_button(t("UI_PICK_LINE", {"name": d.name, "job": job_text, "p": int(round(sim.mission_chance(d, mid) * 100.0))}),
			"btn_yellow", _on_send_mission.bind(d.id, board_i)))
	_event_box.add_child(_biz_button(tr("UI_CANCEL"), "btn_yellow", _close_event_card))
	_place_business_popup()


func _on_send_mission(id: int, board_i: int) -> void:
	_close_event_card()
	_run_command(func() -> void: sim.send_mission(id, board_i))
	_move_sprites()
	_biz_sig = ""
	_refresh_business()


# ───────────────────────── 功法與掌門 ─────────────────────────

func _tech_progress_text(d: Disciple, id: String) -> String:
	var level := d.tech_level(id)
	if level == 0:
		return tr("UI_TECH_UNLEARNED")
	var pct := clampi(int(100.0 * d.tech_progress_for(id) / sim.tech_need(d, id)), 0, 100) if level < int(sim.data.techniques.max_level) else 100
	return t("UI_TECH_BOOK_PROGRESS", {"n": level, "p": pct})


func _tech_item_text(id: String) -> String:
	var td := sim.tech_data(id)
	var el := tr(sim.data.talents.elements[td.element].name_key) if String(td.element) != "" else tr("UI_TECH_NO_EL")
	return t("UI_TECH_ITEM", {"name": tr(td.name_key), "g": tr(sim.tech_grade_data(id).name_key), "el": el})


func _tech_description(id: String, learner: Disciple = null) -> String:
	var td := sim.tech_data(id)
	var description := tr("UI_TECH_ROLE_" + sim.technique_role(id).to_upper()) + " · " + tr(td.desc_key)
	if td.has("duel"):
		var cost := int(td.duel.cost) if learner == null else sim.duel_spell_cost(learner, id)
		description += " · " + t("UI_DUEL_MANA_COST", {"n": cost})
	elif td.kind == "cultivate":
		description += " · " + tr("UI_DUEL_CULTIVATION_MP")
	var mods: Dictionary = td.get("battle_modifiers", {})
	if mods.has("hp_per_level"):
		description += " · " + t("UI_TECH_HP_PER_LEVEL", {"n": int(mods.hp_per_level)})
	if mods.has("dodge_per_level"):
		description += " · " + t("UI_TECH_DODGE_PER_LEVEL", {"n": snappedf(100.0 * float(mods.dodge_per_level), 0.1)})
	return description


func _grade_color(id: String) -> Color:
	return Color(String(sim.tech_grade_data(id).color))


## 功法選單：每本書的修練狀態、升層進度及主修／副修切換。
func _show_tech_picker(disciple_id: int) -> void:
	var d := sim.master if disciple_id == -1 else sim.get_disciple(disciple_id)
	if d == null:
		return
	_clear_event_box()
	_event_box.add_child(_label(t("UI_TECH_PICK_TITLE", {"n": sim.library.size(), "cap": sim.library_capacity()}), C_RED, 20))
	_event_box.add_child(_wrap_label(tr("UI_TECH_TRAINING_HELP"), C_MUTED, 12))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(298, minf(310.0, maxf(94.0, size.y - 300.0)))
	var books := VBoxContainer.new()
	books.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(books)
	_event_box.add_child(scroll)
	for id in sim.library:
		var status := sim.tech_training_role(d, id)
		var status_key := "UI_TECH_STATE_" + status.to_upper() if status != "" else "UI_TECH_STATE_IDLE"
		books.add_child(_wrap_label(_tech_item_text(id), _grade_color(id).darkened(0.35), 14))
		books.add_child(_wrap_label(tr(status_key) + " · " + _tech_progress_text(d, id), Color("#5b4fa0"), 12))
		var desc := _wrap_label(_tech_description(id, d), C_MUTED, 12)
		books.add_child(desc)
		var btns := HBoxContainer.new()
		if status != "main":
			var main_btn := _card_button(tr("UI_TECH_SET_MAIN"), "btn_yellow", _on_tech_training.bind(d, id, true))
			main_btn.custom_minimum_size.x = 110
			btns.add_child(main_btn)
		var role_free := d.technique.is_empty() or sim.technique_role(d.technique) != sim.technique_role(id)
		if role_free:
			var side_btn := _card_button(tr("UI_TECH_STOP_SIDE" if status == "side" else "UI_TECH_SET_SIDE"), "btn_green", _on_tech_training.bind(d, id, false))
			side_btn.custom_minimum_size.x = 110
			btns.add_child(side_btn)
		if btns.get_child_count() > 0:
			books.add_child(btns)
		else:
			btns.queue_free()
		books.add_child(HSeparator.new())
	var cancel := Button.new()
	cancel.text = tr("UI_CANCEL")
	cancel.flat = true
	cancel.focus_mode = Control.FOCUS_NONE
	cancel.add_theme_color_override("font_color", C_MUTED)
	cancel.pressed.connect(_close_event_card)
	_event_box.add_child(cancel)
	_place_event_panel()


func _on_tech_training(d: Disciple, id: String, is_main: bool) -> void:
	_run_command(func() -> void:
		if is_main:
			sim.set_technique(d, id)
		else:
			sim.set_side_technique(d, id))
	_show_tech_picker(d.id)


func _weapon_card_row(d: Disciple) -> HBoxContainer:
	var row := HBoxContainer.new()
	var label := _label(t("UI_WEAPON_EQUIPPED", {"weapon": tr(sim.weapon_data(d.weapon_id).name_key)}), C_MUTED, 13)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var button := _card_button(tr("UI_WEAPON_MANAGE"), "btn_yellow", _show_weapon_shop.bind(d))
	button.custom_minimum_size = Vector2(82, 28)
	row.add_child(button)
	return row


func _on_weapon_action(d: Disciple, action: String, id: String = "", town: String = "") -> void:
	_run_command(func() -> void:
		match action:
			"buy":
				sim.buy_weapon(d, town, id)
			"sell":
				sim.sell_weapon(d, id)
			"equip":
				sim.equip_weapon(d, id)
			"auto":
				sim.set_weapon_auto_trade(d, not d.weapon_auto_trade)
	)
	_show_weapon_shop(d)


func _show_weapon_shop(d: Disciple) -> void:
	_clear_event_box()
	_event_panel.custom_minimum_size.x = minf(330.0, size.x - 12.0)
	var head := HBoxContainer.new()
	var title := _biz_label(t("UI_WEAPON_TITLE", {"name": _member_name(d)}), C_INK, 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_close_button(_close_event_card))
	_event_box.add_child(head)
	_event_box.add_child(_biz_label(t("UI_WEAPON_EQUIPPED", {"weapon": tr(sim.weapon_data(d.weapon_id).name_key)}), C_JADE, 15))
	_event_box.add_child(_biz_label(t("UI_WEAPON_SECT_FUNDS" if d == sim.master else "UI_WEAPON_PERSONAL_FUNDS",
		{"n": sim.weapon_wallet(d)}), C_MUTED, 13))
	var away := d.is_away()
	if d != sim.master:
		_event_box.add_child(_card_button(tr("UI_WEAPON_AUTO_ON" if d.weapon_auto_trade else "UI_WEAPON_AUTO_OFF"), "btn_yellow",
			_on_weapon_action.bind(d, "auto")))
	if away:
		_event_box.add_child(_biz_label(tr("UI_WEAPON_AWAY"), C_RED, 13))

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = clampf(size.y - 258.0, 100.0, 330.0)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 5)
	scroll.add_child(list)
	_event_box.add_child(scroll)

	list.add_child(_biz_label(tr("UI_WEAPON_INVENTORY"), C_INK, 16))
	if d.weapon_inventory.is_empty():
		list.add_child(_biz_label(tr("UI_WEAPON_EMPTY"), C_MUTED, 13))
	for id in d.weapon_inventory:
		var w := sim.weapon_data(id)
		var gear := VBoxContainer.new()
		gear.add_child(_biz_label(tr(w.name_key), C_JADE if d.weapon_id == id else C_INK, 14))
		var actions := HBoxContainer.new()
		var equipped := d.weapon_id == id
		var eq := _card_button(tr("UI_WEAPON_STOW" if equipped else "UI_WEAPON_EQUIP"), "btn_yellow",
			_on_weapon_action.bind(d, "equip", "" if equipped else id), away)
		var sell := _card_button(t("UI_WEAPON_SELL", {"n": sim.weapon_sell_price(id)}), "btn_yellow",
			_on_weapon_action.bind(d, "sell", id), away)
		eq.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		actions.add_child(eq)
		actions.add_child(sell)
		gear.add_child(actions)
		list.add_child(gear)

	for town in sim.data.weapons.shop:
		list.add_child(HSeparator.new())
		list.add_child(_biz_label(t("UI_WEAPON_SHOP_TOWN", {"town": tr(sim.data.market.towns[town].name_key)}), C_INK, 16))
		for id in sim.weapon_offers(town):
			var w := sim.weapon_data(id)
			var row := HBoxContainer.new()
			var info := VBoxContainer.new()
			info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			info.add_child(_biz_label(tr(w.name_key), C_INK, 14))
			info.add_child(_biz_label(t("UI_WEAPON_STATS", {"d": int(w.damage), "r": int(w.reach), "s": "%.2f" % float(w.cooldown)}), C_MUTED, 11))
			var cost := sim.weapon_buy_price(id)
			var owned := d.weapon_inventory.has(id)
			var buy := _card_button(tr("UI_WEAPON_OWNED") if owned else t("UI_WEAPON_BUY", {"n": cost}), "btn_green",
				_on_weapon_action.bind(d, "buy", id, town), away or owned or sim.weapon_wallet(d) < cost)
			buy.custom_minimum_size = Vector2(85, 34)
			row.add_child(info)
			row.add_child(buy)
			list.add_child(row)
	_place_business_popup()


func _open_master() -> void:
	_selected_id = -1
	_selected_building = ""
	_master_open = true
	_card.visible = true
	_dim.visible = true
	_refresh_card()


func _character_name_label(display: String, font_size: int) -> Label:
	var label := _label(display, C_INK, font_size)
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _character_card_actions(member_id: int) -> VBoxContainer:
	var actions := VBoxContainer.new()
	var close := _close_button(_select.bind(-1))
	close.size_flags_horizontal = Control.SIZE_SHRINK_END
	actions.add_child(close)
	var rename := _card_button(tr("UI_RENAME"), "btn_yellow", _show_rename.bind(member_id))
	rename.custom_minimum_size = Vector2(58, 28)
	actions.add_child(rename)
	return actions


func _show_rename(member_id: int) -> void:
	var member := sim.master if member_id == sim.master.id else sim.get_disciple(member_id)
	if member == null or _event_panel.visible:
		return
	_clear_event_box()
	var title := _label(tr("UI_RENAME"), C_INK, 20)
	_event_box.add_child(title)
	var input := LineEdit.new()
	input.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	input.text = member.name
	input.placeholder_text = _member_name(member)
	input.custom_minimum_size.y = 40
	input.keep_editing_on_text_submit = true
	_event_box.add_child(input)
	var message := _wrap_label(t("UI_RENAME_HINT", {"n": SectSim.MEMBER_NAME_LIMIT}), C_MUTED, 13)
	_event_box.add_child(message)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	_event_box.add_child(buttons)
	var save := func() -> void:
		var old := member.name
		var error := sim.rename_member(member_id, input.text)
		if not error.is_empty():
			message.text = t(error, {"n": SectSim.MEMBER_NAME_LIMIT})
			message.add_theme_color_override("font_color", C_RED)
			_place_event_panel()
			return
		_hide_event_panel()
		if old != member.name:
			var sprite: DiscipleSprite = _master_sprite if member == sim.master else _sprites.get(member.id)
			if sprite != null:
				sprite.display_name = _member_name(member)
				sprite.queue_redraw()
			_append_log(sim.history.back())
			_refresh_all()
			_autosave()
	var cancel_btn := _card_button(tr("UI_RENAME_CANCEL"), "btn_yellow", _hide_event_panel)
	var save_btn := _card_button(tr("UI_RENAME_SAVE"), "btn_green", save)
	for b in [cancel_btn, save_btn]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buttons.add_child(b)
	input.text_submitted.connect(func(_value: String) -> void: save.call())
	_place_event_panel()
	input.grab_focus()
	input.select_all()


func _card_button(text: String, style: String, cb: Callable, disabled: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 34)
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_theme_font_size_override("font_size", 14)
	_style_button(b, style, style)
	if style != "btn_yellow":
		b.add_theme_color_override("font_color", Color.WHITE)
		b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color(0.4, 0.35, 0.3, 0.6))
	b.disabled = disabled
	b.pressed.connect(cb)
	return b


## 掌門卡：數值、修為、信仰用法、功法。
func _refresh_master_card() -> void:
	for c in _card_box.get_children():
		_card_box.remove_child(c)
		c.queue_free()
	var m := sim.master
	var cfg: Dictionary = sim.data.economy.master
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	head.add_child(_avatar(ArtLibrary.member_skin(m), 64, ArtLibrary.member_portrait_parts(m)))
	var nb := VBoxContainer.new()
	nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nb.add_theme_constant_override("separation", 1)
	nb.add_child(_character_name_label(_master_title(), 22))
	nb.add_child(_label(_realm_text(m), C_JADE, 14))
	nb.add_child(_label(t("UI_MASTER_LINE", {"root": m.root, "comp": m.comprehension, "con": m.constitution, "el": tr(sim.data.talents.elements[m.element].name_key)}), C_MUTED, 12))
	head.add_child(nb)
	head.add_child(_character_card_actions(m.id))
	_card_box.add_child(head)

	var thr := sim.master_threshold()
	_card_box.add_child(_bar_row(tr("UI_CULT").split(" ")[0], 100.0 * m.cultivation / thr, Color("#5b7fb5"), "%d/%d" % [int(m.cultivation), int(thr)]))
	_card_box.add_child(_icon_line("res_faith", t("UI_FAITH_RATE", {"n": int(sim.faith), "r": "%.1f" % sim.faith_per_day()}), Color("#9a5a2a"), 14))
	if m.injured_days > 0:
		_card_box.add_child(_label(t("OV_MASTER_INJURED", {"n": m.injured_days}), C_RED, 14))
	_card_box.add_child(_sect_status_row())
	_card_box.add_child(_weapon_card_row(m))
	if sim.master_can_break():
		_card_box.add_child(_card_button(t("UI_MASTER_BREAK", {"p": int(sim.master_break_chance(false) * 100)}), "btn_green", func() -> void:
			_run_command(func() -> void: sim.master_breakthrough(false))))
		_card_box.add_child(_card_button(t("UI_MASTER_BREAK_BLESS", {"f": int(cfg.faith_bless_cost), "p": int(sim.master_break_chance(true) * 100)}), "btn_red", func() -> void:
			_run_command(func() -> void: sim.master_breakthrough(true)), sim.faith < float(cfg.faith_bless_cost)))
	else:
		_card_box.add_child(_card_button(t("UI_MASTER_INFUSE", {"f": int(cfg.faith_infuse_cost), "n": int(cfg.faith_infuse_amount)}), "btn_yellow", func() -> void:
			_run_command(func() -> void: sim.master_infuse()), sim.faith < float(cfg.faith_infuse_cost)))

	_card_box.add_child(_label(tr("UI_MASTER_TECHS"), C_INK, 15))
	_card_box.add_child(_card_button(tr("UI_TECH_MANAGE"), "btn_green", _show_tech_picker.bind(-1)))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(300, mini(sim.library.size(), 3) * 78)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	scroll.add_child(list)
	for id in sim.library:
		# 第一行：書本圖示＋功法名稱與層數；第二行：按鈕（不跟名字擠同一行）
		var item := VBoxContainer.new()
		item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		item.add_theme_constant_override("separation", 2)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		var bk := _book_tex(id)
		if bk != null:
			row.add_child(_icon_tex(bk, 22))
		var lv := m.tech_level(id)
		row.add_child(_label(_tech_item_text(id) + ("　%d 層" % lv if lv > 0 else ""), _grade_color(id).darkened(0.35), 14))
		item.add_child(row)
		if sim.tech_training_role(m, id) != "":
			item.add_child(_label(tr("UI_TECH_STATE_" + sim.tech_training_role(m, id).to_upper()) + " · " + _tech_progress_text(m, id), Color("#5b4fa0"), 12))
		var btns := HBoxContainer.new()
		btns.add_theme_constant_override("separation", 6)
		if lv < int(sim.data.techniques.max_level):
			var cost := sim.master_level_cost(id)
			var lb := _card_button(t("UI_MASTER_LEVEL", {"f": int(cost), "n": lv + 1}), "btn_red", func() -> void:
				_run_command(func() -> void: sim.master_level_technique(id)), sim.faith < cost)
			lb.autowrap_mode = TextServer.AUTOWRAP_OFF
			lb.custom_minimum_size = Vector2(150, 30)
			lb.add_theme_font_size_override("font_size", 13)
			btns.add_child(lb)
		if btns.get_child_count() > 0:
			item.add_child(btns)
		list.add_child(item)
		list.add_child(HSeparator.new())
	_card_box.add_child(scroll)
	_card.size = Vector2.ZERO
	_card.reset_size()
	_card.position = ((size - _card.size) / 2.0).floor()
	_card.position.y = maxf(_card.position.y - 20.0, HUD_H)


# ───────────────────────── 建築卡 ─────────────────────────

func _refresh_building_card() -> void:
	var loc := _selected_building
	for c in _card_box.get_children():
		_card_box.remove_child(c)
		c.queue_free()
	var lv := sim.building_level(loc)
	var b: Dictionary = sim.data.buildings
	var is_free := sim.is_free_plot(loc)
	if is_free and sim.building_level(loc) <= 0:
		_tip("free_plot")
	var btype := sim.plot_type(loc)
	var building_here: bool = String(sim.construction.get("loc", "")) == loc

	# 圖＋名字＋等級
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	var key := "plot" if (lv <= 0 or btype == "") else "%s_%d" % [btype, lv]
	if building_here:
		key = "construction"
	var art: Variant = ArtLibrary.prop("buildings", key)
	if art != null:
		var pic := _icon_tex(art.texture, 76)
		head.add_child(pic)
	var nb := VBoxContainer.new()
	nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nb.add_theme_constant_override("separation", 2)
	nb.add_child(_label(_plot_display_name(loc), C_INK, 24))
	var lv_text := tr(b.level_keys[lv]) if lv <= 0 else t("UI_LEVEL_LINE", {"lv": tr(b.level_keys[lv]), "n": lv})
	nb.add_child(_label(lv_text, C_JADE, 15))
	head.add_child(nb)
	head.add_child(_close_button(_select.bind(-1)))
	_card_box.add_child(head)

	# 效果：現在 → 下一級
	var fx_plot_id := btype if btype != "" else loc
	var fx_key: String = b.plots[fx_plot_id].effect_key
	var table: String = {"BLD_FX_JOB": "job_mult", "BLD_FX_MEDITATION": "meditation_mult", "BLD_FX_GATE": "gate_mult"}.get(fx_key, "")
	var fx_text := tr(fx_key)
	if table != "":
		var arr: Array = b[table]
		var now_m := float(arr[maxi(lv, 0)])
		var next_m := float(arr[mini(lv + 1, arr.size() - 1)])
		fx_text = t(fx_key, {"m": _mult_text(now_m)})
		if lv < int(b.max_level):
			fx_text += "（→ ×%s）" % _mult_text(next_m)
	if btype == "dorm":
		fx_text = t("BLD_FX_DORM_CAP", {"n": sim.capacity(), "m": sim.capacity_after_upgrade(loc)})
	elif loc == "library":
		var cap: Array = b.library_capacity
		var mg: Array = b.library_max_grade
		var nxt := mini(maxi(lv, 0) + 1, cap.size() - 1)
		fx_text = t("BLD_FX_LIBRARY", {"n": cap[maxi(lv, 0)], "g": tr("TG_%d" % int(mg[maxi(lv, 0)])), "n2": cap[nxt], "g2": tr("TG_%d" % int(mg[nxt]))})
	elif loc == "temple":
		var tm: Array = sim.data.economy.faith.temple_mult
		fx_text = t("BLD_FX_TEMPLE", {"m": _mult_text(float(tm[maxi(lv, 0)]))}) + "（→ ×%s）" % _mult_text(float(tm[mini(maxi(lv, 0) + 1, tm.size() - 1)]))
	elif btype == "array":
		fx_text = t("BLD_FX_ARRAY", {"m": maxi(lv, 0)})
	elif loc == "training":
		fx_text = t("BLD_FX_TRAINING", {"m": _mult_text(sim.building_mult("training_skill_mult", "training")), "p": maxi(lv, 0) * int(sim.data.missions.power.training_per_level)})
	var fx := _label(fx_text, C_MUTED, 14)
	fx.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fx.custom_minimum_size.x = 290  # 自動換行的字要有寬度，不然卡片會被撐得超高
	_card_box.add_child(fx)

	# 生產設施軟工位與擁擠提示
	if btype != "" and lv > 0 and sim.uses_work_slots(btype):
		var used := sim.workers_at(btype)
		var cap := sim.work_slots_for(btype)
		var own := sim.plot_work_slots(loc)
		if used > cap:
			var cm := sim.crowding_mult(btype)
			var cw := _label(t("UI_WORK_SLOTS_CROWDED", {"used": used, "cap": cap, "m": _mult_text(cm)}), C_RED, 13)
			cw.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			cw.custom_minimum_size.x = 290
			_card_box.add_child(cw)
		else:
			_card_box.add_child(_label(t("UI_WORK_SLOTS", {"used": used, "cap": cap, "own": own}), C_JADE, 14))

	# 同類型複數設施疊加提示
	if btype != "" and sim.building_count(btype) > 1 and table != "":
		var stack_text := t("UI_SAME_TYPE_STACK", {"n": sim.building_count(btype), "m": _mult_text(sim.building_mult(table, btype))})
		_card_box.add_child(_label(stack_text, C_JADE, 14))

	# 藏經閣：列出收藏
	if loc == "library":
		var names: Array = []
		for id in sim.library:
			names.append("《%s》" % tr(sim.tech_data(id).name_key))
		_card_box.add_child(_wrap_label(t("UI_TECH_PICK_TITLE", {"n": sim.library.size(), "cap": sim.library_capacity()}) + "：" + "".join(names), C_JADE, 13))
	# 祖師堂：信仰與祭典
	if loc == "temple":
		_card_box.add_child(_icon_line("res_faith", t("UI_FAITH_RATE", {"n": int(sim.faith), "r": "%.1f" % sim.faith_per_day()}), Color("#9a5a2a"), 14))
		var why_r := sim.ritual_block_reason()
		_card_box.add_child(_card_button(t("UI_RITUAL", {"s": int(sim.data.economy.faith.ritual_cost)}), "btn_red", func() -> void:
			_run_command(func() -> void: sim.hold_ritual()), why_r != ""))
		if why_r != "":
			_card_box.add_child(_label(t(why_r, {"n": sim.ritual_days_left()}), C_MUTED, 13))
	# 演武場：比武
	if loc == "training" and lv >= 1:
		_card_box.add_child(_card_button(tr("UI_DUEL"), "btn_red", _show_duel_setup))
		_card_box.add_child(_card_button(tr("UI_COMPETITION"), "btn_green", _open_tournament_panel))
	# 議事大廳：人數與收徒大會
	if loc == "hall":
		_card_box.add_child(_sect_status_row())
		_card_box.add_child(_label(t("UI_HEADCOUNT", {"n": sim.disciples.size(), "cap": sim.capacity()}), C_JADE, 15))
		_card_box.add_child(_label(_elder_summary(), C_MUTED, 13))
		_card_box.add_child(_overlord_summary())
		_card_box.add_child(_label(t("STAR_NOW", {"stars": _star_text()}), C_JADE, 15))
		var ready := sim.star_block_reason() == ""
		_card_box.add_child(_card_button(tr("STAR_OPEN") + ("！" if ready else ""), "btn_yellow" if ready else "btn_green", _show_star_panel))
		var fair := Button.new()
		fair.text = t("UI_FAIR", {"s": int(sim.data.economy.recruit.fair_cost)})
		fair.focus_mode = Control.FOCUS_NONE
		fair.custom_minimum_size = Vector2(0, 44)
		fair.add_theme_font_size_override("font_size", 16)
		_style_button(fair, "btn_yellow", "btn_yellow")
		var why := sim.fair_block_reason()
		fair.disabled = why != ""
		fair.pressed.connect(_on_hold_fair)
		_card_box.add_child(fair)
		if why != "":
			_card_box.add_child(_label(t(why, {"n": sim.fair_days_left()}), C_MUTED, 13))

	# 施工進度或開工按鈕
	if building_here:
		var pct := 100.0 * float(sim.construction.done) / float(sim.construction.need)
		_card_box.add_child(_bar_row(t("UI_BUILDING", {"p": int(pct)}).split(" ")[0], pct, Color("#c08a3e"), "%d%%" % int(pct)))
		_card_box.add_child(_label(tr("UI_BUILD_HINT"), C_MUTED, 13))
	elif is_free and lv <= 0:
		_card_box.add_child(_label(tr("UI_FREE_PLOT_PICK"), C_INK, 15))
		var first_block := ""
		for cand in sim.allowed_plot_types(loc):
			var ctype := String(cand)
			var c_reason := sim.build_block_reason(loc, ctype)
			if first_block == "" and c_reason != "":
				first_block = c_reason
			var c_cost := sim.build_cost(loc, ctype)
			var btn := Button.new()
			btn.focus_mode = Control.FOCUS_NONE
			btn.custom_minimum_size = Vector2(0, 42)
			btn.add_theme_font_size_override("font_size", 15)
			btn.text = t("UI_BUILD_AS", {"name": tr(sim.data.map.locations[ctype].name_key), "s": int(c_cost.stones)})
			_style_button(btn, "btn_green", "btn_green")
			btn.add_theme_color_override("font_color", Color.WHITE)
			btn.add_theme_color_override("font_hover_color", Color.WHITE)
			btn.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.6))
			btn.disabled = c_reason != ""
			btn.pressed.connect(_on_build_typed.bind(loc, ctype))
			_card_box.add_child(btn)
		if first_block != "" and first_block != "UI_NEED_STONES":
			var msg := tr(first_block)
			if first_block == "UI_NEED_HALL":
				msg = t(first_block, {"lv": tr(b.level_keys[1])})
			_card_box.add_child(_label(msg, C_RED, 13))
	else:
		var reason := sim.build_block_reason(loc)
		var cost := sim.build_cost(loc)
		if not cost.is_empty():
			var btn := Button.new()
			btn.focus_mode = Control.FOCUS_NONE
			btn.custom_minimum_size = Vector2(0, 46)
			btn.add_theme_font_size_override("font_size", 17)
			if lv <= 0:
				btn.text = t("UI_BUILD", {"s": int(cost.stones)})
			else:
				btn.text = t("UI_UPGRADE", {"lv": tr(b.level_keys[lv + 1]), "s": int(cost.stones)})
			_style_button(btn, "btn_green", "btn_green")
			btn.add_theme_color_override("font_color", Color.WHITE)
			btn.add_theme_color_override("font_hover_color", Color.WHITE)
			btn.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.6))
			btn.disabled = reason != ""
			btn.pressed.connect(_on_build.bind(loc))
			_card_box.add_child(btn)
		if reason != "":
			var msg := tr(reason)
			if reason == "UI_NEED_HALL":
				msg = t(reason, {"lv": tr(b.level_keys[lv + 1])})
			_card_box.add_child(_label(msg, C_RED if reason != "UI_MAX_LEVEL" else C_MUTED, 14))
		if is_free and lv > 0:
			var refund := sim.demolish_refund(loc)
			var d_reason := sim.demolish_block_reason(loc)
			_card_box.add_child(_card_button(t("UI_DEMOLISH", {"s": refund}), "btn_red", _on_demolish.bind(loc), d_reason != ""))
			if d_reason != "":
				_card_box.add_child(_label(tr(d_reason), C_RED, 13))

	_card.size = Vector2.ZERO
	_card.reset_size()
	_card.position = ((size - _card.size) / 2.0).floor()
	_card.position.y = maxf(_card.position.y - 20.0, HUD_H)


func _plot_display_name(loc: String) -> String:
	var base := tr(sim.plot_name_key(loc))
	var suf := sim.plot_suffix_key(loc)
	return base if suf == "" else t("BLD_NAMED_SLOT", {"name": base, "idx": tr(suf)})


func _mult_text(m: float) -> String:
	return ("%.2f" % m).rstrip("0").rstrip(".")


func _on_build(loc: String) -> void:
	_run_command(func() -> void: sim.start_build(loc))


func _on_build_typed(loc: String, btype: String) -> void:
	_run_command(func() -> void: sim.start_build_typed(loc, btype))


func _on_demolish(loc: String) -> void:
	_run_command(func() -> void:
		sim.demolish_plot(loc)
		_move_sprites()
	)


func _bar_row(label_text: String, value: float, color: Color, value_text: String = "") -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var l := _label(label_text, C_INK, 14)
	l.custom_minimum_size.x = 40
	row.add_child(l)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.value = value
	bar.custom_minimum_size = Vector2(0, 12)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(6)
	bar.add_theme_stylebox_override("fill", fill)
	row.add_child(bar)
	var v := _label(value_text if value_text != "" else str(int(value)), C_MUTED, 13)
	v.custom_minimum_size.x = 44
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(v)
	return row


func _on_assign(disciple_id: int, job_id: String) -> void:
	_run_command(func() -> void: sim.assign_job(disciple_id, job_id))


func _on_watch(disciple_id: int) -> void:
	_run_command(func() -> void: sim.watch(disciple_id))


func _on_appoint(disciple_id: int) -> void:
	_run_command(func() -> void: sim.appoint_enforcer(disciple_id))
	_move_sprites()  # 換外觀、走去新職位


func _on_punishment(pid: String) -> void:
	_run_command(func() -> void: sim.set_punishment(pid))


## 執行玩家指令，並把指令產生的新日誌顯示出來。
func _run_command(cmd: Callable) -> void:
	var before := sim.history.size()
	cmd.call()
	for i in range(before, sim.history.size()):
		_append_log(sim.history[i])
	_refresh_all()
	_autosave()


# ───────────────────────── 地圖互動與疊圖 ─────────────────────────

## 地圖操作：單指（或滑鼠）拖曳捲動、雙指或滾輪縮放；沒拖動的放開才算點擊。
func _on_map_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
		else:
			_touches.erase(event.index)
		_pinch_dist = 0.0
		return
	if event is InputEventScreenDrag:
		_touches[event.index] = event.position
		if _touches.size() >= 2:
			var pts: Array = _touches.values()
			var d: float = (pts[0] as Vector2).distance_to(pts[1])
			var mid: Vector2 = ((pts[0] as Vector2) + (pts[1] as Vector2)) / 2.0
			if _pinch_dist > 0.0:
				_zoom_at(mid, _zoom * d / _pinch_dist)
			_pinch_dist = d
			_dragged = true
		return
	if event is InputEventMagnifyGesture:
		_zoom_at(event.position, _zoom * event.factor)
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_zoom_at(event.position, _zoom * 1.1)
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_zoom_at(event.position, _zoom / 1.1)
			return
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
		if event.pressed:
			_mouse_down = true
			_dragged = false
			_press_pos = event.position
			return
		_mouse_down = false
		if _dragged or _touches.size() >= 2:
			return
		_tap_map(event.position)
		return
	if event is InputEventMouseMotion and _mouse_down and _touches.size() < 2:
		if not _dragged and event.position.distance_to(_press_pos) < TAP_SLOP:
			return
		_dragged = true
		_pan += event.relative
		_apply_camera()


func _tap_map(screen_pos: Vector2) -> void:
	var map_pos: Vector2 = (screen_pos - _map.position) / _zoom
	var best_id := -1
	var best_dist := 16.0
	for id in _sprites:
		var s: DiscipleSprite = _sprites[id]
		if not s.visible:
			continue
		var dist := (s.position + Vector2(0, -6)).distance_to(map_pos)
		if dist < best_dist:
			best_dist = dist
			best_id = id
	if _master_sprite != null and (_master_sprite.position + Vector2(0, -6)).distance_to(map_pos) < minf(best_dist, 16.0):
		_open_master()
		return
	if best_id >= 0:
		_select(best_id)
		return
	# 點到建築：開建築卡（由下往上找，前面的建築優先）
	var hit := ""
	var hit_bottom := -1.0
	for loc in sim.levels:
		var r: Rect2 = _map.building_hit_rect(loc)
		if r.has_point(map_pos) and r.end.y > hit_bottom:
			hit = loc
			hit_bottom = r.end.y
	if hit != "":
		_select_building(hit)
	elif _tab >= 0:
		_set_tab(-1)


# ───────────────────────── 抓到了！演出 ─────────────────────────

## 流程：長老頭上跳「！」→ 走到現場 → 蓋紅色印章、畫面一震、被抓的人冒冷汗發抖。
## 掌門自己盯到的（catcher = -1）直接蓋章。用真實時間跑，不受倍速影響。
func _update_fx(delta: float) -> void:
	for f in _fx:
		f.age += delta
		if f.stamp_at < 0.0:
			var c: DiscipleSprite = _sprites.get(f.catcher)
			if c == null or not c.visible or not c.is_walking() or f.age > 3.0:
				f.stamp_at = f.age if f.catcher < 0 else maxf(f.age, 0.6)
		if f.stamp_at >= 0.0 and not f.has("hit") and f.age >= f.stamp_at:
			f.hit = true
			_shake = 0.3
			var target: DiscipleSprite = _sprites.get(f.target)
			if target != null:
				target.shake = 1.2
	_fx = _fx.filter(func(f: Dictionary) -> bool: return f.stamp_at < 0.0 or f.age < f.stamp_at + 2.2)
	if _shake > 0.0:
		_shake = maxf(_shake - delta, 0.0)
		var amp := 4.0 * _shake / 0.3
		_map.position = _map_base + Vector2(rng.randf_range(-amp, amp), rng.randf_range(-amp, amp))
	elif _map.position != _map_base:
		_map.position = _map_base


func _sprite_screen(s: DiscipleSprite, offset: Vector2) -> Vector2:
	return _map.position + (s.position + offset) * _zoom


func _draw_fx() -> void:
	for f in _fx:
		var catcher: DiscipleSprite = _sprites.get(f.catcher)
		var target: DiscipleSprite = _sprites.get(f.target)
		# 驚嘆號
		var alert_end: float = (f.stamp_at if f.stamp_at >= 0.0 else f.age) + 0.8
		if catcher != null and catcher.visible and f.age < alert_end:
			var pop := _pop(f.age / 0.25)
			_draw_alert(_sprite_screen(catcher, Vector2(0, -24)), pop)
		if target == null or not target.visible or f.stamp_at < 0.0 or f.age < f.stamp_at:
			continue
		var u: float = f.age - f.stamp_at
		var fade := clampf((2.2 - u) / 0.4, 0.0, 1.0)
		# 冷汗
		if u < 1.8 and ArtLibrary.get_art("fx", "sweat") != null:
			var drop_u := fmod(u * 1.2, 1.0)
			_draw_sweat(_sprite_screen(target, Vector2(9, -18 + drop_u * 5.0)), (1.0 - drop_u * 0.6) * fade)
		elif u < 1.8:
			var head := _sprite_screen(target, Vector2(0, -16))
			for k in 2:
				var drop_t := fmod(u * 1.6 + k * 0.5, 1.0)
				var pos := head + Vector2(10.0 + k * 7.0, -4.0 + drop_t * 14.0)
				_draw_sweat(pos, (1.0 - drop_t) * fade)
		# 紅色印章：從大縮小砸下來
		var sc := lerpf(2.4, 1.0, _ease_out(clampf(u / 0.16, 0.0, 1.0)))
		var a := clampf(u / 0.1, 0.0, 1.0) * fade
		_draw_stamp(_sprite_screen(target, Vector2(0, -6)), sc, a)


func _pop(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return 1.0 + 0.35 * sin(x * PI) if x < 1.0 else 1.0


func _ease_out(x: float) -> float:
	return 1.0 - pow(1.0 - x, 3.0)


func _draw_alert(pos: Vector2, scale_f: float) -> void:
	var art: Variant = ArtLibrary.get_art("fx", "alert")
	if art != null:
		var sz: Vector2 = art.size * _zoom * scale_f
		_overlay.draw_texture_rect(art.texture, Rect2(pos - Vector2(sz.x / 2.0, sz.y), sz), false)
		return
	var r := 12.0 * scale_f
	var c := pos - Vector2(0, r)
	_overlay.draw_circle(c, r + 2.0, C_INK)
	_overlay.draw_circle(c, r, Color("#fff6dc"))
	_overlay.draw_colored_polygon(PackedVector2Array([c + Vector2(-4, r - 1), c + Vector2(4, r - 1), c + Vector2(0, r + 7)]), Color("#fff6dc"))
	var fs := int(20 * scale_f)
	_overlay.draw_string(_font, c + Vector2(-fs * 0.18, fs * 0.36), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, C_RED)


func _draw_sweat(pos: Vector2, alpha: float) -> void:
	var art: Variant = ArtLibrary.get_art("fx", "sweat")
	if art != null:
		var sz: Vector2 = art.size * _zoom
		_overlay.draw_texture_rect(art.texture, Rect2(pos - sz / 2.0, sz), false, Color(1, 1, 1, alpha))
		return
	var col := Color("#7cc3ef", alpha)
	_overlay.draw_circle(pos, 3.2, col)
	_overlay.draw_colored_polygon(PackedVector2Array([pos + Vector2(-3, 0), pos + Vector2(3, 0), pos + Vector2(0, -7)]), col)
	_overlay.draw_circle(pos + Vector2(-1, -0.5), 1.0, Color(1, 1, 1, alpha * 0.8))


func _draw_stamp(center: Vector2, scale_f: float, alpha: float) -> void:
	_overlay.draw_set_transform(center, -0.2, Vector2(scale_f, scale_f))
	var art: Variant = ArtLibrary.get_art("fx", "stamp")
	if art != null:
		var sz: Vector2 = art.size * _zoom
		_overlay.draw_texture_rect(art.texture, Rect2(-sz / 2.0, sz), false, Color(1, 1, 1, alpha))
	else:
		var text := tr("FX_CAUGHT")
		var fs := 20
		var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var box := Rect2(Vector2(-w / 2.0 - 10.0, -18.0), Vector2(w + 20.0, 34.0))
		var red := Color(C_RED, alpha)
		_overlay.draw_rect(box, Color(1.0, 0.97, 0.9, 0.85 * alpha))
		_overlay.draw_rect(box, red, false, 3.0)
		_overlay.draw_rect(box.grow(-4.0), red, false, 1.2)
		_overlay.draw_string(_font, Vector2(-w / 2.0, 7.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, red)
	_overlay.draw_set_transform(Vector2.ZERO)


func _draw_overlay() -> void:
	if _map == null:
		return
	for d in sim.disciples:
		var s: DiscipleSprite = _sprites[d.id]
		if not s.visible:
			continue
		if d.id == _selected_id:
			var feet := _map.position + (s.position + Vector2(0, 7)) * _zoom
			_overlay.draw_arc(feet, 16.0, 0.0, TAU, 32, C_RED, 2.5)
		# 只標出沒在幹活的人，摸魚的一眼就看得到
		if s.is_walking() or d.activity == "work":
			continue
		var icon: Variant = ArtLibrary.status_icon(d.activity)
		if icon == null:
			continue
		var isz: Vector2 = icon.size * _zoom
		var top := _map.position + (s.position + Vector2(0, -16)) * _zoom
		_overlay.draw_texture_rect(icon.texture, Rect2(top - Vector2(isz.x / 2.0, isz.y), isz), false)
	_draw_fx()


# ───────────────────────── 主題與小工具 ─────────────────────────

func _load_styles() -> void:
	var tex := func(n: String) -> Texture2D:
		var p := UI_DIR + n + ".png"
		return load(p) if ResourceLoader.exists(p) else null
	var scroll: Texture2D = tex.call("panel_scroll")
	var pill: Texture2D = tex.call("bar_pill")
	var jade: Texture2D = tex.call("frame_jade")
	_styles.scroll = NineStyle.make(scroll, Vector4(30, 30, 30, 30), 0.55, Vector4(8, 6, 8, 6)) if scroll else _flat(C_PAPER, 10)
	_styles.ticker = NineStyle.make(scroll, Vector4(30, 30, 30, 30), 0.4, Vector4(4, 0, 4, 0)) if scroll else _flat(C_PAPER, 8)
	_styles.pill = NineStyle.make(pill, Vector4(28, 26, 28, 26), 0.5, Vector4(2, -4, 2, -4)) if pill else _flat(C_PAPER, 16)
	_styles.jade = jade
	for n in ["btn_red", "btn_yellow", "btn_green"]:
		var b: Texture2D = tex.call(n)
		_styles[n] = NineStyle.make(b, Vector4(26, 22, 26, 26), 0.5, Vector4(2, -4, 2, -4)) if b else _flat(C_PAPER, 12)
	_styles.row = _flat(Color(1, 1, 1, 0.35), 10)
	_styles.row_hover = _flat(Color(1, 1, 1, 0.6), 10)


func _flat(c: Color, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(6)
	return sb


func _style_button(b: Button, normal: String, active: String) -> void:
	var n: StyleBox = _styles[normal]
	var a: StyleBox = _styles[active]
	var hover: StyleBox = n.tinted(Color(1.08, 1.08, 1.08)) if n is NineStyle else n
	var press: StyleBox = a.tinted(Color(0.9, 0.9, 0.9)) if a is NineStyle else a
	var dis: StyleBox = n.tinted(Color(0.75, 0.75, 0.75, 0.8)) if n is NineStyle else n
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", press)
	b.add_theme_stylebox_override("hover_pressed", press)
	b.add_theme_stylebox_override("disabled", dis)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


func _pill() -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _styles.pill)
	p.custom_minimum_size.y = 36
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


func _close_button(cb: Callable) -> Button:
	var b := Button.new()
	b.text = "×"
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(40, 36)
	b.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	b.add_theme_font_size_override("font_size", 20)
	_style_button(b, "btn_red", "btn_red")
	b.add_theme_color_override("font_color", C_PAPER)
	b.add_theme_color_override("font_hover_color", C_PAPER)
	b.pressed.connect(cb)
	return b


func _icon(key: String, px: int) -> Control:
	var a: Variant = ArtLibrary.get_art("icons", key)
	if a == null:
		var c := Control.new()
		c.custom_minimum_size = Vector2(px, px)
		return c
	return _icon_tex(a.texture, px)


## 一行：小圖示＋文字。
func _icon_line(icon_key: String, text: String, color: Color, font_size: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.add_child(_icon(icon_key, font_size + 6))
	row.add_child(_label(text, color, font_size))
	return row


## 宗門狀態：氣運、龍脈（各帶圖示）。
func _sect_status_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.add_child(_icon_line("res_fortune", t("UI_FORTUNE", {"n": int(sim.fortune)}), C_MUTED, 13))
	row.add_child(_icon_line("res_vein", t("UI_VEIN", {"n": sim.vein_level(), "el": tr(sim.data.talents.elements[sim.vein_element].name_key)}), C_MUTED, 13))
	return row


func _book_tex(id: String) -> Texture2D:
	var a: Variant = ArtLibrary.get_art("icons", "book_%d" % int(sim.tech_data(id).grade))
	return a.texture if a != null else null


func _icon_tex(tex: Texture2D, px: int) -> TextureRect:
	var r := TextureRect.new()
	r.texture = tex
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.custom_minimum_size = Vector2(px, px)
	r.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## 玉框頭像：從角色表朝下站立那格裁出頭部。
func _avatar(skin: String, px: int, parts: Dictionary = {}) -> Control:
	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2(px, px)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _styles.jade != null:
		var sc := px / 160.0 * (0.78 if not parts.is_empty() else 0.9)
		frame.add_theme_stylebox_override("panel", NineStyle.make(_styles.jade, Vector4(34, 34, 34, 34), sc, Vector4(1, 1, 1, 1)))
	if not parts.is_empty():
		var overlay := Control.new()
		overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.add_child(overlay)
		for layer in ArtLibrary.paper_portrait_frames(parts, skin):
			var layer_rect := TextureRect.new()
			layer_rect.texture = layer.texture
			layer_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			layer_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var canvas: Vector2 = layer.get("canvas_size", layer.size)
			layer_rect.anchor_left = float(layer.offset.x / canvas.x) * 0.96 + 0.02
			layer_rect.anchor_top = float(layer.offset.y / canvas.y) * 0.96 + 0.02
			layer_rect.anchor_right = float((layer.offset.x + layer.size.x) / canvas.x) * 0.96 + 0.02
			layer_rect.anchor_bottom = float((layer.offset.y + layer.size.y) / canvas.y) * 0.96 + 0.02
			overlay.add_child(layer_rect)
		return frame
	var art: Variant = ArtLibrary.character_frame(skin, "down", 0, "idle")
	if art != null:
		var face := AtlasTexture.new()
		face.atlas = (art.texture as AtlasTexture).atlas
		var r: Rect2 = (art.texture as AtlasTexture).region
		face.region = Rect2(r.position + Vector2(r.size.x * 0.18, r.size.y * 0.02), r.size * Vector2(0.64, 0.6))
		frame.add_child(_icon_tex(face, int(px * 0.6)))
	return frame


func _label(text: String, color: Color, font_size: int = 14) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", font_size)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _make_theme() -> Theme:
	var th := Theme.new()
	th.default_font = _font
	th.default_font_size = 14
	th.set_color("font_color", "Button", C_INK)
	th.set_color("font_hover_color", "Button", C_INK)
	th.set_color("font_pressed_color", "Button", C_PAPER)
	th.set_color("font_hover_pressed_color", "Button", C_PAPER)
	th.set_color("font_disabled_color", "Button", C_MUTED)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.35, 0.25, 0.15, 0.25)
	bg.set_corner_radius_all(6)
	th.set_stylebox("background", "ProgressBar", bg)
	var fill := StyleBoxFlat.new()
	fill.bg_color = C_JADE
	fill.set_corner_radius_all(6)
	th.set_stylebox("fill", "ProgressBar", fill)
	th.set_stylebox("normal", "RichTextLabel", StyleBoxEmpty.new())
	th.set_color("default_color", "RichTextLabel", C_INK)
	th.set_constant("scroll_bar_width", "VScrollBar", 4)
	return th


# ───────────────────────── 比武 ─────────────────────────

func _show_duel_setup() -> void:
	_select(-1)
	_duel_pick = []
	_duel_mode = "spar"
	_duel_tal = 0
	_refresh_duel_setup()


func _refresh_duel_setup() -> void:
	_clear_event_box()
	var head := HBoxContainer.new()
	var title := _label(tr("UI_DUEL_TITLE"), C_RED, 22)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_close_button(_close_event_card))
	_event_box.add_child(head)
	_event_box.add_child(_wrap_label(tr("UI_DUEL_SPAR_DESC"), C_MUTED, 13))
	# 選人
	_event_box.add_child(_label(tr("UI_DUEL_PICK"), C_INK, 14))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	for d in sim.disciples:
		if d.is_away():
			continue
		var idx := _duel_pick.find(d.id)
		var b := Button.new()
		b.text = d.name + ("（%s）" % tr("UI_DUEL_SIDE_%d" % idx) if idx >= 0 else "")
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(142, 34)
		b.add_theme_font_size_override("font_size", 14)
		b.autowrap_mode = TextServer.AUTOWRAP_OFF
		_style_button(b, "btn_red" if idx == 0 else ("btn_green" if idx == 1 else "btn_yellow"), "btn_yellow")
		b.disabled = d.injured_days > 0 or d.punish_days > 0
		var did := d.id
		b.pressed.connect(func() -> void:
			if _duel_pick.has(did):
				_duel_pick.erase(did)
			elif _duel_pick.size() < 2:
				_duel_pick.append(did)
			_refresh_duel_setup())
		grid.add_child(b)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(296, mini(int(ceil(sim.disciples.size() / 2.0)), 4) * 40)
	scroll.add_child(grid)
	_event_box.add_child(scroll)
	for did in _duel_pick:
		var selected := sim.get_disciple(did)
		if selected == null:
			continue
		var fighter := sim.duel_fighter(selected, 0)
		var costs := PackedStringArray()
		for sp in fighter.spells:
			if _duel_mode == "spar" and bool(sp.get("evil", false)):
				continue
			costs.append(t("UI_DUEL_COST", {"spell": tr(sp.name_key), "cost": sp.cost}))
		_event_box.add_child(_wrap_label(t("UI_DUEL_PREVIEW", {"name": selected.name,
			"max": int(floor(float(fighter.max_mp))), "spells": " / ".join(costs),
			"weapon": tr(fighter.weapon_name_key)}), C_MUTED, 12))
	# 帶符
	var have := int(floor(float(sim.stock.get("talisman", 0.0))))
	var cap := mini(sim.duel_talisman_max(_duel_mode), have / 2)
	_duel_tal = clampi(_duel_tal, 0, maxi(cap, 0))
	var tal := HBoxContainer.new()
	tal.add_theme_constant_override("separation", 6)
	var minus := _card_button("-", "btn_yellow", func() -> void:
		_duel_tal = maxi(_duel_tal - 1, 0)
		_refresh_duel_setup(), _duel_tal <= 0)
	minus.custom_minimum_size = Vector2(40, 32)
	tal.add_child(minus)
	var tl := _label(t("UI_DUEL_TAL", {"n": _duel_tal, "have": have}), Color("#9a5a2a"), 14)
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tal.add_child(tl)
	var plus := _card_button("+", "btn_yellow", func() -> void:
		_duel_tal = mini(_duel_tal + 1, cap)
		_refresh_duel_setup(), _duel_tal >= cap)
	plus.custom_minimum_size = Vector2(40, 32)
	tal.add_child(plus)
	_event_box.add_child(tal)
	# 開打
	var why := ""
	if _duel_pick.size() < 2:
		why = "DUEL_NO_PAIR"
	else:
		why = sim.duel_block_reason(sim.get_disciple(_duel_pick[0]), sim.get_disciple(_duel_pick[1]), _duel_mode)
	var go := _card_button(tr("UI_DUEL_START"), "btn_red", _on_duel_start, why != "")
	go.custom_minimum_size = Vector2(0, 42)
	_event_box.add_child(go)
	if why != "" and _duel_pick.size() == 2:
		_event_box.add_child(_label(tr(why), C_MUTED, 13))
	_place_event_panel()


func _on_duel_start() -> void:
	var duel := sim.start_duel(int(_duel_pick[0]), int(_duel_pick[1]), _duel_mode, _duel_tal, _duel_tal)
	if duel == null:
		return
	_hide_event_panel()
	_open_duel(duel)


func _open_duel(duel: DuelSim) -> void:
	_select(-1)
	_set_tab(-1)
	var used := {}
	for i in 2:
		var d: Disciple = _gm_duel_fighters[i] if (_gm_duel_active and i < _gm_duel_fighters.size()) else sim.get_disciple(int(duel.fighters[i].id))
		_duel_view.skins[i] = ArtLibrary.member_skin(d)
		_duel_view.appearances[i] = d.appearance.duplicate()
		_duel_view.realm_texts[i] = _realm_text(d)
		used[d.id] = true
	var watchers: Array = []
	for d in sim.disciples:
		if not used.has(d.id) and not d.is_away() and watchers.size() < 8:
			# 圍觀弟子用自己的外觀（跟地圖上、比武台上同一個樣子），舊存檔沒有外觀才退回職司服裝
			var head := String(d.appearance.get("head", ""))
			watchers.append(head if ArtLibrary.data().get("characters", {}).has(head) else ArtLibrary.skin_for_job(d.job, d.look_index()))
	_duel_view.spectators = [] if duel.mode == "private" else watchers
	_duel_view.set_meta("competition_title", _tournament_title() if _tournament_match_open else (tr("UI_GM_DUEL") if _gm_duel_active else ""))
	_duel_view.floor_level = 3 if _gm_duel_active else maxi(sim.building_level("training"), 0)
	_duel_view.set_meta("result_line", "")
	_duel_view.open(duel)


## 比武結束（只會呼叫一次）：結算、寫日誌、戰死的人從地圖和名冊拿掉。
func _on_duel_over(duel: DuelSim) -> void:
	if _gm_duel_active:
		var win_i := int(duel.result.get("winner", -1))
		var lose_i := int(duel.result.get("loser", -1))
		if win_i >= 0 and lose_i >= 0:
			var out_key := "DUEL_RES_" + String(duel.result.get("outcome", "surrender")).to_upper()
			_duel_view.set_meta("result_line", t(out_key, {"winner": duel.fighters[win_i].name, "loser": duel.fighters[lose_i].name}))
		return
	var before := sim.history.size()
	var res := {"dead": -1}
	if _tournament_match_open:
		sim.finish_tournament_match(duel)
	else:
		res = sim.finish_duel(duel)
	for j in range(before, sim.history.size()):
		_append_log(sim.history[j])
	if sim.history.size() > before:
		_duel_view.set_meta("result_line", render_event(sim.history[-1]))
	if int(res.dead) >= 0:
		_remove_disciple_view(int(res.dead))
	_autosave()


func _on_duel_close() -> void:
	if _gm_duel_active:
		_gm_duel_active = false
		_gm_duel_fighters.clear()
		_show_gm_duel_setup(_gm_duel_from_title)
		return
	var was_tournament := _tournament_match_open
	_tournament_match_open = false
	_move_sprites()
	_refresh_all()
	if _poll_grievances():
		return
	if was_tournament or _tournament_after_card:
		_tournament_after_card = false
		_show_tournament()


# ───────────────────────── GM 測試比武沙盒 ─────────────────────────

func _show_gm_duel_setup(from_title: bool) -> void:
	_gm_duel_from_title = from_title
	_select(-1)
	_clear_event_box()
	var head := HBoxContainer.new()
	var title := _label(tr("UI_GM_DUEL_TITLE"), C_RED, 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_close_button(_close_gm_duel_setup))
	_event_box.add_child(head)

	# 比武模式：點到為止／生死格鬥／野外私鬥
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 6)
	for pair in [["spar", "UI_DUEL_SPAR"], ["death", "UI_DUEL_DEATH"], ["private", "UI_GM_MODE_PRIVATE"]]:
		var m_id: String = pair[0]
		var active := String(_gm_cfg.mode) == m_id
		var mb := _card_button(tr(pair[1]), "btn_red" if active else "btn_yellow", func() -> void:
			_gm_cfg.mode = m_id
			_show_gm_duel_setup(_gm_duel_from_title)
		)
		mb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mb.custom_minimum_size = Vector2(0, 34)
		mode_row.add_child(mb)
	_event_box.add_child(mode_row)

	# 紅／藍雙方配裝表（可捲動，手機直屏也能順暢點選）
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.custom_minimum_size = Vector2(0, clampf(size.y * 0.48, 240.0, 420.0))
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	list.add_child(_gm_side_block("a", tr("UI_GM_SIDE_A"), C_RED))
	list.add_child(_gm_side_block("b", tr("UI_GM_SIDE_B"), Color("#2c5f8a")))
	sc.add_child(list)
	_event_box.add_child(sc)

	# 底部按鈕：隨機配裝＋開打
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	var rnd_btn := _card_button(tr("UI_GM_RANDOM"), "btn_yellow", _gm_randomize)
	rnd_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rnd_btn.custom_minimum_size = Vector2(0, 42)
	foot.add_child(rnd_btn)
	var go_btn := _card_button(tr("UI_DUEL_START"), "btn_red", _on_gm_duel_start)
	go_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	go_btn.custom_minimum_size = Vector2(0, 42)
	foot.add_child(go_btn)
	_event_box.add_child(foot)
	_place_event_panel()


func _close_gm_duel_setup() -> void:
	_hide_event_panel()
	if _gm_duel_from_title and is_instance_valid(_start_screen):
		_start_screen.show()
		var audio := get_node_or_null("/root/SectAudio")
		if audio != null:
			audio.play_music("title")


func _gm_side_block(side_key: String, heading: String, accent: Color) -> PanelContainer:
	var cfg: Dictionary = _gm_cfg[side_key]
	var box := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.95, 0.90, 0.78, 0.72)
	sb.border_color = accent
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(8)
	box.add_theme_stylebox_override("panel", sb)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	vb.add_child(_label(heading, accent, 15))

	# 境界選項（1~12）
	var realms: Array = []
	for r in range(1, 13):
		var tmp := Disciple.new()
		tmp.realm = r
		realms.append([r, _realm_text(tmp)])
	vb.add_child(_gm_option_row(tr("UI_GM_REALM"), realms, int(cfg.realm), func(v: Variant) -> void: cfg.realm = int(v)))

	# 武器選項（拳頭 + 全部武器）
	var weapons: Array = [["", tr("WEAPON_FISTS")]]
	for wid in sim.data.weapons.weapons:
		var wd: Dictionary = sim.data.weapons.weapons[wid]
		weapons.append([wid, "%s (+%d)" % [tr(wd.name_key), int(wd.damage)]])
	vb.add_child(_gm_option_row(tr("UI_GM_WEAPON"), weapons, String(cfg.weapon), func(v: Variant) -> void: cfg.weapon = String(v)))

	# 基本功／兵器流、進攻功法、防守功法
	var basic_opts: Array = [["", tr("UI_GM_NONE")]]
	var atk_opts: Array = [["", tr("UI_GM_NONE")]]
	var def_opts: Array = [["", tr("UI_GM_NONE")]]
	for tid in sim.data.techniques.techniques:
		var td: Dictionary = sim.data.techniques.techniques[tid]
		if td.has("duel"):
			var dk: String = String(td.duel.get("kind", ""))
			var label := "%s (%dMP)" % [tr(td.name_key), int(td.duel.get("cost", 0))]
			if dk in ["shield", "heal", "blink_back"]:
				def_opts.append([tid, label])
			else:
				atk_opts.append([tid, label])
		elif td.has("battle_modifiers") or String(td.kind) == "cultivate":
			basic_opts.append([tid, tr(td.name_key)])
	vb.add_child(_gm_option_row(tr("UI_GM_BASIC_TECH"), basic_opts, String(cfg.get("basic", "")), func(v: Variant) -> void: cfg.basic = String(v)))
	vb.add_child(_gm_option_row(tr("UI_GM_ATK_TECH"), atk_opts, String(cfg.atk), func(v: Variant) -> void: cfg.atk = String(v)))
	vb.add_child(_gm_option_row(tr("UI_GM_DEF_TECH"), def_opts, String(cfg.def), func(v: Variant) -> void: cfg.def = String(v)))

	# 功法層數 & 符籙
	var lvs: Array = []
	for lv in range(1, 6):
		lvs.append([lv, "Lv.%d" % lv])
	vb.add_child(_gm_option_row(tr("UI_GM_TECH_LV"), lvs, int(cfg.lv), func(v: Variant) -> void: cfg.lv = int(v)))
	var tals: Array = [[0, "0"], [2, "2"], [5, "5"]]
	vb.add_child(_gm_option_row(tr("UI_GM_TALISMAN"), tals, int(cfg.tal), func(v: Variant) -> void: cfg.tal = int(v)))

	box.add_child(vb)
	return box


func _gm_option_row(caption: String, items: Array, current: Variant, on_pick: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var lbl := _label(caption, C_INK, 14)
	lbl.custom_minimum_size.x = 76
	row.add_child(lbl)
	var opt := OptionButton.new()
	opt.focus_mode = Control.FOCUS_NONE
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt.add_theme_font_size_override("font_size", 14)
	opt.add_theme_color_override("font_color", C_INK)
	opt.add_theme_color_override("font_hover_color", C_INK)
	opt.add_theme_color_override("font_pressed_color", C_INK)
	var osb := StyleBoxFlat.new()
	osb.bg_color = Color("#f8f1df")
	osb.border_color = Color("#8b6f47")
	osb.set_border_width_all(1)
	osb.set_corner_radius_all(4)
	osb.content_margin_left = 8
	osb.content_margin_right = 8
	osb.content_margin_top = 4
	osb.content_margin_bottom = 4
	opt.add_theme_stylebox_override("normal", osb)
	opt.add_theme_stylebox_override("hover", osb)
	opt.add_theme_stylebox_override("pressed", osb)
	var sel := 0
	for i in items.size():
		opt.add_item(String(items[i][1]), i)
		if items[i][0] == current:
			sel = i
	opt.select(sel)
	opt.item_selected.connect(func(idx: int) -> void:
		if idx >= 0 and idx < items.size():
			on_pick.call(items[idx][0])
	)
	row.add_child(opt)
	return row


func _gm_randomize() -> void:
	var wids: Array = [""]
	wids.append_array(sim.data.weapons.weapons.keys())
	var basics: Array = [""]
	var atks: Array = [""]
	var defs: Array = [""]
	for tid in sim.data.techniques.techniques:
		var td: Dictionary = sim.data.techniques.techniques[tid]
		if td.has("duel"):
			if String(td.duel.get("kind", "")) in ["shield", "heal", "blink_back"]:
				defs.append(tid)
			else:
				atks.append(tid)
		elif td.has("battle_modifiers") or String(td.kind) == "cultivate":
			basics.append(tid)
	for side_key in ["a", "b"]:
		var c: Dictionary = _gm_cfg[side_key]
		c.realm = rng.randi_range(2, 11)
		c.weapon = wids[rng.randi_range(0, wids.size() - 1)]
		c.basic = basics[rng.randi_range(1, basics.size() - 1)] if basics.size() > 1 else ""
		c.atk = atks[rng.randi_range(1, atks.size() - 1)] if atks.size() > 1 else ""
		c.def = defs[rng.randi_range(0, defs.size() - 1)]
		c.lv = rng.randi_range(1, 5)
		c.tal = [0, 2, 5][rng.randi_range(0, 2)]
	_show_gm_duel_setup(_gm_duel_from_title)


func _make_gm_disciple(side_idx: int, cfg: Dictionary) -> Disciple:
	var d := Disciple.new()
	d.id = -100 - side_idx
	d.name = tr("UI_GM_FIGHTER_A" if side_idx == 0 else "UI_GM_FIGHTER_B")
	d.realm = int(cfg.realm)
	d.root = 68
	d.constitution = 68
	d.comprehension = 68
	d.element = ["metal", "wood", "water", "fire", "earth"][side_idx % 5]
	d.weapon_id = String(cfg.weapon)
	d.job = "drill"
	d.look = side_idx + 1
	if side_idx < sim.disciples.size():
		d.appearance = sim.disciples[side_idx].appearance.duplicate()
	var lv := int(cfg.lv)
	var basic_t := String(cfg.get("basic", ""))
	var atk := String(cfg.atk)
	var def_t := String(cfg.def)
	if basic_t != "":
		d.tech_levels[basic_t] = lv
		d.technique = basic_t
	if atk != "":
		d.tech_levels[atk] = lv
		if d.technique == "":
			d.technique = atk
		else:
			d.tech_side["attack"] = atk
	if def_t != "":
		d.tech_levels[def_t] = lv
		if d.technique == "":
			d.technique = def_t
		else:
			d.tech_side["defense"] = def_t
	return d


func _on_gm_duel_start() -> void:
	var da := _make_gm_disciple(0, _gm_cfg.a)
	var db := _make_gm_disciple(1, _gm_cfg.b)
	_gm_duel_fighters = [da, db]
	_gm_duel_active = true
	var fa := sim.duel_fighter(da, int(_gm_cfg.a.tal))
	var fb := sim.duel_fighter(db, int(_gm_cfg.b.tal))
	var duel := DuelSim.new(fa, fb, String(_gm_cfg.mode), rng.randi(), sim.data)
	_hide_event_panel()
	_open_duel(duel)


func _remove_disciple_view(id: int) -> void:
	if _sprites.has(id):
		_sprites[id].queue_free()
		_sprites.erase(id)
	_last_location.erase(id)
	for b in _list_box.get_children():
		if b.has_meta("id") and int(b.get_meta("id")) == id:
			_list_box.remove_child(b)
			b.queue_free()
	if _selected_id == id:
		_select(-1)


# ───────────────────────── 宗門大比 ─────────────────────────

func _person_name(id: int) -> String:
	var person := sim.get_disciple(id)
	return person.name if person != null else tr("UI_COMPETITION_TBD")


func _tournament_title() -> String:
	var kind := String(sim.tournament.get("kind", "public"))
	return tr("UI_TOURN_KIND_" + kind.to_upper())


func _modal_heading(title: String, close: Callable = Callable()) -> void:
	var row := HBoxContainer.new()
	var l := _label(title, C_RED, 21)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	if close.is_valid():
		row.add_child(_close_button(close))
	_event_box.add_child(row)


func _open_tournament_panel() -> void:
	_picked_tournament.clear()
	_show_tournament()


func _show_tournament() -> void:
	_select(-1)
	_set_tab(-1)
	_clear_event_box()
	if sim.tournament.is_empty():
		_modal_heading(tr("UI_COMPETITION"), _close_event_card)
		_event_box.add_child(_wrap_label(tr("UI_COMPETITION_RULES"), C_INK, 14))
		var candidates := sim.tournament_candidates()
		var sc := ScrollContainer.new()
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.custom_minimum_size = Vector2(294, minf(164.0, maxf(40.0, ceilf(candidates.size() / 2.0) * 36.0)))
		var grid := GridContainer.new()
		grid.columns = 2
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for id in candidates:
			var color := "btn_green" if _picked_tournament.has(id) else "btn_yellow"
			var d := sim.get_disciple(id)
			var entrant := _card_button(d.name + " · " + _realm_text(d), color, _pick_tournament.bind(id))
			entrant.custom_minimum_size.x = 142
			grid.add_child(entrant)
		sc.add_child(grid)
		_event_box.add_child(sc)
		var valid := _picked_tournament.size() == 4 and sim.can_start_tournament("public", _picked_tournament)
		var start := _card_button(t("UI_COMPETITION_START", {"n": _picked_tournament.size()}),
			"btn_green", _start_tournament, not valid)
		_event_box.add_child(start)
		if candidates.size() < 4:
			_event_box.add_child(_wrap_label(tr("UI_COMPETITION_NEED_FOUR"), C_MUTED, 13))
		elif sim.total_days - sim.last_public_tournament_day < 30:
			_event_box.add_child(_wrap_label(t("UI_COMPETITION_COOLDOWN",
				{"n": 30 - (sim.total_days - sim.last_public_tournament_day)}), C_MUTED, 13))
	else:
		_modal_heading(_tournament_title(), _close_event_card)
		_event_box.add_child(_wrap_label(tr("UI_COMPETITION_NONLETHAL"), C_INK, 14))
		var ix := 0
		for match_data in sim.tournament.get("matches", []):
			var a := _person_name(int(match_data.get("a", -1)))
			var b := _person_name(int(match_data.get("b", -1)))
			var label := t("UI_COMPETITION_PAIR", {"round": tr("UI_COMPETITION_FINAL" if ix >= 2 else "UI_COMPETITION_SEMI"),
				"n": ix + 1, "a": a, "b": b})
			var win := int(match_data.get("winner", -1))
			if win >= 0:
				label += "  " + t("UI_COMPETITION_WIN", {"name": _person_name(win)})
			_event_box.add_child(_wrap_label(label, C_JADE if win >= 0 else C_INK, 14))
			ix += 1
		if String(sim.tournament.get("status", "")) == "finished":
			_event_box.add_child(_wrap_label(t("UI_COMPETITION_CHAMPION",
				{"name": _person_name(int(sim.tournament.get("winner", -1)))}), C_RED, 17))
			_event_box.add_child(_card_button(tr("UI_CARD_OK"), "btn_green", _clear_tournament_result))
		else:
			_event_box.add_child(_card_button(tr("UI_COMPETITION_WATCH"), "btn_green", _watch_tournament_match))
	_place_event_panel()


func _pick_tournament(id: int) -> void:
	if _picked_tournament.has(id):
		_picked_tournament.erase(id)
	elif _picked_tournament.size() < 4:
		_picked_tournament.append(id)
	_show_tournament()


func _start_tournament() -> void:
	var started: Array[bool] = [false]
	_run_command(func() -> void: started[0] = sim.start_tournament("public", _picked_tournament))
	if not started[0]:
		_show_toast(tr("UI_COMPETITION_UNAVAILABLE"))
	_show_tournament()


func _clear_tournament_result() -> void:
	_run_command(func() -> void: sim.clear_tournament_result())
	_close_event_card()


func _watch_tournament_match() -> void:
	var before := sim.history.size()
	var duel := sim.open_tournament_match()
	for j in range(before, sim.history.size()):
		_append_log(sim.history[j])
	_autosave()
	if duel == null:
		if String(sim.tournament.get("status", "")) != "finished":
			_show_toast(tr("UI_COMPETITION_UNAVAILABLE"))
		_show_tournament()
		return
	_hide_event_panel()
	_tournament_match_open = true
	_open_duel(duel)


# ───────────────────────── 弟子恩怨、場外決鬥 ─────────────────────────

func _poll_grievances() -> bool:
	if _event_panel.visible or _duel_view.visible:
		return false
	if not sim.pending_private_duel.is_empty():
		_autosave()
		_show_private_pending()
		return true
	if not sim.pending_grievance_alert.is_empty():
		_autosave()
		_show_grievance_alert()
		return true
	return false


func _grievance_pair(row: Dictionary) -> String:
	return t("UI_GRIEVANCE_PAIR", {"from": _person_name(int(row.get("from", -1))),
		"to": _person_name(int(row.get("to", -1)))})


func _show_grievances(disciple_id: int) -> void:
	_clear_event_box()
	_modal_heading(tr("UI_GRIEVANCE_TITLE"), _close_event_card)
	var rows := sim.grievance_rows(disciple_id)
	if rows.is_empty():
		_event_box.add_child(_wrap_label(tr("UI_GRIEVANCE_NONE"), C_MUTED, 14))
	else:
		var sc := ScrollContainer.new()
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.custom_minimum_size = Vector2(294, minf(290.0, float(rows.size()) * 58.0))
		var list := VBoxContainer.new()
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sc.add_child(list)
		_event_box.add_child(sc)
		for row in rows:
			var risk := tr(String(row.get("risk_key", "")))
			var button := _card_button(_grievance_pair(row) + " · " + risk, "btn_yellow",
				_show_grievance_case.bind(row, false))
			list.add_child(button)
	_place_event_panel()


func _show_grievance_alert() -> void:
	var row: Dictionary = sim.pending_grievance_alert.duplicate()
	_show_grievance_case(row, true)


func _show_grievance_case(row: Dictionary, alert: bool) -> void:
	_select(-1)
	_set_tab(-1)
	_clear_event_box()
	_modal_heading(tr("UI_GRIEVANCE_WARNING" if alert else "UI_GRIEVANCE_TITLE"))
	_event_box.add_child(_wrap_label(_grievance_pair(row) + " · " + tr(String(row.get("risk_key", ""))), C_RED, 16))
	var clue := String(row.get("clue_key", ""))
	if clue != "":
		_event_box.add_child(_wrap_label(tr(clue), C_INK, 14))
	var safe_days := int(row.get("separated_days", 0))
	if safe_days > 0:
		_event_box.add_child(_wrap_label(t("UI_GRIEVANCE_SEPARATED", {"n": safe_days}), C_JADE, 13))
	if bool(row.get("high", false)):
		_event_box.add_child(_wrap_label(tr("UI_GRIEVANCE_WARNING_DESC"), C_MUTED, 13))
	var id_a := int(row.get("from", -1))
	var id_b := int(row.get("to", -1))
	for action in ["separate", "investigate", "compensate", "ward", "punish"]:
		var label := tr("UI_GRIEVANCE_ACT_" + action.to_upper())
		_event_box.add_child(_card_button(label, "btn_red" if action == "punish" else "btn_yellow",
			_apply_grievance_action.bind(id_a, id_b, action, alert), not sim.grievance_action_ok(id_a, id_b, action)))
	_event_box.add_child(_card_button(tr("UI_GRIEVANCE_LEAVE"), "btn_green", _leave_grievance_case.bind(alert)))
	_place_event_panel()


func _apply_grievance_action(a: int, b: int, action: String, alert: bool) -> void:
	var before := sim.history.size()
	var done: Array[bool] = [false]
	_run_command(func() -> void: done[0] = sim.intervene_grievance(a, b, action))
	if not done[0]:
		_show_toast(tr("UI_GRIEVANCE_UNAVAILABLE"))
		return
	if alert:
		sim.dismiss_grievance_alert()
		_autosave()
	var updated: Dictionary = {}
	for row in sim.grievance_rows(a):
		if int(row.from) == a and int(row.to) == b:
			updated = row
			break
	_clear_event_box()
	_modal_heading(tr("UI_GRIEVANCE_INTERVENTION"))
	if sim.history.size() > before:
		_event_box.add_child(_wrap_label(render_event(sim.history[-1]), C_INK, 15))
	if not updated.is_empty():
		_event_box.add_child(_card_button(tr("UI_GRIEVANCE_CONTINUE_CASE"), "btn_yellow",
			_show_grievance_case.bind(updated, false)))
	_event_box.add_child(_card_button(tr("UI_CARD_OK"), "btn_green", _close_event_card))
	_place_event_panel()


func _leave_grievance_case(alert: bool) -> void:
	if alert:
		sim.dismiss_grievance_alert()
		_autosave()
	_close_event_card()


func _show_private_pending() -> void:
	var row: Dictionary = sim.pending_private_duel
	_select(-1)
	_set_tab(-1)
	_clear_event_box()
	_modal_heading(tr("UI_GRIEVANCE_PRIVATE"))
	_event_box.add_child(_wrap_label(_grievance_pair(row), C_RED, 17))
	_event_box.add_child(_wrap_label(tr("UI_GRIEVANCE_PRIVATE_DESC"), C_INK, 15))
	_event_box.add_child(_card_button(tr("UI_GRIEVANCE_STOP_BEFORE"),
		"btn_green", _stop_private_before.bind(int(row.get("from", -1)), int(row.get("to", -1))),
		not sim.grievance_action_ok(int(row.get("from", -1)), int(row.get("to", -1)), "separate")))
	_event_box.add_child(_card_button(tr("UI_GRIEVANCE_WATCH"), "btn_red", _enter_private_duel))
	_place_event_panel()


func _stop_private_before(a: int, b: int) -> void:
	var done: Array[bool] = [false]
	_run_command(func() -> void: done[0] = sim.intervene_grievance(a, b, "separate"))
	if done[0]:
		_close_event_card()
	else:
		_show_toast(tr("UI_GRIEVANCE_UNAVAILABLE"))


func _enter_private_duel() -> void:
	var before := sim.history.size()
	var duel := sim.start_private_duel()
	for j in range(before, sim.history.size()):
		_append_log(sim.history[j])
	_hide_event_panel()
	_autosave()
	if duel != null:
		_open_duel(duel)
	else:
		_show_toast(tr("UI_GRIEVANCE_UNAVAILABLE"))


# ───────────────────────── 上級宗門與守山門之戰 ─────────────────────────
# 規則在模擬層 OverlordRules；這裡只有畫面：議事大廳卡片的摘要、上級宗門面板、備戰畫面、戰報。

func _overlord_color() -> Color:
	return C_RED if sim.displeasure >= 60.0 else (Color("#b07a2a") if sim.displeasure >= 30.0 else C_JADE)


## 議事大廳卡片上的一小塊：關係、貢金、戰事倒數、打開面板的按鈕。
func _overlord_summary() -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.add_child(HSeparator.new())
	if not sim.vassal:
		box.add_child(_label(t("OV_FREE_TITLE", {"overlord": sim.overlord_name}), C_JADE, 15))
		return box
	box.add_child(_label(t("OV_TITLE", {"overlord": sim.overlord_name}), C_INK, 15))
	box.add_child(_label(t("OV_REL_LINE", {"rel": tr(sim.overlord_relation_key()), "d": int(sim.displeasure)}), _overlord_color(), 14))
	box.add_child(_label(t("OV_TRIBUTE_LINE", {"t": sim.tribute_now, "debt": sim.tribute_debt}), C_MUTED, 13))
	if sim.war_days_left() >= 0:
		box.add_child(_label(t("OV_WAR_COUNTDOWN", {"overlord": sim.overlord_name, "n": sim.war_days_left()}), C_RED, 14))
	var b := _card_button(tr("OV_BTN_OPEN"), "btn_yellow", _show_overlord_panel)
	b.custom_minimum_size = Vector2(0, 36)
	box.add_child(b)
	return box


func _show_overlord_panel() -> void:
	_select(-1)
	_ov_confirm = false
	_refresh_overlord_panel()


func _refresh_overlord_panel() -> void:
	_clear_event_box()
	var head := HBoxContainer.new()
	var title := _label(t("OV_TITLE", {"overlord": sim.overlord_name}) if sim.vassal else t("OV_FREE_TITLE", {"overlord": sim.overlord_name}), C_RED, 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_close_button(_hide_event_panel))
	_event_box.add_child(head)
	if not sim.vassal:
		_event_box.add_child(_wrap_label(tr("OV_FREE_DESC"), C_JADE, 15))
		_place_event_panel()
		return
	_event_box.add_child(_bar_row(tr(sim.overlord_relation_key()), sim.displeasure, _overlord_color(), "%d" % int(sim.displeasure)))
	_event_box.add_child(_label(t("OV_TRIBUTE_LINE", {"t": sim.tribute_now, "debt": sim.tribute_debt}), C_INK, 14))
	if sim.tribute_withheld:
		_event_box.add_child(_wrap_label(tr("OV_WITHHELD_NOTE"), C_RED, 13))
	if sim.war_days_left() >= 0:
		_event_box.add_child(_label(t("OV_WAR_COUNTDOWN", {"overlord": sim.overlord_name, "n": sim.war_days_left()}), C_RED, 15))
	_event_box.add_child(_wrap_label(tr("OV_HELP"), C_MUTED, 13))
	# 補繳欠款
	if sim.tribute_debt > 0:
		var pay := OverlordRules.pay_debt_amount(sim)
		_event_box.add_child(_ov_button(t("OV_BTN_PAY_DEBT", {"s": pay}), "btn_green", func() -> void: sim.pay_overlord_debt(), pay <= 0))
	# 送禮
	var g: Dictionary = sim.data.overlord.gift
	var gift_why := sim.overlord_gift_block_reason()
	_event_box.add_child(_ov_button(t("OV_BTN_GIFT", {"s": int(g.cost), "r": int(g.relief)}), "btn_green", func() -> void: sim.send_overlord_gift(), gift_why != ""))
	if gift_why == "OV_GIFT_COOLDOWN":
		_event_box.add_child(_label(tr(gift_why), C_MUTED, 12))
	# 暫緩／恢復納貢
	var on := sim.tribute_withheld
	_event_box.add_child(_ov_button(tr("OV_BTN_RESUME" if on else "OV_BTN_WITHHOLD"), "btn_yellow", func() -> void: sim.set_tribute_withheld(not on)))
	# 贖身
	var buy_why := sim.buyout_block_reason()
	_event_box.add_child(_ov_button(t("OV_BTN_BUYOUT", {"s": sim.buyout_cost()}), "btn_yellow", func() -> void: sim.buy_freedom(), buy_why != ""))
	if buy_why != "" and buy_why != "UI_NEED_STONES":
		_event_box.add_child(_wrap_label(tr(buy_why), C_MUTED, 12))
	# 翻臉獨立（要按兩次）
	var ind_why := sim.independence_block_reason()
	if _ov_confirm and ind_why == "":
		var w: Dictionary = sim.data.overlord.war
		var ec: Dictionary = w.enemy_count
		var n := mini(int(ec.base) + sim.total_days / int(ec.per_days), int(ec.max)) + int(ec.independence_extra)
		_event_box.add_child(_wrap_label(t("OV_INDEP_WARN", {"overlord": sim.overlord_name, "d": int(w.warning_days), "n": n}), C_RED, 14))
		_event_box.add_child(_ov_button(tr("OV_INDEP_CONFIRM"), "btn_red", func() -> void: sim.declare_independence(), false, true))
	else:
		_event_box.add_child(_card_button(tr("OV_BTN_INDEPENDENCE"), "btn_red", func() -> void:
			_ov_confirm = true
			_refresh_overlord_panel(), ind_why != ""))
		if ind_why == "OV_RETRY_LATER":
			_event_box.add_child(_label(t(ind_why, {"n": sim.independence_retry_day - sim.total_days}), C_MUTED, 12))
		elif ind_why == "OV_AT_WAR":
			_event_box.add_child(_label(tr(ind_why), C_MUTED, 12))
	_place_event_panel()


## 上級宗門面板的按鈕：執行指令、寫日誌、存檔，再刷新面板（close = 做完關掉面板）。
func _ov_button(text: String, style: String, cmd: Callable, disabled: bool = false, close: bool = false) -> Button:
	var b := _card_button(text, style, func() -> void:
		_run_command(cmd)
		if close:
			_hide_event_panel()
		else:
			_refresh_overlord_panel(), disabled)
	b.custom_minimum_size = Vector2(0, 40)
	return b


## 備戰畫面：敵軍名單、我方人數、勝算、掌門要不要出戰、迎戰或投降。這段期間時間停住。
func _show_war_prep() -> void:
	if not sim.war_ready():
		return
	_select(-1)
	_war_master_join = sim.master_can_fight()
	_refresh_war_prep()


func _refresh_war_prep() -> void:
	_clear_event_box()
	var kind := String(sim.overlord_war.kind)
	_event_box.add_child(_label(t("OV_WAR_TITLE_" + kind.to_upper(), {"overlord": sim.overlord_name}), C_RED, 22))
	var est := sim.war_estimate(_war_master_join)
	_event_box.add_child(_label(t("OV_WAR_FOES", {"n": est.count_theirs, "p": int(est.theirs)}), C_INK, 15))
	var foes: Array = []
	for e in sim.overlord_war.enemies:
		foes.append(t("OV_WAR_FOE_LINE", {"title": tr(String(e.title)), "name": String(e.name)}))
	_event_box.add_child(_wrap_label("、".join(foes), C_MUTED, 13))
	_event_box.add_child(_wrap_label(t("OV_WAR_OURS", {"n": est.count_ours, "p": int(est.ours)}), C_INK, 15))
	var est_color := C_JADE if est.key == "OV_EST_SURE" else (Color("#b07a2a") if est.key == "OV_EST_EVEN" else C_RED)
	_event_box.add_child(_label(t("OV_WAR_EST", {"e": tr(est.key)}), est_color, 18))
	if sim.master_can_fight():
		var mb := _card_button(tr("OV_WAR_MASTER_JOIN" if _war_master_join else "OV_WAR_MASTER_STAY"),
			"btn_green" if _war_master_join else "btn_yellow", func() -> void:
				_war_master_join = not _war_master_join
				_refresh_war_prep())
		mb.custom_minimum_size = Vector2(0, 38)
		_event_box.add_child(mb)
		if _war_master_join:
			_event_box.add_child(_wrap_label(tr("OV_WAR_MASTER_RISK"), C_MUTED, 12))
	else:
		_event_box.add_child(_label(t("OV_MASTER_INJURED", {"n": sim.master.injured_days}), C_RED, 14))
	var fight := _card_button(tr("OV_WAR_FIGHT"), "btn_red", _on_war_fight)
	fight.custom_minimum_size = Vector2(0, 46)
	_event_box.add_child(fight)
	var sur := _card_button(t("OV_WAR_SURRENDER" if kind == "punish" else "OV_WAR_SURRENDER_INDEPENDENCE", {"s": sim.war_surrender_cost()}), "btn_yellow", _on_war_surrender)
	sur.custom_minimum_size = Vector2(0, 40)
	_event_box.add_child(sur)
	_place_event_panel()


func _on_war_fight() -> void:
	var before := sim.history.size()
	var report := sim.war_fight(_war_master_join)
	for i in range(before, sim.history.size()):
		_append_log(sim.history[i])
	_sync_disciples()
	_move_sprites()
	_refresh_all()
	_autosave()
	_show_war_report(report)


func _on_war_surrender() -> void:
	_run_command(func() -> void: sim.war_surrender())
	_hide_event_panel()
	_show_toast(render_event(sim.history[-1]))


func _war_line_text(line: Dictionary) -> String:
	var p: Dictionary = line.params.duplicate()
	if p.has("etitle"):
		p["etitle"] = tr(String(p.etitle))
	return t(String(line.key), p)


## 戰報：一行一句，回合標題另外上色；結尾是勝負與戰死名單。
func _show_war_report(report: Dictionary) -> void:
	_clear_event_box()
	var won := String(report.get("result", "")) == "win"
	var head := HBoxContainer.new()
	var title := _label(tr("OV_REPORT_TITLE"), C_INK, 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_label(tr("OV_REPORT_WIN" if won else "OV_REPORT_LOSE"), C_JADE if won else C_RED, 20))
	_event_box.add_child(head)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 4)
	for line in report.get("lines", []):
		var is_round := String(line.key) == "WAR_ROUND"
		list.add_child(_wrap_label(_war_line_text(line), Color("#9a5a2a") if is_round else C_INK, 14 if is_round else 15))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(300, mini(int(size.y) - 260, 420))
	scroll.add_child(list)
	_event_box.add_child(scroll)
	var names: Array = report.get("death_names", [])
	if not names.is_empty():
		_event_box.add_child(_wrap_label(t("OV_REPORT_DEATHS", {"names": "、".join(names)}), C_RED, 14))
	var ok := _card_button(tr("OV_REPORT_CLOSE"), "btn_green", _close_war_report)
	ok.custom_minimum_size = Vector2(0, 44)
	_event_box.add_child(ok)
	_place_event_panel()


func _close_war_report() -> void:
	_hide_event_panel()
	if not sim.pending_card.is_empty():
		_show_event_card()  # 掌門被俘：接著跳贖金事件


## 頂端警示條：戰事倒數最優先，其次上級震怒（不滿 60 以上），再來是暫緩納貢中。
func _refresh_warning() -> void:
	if _warn_btn == null:
		return
	var text := ""
	var p := {"overlord": sim.overlord_name}
	if sim.war_days_left() >= 0:
		text = t("OV_HUD_WAR", p.merged({"n": sim.war_days_left()}))
	elif sim.vassal and sim.displeasure >= 60.0:
		text = t("OV_HUD_ANGRY", p.merged({"rel": tr(sim.overlord_relation_key()), "d": int(sim.displeasure)}))
	elif sim.vassal and sim.tribute_withheld:
		text = t("OV_HUD_WITHHELD", p)
	_warn_btn.visible = text != ""
	_warn_btn.text = text


# ───────────────────────── 新手提示卡 ─────────────────────────
# 每張只出現一次（看過的記在 Settings 的 tips_seen，不進存檔），設定頁可以關閉或重新顯示。
# 提示 id 與順序在 data/tips.json；文字是翻譯表的 TIP_<ID>_T／TIP_<ID>_B。

func _tip_seen(id: String) -> bool:
	return id in (Settings.get_value("tips_seen") as Array)


## 觸發一張提示：沒看過才出現；正在跳別的面板就先排隊。
func _tip(id: String) -> void:
	if not tips_enabled or not _gameplay_started or _choosing_founder or not bool(Settings.get_value("show_tips")):
		return
	if _tip_seen(id) or id in _tip_queue:
		return
	_tip_queue.append(id)
	_flush_tips()


## 每次畫面刷新時看一次條件（這些提示跟遊戲狀態有關，不是跟某個按鈕有關）。
func _check_tips() -> void:
	if not _gameplay_started or _choosing_founder:
		return
	_tip("welcome")
	if sim.disciples.size() > 0 and _selected_id >= 0:
		_tip("jobs")
	if sim.vassal and sim.total_days >= 30:
		_tip("overlord")
	if sim.war_days_left() >= 0:
		_tip("war")
	if not sim.vassal and sim.star < 2:
		_tip("star")
	if sim.total_days > 5 and sim.disciples.size() >= sim.capacity():
		_tip("dorm_full")
	for job in sim.data.jobs:
		var loc := String(sim.data.jobs[job].get("location", ""))
		if loc != "" and sim.uses_work_slots(loc) and sim.crowding_mult(loc) < 0.999:
			_tip("work_slots")
			break
	_flush_tips()


## 沒有別的面板開著時，跳出排在最前面的提示。回傳有沒有跳出來。
func _flush_tips() -> bool:
	if _tip_queue.is_empty() or _tip_showing:
		return false
	if _event_panel.visible or _duel_view.visible or sim.war_ready() or not sim.pending_card.is_empty():
		return false
	var id: String = _tip_queue.pop_front()
	if _tip_seen(id):
		return _flush_tips()
	var seen: Array = (Settings.get_value("tips_seen") as Array).duplicate()
	seen.append(id)
	Settings.set_value("tips_seen", seen)
	_tip_showing = true
	_clear_event_box()
	var p := {"overlord": sim.overlord_name}
	_event_box.add_child(_label(t("TIP_%s_T" % id.to_upper(), p), C_JADE, 20))
	_event_box.add_child(_wrap_label(t("TIP_%s_B" % id.to_upper(), p), C_INK, 15))
	var ok := _card_button(tr("UI_TIP_OK"), "btn_green", func() -> void:
		_tip_showing = false
		_hide_event_panel()
		_flush_tips())
	ok.custom_minimum_size = Vector2(0, 42)
	_event_box.add_child(ok)
	_place_event_panel()
	return true


# ───────────────────────── 長老任命 ─────────────────────────
# 執法長老沿用 appoint_enforcer；工務／傳功／外務走 ElderRules（數值在 data/elders.json）。

func _elder_line(post: String, d: Disciple) -> String:
	var q := ElderRules.ability(sim, post, d) * float(sim.data.elders.styles[ElderRules.style(sim, d)].mult)
	return t("UI_ELDER_LINE", {"post": tr(sim.data.elders.posts[post].name_key),
		"style": tr(sim.data.elders.styles[ElderRules.style(sim, d)].name_key), "q": "%.2f" % q})


func _elder_summary() -> String:
	var parts: Array = []
	var e := sim.enforcer()
	if e != null:
		parts.append("%s %s" % [tr("JOB_ENFORCER"), e.name])
	for post in ElderRules.posts(sim):
		var h := sim.elder_of(post)
		if h != null:
			parts.append("%s %s" % [tr(sim.data.elders.posts[post].name_key), h.name])
	return t("UI_ELDER_SUMMARY", {"list": "、".join(parts)}) if not parts.is_empty() else tr("UI_ELDER_SUMMARY_NONE")


## 任命長老：列出四個職位（執法、工務、傳功、外務），說明、現任、這位弟子擔任的話能力多少。
func _show_elder_picker(disciple_id: int) -> void:
	var d := sim.get_disciple(disciple_id)
	if d == null:
		return
	_select(-1)
	_clear_event_box()
	var head := HBoxContainer.new()
	var title := _label(t("UI_ELDER_PICK_TITLE", {"name": d.name}), C_RED, 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_close_button(_hide_event_panel))
	_event_box.add_child(head)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	for post in ["enforcer"] + ElderRules.posts(sim):
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 1)
		var holder: Disciple
		var name_key: String
		var desc_key: String
		var style_key: String
		var q_text := ""
		if post == "enforcer":
			holder = sim.enforcer()
			name_key = "JOB_ENFORCER"
			desc_key = "ELDER_ENFORCER_DESC"
			style_key = sim.data.economy.enforcer.styles[sim.enforcer_style(d)].name_key
		else:
			var pc: Dictionary = sim.data.elders.posts[post]
			holder = sim.elder_of(post)
			name_key = pc.name_key
			desc_key = pc.desc_key
			style_key = sim.data.elders.styles[ElderRules.style(sim, d)].name_key
			q_text = "%.2f" % (ElderRules.ability(sim, post, d) * float(sim.data.elders.styles[ElderRules.style(sim, d)].mult))
		box.add_child(_label(tr(name_key), C_INK, 16))
		box.add_child(_wrap_label(tr(desc_key), C_MUTED, 13))
		box.add_child(_label(t("UI_ELDER_HOLDER", {"name": holder.name}) if holder != null else tr("UI_ELDER_VACANT"), C_MUTED, 13))
		if q_text != "":
			box.add_child(_label(t("UI_ELDER_PREVIEW", {"name": d.name, "q": q_text, "style": tr(style_key)}), C_JADE, 13))
		var p := String(post)
		var b := _card_button(tr("UI_ELDER_DO"), "btn_green", func() -> void:
			_hide_event_panel()
			if p == "enforcer":
				_on_appoint(disciple_id)
			else:
				_on_appoint_elder(p, disciple_id)
			_select(disciple_id), holder == d)
		b.custom_minimum_size = Vector2(0, 34)
		box.add_child(b)
		list.add_child(box)
		list.add_child(HSeparator.new())
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(300, mini(int(size.y) - 220, 460))
	scroll.add_child(list)
	_event_box.add_child(scroll)
	_place_event_panel()


func _on_appoint_elder(post: String, disciple_id: int) -> void:
	_run_command(func() -> void: sim.appoint_elder(post, disciple_id))
	_move_sprites()


# ───────────────────────── 宗門升星 ─────────────────────────

func _star_text() -> String:
	var top := maxi(sim.star, sim.data.stars.levels.size() + 1)
	return "★".repeat(sim.star) + "☆".repeat(maxi(top - sim.star, 0))


## 升星面板：逐條列出條件（達成打勾）、升星後的好處，全部達成才能按「舉行升星大典」。
func _show_star_panel() -> void:
	_select(-1)
	_clear_event_box()
	var head := HBoxContainer.new()
	var title := _label(tr("STAR_TITLE"), C_RED, 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_close_button(_hide_event_panel))
	_event_box.add_child(head)
	_event_box.add_child(_label(t("STAR_NOW", {"stars": _star_text()}), C_INK, 16))
	var lv := StarRules.next_level(sim)
	if lv.is_empty():
		_event_box.add_child(_wrap_label(tr("STAR_MAX"), C_MUTED, 14))
		_place_event_panel()
		return
	_event_box.add_child(_label(t("STAR_NEXT", {"star": sim.star + 1}), C_INK, 15))
	for c in sim.star_checklist():
		var params: Dictionary = c.params.duplicate()
		for k in ["realm", "b"]:
			if params.has(k):
				params[k] = tr(String(params[k])).format({"n": params.get("n", 0)})
		var row := _wrap_label(("✔ " if c.ok else "✘ ") + t(String(c.key), params), C_JADE if c.ok else C_RED, 14)
		_event_box.add_child(row)
	var un: Dictionary = lv.get("unlock", {})
	_event_box.add_child(_wrap_label(t("STAR_UNLOCK", {"lv": int(un.get("max_building_level", 0)), "beds": int(un.get("dorm_bonus", 0))}), C_MUTED, 13))
	var reason := sim.star_block_reason()
	var btn := _card_button(t("STAR_DO", {"s": int(lv.need.get("stones", 0))}), "btn_yellow", func() -> void:
		_hide_event_panel()
		_run_command(func() -> void: sim.promote_star())
		_refresh_all()
		if not sim.pending_card.is_empty():
			_show_event_card(), reason != "")
	_event_box.add_child(btn)
	if reason != "":
		_event_box.add_child(_label(tr(reason), C_MUTED, 13))
	_place_event_panel()
