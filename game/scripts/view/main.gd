extends Control
## 主畫面（表現層）：豎屏 360×640。
## 上：狀態列；中：宗門地圖；下：弟子／日誌分頁。點弟子跳出角色卡。
## 所有遊戲規則都在 SectSim（模擬層），這裡只負責顯示與把玩家操作轉給模擬層。

const MAP_SCALE := 2.0
const TOP_H := 44.0
const BOTTOM_H := 180.0
const DAY_SECONDS := 3.0          ## 1 倍速下一天幾秒（原型先放慢，讓弟子走得到目的地）
const SPEEDS := [0, 1, 2, 4]
const SIT_ACTIVITIES := ["slack", "sleep", "self_cultivate", "rest"]

# 配色：宣紙 + 墨色 + 朱紅
const C_INK := Color("#2a2420")
const C_PAPER := Color("#efe3c8")
const C_PAPER_DARK := Color("#d9c9a3")
const C_RED := Color("#a8322a")
const C_JADE := Color("#3f7d6b")
const C_MUTED := Color("#7d705c")

var sim: SectSim
var rng := RandomNumberGenerator.new()
var speed: int = 1
var _day_acc: float = 0.0
var _selected_id: int = -1
var _sprites: Dictionary = {}      ## disciple id -> DiscipleSprite
var _last_location: Dictionary = {}  ## disciple id -> location id
var _font: Font

# 節點
var _stones_label: Label
var _date_label: Label
var _align_label: Label
var _speed_buttons: Array[Button] = []
var _map_holder: Control
var _map: SectMap
var _overlay: Control
var _tab_buttons: Array[Button] = []
var _list_box: VBoxContainer
var _log_view: RichTextLabel
var _card: PanelContainer
var _card_box: VBoxContainer
var _toast: PanelContainer
var _toast_label: Label
var _toast_time: float = 0.0


func _ready() -> void:
	TranslationServer.set_locale("zh_TW")
	_font = load("res://assets/fonts/jf-openhuninn-2.1.ttf")
	theme = _make_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	rng.randomize()
	sim = SectSim.new()
	_build_ui()
	_spawn_sprites()
	for ev in sim.history:
		_append_log(ev)
	_refresh_all()


# ───────────────────────── 時間推進 ─────────────────────────

func _process(delta: float) -> void:
	var mult: int = SPEEDS[speed]
	for s in _sprites.values():
		s.time_scale = maxf(float(mult), 0.0)
	if mult > 0:
		_day_acc += delta * mult
		while _day_acc >= DAY_SECONDS:
			_day_acc -= DAY_SECONDS
			_advance_day()
	_update_away_visibility()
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
	_move_sprites()
	_refresh_all()


# ───────────────────────── 弟子小人 ─────────────────────────

func _spawn_sprites() -> void:
	var taken := {}
	for d in sim.disciples:
		var s := DiscipleSprite.new()
		s.disciple_id = d.id
		s.robe = _robe_color(d)
		s.skin = ArtLibrary.skin_for_job(d.job, d.id)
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
		s.skin = ArtLibrary.skin_for_job(d.job, d.id)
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
			s.position = _map.cell_center(Vector2i(5, 12))
			from_cell = Vector2i(5, 12)
			s.visible = true
		s.walk_to(_map.find_path(from_cell, target), target, sit)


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
		p[k] = t(n.key, n.params)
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
	var bg := ColorRect.new()
	bg.color = C_INK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	_build_top_bar()
	_build_map()
	_build_bottom()
	_build_card()
	_build_toast()


