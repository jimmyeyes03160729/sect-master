extends "res://scripts/view/main_cards.gd"
## 主畫面第 4 層：經營頁（倉庫、市集、任務榜）、功法與掌門、上級宗門與守山門之戰、宗門升星。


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
