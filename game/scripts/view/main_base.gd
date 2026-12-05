extends Control
## 主畫面第 1 層：常數、所有成員變數、文字與主題小工具，以及後面各層函式的宣告（讓各分檔可以互相呼叫）。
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
const DAY_SECONDS := 2.0          ## 1 倍速下一天幾秒（第 2 版開羅式節奏：一個月約 1 分鐘）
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


# ───────────────────────── 後面各層的函式宣告 ─────────────────────────
# 真正的內容在 main_hud／main_cards／main_business／main_duel／main.gd；這裡只是讓前面的檔可以呼叫後面的函式。
# 新增函式時，如果前面的檔要呼叫它，就在這裡加一個「簽名完全相同」的空殼（不然會編譯錯誤）。


func _autosave() -> void:
	pass


func _build_event_panel() -> void:
	pass


func _card_button(text: String, style: String, cb: Callable, disabled: bool = false) -> Button:
	return null


func _character_card_actions(member_id: int) -> VBoxContainer:
	return null


func _character_name_label(display: String, font_size: int) -> Label:
	return null


func _check_tips() -> void:
	pass


func _on_duel_close() -> void:
	pass


func _on_duel_over(duel: DuelSim) -> void:
	pass


func _on_restart_pressed() -> void:
	pass


func _on_show_names(on: bool) -> void:
	pass


func _open_duel(duel: DuelSim) -> void:
	pass


func _open_master() -> void:
	pass


func _open_tournament_panel() -> void:
	pass


func _overlord_summary() -> VBoxContainer:
	return null


func _plot_display_name(loc: String) -> String:
	return ""


func _poll_grievances() -> bool:
	return false


func _refresh_business() -> void:
	pass


func _refresh_card() -> void:
	pass


func _refresh_master_card() -> void:
	pass


func _refresh_warning() -> void:
	pass


func _remove_disciple_view(id: int) -> void:
	pass


func _select(disciple_id: int) -> void:
	pass


func _select_building(loc: String) -> void:
	pass


func _show_duel_setup() -> void:
	pass


func _show_gm_duel_setup(from_title: bool) -> void:
	pass


func _show_grievances(disciple_id: int) -> void:
	pass


func _show_overlord_panel() -> void:
	pass


func _show_star_panel() -> void:
	pass


func _show_tech_picker(disciple_id: int) -> void:
	pass


func _show_tournament() -> void:
	pass


func _show_war_prep() -> void:
	pass


func _star_text() -> String:
	return ""


func _tip(id: String) -> void:
	pass


func _weapon_card_row(d: Disciple) -> HBoxContainer:
	return null