func _build_top_bar() -> void:
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", _box(C_PAPER, C_INK, 0, 0, 6))
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.offset_bottom = TOP_H
	add_child(bar)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	bar.add_child(row)

	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 2)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(left)
	_stones_label = _label("", C_INK)
	_date_label = _label("", C_MUTED)
	left.add_child(_stones_label)
	left.add_child(_date_label)

	_align_label = _label("", C_JADE)
	_align_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_align_label)

	var speeds := HBoxContainer.new()
	speeds.add_theme_constant_override("separation", 2)
	speeds.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(speeds)
	for i in SPEEDS.size():
		var b := Button.new()
		b.text = tr("UI_PAUSE") if SPEEDS[i] == 0 else "%dx" % SPEEDS[i]
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(30, 28)
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_set_speed.bind(i))
		speeds.add_child(b)
		_speed_buttons.append(b)
	_set_speed(speed)


func _build_map() -> void:
	_map_holder = Control.new()
	_map_holder.clip_contents = true
	_map_holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	_map_holder.offset_top = TOP_H
	_map_holder.offset_bottom = -BOTTOM_H
	_map_holder.mouse_filter = Control.MOUSE_FILTER_STOP
	_map_holder.gui_input.connect(_on_map_input)
	_map_holder.resized.connect(_layout_map)
	add_child(_map_holder)

	var grass := ColorRect.new()
	grass.color = Color("#4f7a36")
	grass.set_anchors_preset(Control.PRESET_FULL_RECT)
	grass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_holder.add_child(grass)

	_map = SectMap.new()
	_map.scale = Vector2(MAP_SCALE, MAP_SCALE)
	_map.y_sort_enabled = true  # 弟子依 y 座標前後遮擋
	_map.setup(sim.data.map)
	_map_holder.add_child(_map)

	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay)
	_overlay.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_map_holder.add_child(_overlay)
	_layout_map()


func _layout_map() -> void:
	if _map == null:
		return
	var size_px := _map.map_size_px() * MAP_SCALE
	_map.position = ((_map_holder.size - size_px) / 2.0).floor()
	_map.position.y = maxf(_map.position.y, 0.0)


func _build_bottom() -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(C_PAPER, C_INK, 0, 0, 4))
	panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	panel.offset_top = -BOTTOM_H
	add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	panel.add_child(box)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	box.add_child(tabs)
	for key in ["UI_TAB_DISCIPLES", "UI_TAB_LOG"]:
		var b := Button.new()
		b.text = tr(key)
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(64, 24)
		b.pressed.connect(_set_tab.bind(_tab_buttons.size()))
		tabs.add_child(b)
		_tab_buttons.append(b)
	var hint := _label(tr("UI_TAP_HINT"), C_MUTED)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint.clip_text = true
	tabs.add_child(hint)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 2)
	scroll.add_child(_list_box)

	_log_view = RichTextLabel.new()
	_log_view.bbcode_enabled = true
	_log_view.scroll_following = true
	_log_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_view.add_theme_color_override("default_color", C_INK)
	box.add_child(_log_view)

	for d in sim.disciples:
		_list_box.add_child(_make_row(d))
	_set_tab(0)


func _make_row(d: Disciple) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 28)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(_select.bind(d.id))
	b.set_meta("id", d.id)
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 6
	row.offset_right = -6
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)
	var swatch := ColorRect.new()
	swatch.name = "Swatch"
	swatch.custom_minimum_size = Vector2(10, 10)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(swatch)
	for n in ["Name", "Job", "Doing"]:
		var l := _label("", C_INK)
		l.name = n
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(l)
	row.get_node("Name").custom_minimum_size.x = 64
	row.get_node("Job").custom_minimum_size.x = 64
	row.get_node("Doing").size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var mood := ProgressBar.new()
	mood.name = "Mood"
	mood.show_percentage = false
	mood.custom_minimum_size = Vector2(48, 8)
	mood.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(mood)
	return b


func _build_card() -> void:
	_card = PanelContainer.new()
	_card.add_theme_stylebox_override("panel", _box(C_PAPER, C_RED, 2, 6, 10))
	_card.visible = false
	_card.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_card.custom_minimum_size = Vector2(310, 0)
	add_child(_card)
	_card_box = VBoxContainer.new()
	_card_box.add_theme_constant_override("separation", 5)
	_card.add_child(_card_box)


