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
var _duel_confirm := false        ## 生死格鬥要按第二次確認


func _ready() -> void:
	TranslationServer.set_locale("zh_TW")
	_font = load("res://assets/fonts/jf-openhuninn-2.1.ttf")
	_load_styles()
	theme = _make_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	rng.randomize()
	sim = SectSim.new()
	var loaded := SectSim.new()
	if SaveGame.load_into(loaded):
		sim = loaded
		sim._add_log("LOG_LOADED", {})
	_build_ui()
	_spawn_sprites()
	for ev in sim.history:
		_append_log(ev)
	_refresh_all()
	if not sim.pending_card.is_empty():
		_show_event_card()  # 上次離開時卡片還沒選
	elif not sim.fair_candidates.is_empty():
		_show_fair()
	elif not sim.pending_duel.is_empty():
		_close_event_card()  # 上次事件卡選了上演武場，還沒開打


# ───────────────────────── 存檔 ─────────────────────────

## 單一存檔、自動覆寫：月結、重大事件、玩家下指令、App 切到背景時都存。
func _autosave() -> void:
	SaveGame.save(sim)


func _notification(what: int) -> void:
	if sim == null:
		return
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_CLOSE_REQUEST:
		_autosave()


## 放棄宗門重開：要連按兩次（第一次按鈕變成「確定？」），刪存檔後整個畫面重來。
func _on_show_names(on: bool) -> void:
	Settings.set_value("show_names", on)
	if _master_sprite != null:
		_master_sprite.show_name = on
		_master_sprite.queue_redraw()
	for sp in _sprites.values():
		sp.show_name = on
		sp.queue_redraw()


func _on_restart_pressed() -> void:
	if not _restart_armed:
		_restart_armed = true
		_restart_btn.text = tr("UI_RESTART_CONFIRM")
		return
	SaveGame.delete()
	get_tree().reload_current_scene()


# ───────────────────────── 時間推進 ─────────────────────────

func _process(delta: float) -> void:
	var mult: int = SPEEDS[speed]
	for s in _sprites.values():
		s.time_scale = maxf(float(mult), 0.0)
	if mult > 0 and not _event_panel.visible and not _duel_view.visible:  # 事件卡、收徒大會、派人選單、比武時時間暫停
		_day_acc += delta * mult
		while _day_acc >= DAY_SECONDS:
			_day_acc -= DAY_SECONDS
			_advance_day()
	_update_away_visibility()
	_update_fx(delta)
	_overlay.queue_redraw()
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
	_move_sprites()
	for ev in events:
		if ev.type == "fx" and ev.fx == "caught":
			_fx.append({"target": ev.target, "catcher": ev.catcher, "age": 0.0, "stamp_at": -1.0})
	_refresh_all()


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
	var taken := {}
	var names_on: bool = Settings.get_value("show_names")
	for d in sim.disciples:
		if not _sprites.has(d.id):
			_spawn_one(d, taken, names_on)
			_list_box.add_child(_make_row(d))


func _spawn_master() -> void:
	var s := DiscipleSprite.new()
	s.disciple_id = -1
	s.display_name = tr("UI_MASTER")
	s.show_name = Settings.get_value("show_names")
	s.skin = "sect_master"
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
	s.skin = ArtLibrary.skin_for_job(d.job, d.look_index())
	s.pose = _pose_for(d.activity)
	var c := _map.pick_stand_cell(d.location, rng, taken)
	taken[c] = true
	s.cell = c
	s.position = _map.cell_center(c)
	s.sitting = SIT_ACTIVITIES.has(d.activity)
	_map.add_child(s)
	_sprites[d.id] = s
	_last_location[d.id] = d.location


func _move_sprites() -> void:
	var taken := {}
	for s in _sprites.values():
		taken[s.cell] = true
	for d in sim.disciples:
		var s: DiscipleSprite = _sprites[d.id]
		s.robe = _robe_color(d)
		s.skin = ArtLibrary.skin_for_job(d.job, d.look_index())
		s.pose = _pose_for(d.activity)
		var sit := SIT_ACTIVITIES.has(d.activity)
		if _last_location.get(d.id, "") == d.location:
			s.sitting = sit
			s.queue_redraw()
			continue
		_last_location[d.id] = d.location
		taken.erase(s.cell)
		var target := _map.pick_stand_cell(d.location, rng, taken)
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


