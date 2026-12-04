extends Control
## Opening order follows the studio's card game: play notice, production
## stamp, and an illustrated title. Static between stages to keep web cool.

signal continue_requested
signal new_game_requested
signal gm_duel_requested

const BRUSH = preload("res://assets/fonts/sect-title-brush.ttf")
const WOODS = preload("res://assets/art/hand/duel/bamboo_clearing.jpeg")
const PAPER := Color("#f7eacb")
const MUTED := Color("#c4b492")
const GOLD := Color("#b39460")
const SEAL := Color("#ad4738")

var has_save := false
var skip_intro := false
var stage := -1 # 0 notice, 1 studio, 2 title
var _layer: Control
var _content: VBoxContainer
var _heading: Label
var _footer: Label
var _audio_tapped := false
var _settings := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	resized.connect(_place_content)
	_show_stage(2 if skip_intro else 0)


func _show_stage(next: int) -> void:
	stage = next
	if is_instance_valid(_layer):
		remove_child(_layer)
		_layer.queue_free()
	_layer = Control.new()
	_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_layer)
	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", 8)
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_heading = null
	_footer = null
	match stage:
		0: _build_notice()
		1: _build_studio()
		2: _build_title()
	_place_content()
	_place_content.call_deferred()
	if stage < 2:
		var timer := Timer.new()
		timer.one_shot = true
		timer.wait_time = 2.5 if stage == 0 else 1.45
		timer.timeout.connect(func() -> void: _show_stage(stage + 1))
		_layer.add_child(timer)
		timer.start()


func _skip() -> void:
	_unlock()
	_show_stage(2)


func _input(event: InputEvent) -> void:
	if stage != 2 or not is_visible_in_tree() or _audio_tapped:
		return
	if (event is InputEventScreenTouch and event.pressed) or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		_unlock()