func _build_toast() -> void:
	_toast = PanelContainer.new()
	_toast.add_theme_stylebox_override("panel", _box(Color(C_INK, 0.88), C_PAPER_DARK, 1, 4, 6))
	_toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast.position = Vector2(20, TOP_H + 6)
	_toast.custom_minimum_size = Vector2(320, 0)
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.visible = false
	add_child(_toast)
	_toast_label = _label("", C_PAPER)
	_toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.add_child(_toast_label)


# ───────────────────────── 更新顯示 ─────────────────────────

func _refresh_all() -> void:
	_stones_label.text = t("UI_STONES", {"n": sim.stones})
	_stones_label.add_theme_color_override("font_color", C_RED if sim.stones < 0 else C_INK)
	_date_label.text = t("UI_DATE", {"y": sim.year, "m": sim.month, "d": sim.day})
	var a := sim.sect_alignment()
	var akey := "ALIGN_RIGHTEOUS" if a >= 25 else ("ALIGN_DEMONIC" if a <= -25 else "ALIGN_NEUTRAL")
	_align_label.text = t("UI_SECT_ALIGN", {"a": tr(akey)})
	for b in _list_box.get_children():
		var d := sim.get_disciple(b.get_meta("id"))
		var row: HBoxContainer = b.get_child(0)
		(row.get_node("Swatch") as ColorRect).color = _robe_color(d)
		(row.get_node("Name") as Label).text = d.name
		(row.get_node("Job") as Label).text = _job_text(d)
		var doing := row.get_node("Doing") as Label
		doing.text = _activity_text(d, false)
		var lazy := d.activity != "work" and d.job != "" and not d.is_away()
		doing.add_theme_color_override("font_color", C_RED if lazy else C_JADE)
		(row.get_node("Mood") as ProgressBar).value = d.mood
	if _card.visible:
		_refresh_card()


func _append_log(ev: Dictionary) -> void:
	var date := "[color=#9a8b6e]%d/%d[/color] " % [ev.m, ev.d]
	var text := render_event(ev)
	if String(ev.key).begins_with("LOG_MONTH") or ev.key == "LOG_UNPAID":
		text = "[color=#a8322a]%s[/color]" % text
	_log_view.append_text(date + text + "\n")


func _show_month_toast(ev: Dictionary) -> void:
	var text := t("UI_MONTH_TOAST", {"income": ev.income, "cost": ev.cost, "stones": ev.stones})
	if ev.unpaid:
		text += "\n" + tr("UI_UNPAID")
	_toast_label.text = text
	_toast.visible = true
	_toast.modulate.a = 1.0
	_toast_time = 3.5


func _set_speed(i: int) -> void:
	speed = i
	for j in _speed_buttons.size():
		_speed_buttons[j].set_pressed_no_signal(j == i)


func _set_tab(i: int) -> void:
	for j in _tab_buttons.size():
		_tab_buttons[j].set_pressed_no_signal(j == i)
	_list_box.get_parent().visible = i == 0
	_log_view.visible = i == 1


# ───────────────────────── 角色卡 ─────────────────────────

func _select(disciple_id: int) -> void:
	_selected_id = disciple_id
	_card.visible = disciple_id >= 0
	if _card.visible:
		_refresh_card()