func render_event(ev: Dictionary) -> String:
	var p: Dictionary = ev.params.duplicate()
	for k in ev.tparams:
		p[k] = tr(ev.tparams[k])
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
		return t("UI_AWAY")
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
		var nm := tr(sim.data.map.locations[loc].name_key)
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
	_sheet.offset_top = -DOCK_H - SHEET_H
	_sheet.visible = false
	add_child(_sheet)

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
	var mrow := _card_button(tr("UI_MASTER"), "btn_red", _open_master)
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
	var av := _avatar(ArtLibrary.skin_for_job(d.job, d.look_index()), 46)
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
	_stones_label.text = str(sim.stones)
	_faith_label.text = str(int(sim.faith))
	_stones_label.add_theme_color_override("font_color", C_RED if sim.stones < 0 else C_INK)
	var a := sim.sect_alignment()
	var akey := "ALIGN_RIGHTEOUS" if a >= 25 else ("ALIGN_DEMONIC" if a <= -25 else "ALIGN_NEUTRAL")
	_date_label.text = "%s · %s" % [t("UI_DATE", {"y": sim.year, "m": sim.month, "d": sim.day}), tr(akey)]
	for b in _list_box.get_children():
		if not b.has_meta("id"):
			continue  # 掌門那一列
		var d := sim.get_disciple(b.get_meta("id"))
		var row: HBoxContainer = b.get_child(0)
		var skin := ArtLibrary.skin_for_job(d.job, d.look_index())
		if b.get_meta("skin", "") != skin:
			b.set_meta("skin", skin)
			var old_av := row.get_node_or_null("Avatar")
			if old_av != null:
				row.remove_child(old_av)
				old_av.queue_free()
			var av := _avatar(skin, 46)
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
	_map.set_buildings(sim.levels, String(sim.construction.get("loc", "")))
	if _tab == 3:
		_refresh_business()
	if _card.visible:
		_refresh_card()


func _append_log(ev: Dictionary) -> void:
	var date := "[color=#a08a68]%d/%d[/color]  " % [ev.m, ev.d]
	var text := render_event(ev)
	if String(ev.key).begins_with("LOG_MONTH") or ev.key == "LOG_UNPAID":
		text = "[color=#b8432f]%s[/color]" % text
	_log_view.append_text(date + text + "\n")
	_ticker_label.text = render_event(ev)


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
	_restart_armed = false
	_restart_btn.text = tr("UI_RESTART")


# ───────────────────────── 角色卡 ─────────────────────────

func _select(disciple_id: int) -> void:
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
	head.add_child(_avatar(ArtLibrary.skin_for_job(d.job, d.look_index()), 68))
	var nb := VBoxContainer.new()
	nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nb.add_theme_constant_override("separation", 2)
	nb.add_child(_label(d.name, C_INK, 24))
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
	head.add_child(_close_button(_select.bind(-1)))
	_card_box.add_child(head)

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
	var tlabel := _label(_tech_text(d), Color("#5b4fa0"), 13)
	tlabel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	trow.add_child(tlabel)
	var tb := Button.new()
	tb.text = tr("UI_CHANGE_TECH")
	tb.focus_mode = Control.FOCUS_NONE
	tb.custom_minimum_size = Vector2(64, 28)
	tb.add_theme_font_size_override("font_size", 12)
	_style_button(tb, "btn_yellow", "btn_yellow")
	tb.pressed.connect(_show_tech_picker.bind(d.id))
	trow.add_child(tb)
	_card_box.add_child(trow)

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
	var is_elder := d.id == sim.enforcer_id
	elder.text = tr("UI_DISMISS_ENFORCER" if is_elder else "UI_APPOINT_ENFORCER")
	_style_button(elder, "btn_yellow" if is_elder else "btn_green", "btn_green")
	if not is_elder:
		elder.add_theme_color_override("font_color", Color.WHITE)
		elder.add_theme_color_override("font_hover_color", Color.WHITE)
	elder.pressed.connect(_on_appoint.bind(d.id))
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
		if int(o.get("cost", 0)) > 0:
			text += t("UI_COST", {"s": int(o.cost)})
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
	var res := sim.resolve_card(i)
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
	row.add_child(_avatar(skin, 46))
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


