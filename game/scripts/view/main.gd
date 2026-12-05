extends "res://scripts/view/main_duel.gd"
## 主畫面最外層（場景用的腳本）：開場、進入宗門、網頁版背景暫停、存檔、時間推進。
## 其他部分分在 main_base → main_hud → main_cards → main_business → main_duel → main（一層接一層繼承）。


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
	_start_screen.village_requested.connect(func() -> void: get_tree().change_scene_to_file("res://scenes/village.tscn"))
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
		elif ev.type == "fx" and ev.fx == "gain":
			_float_gain(int(ev.target), String(ev.item), int(ev.n))
		elif ev.type == "fx" and ev.fx == "breakthrough":
			_spawn_float(int(ev.target), tr("FX_BREAK"), Color("#ffd76a"), 20, 2.2, 30.0)
	_refresh_all()
	if not _event_panel.visible and not _duel_view.visible:
		_poll_grievances()
