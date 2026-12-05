extends "res://scripts/view/main_hud.gd"
## 主畫面第 3 層：角色卡、事件卡、建築卡、長老任命、新手提示卡。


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