func _close_event_card() -> void:
	_event_panel.visible = false
	_event_dim.visible = false
	# 事件卡選了「上演武場」
	if not sim.pending_duel.is_empty():
		var pd: Dictionary = sim.pending_duel
		sim.pending_duel = {}
		var duel := sim.start_duel(int(pd.a), int(pd.b), String(pd.mode), 0, 0, true)
		if duel == null:
			var why := sim.duel_block_reason(sim.get_disciple(int(pd.a)), sim.get_disciple(int(pd.b)), String(pd.mode), true)
			_show_toast(t("UI_DUEL_FAILED", {"why": tr(why)}))
		else:
			_open_duel(duel)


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
		parts.append([d.id, d.job, d.away_days, d.errand.get("kind", ""), d.injured_days])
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
	_biz_box.add_child(_label(tr("UI_WAREHOUSE"), C_INK, 18))
	var goods := sim.sellable_stock()
	if goods.is_empty():
		_biz_box.add_child(_label(tr("UI_EMPTY_STOCK"), C_MUTED, 14))
	else:
		var parts: Array = []
		for p in goods:
			parts.append(t("UI_STOCK_LINE", {"p": tr(m.products[p].name_key), "n": goods[p]}))
		_biz_box.add_child(_label("　".join(parts), C_INK, 15))
	var towns: Array = GameData.entries(m.towns)
	_biz_box.add_child(_label(t("UI_PRICE_HEAD", {"t1": tr(m.towns[towns[0]].name_key), "t2": tr(m.towns[towns[1]].name_key)}), C_MUTED, 12))
	for p in m.products:
		_biz_box.add_child(_label(t("UI_PRICE_LINE", {"p": tr(m.products[p].name_key), "a": "%.1f" % sim.trader_price(p), "b": "%.1f" % sim.price(towns[0], p), "c": "%.1f" % sim.price(towns[1], p)}), C_MUTED, 13))
	if not goods.is_empty():
		var est := 0.0
		for p in goods:
			est += sim.trader_price(p) * int(goods[p])
		_biz_box.add_child(_biz_button(t("UI_SELL_TRADER", {"s": int(est)}), "btn_yellow", _on_sell_trader))
		var merchants := sim.available_merchants()
		if merchants.is_empty():
			_biz_box.add_child(_label(tr("UI_NO_MERCHANT"), C_MUTED, 13))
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
		if d.errand.kind == "caravan":
			what = t("UI_ON_CARAVAN", {"town": tr(m.towns[d.errand.town].name_key)})
		else:
			what = t("UI_ON_MISSION", {"title": tr(sim.data.missions.missions[d.errand.id].title)})
		_biz_box.add_child(_label(t("UI_ON_ROAD", {"name": d.name, "what": what, "d": d.away_days}), C_JADE, 13))

	# 書鋪
	_biz_box.add_child(HSeparator.new())
	_biz_box.add_child(_label(tr("UI_BOOKSHOP"), C_INK, 18))
	if sim.book_offers.is_empty():
		_biz_box.add_child(_label(tr("UI_BOOK_EMPTY"), C_MUTED, 14))
	for i in sim.book_offers.size():
		var bid: String = sim.book_offers[i]
		var brow := HBoxContainer.new()
		var bk2 := _book_tex(bid)
		if bk2 != null:
			brow.add_child(_icon_tex(bk2, 28))
		var bcol := VBoxContainer.new()
		bcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bcol.add_theme_constant_override("separation", 0)
		bcol.add_child(_label(_tech_item_text(bid), _grade_color(bid).darkened(0.35), 15))
		var bd := _label(tr(sim.tech_data(bid).desc_key), C_MUTED, 12)
		bd.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		bd.custom_minimum_size.x = 160
		bcol.add_child(bd)
		var why_b := sim.library_block_reason(bid)
		if why_b != "":
			bcol.add_child(_label(tr(why_b), C_RED, 12))
		brow.add_child(bcol)
		var bb := _card_button(t("UI_BOOK_BUY", {"s": sim.book_price(bid)}), "btn_green", _on_buy_book.bind(i), why_b != "" or sim.stones < sim.book_price(bid))
		bb.custom_minimum_size = Vector2(96, 38)
		bb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		brow.add_child(bb)
		_biz_box.add_child(brow)

	# 任務榜
	var sep := HSeparator.new()
	_biz_box.add_child(sep)
	_biz_box.add_child(_label(tr("UI_MISSIONS"), C_INK, 18))
	if sim.mission_board.is_empty():
		_biz_box.add_child(_label(tr("UI_MISSION_EMPTY"), C_MUTED, 14))
	for i in sim.mission_board.size():
		var ms: Dictionary = sim.data.missions.missions[sim.mission_board[i]]
		var row := HBoxContainer.new()
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 0)
		var title := tr(ms.title)
		if ms.kind == "dark":
			title += "（" + tr("UI_MISSION_DARK") + "）"
		col.add_child(_label(title, C_RED if ms.kind == "dark" else C_INK, 16))
		var desc := _label(tr(ms.desc), C_MUTED, 12)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.custom_minimum_size.x = 220
		col.add_child(desc)
		var reward := str(int(ms.reward)) if int(ms.reward) > 0 else tr("UI_MISSION_REWARD_GOODS")
		col.add_child(_label(t("UI_MISSION_LINE", {"diff": int(ms.difficulty), "d": int(ms.days), "r": reward}), C_JADE, 12))
		row.add_child(col)
		var b := Button.new()
		b.text = tr("UI_MISSION_SEND")
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(56, 38)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_style_button(b, "btn_green", "btn_green")
		b.add_theme_color_override("font_color", Color.WHITE)
		b.pressed.connect(_show_mission_picker.bind(i))
		row.add_child(b)
		_biz_box.add_child(row)