func _refresh_card() -> void:
	var d := sim.get_disciple(_selected_id)
	if d == null:
		_card.visible = false
		return
	for c in _card_box.get_children():
		c.queue_free()

	var title := HBoxContainer.new()
	var name_l := _label(d.name, C_INK, 24)
	title.add_child(name_l)
	var realm_l := _label(_realm_text(d), C_JADE)
	realm_l.size_flags_vertical = Control.SIZE_SHRINK_END
	realm_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_child(realm_l)
	var close := Button.new()
	close.text = tr("UI_CLOSE")
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(_select.bind(-1))
	title.add_child(close)
	_card_box.add_child(title)

	var trait_names: Array[String] = []
	for tr_id in d.traits:
		trait_names.append(tr(sim.data.traits[tr_id].name_key))
	_card_box.add_child(_label("%s：%s" % [tr("UI_TRAITS"), "、".join(trait_names)], C_INK))
	_card_box.add_child(_label("%s %d　%s %d　%s %s" % [
		tr("UI_ROOT"), d.root, tr("UI_COMP"), d.comprehension, tr("UI_ALIGN"), tr(d.alignment_key())], C_INK))
	_card_box.add_child(_bar_row(tr("UI_MOOD"), d.mood))
	_card_box.add_child(_bar_row(tr("UI_LOYALTY"), d.loyalty))
	_card_box.add_child(_label(t("UI_CULT", {"c": int(d.cultivation), "t": int(sim.breakthrough_threshold(d))}), C_MUTED))
	var doing := _label(t("UI_DOING", {"a": _activity_text(d, false)}), C_RED if d.activity != "work" else C_JADE)
	_card_box.add_child(doing)

	_card_box.add_child(_label(tr("UI_JOB"), C_MUTED))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	var job_ids: Array = GameData.entries(sim.data.jobs)
	job_ids.append("")
	for job_id in job_ids:
		var b := Button.new()
		b.text = tr(sim.data.jobs[job_id].name_key) if job_id != "" else tr("UI_NO_JOB")
		b.toggle_mode = true
		b.button_pressed = d.job == job_id
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(94, 28)
		b.pressed.connect(_on_assign.bind(d.id, job_id))
		grid.add_child(b)
	_card_box.add_child(grid)

	var watch := Button.new()
	watch.focus_mode = Control.FOCUS_NONE
	watch.custom_minimum_size = Vector2(0, 30)
	if d.watched_days > 0:
		watch.text = t("UI_WATCHING", {"n": d.watched_days})
		watch.disabled = true
	else:
		watch.text = tr("UI_WATCH")
		watch.disabled = d.is_away()
	watch.pressed.connect(_on_watch.bind(d.id))
	_card_box.add_child(watch)

	_card.reset_size()
	_card.position = Vector2((size.x - _card.size.x) / 2.0, TOP_H + 8)


func _bar_row(label_text: String, value: float) -> HBoxContainer:
	var row := HBoxContainer.new()
	var l := _label(label_text, C_INK)
	l.custom_minimum_size.x = 36
	row.add_child(l)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.value = value
	bar.custom_minimum_size = Vector2(0, 10)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(bar)
	row.add_child(_label(str(int(value)), C_MUTED))
	return row


func _on_assign(disciple_id: int, job_id: String) -> void:
	_run_command(func() -> void: sim.assign_job(disciple_id, job_id))


func _on_watch(disciple_id: int) -> void:
	_run_command(func() -> void: sim.watch(disciple_id))


## 執行玩家指令，並把指令產生的新日誌顯示出來。
func _run_command(cmd: Callable) -> void:
	var before := sim.history.size()
	cmd.call()
	for i in range(before, sim.history.size()):
		_append_log(sim.history[i])
	_refresh_all()


# ───────────────────────── 地圖互動與疊字 ─────────────────────────

func _on_map_input(event: InputEvent) -> void:
	var pressed: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	if not pressed:
		return
	var map_pos: Vector2 = (event.position - _map.position) / MAP_SCALE
	var best_id := -1
	var best_dist := 14.0
	for id in _sprites:
		var s: DiscipleSprite = _sprites[id]
		if not s.visible:
			continue
		var dist := (s.position + Vector2(0, -2)).distance_to(map_pos)
		if dist < best_dist:
			best_dist = dist
			best_id = id
	_select(best_id)


