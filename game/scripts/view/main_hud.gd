extends "res://scripts/view/main_base.gd"
## 主畫面第 2 層：介面建構、資源列與底部按鈕更新、弟子小人、地圖互動與疊圖、「抓到了！」演出。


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


# ───────────────────────── 頭上跳字（開羅式回饋） ─────────────────────────

const FLOAT_COLORS := {"stones": Color("#ffe27a"), "cult": Color("#9fe6ff"), "pill": Color("#ffb3a0"), "herb": Color("#b8f08a")}
var _float_cooldown: Dictionary = {}   ## 弟子 id → 上次跳字的時間，避免 4 倍速時字疊成一團


## 產出跳字：靈石／產品顯示「+n 名稱」，修為顯示「修為↑」。
func _float_gain(id: int, item: String, n: int) -> void:
	var text: String
	if item == "labor":  # 雜役打零工：月底照價換靈石，直接顯示成靈石
		item = "stones"
		n = n * int(sim.data.economy.products.get("labor", {}).get("price", 1))
	if item == "stones":
		text = t("FX_GAIN_STONES", {"n": n})
	elif item == "cult":
		text = tr("FX_CULT")
	else:
		text = t("FX_GAIN_ITEM", {"n": n, "item": tr("PRODUCT_" + item.to_upper())})
	_spawn_float(id, text, FLOAT_COLORS.get(item, Color("#fff4d6")), 14 if item != "cult" else 12)


func _spawn_float(id: int, text: String, color: Color, size_px: int = 14, life: float = 1.4, rise: float = 20.0) -> void:
	var sp: Node2D = _sprites.get(id)
	if sp == null or not sp.visible or _map == null:
		return
	var now := Time.get_ticks_msec() / 1000.0
	var last := float(_float_cooldown.get(id, -10.0))
	var stagger := 0.0
	if now - last < 0.45:
		stagger = 12.0  # 同一個人連續跳字時錯開高度
	_float_cooldown[id] = now
	if FloatText.font == null:
		FloatText.font = _font
	var f := FloatText.new()
	f.text = text
	f.color = color
	f.size_px = size_px
	f.life = life
	f.rise = rise
	f.position = sp.position + Vector2(0, -30.0 - stagger)
	sp.get_parent().add_child(f)