func _on_buy_book(i: int) -> void:
	_run_command(func() -> void: sim.buy_book(i))
	_biz_sig = ""
	_refresh_business()


func _biz_button(text: String, style: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.custom_minimum_size = Vector2(290, 38)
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
	_event_box.add_child(_label(tr("UI_PICK_TITLE"), C_RED, 22))
	_event_box.add_child(_wrap_label(tr(ms.title) + "：" + tr(ms.desc), C_INK, 14))
	var people := sim.available_for_mission()
	people.sort_custom(func(a: Disciple, b: Disciple) -> bool: return sim.mission_chance(a, mid) > sim.mission_chance(b, mid))
	for d in people:
		var job_text := tr(sim.data.jobs[d.job].name_key) if d.job != "" else tr("UI_NO_JOB")
		var b := Button.new()
		b.text = t("UI_PICK_LINE", {"name": d.name, "job": job_text, "p": int(round(sim.mission_chance(d, mid) * 100.0))})
		b.custom_minimum_size = Vector2(290, 38)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 14)
		_style_button(b, "btn_yellow", "btn_yellow")
		b.pressed.connect(_on_send_mission.bind(d.id, board_i))
		_event_box.add_child(b)
	var cancel := Button.new()
	cancel.text = tr("UI_CANCEL")
	cancel.custom_minimum_size = Vector2(290, 38)
	cancel.focus_mode = Control.FOCUS_NONE
	cancel.flat = true
	cancel.add_theme_color_override("font_color", C_MUTED)
	cancel.pressed.connect(_close_event_card)
	_event_box.add_child(cancel)
	_place_event_panel()


func _on_send_mission(id: int, board_i: int) -> void:
	_close_event_card()
	_run_command(func() -> void: sim.send_mission(id, board_i))
	_move_sprites()
	_biz_sig = ""
	_refresh_business()


# ───────────────────────── 功法與掌門 ─────────────────────────

func _tech_text(d: Disciple) -> String:
	if d.technique == "":
		return tr("UI_TECH_NONE")
	var td := sim.tech_data(d.technique)
	var pct := int(100.0 * d.tech_progress / sim.tech_need(d, d.technique)) if d.tech_level(d.technique) < int(sim.data.techniques.max_level) else 100
	return t("UI_TECH_LINE", {"tech": tr(td.name_key), "n": d.tech_level(d.technique), "p": pct})


func _tech_item_text(id: String) -> String:
	var td := sim.tech_data(id)
	var el := tr(sim.data.talents.elements[td.element].name_key) if String(td.element) != "" else tr("UI_TECH_NO_EL")
	return t("UI_TECH_ITEM", {"name": tr(td.name_key), "g": tr(sim.data.techniques.grades[str(td.grade)].name_key), "el": el})