func _unhandled_key_input(event: InputEvent) -> void:
	if stage < 2 and (event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_cancel")):
		get_viewport().set_input_as_handled()
		_skip()


func _backdrop(color: Color) -> void:
	var bg := ColorRect.new()
	bg.color = color
	_add_full(bg)


func _add_full(item: Control) -> void:
	item.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	item.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(item)


func _title_backdrop() -> void:
	_backdrop(Color("#141f1a"))
	var art := TextureRect.new()
	art.texture = WOODS
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_add_full(art)
	var shade := TextureRect.new()
	var tex := GradientTexture2D.new()
	tex.width = 8
	tex.height = 128
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(0, 1)
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	grad.colors = PackedColorArray([Color(0.04, 0.07, 0.06, 0.69), Color(0.03, 0.08, 0.06, 0.64), Color(0.05, 0.08, 0.07, 0.98)])
	tex.gradient = grad
	shade.texture = tex
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_add_full(shade)


func _notice_skip() -> void:
	var skip := _button(tr("UI_START_SKIP"), _skip, false)
	_layer.add_child(skip)
	skip.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	skip.offset_left = 28
	skip.offset_right = -28
	skip.offset_top = -74
	skip.offset_bottom = -28


func _build_notice() -> void:
	_backdrop(Color("#151914"))
	_layer.add_child(_content)
	_content.add_child(_label(tr("UI_START_NOTICE"), 16, MUTED))
	_heading = _label(tr("UI_START_NOTICE_TEXT"), 27, PAPER)
	_content.add_child(_heading)
	_content.add_child(_label(tr("UI_START_NOTICE_DETAIL"), 14, MUTED))
	_notice_skip()


func _build_studio() -> void:
	_backdrop(Color("#ece1c4"))
	_layer.add_child(_content)
	var stamp := _label("魚", 37, PAPER, true)
	stamp.custom_minimum_size = Vector2(61, 60)
	stamp.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	stamp.add_theme_stylebox_override("normal", _box(SEAL, Color("#862f25"), 3))
	_content.add_child(stamp)
	_heading = _label(tr("UI_START_STUDIO"), 38, Color("#352d24"), true)
	_content.add_child(_heading)
	_content.add_child(_label(tr("UI_START_PRODUCTION"), 15, Color("#795544")))
	_notice_skip()
	var audio := _audio()
	if audio != null:
		audio.play_sfx("seal")


func _build_title() -> void:
	_title_backdrop()
	_layer.add_child(_content)
	_content.add_child(_label(tr("UI_START_KICKER"), 15, MUTED))
	_heading = _label(tr("UI_START_GAME"), 54, PAPER, true)
	_heading.add_theme_constant_override("outline_size", 5)
	_heading.add_theme_color_override("font_outline_color", Color("#1a2720"))
	_content.add_child(_heading)
	var line := HSeparator.new()
	var rule := StyleBoxLine.new()
	rule.color = Color("#ae8c57")
	rule.thickness = 1
	line.add_theme_stylebox_override("separator", rule)
	line.custom_minimum_size.x = 76
	line.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_content.add_child(line)
	_content.add_child(_label(tr("UI_START_TAGLINE"), 14, PAPER))
	if _settings:
		_build_settings()
	else:
		var resume := _button(tr("UI_START_CONTINUE"), func() -> void: _click(); continue_requested.emit(), true)
		resume.name = "Continue"
		resume.disabled = not has_save
		_content.add_child(resume)
		var new_game := _button(tr("UI_START_NEW"), func() -> void: _click(); new_game_requested.emit(), not has_save)
		new_game.name = "NewGame"
		_content.add_child(new_game)
		_content.add_child(_label(tr("UI_START_EXISTING" if has_save else "UI_START_NO_SAVE"), 12, MUTED))
		if _audio() != null:
			_content.add_child(_button(tr("UI_START_AUDIO"), func() -> void: _click(); _settings = true; _show_stage(2), false))
		var gm_btn := _button(tr("UI_GM_DUEL"), func() -> void: _click(); gm_duel_requested.emit(), false)
		gm_btn.name = "GMDuel"
		_content.add_child(gm_btn)
		_footer = _label(tr("UI_START_TAP_AUDIO" if OS.has_feature("web") and not _audio_tapped and _audio() != null else "UI_START_STUDIO"), 12, MUTED)
		_layer.add_child(_footer)
		_footer.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		_footer.offset_left = 16
		_footer.offset_right = -16
		_footer.offset_top = -44
		_footer.offset_bottom = -22
	var audio := _audio()
	if audio != null:
		audio.play_music("title")


func _build_settings() -> void:
	var audio := _audio()
	if audio != null:
		for config in [["UI_START_MUSIC", "music"], ["UI_START_SFX", "sfx"]]:
			var cue: String = config[1]
			var toggle := CheckButton.new()
			toggle.text = tr(config[0])
			toggle.custom_minimum_size.y = 44
			toggle.button_pressed = bool(audio.call("get_%s_enabled" % cue))
			toggle.add_theme_color_override("font_color", PAPER)
			toggle.add_theme_color_override("font_hover_color", PAPER)
			toggle.toggled.connect(func(on: bool) -> void:
				_unlock()
				audio.call("set_%s_enabled" % cue, on)
				if cue == "music" and on:
					audio.play_music("title")
				audio.play_sfx("click"))
			_content.add_child(toggle)
	_content.add_child(_button(tr("UI_START_BACK"), func() -> void: _click(); _settings = false; _show_stage(2), false))


func _place_content() -> void:
	if not is_instance_valid(_content):
		return
	var landscape := stage == 2 and size.x >= 620 and size.x > size.y
	var width := minf(size.x - 46.0, 340.0 if landscape else 420.0)
	width = maxf(width, 200.0)
	if is_instance_valid(_heading):
		_heading.add_theme_font_size_override("font_size", clampi(int(width / 5.65), 38, 59) if stage == 2 else (38 if stage == 1 else 27))
	_content.size = Vector2(width, 0)
	var height := _content.get_combined_minimum_size().y
	var x := maxf(28.0, size.x * 0.085) if landscape else (size.x - width) * 0.5
	var y := maxf(12.0, (size.y - height) * (0.57 if stage == 2 and not landscape else 0.48))
	_content.position = Vector2(x, y).floor()


func _label(value: String, font_size: int, color: Color, brush := false) -> Label:
	var label := Label.new()
	label.text = value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", font_size)
	if brush:
		var f := FontVariation.new()
		f.base_font = BRUSH
		f.fallbacks = [get_theme_default_font()]
		label.add_theme_font_override("font", f)
	return label


func _button(value: String, callback: Callable, primary: bool) -> Button:
	var b := Button.new()
	b.text = value
	b.custom_minimum_size.y = 44
	b.add_theme_font_size_override("font_size", 16)
	b.add_theme_color_override("font_color", PAPER)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color("#968c76"))
	b.add_theme_stylebox_override("normal", _box(Color("#893c32") if primary else Color("#26372e"), GOLD if primary else Color("#73664a")))
	b.add_theme_stylebox_override("hover", _box(Color("#a74d3f") if primary else Color("#34473a"), GOLD))
	b.add_theme_stylebox_override("pressed", _box(Color("#6f2e27") if primary else Color("#1e3026"), GOLD))
	b.add_theme_stylebox_override("disabled", _box(Color("#29332a"), Color("#575847")))
	b.add_theme_stylebox_override("focus", _box(Color.TRANSPARENT, Color("#f9deaa"), 2))
	b.pressed.connect(callback)
	return b


func _box(fill: Color, border: Color, weight: int = 1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.set_border_width_all(weight)
	s.set_corner_radius_all(4)
	s.content_margin_left = 12
	s.content_margin_right = 12
	return s


func _audio() -> Node:
	return get_node_or_null("/root/SectAudio")


func _unlock() -> void:
	var audio := _audio()
	if audio != null:
		audio.unlock_audio()
		_audio_tapped = true
		if is_instance_valid(_footer):
			_footer.text = tr("UI_START_STUDIO")


func _click() -> void:
	_unlock()
	var audio := _audio()
	if audio != null:
		audio.play_sfx("click")