func _draw_overlay() -> void:
	if _map == null:
		return
	# 地點名牌
	for loc_id in sim.data.map.locations:
		var loc: Dictionary = sim.data.map.locations[loc_id]
		if loc.kind == "offmap":
			continue
		var p := _map.position + _map.location_label_pos(loc_id) * MAP_SCALE
		p.y = maxf(p.y + 12.0, 16.0)
		_draw_tag(p, tr(loc.name_key), Color(C_INK, 0.55), C_PAPER)
	# 弟子頭上的狀態泡泡
	for d in sim.disciples:
		var s: DiscipleSprite = _sprites[d.id]
		if not s.visible:
			continue
		var head := _map.position + (s.position + Vector2(0, -9)) * MAP_SCALE
		if d.id == _selected_id:
			var feet := _map.position + (s.position + Vector2(0, 6)) * MAP_SCALE
			_overlay.draw_arc(feet, 14.0, 0.0, TAU, 24, C_RED, 2.0)
		# 只標出沒在幹活的人，摸魚的一眼就看得到
		if s.is_walking() or d.activity == "work":
			continue
		var icon: Variant = ArtLibrary.status_icon(d.activity)
		if icon != null:
			var isz: Vector2 = icon.size * MAP_SCALE
			var top := _map.position + (s.position + Vector2(0, -16)) * MAP_SCALE
			_overlay.draw_texture_rect(icon.texture, Rect2(top - Vector2(isz.x / 2.0, isz.y), isz), false)
		else:
			_draw_tag(head + Vector2(0, -1), _activity_text(d, true), Color(C_RED, 0.9), C_PAPER)


func _draw_tag(center_bottom: Vector2, text: String, bg: Color, fg: Color) -> void:
	var fs := 12
	var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var rect := Rect2(center_bottom + Vector2(-w / 2.0 - 3.0, -14.0), Vector2(w + 6.0, 14.0))
	_overlay.draw_rect(rect, bg)
	_overlay.draw_string(_font, Vector2(rect.position.x + 3.0, rect.position.y + 11.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, fg)


# ───────────────────────── 主題與小工具 ─────────────────────────

func _label(text: String, color: Color, font_size: int = 12) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	if font_size != 12:
		l.add_theme_font_size_override("font_size", font_size)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _box(bg: Color, border: Color, border_w: int, radius: int, margin: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(margin)
	return sb


func _make_theme() -> Theme:
	var th := Theme.new()
	th.default_font = _font
	th.default_font_size = 12
	var normal := _box(C_PAPER_DARK, C_INK, 1, 3, 4)
	var hover := _box(C_PAPER_DARK.lightened(0.15), C_INK, 1, 3, 4)
	var pressed := _box(C_RED, C_INK, 1, 3, 4)
	var disabled := _box(C_PAPER_DARK.darkened(0.15), C_MUTED, 1, 3, 4)
	th.set_stylebox("normal", "Button", normal)
	th.set_stylebox("hover", "Button", hover)
	th.set_stylebox("pressed", "Button", pressed)
	th.set_stylebox("hover_pressed", "Button", pressed)
	th.set_stylebox("disabled", "Button", disabled)
	th.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	th.set_color("font_color", "Button", C_INK)
	th.set_color("font_hover_color", "Button", C_INK)
	th.set_color("font_pressed_color", "Button", C_PAPER)
	th.set_color("font_hover_pressed_color", "Button", C_PAPER)
	th.set_color("font_disabled_color", "Button", C_MUTED)
	th.set_stylebox("background", "ProgressBar", _box(C_PAPER_DARK.darkened(0.2), C_INK, 0, 2, 0))
	th.set_stylebox("fill", "ProgressBar", _box(C_JADE, C_JADE, 0, 2, 0))
	th.set_stylebox("normal", "RichTextLabel", StyleBoxEmpty.new())
	th.set_color("default_color", "RichTextLabel", C_INK)
	return th