func _grade_color(id: String) -> Color:
	return Color(String(sim.data.techniques.grades[str(sim.tech_data(id).grade)].color))


## 換功法選單：列出藏經閣所有功法。
func _show_tech_picker(disciple_id: int) -> void:
	var d := sim.get_disciple(disciple_id)
	if d == null:
		return
	_clear_event_box()
	_event_box.add_child(_label(t("UI_TECH_PICK_TITLE", {"n": sim.library.size(), "cap": sim.library_capacity()}), C_RED, 20))
	for id in sim.library:
		var b := Button.new()
		b.text = _tech_item_text(id) + ("　" + str(d.tech_level(id)) + "層" if d.tech_level(id) > 0 else "")
		b.icon = _book_tex(id)
		b.add_theme_constant_override("icon_max_width", 20)
		b.custom_minimum_size = Vector2(290, 34)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 14)
		b.add_theme_color_override("font_color", _grade_color(id).darkened(0.35))
		_style_button(b, "btn_green" if d.technique == id else "btn_yellow", "btn_yellow")
		b.pressed.connect(func() -> void:
			_close_event_card()
			_run_command(func() -> void: sim.set_technique(d, id)))
		_event_box.add_child(b)
		var desc := _wrap_label(tr(sim.tech_data(id).desc_key), C_MUTED, 12)
		_event_box.add_child(desc)
	var cancel := Button.new()
	cancel.text = tr("UI_CANCEL")
	cancel.flat = true
	cancel.focus_mode = Control.FOCUS_NONE
	cancel.add_theme_color_override("font_color", C_MUTED)
	cancel.pressed.connect(_close_event_card)
	_event_box.add_child(cancel)
	_place_event_panel()


