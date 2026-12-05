extends "res://scripts/view/main_business.gd"
## 主畫面第 5 層：比武、GM 測試比武沙盒、宗門大比、弟子恩怨與場外決鬥。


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