func _open_master() -> void:
	_selected_id = -1
	_selected_building = ""
	_master_open = true
	_card.visible = true
	_dim.visible = true
	_refresh_card()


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
	head.add_child(_avatar("sect_master", 64))
	var nb := VBoxContainer.new()
	nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nb.add_theme_constant_override("separation", 1)
	nb.add_child(_label(tr("UI_MASTER"), C_INK, 22))
	nb.add_child(_label(_realm_text(m), C_JADE, 14))
	nb.add_child(_label(t("UI_MASTER_LINE", {"root": m.root, "comp": m.comprehension, "con": m.constitution, "el": tr(sim.data.talents.elements[m.element].name_key)}), C_MUTED, 12))
	head.add_child(nb)
	head.add_child(_close_button(_select.bind(-1)))
	_card_box.add_child(head)

	var thr := sim.master_threshold()
	_card_box.add_child(_bar_row(tr("UI_CULT").split(" ")[0], 100.0 * m.cultivation / thr, Color("#5b7fb5"), "%d/%d" % [int(m.cultivation), int(thr)]))
	_card_box.add_child(_icon_line("res_faith", t("UI_FAITH_RATE", {"n": int(sim.faith), "r": "%.1f" % sim.faith_per_day()}), Color("#9a5a2a"), 14))
	_card_box.add_child(_sect_status_row())
	if sim.master_can_break():
		_card_box.add_child(_card_button(t("UI_MASTER_BREAK", {"p": int(sim.master_break_chance(false) * 100)}), "btn_green", func() -> void:
			_run_command(func() -> void: sim.master_breakthrough(false))))
		_card_box.add_child(_card_button(t("UI_MASTER_BREAK_BLESS", {"f": int(cfg.faith_bless_cost), "p": int(sim.master_break_chance(true) * 100)}), "btn_red", func() -> void:
			_run_command(func() -> void: sim.master_breakthrough(true)), sim.faith < float(cfg.faith_bless_cost)))
	else:
		_card_box.add_child(_card_button(t("UI_MASTER_INFUSE", {"f": int(cfg.faith_infuse_cost), "n": int(cfg.faith_infuse_amount)}), "btn_yellow", func() -> void:
			_run_command(func() -> void: sim.master_infuse()), sim.faith < float(cfg.faith_infuse_cost)))

	_card_box.add_child(_label(tr("UI_MASTER_TECHS"), C_INK, 15))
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
		if m.technique == id:
			item.add_child(_label(_tech_text(m), Color("#5b4fa0"), 12))
		var btns := HBoxContainer.new()
		btns.add_theme_constant_override("separation", 6)
		if m.technique != id:
			var pb := _card_button(tr("UI_MASTER_PRACTICE"), "btn_yellow", func() -> void:
				_run_command(func() -> void: sim.set_technique(sim.master, id)))
			pb.autowrap_mode = TextServer.AUTOWRAP_OFF
			pb.custom_minimum_size = Vector2(92, 30)
			pb.add_theme_font_size_override("font_size", 13)
			btns.add_child(pb)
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
	var building_here: bool = String(sim.construction.get("loc", "")) == loc

	# 圖＋名字＋等級
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	var key := "plot" if lv <= 0 else "%s_%d" % [loc, lv]
	if building_here:
		key = "construction"
	var art: Variant = ArtLibrary.prop("buildings", key)
	if art != null:
		var pic := _icon_tex(art.texture, 76)
		head.add_child(pic)
	var nb := VBoxContainer.new()
	nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nb.add_theme_constant_override("separation", 2)
	nb.add_child(_label(tr(sim.data.map.locations[loc].name_key), C_INK, 24))
	var lv_text := tr(b.level_keys[lv]) if lv <= 0 else t("UI_LEVEL_LINE", {"lv": tr(b.level_keys[lv]), "n": lv})
	nb.add_child(_label(lv_text, C_JADE, 15))
	head.add_child(nb)
	head.add_child(_close_button(_select.bind(-1)))
	_card_box.add_child(head)

	# 效果：現在 → 下一級
	var fx_key: String = b.plots[loc].effect_key
	var table: String = {"BLD_FX_JOB": "job_mult", "BLD_FX_MEDITATION": "meditation_mult", "BLD_FX_GATE": "gate_mult"}.get(fx_key, "")
	var fx_text := tr(fx_key)
	if table != "":
		var arr: Array = b[table]
		var now_m := float(arr[maxi(lv, 0)])
		var next_m := float(arr[mini(lv + 1, arr.size() - 1)])
		fx_text = t(fx_key, {"m": _mult_text(now_m)})
		if lv < int(b.max_level):
			fx_text += "（→ ×%s）" % _mult_text(next_m)
	if loc == "dorm":
		var caps: Array = b.dorm_capacity
		fx_text = t("BLD_FX_DORM_CAP", {"n": sim.capacity(), "m": caps[mini(lv + 1, caps.size() - 1)]})
	elif loc == "library":
		var cap: Array = b.library_capacity
		var mg: Array = b.library_max_grade
		var nxt := mini(maxi(lv, 0) + 1, cap.size() - 1)
		fx_text = t("BLD_FX_LIBRARY", {"n": cap[maxi(lv, 0)], "g": tr("TG_%d" % int(mg[maxi(lv, 0)])), "n2": cap[nxt], "g2": tr("TG_%d" % int(mg[nxt]))})
	elif loc == "temple":
		var tm: Array = sim.data.economy.faith.temple_mult
		fx_text = t("BLD_FX_TEMPLE", {"m": _mult_text(float(tm[maxi(lv, 0)]))}) + "（→ ×%s）" % _mult_text(float(tm[mini(maxi(lv, 0) + 1, tm.size() - 1)]))
	elif loc == "array":
		fx_text = t("BLD_FX_ARRAY", {"m": maxi(lv, 0)})
	elif loc == "training":
		fx_text = t("BLD_FX_TRAINING", {"m": _mult_text(sim.building_mult("training_skill_mult", "training")), "p": maxi(lv, 0) * int(sim.data.missions.power.training_per_level)})
	var fx := _label(fx_text, C_MUTED, 14)
	fx.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fx.custom_minimum_size.x = 290  # 自動換行的字要有寬度，不然卡片會被撐得超高
	_card_box.add_child(fx)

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
	# 議事大廳：人數與收徒大會
	if loc == "hall":
		_card_box.add_child(_sect_status_row())
		_card_box.add_child(_label(t("UI_HEADCOUNT", {"n": sim.disciples.size(), "cap": sim.capacity()}), C_JADE, 15))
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

	_card.size = Vector2.ZERO
	_card.reset_size()
	_card.position = ((size - _card.size) / 2.0).floor()
	_card.position.y = maxf(_card.position.y - 20.0, HUD_H)


func _mult_text(m: float) -> String:
	return ("%.2f" % m).rstrip("0").rstrip(".")


func _on_build(loc: String) -> void:
	_run_command(func() -> void: sim.start_build(loc))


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
func _avatar(skin: String, px: int) -> Control:
	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2(px, px)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _styles.jade != null:
		var sc := px / 160.0 * 0.9
		frame.add_theme_stylebox_override("panel", NineStyle.make(_styles.jade, Vector4(34, 34, 34, 34), sc, Vector4(1, 1, 1, 1)))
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
	_duel_confirm = false
	_refresh_duel_setup()


func _refresh_duel_setup() -> void:
	_clear_event_box()
	var head := HBoxContainer.new()
	var title := _label(tr("UI_DUEL_TITLE"), C_RED, 22)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_close_button(_close_event_card))
	_event_box.add_child(head)
	# 點到為止／生死格鬥
	var modes := HBoxContainer.new()
	modes.add_theme_constant_override("separation", 8)
	for m in ["spar", "death"]:
		var mb := _card_button(tr("UI_DUEL_SPAR" if m == "spar" else "UI_DUEL_DEATH"),
			("btn_red" if m == "death" else "btn_green") if _duel_mode == m else "btn_yellow",
			func() -> void:
				_duel_mode = m
				_duel_confirm = false
				_duel_tal = mini(_duel_tal, sim.duel_talisman_max(m))
				_refresh_duel_setup())
		mb.custom_minimum_size = Vector2(140, 36)
		mb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		modes.add_child(mb)
	_event_box.add_child(modes)
	_event_box.add_child(_wrap_label(tr("UI_DUEL_SPAR_DESC" if _duel_mode == "spar" else "UI_DUEL_DEATH_DESC"), C_MUTED, 13))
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
			_duel_confirm = false
			_refresh_duel_setup())
		grid.add_child(b)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(296, mini(int(ceil(sim.disciples.size() / 2.0)), 4) * 40)
	scroll.add_child(grid)
	_event_box.add_child(scroll)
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
	if _duel_confirm:
		_event_box.add_child(_wrap_label(tr("UI_DUEL_DEATH_WARN"), C_RED, 14))
	var go := _card_button(tr("UI_DUEL_CONFIRM" if _duel_confirm else "UI_DUEL_START"), "btn_red", _on_duel_start, why != "")
	go.custom_minimum_size = Vector2(0, 42)
	_event_box.add_child(go)
	if why != "" and _duel_pick.size() == 2:
		_event_box.add_child(_label(tr(why), C_MUTED, 13))
	_place_event_panel()


func _on_duel_start() -> void:
	if _duel_mode == "death" and not _duel_confirm:
		_duel_confirm = true
		_refresh_duel_setup()
		return
	var duel := sim.start_duel(int(_duel_pick[0]), int(_duel_pick[1]), _duel_mode, _duel_tal, _duel_tal)
	if duel == null:
		return
	_close_event_card()
	_open_duel(duel)


func _open_duel(duel: DuelSim) -> void:
	_select(-1)
	_set_tab(-1)
	var used := {}
	for i in 2:
		var d := sim.get_disciple(int(duel.fighters[i].id))
		_duel_view.skins[i] = ArtLibrary.skin_for_job(d.job, d.look_index())
		_duel_view.realm_texts[i] = _realm_text(d)
		used[d.id] = true
	var watchers: Array = []
	for d in sim.disciples:
		if not used.has(d.id) and not d.is_away() and watchers.size() < 8:
			watchers.append(ArtLibrary.skin_for_job(d.job, d.look_index()))
	_duel_view.spectators = watchers
	_duel_view.floor_level = maxi(sim.building_level("training"), 0)
	_duel_view.set_meta("result_line", "")
	_duel_view.open(duel)


## 比武結束（只會呼叫一次）：結算、寫日誌、戰死的人從地圖和名冊拿掉。
func _on_duel_over(duel: DuelSim) -> void:
	var before := sim.history.size()
	var res := sim.finish_duel(duel)
	for j in range(before, sim.history.size()):
		_append_log(sim.history[j])
	if sim.history.size() > before:
		_duel_view.set_meta("result_line", render_event(sim.history[-1]))
	if int(res.dead) >= 0:
		_remove_disciple_view(int(res.dead))
	_autosave()


func _on_duel_close() -> void:
	_move_sprites()
	_refresh_all()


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
