class_name SectSim
extends RefCounted
## 宗門模擬層：以「每日 tick」推進，完全不依賴畫面，可以無畫面高速跑。
## 對外只回傳「事件」字典，文字一律是翻譯 key，由表現層負責翻譯。
##
## 事件格式：
##   {"type": "log", "key": "LOG_xxx", "params": {...原樣代入}, "tparams": {...先翻譯再代入}}
##   {"type": "month", "income": int, "cost": int, "stones": int, "unpaid": bool}
##   {"type": "fx", "fx": "caught", "target": 弟子 id, "catcher": 弟子 id（-1 = 掌門本人）}
##   {"type": "building", "loc": 地點 id, "level": int}   （建築等級或施工狀態有變）
##   {"type": "card"}   （跳出事件卡：內容看 pending_card，玩家選完呼叫 resolve_card）
##   {"type": "recruit", "id": 弟子 id}   （新弟子入門）

const MAX_LOG := 300
const MEMBER_NAME_LIMIT := 12
const NAME_SPACES := [0x20, 0xA0, 0x1680, 0x202F, 0x205F, 0x3000]
const SAVE_VERSION := 1
## 存檔要保存的欄位（弟子另外處理）
const SAVE_FIELDS := [
	"day", "month", "year", "total_days", "stones", "stock", "overlord_name", "unpaid",
	"history", "enforcer_id", "punishment", "levels", "plot_types", "construction", "_recent_lines",
	"pending_card", "last_card_day", "card_seen", "fair_candidates", "last_fair_day",
	"demand", "saturation", "mission_board", "grudge",
	"library", "book_offers", "faith", "fortune", "vein_element", "last_ritual_day",
	"last_duel", "pending_duel",
	"disciple_grievances", "grievance_incidents", "grievance_pair_orders", "pending_grievance_alert", "pending_private_duel",
	"vassal", "displeasure", "tribute_now", "tribute_debt", "tribute_withheld", "last_gift_day",
	"independence_retry_day", "overlord_war", "ransom_due", "last_war_report", "elders",
	"star", "star_visit_day",
	"tournament", "foundation_pills", "foundation_pill_crafted_day", "tournament_pill_boost", "tournament_exempt_until", "last_public_tournament_day",
]

var rng := RandomNumberGenerator.new()
var data: Dictionary

var day: int = 1
var month: int = 1
var year: int = 1
var total_days: int = 0

var stones: int = 0
var stock: Dictionary = {}          ## 產品 id -> 數量（月結時自動賣掉）
var disciples: Array[Disciple] = []
var overlord_name: String = ""
var unpaid: bool = false            ## 上個月是否欠薪
var history: Array[Dictionary] = []     ## 最近的日誌事件（含日期）
var enforcer_id: int = -1           ## 執法長老是哪位弟子，-1 = 沒有
var star: int = 1                   ## 宗門星級（StarRules）
var _pending_fx: Array[Dictionary] = []  ## 這一天要在畫面上跳的字（產出、修為、突破），tick_day 結束時併進事件
var _gain_acc: Dictionary = {}           ## 弟子 id:產品 → 還沒滿 1 個的零頭產出（不進存檔，只影響跳字）
var star_visit_day: int = -1        ## 升星後鄰宗來道賀的日子，-1 = 沒有
var elders: Dictionary = {}         ## 工務／傳功／外務長老：職位 → 弟子 id（規則在 ElderRules）
var punishment: String = ""         ## 門規罰法（economy.json 的 enforcer.punishments）
var levels: Dictionary = {}         ## 建築等級：地點 id → 0~4（0 = 空地基）
var plot_types: Dictionary = {}     ## 自由地基選定的設施類型：地點 id → 設施 id（如 "alchemy" / "field"）
var construction: Dictionary = {}   ## 施工中：{"loc", "target", "done", "need"}；空 = 沒在蓋
var _build_units: float = 0.0       ## 今天雜役上工累積的施工量
var pending_card: Dictionary = {}   ## 等玩家選擇的事件卡：{"id", "target", "other"}；空 = 沒有
var last_card_day: int = -999       ## 上一張事件卡是第幾天
var card_seen: Dictionary = {}      ## 事件 id → 上次出現是第幾天（冷卻、只出現一次用）
var fair_candidates: Array = []     ## 收徒大會正在挑的候選人（弟子存檔字典）；空 = 沒在辦
var last_fair_day: int = -9999
var demand: Dictionary = {}         ## 城鎮 → 產品 → 需求倍率（每月起伏）
var saturation: Dictionary = {}     ## 城鎮 → 產品 → 最近賣太多壓低的比例
var mission_board: Array = []       ## 任務榜上的委託 id
var grudge: int = 0                 ## 黑道委託結下的仇（報復事件會消耗）
var master: Disciple                ## 掌門（玩家本人），資料結構跟弟子一樣，另外存
var library: Array = []             ## 藏經閣收藏的功法 id
var book_offers: Array = []         ## 青石城書鋪這個月在賣的功法 id
var faith: float = 0.0              ## 信仰（香火），只給掌門用
var fortune: float = 50.0           ## 宗門氣運 0~100
var vein_element: String = ""       ## 龍脈屬性
var last_ritual_day: int = -9999
var last_duel: Dictionary = {}      ## 弟子 id → 上次比武（點到為止）是第幾天
var pending_duel: Dictionary = {}   ## 事件卡選了「上演武場」：{"a", "b", "mode"}；表現層看到就開比武畫面
var tournament: Dictionary = {}
var foundation_pills: int = 0
var foundation_pill_crafted_day: int = -9999
var tournament_pill_boost: Dictionary = {}  ## 弟子 id → 下次築基時用丹
var tournament_exempt_until: Dictionary = {} ## 弟子 id → 豁免掃茅廁到期日（不含）
var last_public_tournament_day: int = -9999
var _active_tournament_duel: DuelSim = null
var _forcing_card := false
var last_war_rescuer_dead: String = ""      ## 戰敗緩衝「弟子救主」戰死的人（暫存，寫進戰報後清掉）

var disciple_grievances: Dictionary = {}    ## "from:to" → 單向恩怨
var grievance_incidents: Dictionary = {}    ## 已結算因緣，防止相同事件重複加分
var grievance_pair_orders: Dictionary = {}  ## 不分方向的隔離／調解時點
var pending_grievance_alert: Dictionary = {}
var pending_private_duel: Dictionary = {}   ## 保留到戰鬥結算，重開仍是同一戰

# 上級宗門（規則在 OverlordRules，數值在 data/overlord.json）
var vassal: bool = true                     ## 還是不是附庸；贖身或打贏獨立決戰後變 false
var displeasure: float = 10.0               ## 上級的不滿值 0~100，滿 100 派兵懲戒
var tribute_now: int = 30                   ## 目前每月貢金（會被來函加價）
var tribute_debt: int = 0                   ## 欠繳的貢金
var tribute_withheld: bool = false          ## 玩家選了「暫緩納貢」
var last_gift_day: int = -9999
var independence_retry_day: int = 0         ## 獨立決戰打輸後，這天以前不能再翻臉
var overlord_war: Dictionary = {}           ## 戰事：{kind, arrive_day, ready, enemies}；ready = 敵軍已到，等玩家決定
var ransom_due: int = 0                     ## 掌門被俘時的贖金
var last_war_report: Dictionary = {}        ## 最近一場守山門之戰的戰報（畫面重開也能看）


func _init(seed_value: int = -1, disciple_count: int = 5) -> void:
	data = GameData.get_all()
	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.randomize()
	var eco: Dictionary = data.economy
	stones = int(eco.start_stones)
	punishment = String(eco.enforcer.default_punishment)
	for product in eco.products:
		stock[product] = 0.0
	overlord_name = _pick(data.names.sect_names)
	tribute_now = int(eco.tribute)
	displeasure = float(data.overlord.start_displeasure)
	for loc in data.buildings.plots:
		levels[loc] = int(data.buildings.plots[loc].start)
	_init_market()
	_refresh_missions()
	fortune = float(eco.fortune.start)
	vein_element = _roll_element()
	library.assign(data.techniques.starting)
	master = _make_master()
	_refresh_books()
	for i in disciple_count:
		disciples.append(_make_disciple(i))
	_give_starting_jobs()
	for d in disciples:
		var first := choose_activity(d)
		_set_activity(d, "work" if first == "wander" else first)
	_add_log("LOG_START", {"overlord": overlord_name, "tribute": int(eco.tribute)})
	_add_log("LOG_START_BUILD", {})


# ───────────────────────── 存檔 ─────────────────────────

## 整個宗門狀態轉成一個字典（給 SaveGame 寫檔）。
func to_save() -> Dictionary:
	var out := {"version": SAVE_VERSION, "rng_seed": rng.seed, "rng_state": rng.state}
	for f in SAVE_FIELDS:
		var v: Variant = get(f)
		if v is Array:
			var plain: Array = []
			plain.assign(v)
			v = plain
		out[f] = (v as Variant).duplicate(true) if (v is Dictionary or v is Array) else v
	var ds: Array = []
	for d in disciples:
		ds.append(d.to_save())
	out["disciples"] = ds
	out["master"] = master.to_save()
	return out


## 從存檔還原。版本不對或資料壞掉回傳 false（呼叫端就開新局）。
func load_save(s: Dictionary) -> bool:
	if int(s.get("version", 0)) != SAVE_VERSION or not s.has("disciples"):
		return false
	_active_tournament_duel = null
	plot_types = {}
	tournament = {}
	foundation_pills = 0
	foundation_pill_crafted_day = -9999
	tournament_pill_boost = {}
	tournament_exempt_until = {}
	last_public_tournament_day = -9999
	for f in SAVE_FIELDS:
		if not s.has(f):
			continue
		var cur: Variant = get(f)
		if cur is Array:
			(cur as Array).assign(s[f])
		else:
			set(f, s[f])
	disciples.clear()
	for ds in s.disciples:
		var d := Disciple.new()
		d.load_save(ds)
		disciples.append(d)
	rng.seed = int(s.rng_seed)
	rng.state = int(s.rng_state)
	if demand.is_empty():
		_init_market()
	# 新版加的產品，舊存檔的市集與倉庫補上
	for town in data.market.towns:
		for p in data.market.products:
			if not demand[town].has(p):
				demand[town][p] = 1.0
				saturation[town][p] = 0.0
	for p in data.economy.products:
		if not stock.has(p):
			stock[p] = 0.0
	if s.has("master"):
		master = Disciple.new()
		master.load_save(s.master)
	else:
		master = _make_master()  # 舊存檔沒有掌門資料
	if library.is_empty():
		library.assign(data.techniques.starting)
	if vein_element == "":
		vein_element = _roll_element()
	for d in disciples:
		_fill_new_fields(d)
	if mission_board.is_empty():
		_refresh_missions()
	# 新版加的建築，舊存檔沒有的話補上初始等級；舊存檔已蓋好的生產建築自動補 plot_types
	for loc in data.buildings.plots:
		if not levels.has(loc):
			levels[loc] = int(data.buildings.plots[loc].start)
		if int(levels[loc]) > 0 and is_free_plot(loc) and not plot_types.has(loc) and loc in allowed_plot_types(loc):
			plot_types[loc] = loc
	# 舊存檔剛好在施工：工地還是 0 級，上面也要補上要蓋的設施（舊版的工地就是蓋同名設施）
	if not construction.is_empty():
		var cloc := String(construction.get("loc", ""))
		if is_free_plot(cloc) and not plot_types.has(cloc) and cloc in allowed_plot_types(cloc):
			plot_types[cloc] = cloc
	return true


# ───────────────────────── 玩家指令 ─────────────────────────

func assign_job(disciple_id: int, job_id: String) -> void:
	var d := get_disciple(disciple_id)
	if d == null or (job_id != "" and not data.jobs.has(job_id)):
		return
	if job_id != "" and data.jobs[job_id].get("elder", false):
		return  # 長老職位走 appoint_enforcer
	if d.id == enforcer_id:
		enforcer_id = -1
	ElderRules.forget(self, d)
	d.job = job_id
	if job_id != "":
		_add_log("LOG_ASSIGN", {"name": d.name}, {"job": data.jobs[job_id].name_key})


## 掌門盯著某位弟子幾天：幹活意願大增，但心情會下降。
func watch(disciple_id: int) -> void:
	var d := get_disciple(disciple_id)
	if d == null or d.is_away():
		return
	var cfg: Dictionary = data.economy.watch
	d.watched_days = int(cfg.days)
	d.mood = clampf(d.mood - float(cfg.mood_cost), 0.0, 100.0)
	_add_log(_pick_line(data.events.watch_lines), {"name": d.name})


## 任命（或再按一次卸任）執法長老。同時只能有一位；原本的長老改回雜役。
func appoint_enforcer(disciple_id: int) -> void:
	var d := get_disciple(disciple_id)
	if d == null:
		return
	var old := get_disciple(enforcer_id)
	if old != null:
		old.job = "chores"
		_add_log("LOG_DISMISS", {"name": old.name})
	if old == d:
		enforcer_id = -1
		return
	ElderRules.forget(self, d)
	enforcer_id = d.id
	d.job = "enforcer"
	_add_log("LOG_APPOINT", {"name": d.name})


## 改門規罰法（全宗通用）。
func set_punishment(p: String) -> void:
	if p == punishment or not data.economy.enforcer.punishments.has(p):
		return
	punishment = p
	_add_log("LOG_RULES", {}, {"p": data.economy.enforcer.punishments[p].name_key})


# ───────────────────────── 建築 ─────────────────────────

func building_level(loc: String) -> int:
	return int(levels.get(loc, -1))


func is_free_plot(loc: String) -> bool:
	return not allowed_plot_types(loc).is_empty()


func allowed_plot_types(loc: String) -> Array:
	return data.buildings.plots.get(loc, {}).get("allowed", [])


## 地點對應的實際建築類型（自由地基回傳選定的類型，未蓋回傳 ""；固定地基回傳自身）。
func plot_type(loc: String) -> String:
	if is_free_plot(loc):
		var chosen := String(plot_types.get(loc, ""))
		if chosen != "":
			return chosen
		if building_level(loc) > 0 and loc in allowed_plot_types(loc):
			return loc
		return ""
	return loc


## 顯示用的建築名稱 key（未蓋的自由地基顯示區域空地名，已選定則顯示該設施名）。
func plot_name_key(loc: String) -> String:
	var bt := plot_type(loc)
	if bt != "" and data.map.locations.has(bt):
		return String(data.map.locations[bt].name_key)
	if is_free_plot(loc):
		var z := String(data.buildings.plots[loc].get("zone", "work"))
		return "LOC_WORK_PLOT" if z == "work" else "LOC_AGRO_PLOT"
	return String(data.map.locations[loc].name_key)


## 同類型有 2 座以上（含施工中）時回傳編號 key（NUM_1=甲、NUM_2=乙…），否則空字串。
func plot_suffix_key(loc: String) -> String:
	var bt := plot_type(loc)
	if bt == "":
		return ""
	var group: Array[String] = []
	for l in data.buildings.plots:
		if plot_type(l) == bt and (building_level(l) > 0 or String(construction.get("loc", "")) == l):
			group.append(l)
	if group.size() < 2:
		return ""
	var idx := group.find(loc)
	if idx < 0:
		return ""
	return "NUM_%d" % clampi(idx + 1, 1, 7)


func _plot_log_tparams(loc: String, extra: Dictionary = {}) -> Dictionary:
	var out := extra.duplicate()
	out["loc"] = plot_name_key(loc)
	var suf := plot_suffix_key(loc)
	if suf != "":
		out["loc_idx"] = suf
	return out


## 全宗已蓋好（等級 > 0）的同類型設施地點列表。
func built_locations_of(btype: String) -> Array[String]:
	var out: Array[String] = []
	if btype == "":
		return out
	for loc in levels:
		if int(levels[loc]) > 0 and plot_type(loc) == btype:
			out.append(loc)
	return out


func building_count(btype: String) -> int:
	return built_locations_of(btype).size()


## 全宗某類建築的最高等級（固定地基與自由地基一起算，事件卡條件用）。
## 只看「真的蓋了這種設施」的地基：名叫 alchemy 的地基上如果蓋的是煉器房，不算煉丹房。
func max_building_level(btype: String) -> int:
	var best := 0
	for loc in levels:
		if plot_type(loc) == btype:
			best = maxi(best, int(levels[loc]))
	return best


## 是不是一種建築設施類型（固定地基本身，或自由地基可選的類型）。
## 跟地基 id 分開判斷：不能靠「剛好有同名地基」來認定。
func is_building_type(btype: String) -> bool:
	if btype == "":
		return false
	var plots: Dictionary = data.buildings.plots
	for loc in plots:
		var allowed: Array = plots[loc].get("allowed", [])
		if allowed.is_empty():
			if loc == btype:
				return true
		elif btype in allowed:
			return true
	return false


## 弟子實際站在哪塊地基／地點（畫面擺小人用）。
## d.location 平常是設施類型（上班、休養，例如 "alchemy"），施工的雜役則是工地的地基 id。
## 同類設施有多座時，依弟子編號分散到各座。
func stand_location(d: Disciple) -> String:
	var loc := d.location
	if not construction.is_empty() and loc == String(construction.loc) and d.activity == "work" \
			and (d.id in construction.get("builders", []) or d.id == int(construction.get("builder_id", -1))):
		return loc
	if not is_building_type(loc):
		return loc
	var locs := built_locations_of(loc)
	if locs.size() > 0:
		return locs[d.id % locs.size()]
	# 這種設施一座都還沒蓋：同名地基是空地（或就是這種設施）才站過去，否則改到廣場
	var here := plot_type(loc)
	if here == "" or here == loc:
		return loc
	return "plaza"


## 這塊地基蓋到下一級要多少：{"stones", "work"}；已滿級回傳空字典。
func build_cost(loc: String, btype: String = "") -> Dictionary:
	var lv := building_level(loc)
	var b: Dictionary = data.buildings
	if lv < 0 or lv >= int(b.max_level):
		return {}
	var c: Dictionary = b.costs[lv]
	var cost_loc := loc
	if is_free_plot(loc):
		var chosen := btype if btype != "" else plot_type(loc)
		if chosen != "" and b.plots.has(chosen):
			cost_loc = chosen
	var m := float(b.plots[cost_loc].cost_mult)
	return {"stones": int(round(float(c.stones) * m)), "work": float(c.work) * m}


## 能不能開工：可以回傳 ""，不行回傳原因的翻譯 key（UI_MAX_LEVEL / UI_NEED_HALL / UI_NEED_STONES / UI_ONE_AT_A_TIME）。
func build_block_reason(loc: String, btype: String = "") -> String:
	var lv := building_level(loc)
	if lv < 0:
		return "UI_MAX_LEVEL"
	if lv >= int(data.buildings.max_level):
		return "UI_MAX_LEVEL"
	if is_free_plot(loc) and lv == 0 and btype != "" and not (btype in allowed_plot_types(loc)):
		return "UI_MAX_LEVEL"
	var target_type := btype if btype != "" else plot_type(loc)
	if target_type == "array" and vein_level() >= int(data.economy.vein.max):
		return "UI_VEIN_MAX"
	if not construction.is_empty():
		return "UI_ONE_AT_A_TIME"
	if lv + 1 > StarRules.max_building_level(self):
		return "UI_NEED_STAR"  # 1 星宗門的建築最高 3 級
	if loc != "hall" and lv + 1 > building_level("hall"):
		return "UI_NEED_HALL"
	if stones < int(build_cost(loc, btype).stones):
		return "UI_NEED_STONES"
	return ""


## 開工（蓋新的或升級）。先付靈石，雜役上工才會推進。
func start_build(loc: String) -> bool:
	if is_free_plot(loc) and building_level(loc) == 0:
		if loc in allowed_plot_types(loc):
			return start_build_typed(loc, loc)
		return false
	if build_block_reason(loc) != "":
		return false
	var cost := build_cost(loc)
	var lv := building_level(loc)
	stones -= int(cost.stones)
	construction = {"loc": loc, "target": lv + 1, "done": 0.0, "need": float(cost.work), "cost": int(cost.stones)}
	_assign_builder()
	if lv == 0:
		_add_log("LOG_BUILD_START", {}, _plot_log_tparams(loc))
	else:
		_add_log("LOG_UPGRADE_START", {}, _plot_log_tparams(loc, {"lv": data.buildings.level_keys[lv + 1]}))
	return true


## 在自由地基上選定設施並開工。
func start_build_typed(loc: String, btype: String) -> bool:
	if not is_free_plot(loc) or building_level(loc) != 0:
		return false
	if not (btype in allowed_plot_types(loc)):
		return false
	if build_block_reason(loc, btype) != "":
		return false
	var cost := build_cost(loc, btype)
	stones -= int(cost.stones)
	plot_types[loc] = btype
	construction = {"loc": loc, "target": 1, "done": 0.0, "need": float(cost.work), "btype": btype, "cost": int(cost.stones)}
	_assign_builder()
	_add_log("LOG_BUILD_START", {}, _plot_log_tparams(loc))
	return true


## 拆除自由地基可退還的靈石。
func demolish_refund(loc: String) -> int:
	if not is_free_plot(loc):
		return 0
	var lv := building_level(loc)
	if lv <= 0:
		return 0
	var b: Dictionary = data.buildings
	var bt := plot_type(loc)
	var m := float(b.plots.get(bt, b.plots[loc]).cost_mult)
	var spent := 0.0
	for i in range(lv):
		spent += float(b.costs[i].stones) * m
	return int(round(spent * float(b.get("demolish_refund", 0.5))))


## 能不能拆除自由地基：可以回傳 ""，不行回傳原因翻譯 key。
func demolish_block_reason(loc: String) -> String:
	if not is_free_plot(loc) or building_level(loc) <= 0:
		return "UI_MAX_LEVEL"
	if String(construction.get("loc", "")) == loc:
		return "UI_ONE_AT_A_TIME"
	if plot_type(loc) == "dorm":
		var caps: Array = data.buildings.dorm_capacity
		var after_sum := 0
		for l in built_locations_of("dorm"):
			if l != loc:
				after_sum += dorm_cap(building_level(l))
		var after_cap := maxi(after_sum, int(caps[0]))
		if disciples.size() > after_cap:
			return "UI_DEMOLISH_DORM_IN_USE"
	return ""


## 拆除已蓋好的自由地基，退還部分靈石並清空回空地。
func demolish_plot(loc: String) -> bool:
	if demolish_block_reason(loc) != "":
		return false
	var refund := demolish_refund(loc)
	var old_btype := plot_type(loc)
	var log_tp := _plot_log_tparams(loc)
	stones += refund
	levels[loc] = 0
	plot_types.erase(loc)
	if old_btype != "" and built_locations_of(old_btype).is_empty():
		for d in disciples:
			if d.location == old_btype and d.activity == "work":
				d.location = "plaza"
	_add_log("LOG_DEMOLISH", {"s": refund}, log_tp)
	return true


## 生產設施軟工位上限與擁擠遞減。
func uses_work_slots(btype: String) -> bool:
	return btype in data.buildings.get("slot_types", [])


func plot_work_slots(loc: String) -> int:
	if not uses_work_slots(plot_type(loc)):
		return 0
	var arr: Array = data.buildings.get("work_slots", [0, 2, 3, 4, 5])
	return int(arr[clampi(building_level(loc), 0, arr.size() - 1)])


func work_slots_for(btype: String) -> int:
	if not uses_work_slots(btype):
		return 0
	var total := 0
	for l in built_locations_of(btype):
		total += plot_work_slots(l)
	return total


func workers_at(btype: String) -> int:
	if btype == "":
		return 0
	var count := 0
	for d in disciples:
		if d.is_away():
			continue
		var j := effective_job(d)
		if j != "" and String(data.jobs[j].location) == btype:
			count += 1
	return count


func crowding_mult(btype: String) -> float:
	if not uses_work_slots(btype):
		return 1.0
	var cap := work_slots_for(btype)
	var used := workers_at(btype)
	if cap <= 0 or used <= cap:
		return 1.0
	# 工位內的人全效；超出的第 1 人 × per、第 2 人 × per²……回傳全體平均效率。
	# 這樣「總產出 = 人數 × 平均效率」隨人數只增不減，但多塞的人越來越沒用。
	var per := float(data.buildings.get("crowding_mult_per_extra", 0.85))
	var eff := float(cap)
	var w := 1.0
	for i in range(used - cap):
		w *= per
		eff += w
	return eff / float(used)


## 某類設施（含同類複數設施）的建築倍率（buildings.json 的 job_mult / meditation_mult …）。
## 參數是「設施類型」（例如 "alchemy"、"dorm"），不是地基 id；自由地基請先用 plot_type(loc) 換成類型。
## 一座都沒蓋時回傳 0 級的值。同類型有多座時：取最高等級作為主倍率，每多一座額外疊加 extra_building_bonus 倍。
func building_mult(table: String, btype: String) -> float:
	var arr: Array = data.buildings[table]
	var locs := built_locations_of(btype)
	if locs.is_empty():
		return float(arr[0])
	var vals: Array[float] = []
	for l in locs:
		vals.append(float(arr[clampi(building_level(l), 0, arr.size() - 1)]))
	vals.sort()
	vals.reverse()
	var total := vals[0]
	var extra_bonus := float(data.buildings.get("extra_building_bonus", 0.35))
	for i in range(1, vals.size()):
		total += vals[i] * extra_bonus
	return total


## 實際在做的職司：上班地點還沒蓋的人，先去打雜（有工地就去幫忙蓋）。
func effective_job(d: Disciple) -> String:
	if d.job != "" and data.jobs.has(d.job) and data.jobs[d.job].get("elder", false):
		return d.job  # 長老在自己的地點辦公，地點沒蓋也不去打雜
	if d.job != "" and not _job_location_ready(d.job):
		return "chores"
	return d.job


func _job_location_ready(job_id: String) -> bool:
	var loc: String = data.jobs[job_id].location
	return not is_building_type(loc) or not built_locations_of(loc).is_empty()


## 工地只派少數（預設 1 名）雜役過去蓋，避免開局全宗弟子一窩蜂擠在同一個鷹架旁。
func _is_eligible_builder(d: Disciple) -> bool:
	return d != null and not d.is_away() and d.injured_days <= 0 and d.punish_days <= 0 and effective_job(d) == "chores"


func _assign_builder() -> int:
	if construction.is_empty():
		return -1
	var cur_id := int(construction.get("builder_id", -1))
	if cur_id >= 0 and _is_eligible_builder(get_disciple(cur_id)):
		return cur_id
	var fallback := -1
	for d in disciples:
		if not _is_eligible_builder(d):
			continue
		if d.job == "chores":
			construction["builder_id"] = d.id
			return d.id
		if fallback < 0:
			fallback = d.id
	construction["builder_id"] = fallback
	return fallback


func _active_builder_id() -> int:
	if construction.is_empty():
		return -1
	return _assign_builder()


## 每天最多幾名雜役去工地（buildings.json 的 max_builders）。
func max_builders() -> int:
	var n := maxi(int(data.buildings.get("max_builders", 1)), 1)
	if ElderRules.on_duty(self, "works"):
		n += int(data.elders.works.extra_builders)  # 工務長老多派一名雜役
	return n


## 這位雜役今天去不去工地。只有選了「上工」的雜役會來問，先到先得、滿額為止；
## 所以排到的人摸魚那天，其他上工的雜役會自動遞補。名單記在 construction.builders（每天清空）。
func _claim_build_slot(d: Disciple) -> bool:
	if construction.is_empty() or not _is_eligible_builder(d):
		return false
	var today: Array = construction.get("builders", [])
	if d.id in today:
		return true
	if today.size() >= max_builders():
		return false
	today.append(d.id)
	construction["builders"] = today
	return true


func _is_building_today(d: Disciple) -> bool:
	return not construction.is_empty() and d.id in construction.get("builders", [])


func _progress_construction(events: Array[Dictionary]) -> void:
	if construction.is_empty():
		return
	var loc: String = construction.loc
	if _build_units <= 0.0:
		if rng.randf() < float(data.buildings.stall_log_chance):
			events.append(_add_log(_pick_line(data.events.stall_lines), {}, _plot_log_tparams(loc)))
		return
	construction.done = float(construction.done) + _build_units * (1.0 + ElderRules.effect(self, "works", "build_speed"))
	if float(construction.done) >= float(construction.need):
		levels[loc] = int(construction.target)
		var paid := int(construction.get("cost", 0))
		construction = {}
		stones -= ElderRules.skim(self, "works", paid)  # 貪財的工務長老從造價裡揩油
		events.append(_add_log("LOG_BUILD_DONE", {}, _plot_log_tparams(loc, {"lv": data.buildings.level_keys[levels[loc]]})))
		events.append({"type": "building", "loc": loc, "level": levels[loc]})


## 破爛（1 級）的建築偶爾出事：漏雨、掉茅草、鬧老鼠……全宗心情小扣。
func _building_mishaps(events: Array[Dictionary]) -> void:
	var b: Dictionary = data.buildings
	for loc in levels:
		var mishap := float(b.mishap_chance) * (1.0 - minf(ElderRules.effect(self, "works", "mishap_cut"), 0.9))
		if int(levels[loc]) != 1 or rng.randf() >= mishap:
			continue
		var victim: Disciple = disciples[rng.randi_range(0, disciples.size() - 1)]
		add_fortune(float(data.economy.fortune.mishap))
		for d in disciples:
			d.mood = clampf(d.mood + float(b.mishap_mood), 0.0, 100.0)
		events.append(_add_log(_pick_line(data.events.mishap_lines), {"name": victim.name}, _plot_log_tparams(loc)))
		return


# ───────────────────────── 事件卡 ─────────────────────────
# 資料在 data/stories.json。每天有機率抽一張符合條件的事件，跳卡等玩家選；選項效果寫在資料檔。

func _maybe_draw_card(events: Array[Dictionary]) -> void:
	var cfg: Dictionary = data.stories.settings
	if not pending_card.is_empty() or total_days < int(cfg.first_day):
		return
	if total_days - last_card_day < int(cfg.min_gap_days) or rng.randf() >= float(cfg.daily_chance):
		return
	var pool: Array = []
	var weights: Array = []
	var total := 0.0
	for id in GameData.entries(data.stories.events):
		var ev: Dictionary = data.stories.events[id]
		var cast := _card_cast(ev)
		if cast.is_empty():
			continue
		if card_seen.has(id):
			if ev.get("once", false) or total_days - int(card_seen[id]) < int(ev.get("cooldown", cfg.default_cooldown)):
				continue
		pool.append([id, cast])
		weights.append(float(ev.get("weight", 10)))
		total += float(ev.get("weight", 10))
	if pool.is_empty():
		return
	var roll := rng.randf() * total
	var pick: Array = pool[-1]
	for i in pool.size():
		roll -= weights[i]
		if roll <= 0.0:
			pick = pool[i]
			break
	pending_card = {"id": pick[0], "target": pick[1].target, "other": pick[1].other}
	var ev_data: Dictionary = data.stories.events[pick[0]]
	if ev_data.has("candidate"):
		pending_card["cand"] = make_candidate(ev_data.candidate)
	card_seen[pick[0]] = total_days
	last_card_day = total_days
	events.append({"type": "card"})


## 檢查事件條件，挑出主角與配角。不符合回傳空字典。
func _card_cast(ev: Dictionary) -> Dictionary:
	var need: Dictionary = ev.get("need", {})
	for loc in need.get("level_min", {}):
		if max_building_level(loc) < int(need.level_min[loc]):
			return {}
	if need.get("foundation_scarcity", false):
		var eligible := _foundation_claimants()
		if foundation_pills != 1 or eligible.size() < 2 or _tournament_in_progress():
			return {}
		return {"target": eligible[0], "other": eligible[1]}
	for loc in need.get("level_max", {}):
		if max_building_level(loc) > int(need.level_max[loc]):
			return {}
	if need.get("construction", false) and construction.is_empty():
		return {}
	for p in need.get("stock_min", {}):
		if float(stock.get(p, 0.0)) < float(need.stock_min[p]):
			return {}
	if need.has("min_day") and total_days < int(need.min_day):
		return {}
	if need.get("room", false) and not has_room():
		return {}
	if need.has("grudge_min") and grudge < int(need.grudge_min):
		return {}
	if need.get("trigger_only", false) and not _forcing_card:
		return {}  # 只由程式觸發的事件（例如掌門被俘）
	if need.has("vassal") and bool(need.vassal) != vassal:
		return {}
	if need.has("displeasure_min") and displeasure < float(need.displeasure_min):
		return {}
	if need.has("debt_min") and tribute_debt < int(need.debt_min):
		return {}
	if need.has("star_min") and star < int(need.star_min):
		return {}
	if need.get("enforcer", false) and enforcer() == null:
		return {}
	if need.has("elder") and ElderRules.holder(self, String(need.elder)) == null:
		return {}
	if ev.has("grievance_type"):
		return GrievanceRules.card_cast(self, String(ev.grievance_type))
	var tf: Dictionary = ev.get("target", {})
	var cands: Array[Disciple] = []
	for d in disciples:
		if d.is_away() or (d.injured_days > 0 and not _forcing_card):
			continue  # 程式觸發的事件（例如打輸仗後贖回掌門）受傷的人也可以當主角
		if tf.has("trait") and not d.has_trait(tf.trait):
			continue
		if tf.get("spy", false) and not (d.spy != "" and d.spy_known and not d.spy_turned):
			continue
		if tf.has("job") and d.job != tf.job:
			continue
		if tf.has("min_align") and d.alignment < int(tf.min_align):
			continue
		if tf.has("max_align") and d.alignment > int(tf.max_align):
			continue
		if tf.get("enforcer", false) and d.id != enforcer_id:
			continue
		if tf.has("enforcer_style") and (d.id != enforcer_id or enforcer_style(d) != tf.enforcer_style):
			continue
		if tf.has("elder_post") and ElderRules.post_of(self, d) != String(tf.elder_post):
			continue
		if tf.has("spy_hidden") and bool(tf.spy_hidden) != (d.spy != "" and not d.spy_known):
			continue  # 臥底疑雲：true＝真的臥底；false＝清白的人（玩家分不出來）
		if tf.has("min_realm") and d.realm < int(tf.min_realm):
			continue
		cands.append(d)
	if cands.is_empty():
		if _forcing_card and not ev.get("needs_other", false):
			return {"target": -1, "other": -1}  # 一個弟子都不在，也要能跳卡（需要主角的選項會被擋）
		return {}
	var target: Disciple = cands[rng.randi_range(0, cands.size() - 1)]
	var other := _random_other(target)
	if ev.get("needs_other", false) and (other == target or other.is_away()):
		return {}
	return {"target": target.id, "other": other.id}


## 事件卡上的文字參數：{name}、{other}、{elder}、{overlord}、{loc}（tparams 要再翻譯）。
func card_params() -> Dictionary:
	var t := get_disciple(int(pending_card.get("target", -1)))
	var o := get_disciple(int(pending_card.get("other", -1)))
	var e := enforcer()
	return {
		"name": t.name if t != null else "",
		"other": o.name if o != null else "",
		"elder": e.name if e != null else "",
		"overlord": overlord_name,
		"cand": String(pending_card.get("cand", {}).get("name", "")),
		"star": star,
	}


func card_tparams() -> Dictionary:
	var loc := String(construction.get("loc", "hall"))
	return {"loc": data.map.locations[loc].name_key}


## 選項能不能選（錢或庫存不夠就不行）。
## 選項要花多少靈石：固定的 cost，加上 cost_var 指到的欄位（例如贖金 ransom_due）。
func card_option_cost(i: int) -> int:
	if pending_card.is_empty():
		return 0
	var opt: Dictionary = data.stories.events[pending_card.id].options[i]
	var c := int(opt.get("cost", 0))
	if opt.has("cost_var"):
		c += int(get(String(opt.cost_var)))
	return c


## 由程式觸發一張事件卡（不看機率與冷卻，只看條件）；主角隨機挑。成功回傳 true。
func trigger_card(id: String) -> bool:
	if not data.stories.events.has(id):
		return false
	_forcing_card = true
	var cast := _card_cast(data.stories.events[id])
	_forcing_card = false
	if cast.is_empty():
		return false
	pending_card = {"id": id, "target": cast.target, "other": cast.other}
	if data.stories.events[id].has("candidate"):
		pending_card["cand"] = make_candidate(data.stories.events[id].candidate)
	card_seen[id] = total_days
	return true


func card_option_ok(i: int) -> bool:
	if pending_card.is_empty():
		return false
	var options: Array = data.stories.events[pending_card.id].options
	if i < 0 or i >= options.size():
		return false
	var opt: Dictionary = data.stories.events[pending_card.id].options[i]
	var cost := card_option_cost(i)
	if cost > 0 and stones < cost:
		return false
	if opt.has("need_tech") and library.size() < int(opt.need_tech):
		return false
	if opt.get("effects", {}).get("pay_debt", false) and OverlordRules.pay_debt_amount(self) <= 0:
		return false
	if opt.get("effects", {}).get("hand_over", false) and get_disciple(int(pending_card.get("target", -1))) == null:
		return false
	for p in opt.get("need_stock", {}):
		if float(stock.get(p, 0.0)) < float(opt.need_stock[p]):
			return false
	if opt.get("effects", {}).get("recruit", false) and not has_room():
		return false
	var fx: Dictionary = opt.get("effects", {})
	if fx.has("tournament") and not can_start_tournament(String(fx.tournament), _card_tournament_seeds(String(fx.tournament))):
		return false
	if fx.get("foundation_pill", "") == "contribution" and (foundation_pills != 1 or _foundation_claimants().is_empty()):
		return false
	return true


## 玩家選了第 i 個選項：結算效果、寫日誌。回傳 {"result": 結果文字 key, "ok": 成功與否}。
func resolve_card(i: int) -> Dictionary:
	if not card_option_ok(i):
		return {}
	var ev: Dictionary = data.stories.events[pending_card.id]
	var opt: Dictionary = ev.options[i]
	stones -= card_option_cost(i)
	for p in opt.get("need_stock", {}):
		stock[p] = float(stock.get(p, 0.0)) - float(opt.need_stock[p])
	var ok := true
	if opt.has("chance") or opt.has("chance_stat"):
		var pct := float(opt.get("chance", 0.5))
		var t := get_disciple(int(pending_card.target))
		if opt.has("chance_stat") and t != null:
			pct = float(t.get(String(opt.chance_stat))) / 100.0
		if String(opt.get("bonus", "")) != "":
			pct = minf(pct + ElderRules.effect(self, String(opt.bonus), "bargain_chance"), 0.95)  # 例如外務長老出面談判
		ok = rng.randf() < pct
	var fx: Dictionary = opt.get("effects", {}) if ok else opt.get("fail_effects", {})
	_apply_card_effects(fx)
	GrievanceRules.record_card(self, i)
	var result: String = opt.result if ok else String(opt.get("fail_result", opt.result))
	var params := card_params()
	_add_log("LOG_CARD", {}, {"title": ev.title}, {"result": {"key": result, "params": params, "tparams": card_tparams()}})
	pending_card = {}
	return {"result": result, "ok": ok}


func _apply_card_effects(fx: Dictionary) -> void:
	stones += int(fx.get("stones", 0))
	for p in fx.get("stock", {}):
		stock[p] = maxf(float(stock.get(p, 0.0)) + float(fx.stock[p]), 0.0)
	if fx.has("build") and not construction.is_empty():
		construction.done = clampf(float(construction.done) + float(fx.build), 0.0, float(construction.need) - 0.01)
	if fx.get("dismiss_enforcer", false) and enforcer_id >= 0:
		appoint_enforcer(enforcer_id)
	grudge = maxi(grudge + int(fx.get("grudge", 0)), 0)
	OverlordRules.add_displeasure(self, float(fx.get("displeasure", 0)))
	tribute_now = maxi(tribute_now + int(fx.get("tribute", 0)), 0)
	if fx.get("pay_debt", false):
		OverlordRules.pay_debt(self)
	if fx.get("subjugate", false):
		tribute_now = int(round(tribute_now * float(data.overlord.defeat_buffer.subjugated_tribute_mult)))
		_add_log("OV_LOG_SUBJUGATE", {"overlord": overlord_name})
	if fx.get("lose_technique", false) and library.size() > 1:
		var lost: String = library[rng.randi_range(0, library.size() - 1)]
		library.erase(lost)
		var people: Array = []
		people.assign(disciples)
		people.append(master)
		for d in people:
			if d.technique == lost:
				d.technique = library[0]
		_add_log("OV_LOG_LOSE_TECH", {"overlord": overlord_name}, {"tech": tech_data(lost).name_key})
	add_fortune(float(fx.get("fortune", 0)))
	faith += float(fx.get("faith", 0))
	if fx.has("technique"):
		var tid := String(fx.technique)
		if tid.begins_with("random:"):
			tid = random_technique(int(tid.get_slice(":", 1)))
		if tid != "":
			add_technique(tid, "SRC_EVENT")
	if fx.has("tournament"):
		var kind := String(fx.tournament)
		start_tournament(kind, _card_tournament_seeds(kind))
	if fx.get("foundation_pill", "") == "contribution":
		var claimants := _foundation_claimants()
		if foundation_pills > 0 and not claimants.is_empty():
			foundation_pills -= 1
			_award_foundation_pill(claimants[0])
	if fx.has("duel") and pending_card.has("other"):
		pending_duel = {"a": int(pending_card.target), "b": int(pending_card.other), "mode": String(fx.duel)}
	if fx.get("recruit", false) and pending_card.has("cand"):
		recruit(pending_card.cand, float(fx.get("recruit_loyalty", 0)))
	var t := get_disciple(int(pending_card.get("target", -1)))
	var o := get_disciple(int(pending_card.get("other", -1)))
	for suffix in ["", "_other", "_all"]:
		var who: Array[Disciple] = []
		if suffix == "" and t != null:
			who.append(t)
		elif suffix == "_other" and o != null and o != t:
			who.append(o)
		elif suffix == "_all":
			who.assign(disciples)
		for d in who:
			d.mood = clampf(d.mood + float(fx.get("mood" + suffix, 0)), 0.0, 100.0)
			d.loyalty = clampf(d.loyalty + float(fx.get("loyalty" + suffix, 0)), 0.0, 100.0)
			d.alignment = clampi(d.alignment + int(fx.get("align" + suffix, 0)), -100, 100)
			d.cultivation = maxf(d.cultivation + float(fx.get("cult" + suffix, 0)), 0.0)
			d.deter_days = maxi(d.deter_days, int(fx.get("deter" + suffix, 0)))
			if int(fx.get("rest" + suffix, 0)) > 0 and not d.is_away():
				d.injured_days = maxi(d.injured_days, int(fx.get("rest" + suffix, 0)))
				_set_activity(d, "rest")
			if int(fx.get("away" + suffix, 0)) > 0 and not d.is_away():
				_set_activity(d, "wander")
				d.away_days = int(fx.get("away" + suffix, 0))
	if fx.has("suspicion") and t != null and t.spy != "":
		t.spy_suspicion += int(fx.suspicion)  # 被盯上的臥底比較容易露出馬腳
	if fx.get("expose", false) and t != null and t.spy != "" and not t.spy_known:
		t.spy_known = true
		_add_log("LOG_SPY_FOUND", {"name": t.name}, {"side": SpyRules.side_key(t)})
	if fx.has("spy") and t != null:
		SpyRules.handle(self, t, String(fx.spy))
	if fx.get("hand_over", false) and t != null:
		_add_log("OV_LOG_HAND_OVER", {"name": t.name, "overlord": overlord_name})
		remove_disciple(t)


# ───────────────────────── 招收弟子 ─────────────────────────

## 弟子房等級決定最多住幾人（所有已建弟子房累加，未蓋任何弟子房時保底為 0 級容量）。
func capacity() -> int:
	var caps: Array = data.buildings.dorm_capacity
	var total := 0
	for loc in built_locations_of("dorm"):
		total += dorm_cap(building_level(loc))
	return maxi(total, int(caps[0]))


## 一座弟子房住幾人：等級容量＋星級加床（StarRules 的 dorm_bonus）。
func dorm_cap(lv: int) -> int:
	var caps: Array = data.buildings.dorm_capacity
	var n := int(caps[clampi(lv, 0, caps.size() - 1)])
	if lv > 0:
		n += int(StarRules.unlock(self, "dorm_bonus"))
	return n


## 升級某座弟子房後的宗門總容量（避免多座弟子房時預覽數字倒退）。
func capacity_after_upgrade(loc: String) -> int:
	var caps: Array = data.buildings.dorm_capacity
	var lv := building_level(loc)
	if lv < 0 or lv >= caps.size() - 1:
		return capacity()
	var total := 0
	for l in built_locations_of("dorm"):
		if l != loc:
			total += dorm_cap(building_level(l))
	total += dorm_cap(lv + 1)
	return maxi(total, int(caps[0]))


func has_room() -> bool:
	return disciples.size() < capacity()


func _next_id() -> int:
	var m := -1
	for d in disciples:
		m = maxi(m, d.id)
	return m + 1


## 依來源產生一位候選人（還沒入門，回傳弟子存檔字典）。
func make_candidate(profile_id: String) -> Dictionary:
	var pf: Dictionary = data.economy.recruit.profiles[profile_id]
	var d := _make_disciple(_next_id())
	var bonus := int(pf.get("root_per_hall", 0)) * maxi(building_level("hall") - 1, 0)
	bonus += int(data.economy.vein.recruit_per_level) * vein_level() + int(fortune_bonus("recruit_div"))
	d.root = clampi(rng.randi_range(int(pf.root[0]), int(pf.root[1])) + bonus, 1, 100)
	d.comprehension = rng.randi_range(int(pf.comprehension[0]), int(pf.comprehension[1]))
	d.loyalty = rng.randf_range(float(pf.loyalty[0]), float(pf.loyalty[1]))
	d.mood = rng.randf_range(float(pf.mood[0]), float(pf.mood[1]))
	d.alignment = int(round((d.alignment + sect_alignment()) / 2.0))
	d.look = rng.randi_range(0, 999)
	_set_disciple_base_appearance(d)
	d.spy = SpyRules.roll_faction(self, profile_id)  # 臥底：畫面上看不出來
	var out := d.to_save()
	out["source"] = profile_id
	return out


## 收下候選人。滿了回傳 null。
func recruit(cand: Dictionary, extra_loyalty: float = 0.0) -> Disciple:
	if not has_room():
		return null
	var d := Disciple.new()
	d.load_save(cand)
	d.id = _next_id()
	while _name_taken(d.name):
		d.name = _pick(data.names.surnames) + _pick(data.names.given)
	d.loyalty = clampf(d.loyalty + extra_loyalty, 0.0, 100.0)
	d.job = String(data.economy.recruit.new_job)
	d.location = "gate"
	d.activity = "rest"
	disciples.append(d)
	var src: String = data.economy.recruit.profiles[String(cand.get("source", "walkin"))].source_key
	_add_log("LOG_RECRUIT", {"name": d.name}, {"src": src})
	return d


## 收徒大會：能不能辦（回傳原因 key 或 ""）。
func fair_block_reason() -> String:
	var cfg: Dictionary = data.economy.recruit
	if not fair_candidates.is_empty():
		return "UI_FAIR_RUNNING"
	if total_days - last_fair_day < int(cfg.fair_cooldown):
		return "UI_FAIR_COOLDOWN"
	if not has_room():
		return "UI_DORM_FULL"
	if stones < int(cfg.fair_cost):
		return "UI_NEED_STONES"
	return ""


func fair_days_left() -> int:
	return maxi(int(data.economy.recruit.fair_cooldown) - (total_days - last_fair_day), 0)


func hold_fair() -> bool:
	if fair_block_reason() != "":
		return false
	var cfg: Dictionary = data.economy.recruit
	stones -= int(cfg.fair_cost)
	last_fair_day = total_days
	fair_candidates.clear()
	for i in int(cfg.fair_count):
		fair_candidates.append(make_candidate("fair"))
	_add_log("LOG_FAIR", {"n": fair_candidates.size()})
	return true


## 收徒大會收下第 i 位；收完的人從名單拿掉。
func fair_pick(i: int) -> Disciple:
	if i < 0 or i >= fair_candidates.size():
		return null
	var d := recruit(fair_candidates[i])
	if d != null:
		fair_candidates.remove_at(i)
	return d


func fair_close() -> void:
	fair_candidates.clear()


# ───────────────────────── 功法與藏經閣 ─────────────────────────

func tech_data(id: String) -> Dictionary:
	return data.techniques.techniques[id]


## JSON 數字可能讀成浮點數，但品階表的 key 固定是整數字串。
func tech_grade_data(id: String) -> Dictionary:
	return data.techniques.grades[str(int(tech_data(id).grade))]


func technique_role(id: String) -> String:
	var t: Dictionary = data.techniques.techniques.get(id, {})
	if t.get("kind", "") != "combat":
		return "enhancement"
	var spell: Dictionary = t.get("duel", {})
	return "defense" if spell.get("kind") in ["shield", "heal"] else "offense"


func active_techniques(d: Disciple) -> Array[String]:
	var ids: Array[String] = []
	if not d.technique.is_empty() and data.techniques.techniques.has(d.technique):
		ids.append(d.technique)
	for role in ["offense", "defense", "enhancement"]:
		var id := String(d.tech_side.get(role, ""))
		if id.is_empty() or ids.has(id) or not data.techniques.techniques.has(id):
			continue
		if not d.technique.is_empty() and technique_role(d.technique) == role:
			continue
		ids.append(id)
	return ids


func tech_training_role(d: Disciple, id: String) -> String:
	if d.technique == id:
		return "main"
	return "side" if active_techniques(d).has(id) else ""


func set_side_technique(d: Disciple, id: String) -> bool:
	if d == null or not library.has(id) or not data.techniques.techniques.has(id):
		return false
	var role := technique_role(id)
	if not d.technique.is_empty() and technique_role(d.technique) == role:
		return false
	if String(d.tech_side.get(role, "")) == id:
		d.tech_side.erase(role)
	else:
		d.tech_side[role] = id
		if d.tech_level(id) == 0:
			d.tech_levels[id] = 1
	return true


## 同類別至多一本在生效，主修與副修可同時供應不同用途的加成。
func _tech_bonus(d: Disciple, kind: String, skill_id: String = "") -> float:
	var bonus := 0.0
	for id in active_techniques(d):
		var t := tech_data(id)
		if t.kind != kind or (kind == "craft" and String(t.get("skill", "")) != skill_id):
			continue
		bonus = maxf(bonus, float(t.per_level) * d.tech_level(id))
	return bonus


## 修為倍率：龍脈、靈根屬性對上龍脈、修煉類功法。
func cultivation_mult(d: Disciple) -> float:
	var v: Dictionary = data.economy.vein
	var m := 1.0 + float(v.per_level) * vein_level()
	if d.element == vein_element:
		m *= float(v.element_bonus)
	if d != master:
		m *= 1.0 + ElderRules.effect(self, "teaching", "cultivation")  # 傳功長老
	return m * (1.0 + _tech_bonus(d, "cultivate"))


func tech_need(d: Disciple, id: String) -> float:
	return float(data.techniques.level_base) * (d.tech_level(id) + 1) * float(tech_grade_data(id).mult)


## 累積功法進度，滿了升一層；魔功會把人拉向偏魔。回傳是否升層。
func _practice_technique(d: Disciple, amount: float) -> bool:
	if d != master:
		amount *= 1.0 + ElderRules.effect(self, "teaching", "technique")
	var improved := false
	for id in active_techniques(d):
		var rate := 1.0 if id == d.technique else float(data.techniques.get("side_training_rate", 0.45))
		if _practice_book(d, id, amount, rate):
			improved = true
	return improved


func _practice_book(d: Disciple, id: String, amount: float, rate: float) -> bool:
	var t := tech_data(id)
	var lv := d.tech_level(id)
	if int(t.get("align_drift", 0)) != 0 and rng.randf() < 0.1 * rate:
		d.alignment = clampi(d.alignment + int(t.align_drift), -100, 100)
	if lv >= int(data.techniques.max_level):
		return false
	var gain := amount * rate * (0.5 + d.comprehension / 100.0)
	if String(t.element) != "" and String(t.element) == d.element:
		gain *= float(data.techniques.element_match)
	var progress := d.tech_progress_for(id) + gain
	var threshold := tech_need(d, id)
	if progress < threshold:
		d.set_tech_progress_for(id, progress)
		return false
	d.tech_levels[id] = lv + 1
	d.set_tech_progress_for(id, minf(progress - threshold, tech_need(d, id) - 0.01))
	if d.id >= 0:
		_add_log("LOG_TECH_UP", {"name": d.name, "n": lv + 1}, {"tech": t.name_key})
	else:
		_add_log("LOG_MASTER_TECH_UP", {"n": lv + 1}, {"tech": t.name_key})
	return true


## 更換主修，保留每本進度。舊主修在跨類時可接續為副修。
func set_technique(d: Disciple, id: String) -> void:
	if d == null or not library.has(id) or d.technique == id:
		return
	var role := technique_role(id)
	d.tech_side.erase(role)
	if not d.technique.is_empty():
		var previous_role := technique_role(d.technique)
		d.tech_book_progress[d.technique] = d.tech_progress
		if previous_role != role:
			d.tech_side[previous_role] = d.technique
	d.technique = id
	d.tech_progress = float(d.tech_book_progress.get(id, 0.0))
	d.tech_book_progress.erase(id)
	if d.tech_level(id) == 0:
		d.tech_levels[id] = 1


func library_capacity() -> int:
	var caps: Array = data.buildings.library_capacity
	return int(caps[clampi(building_level("library"), 0, caps.size() - 1)])


func library_max_grade() -> int:
	var g: Array = data.buildings.library_max_grade
	return int(g[clampi(building_level("library"), 0, g.size() - 1)])


## 能不能收進藏經閣：可以回傳 ""，不行回傳原因 key。
func library_block_reason(id: String) -> String:
	if library.has(id):
		return "UI_TECH_OWNED"
	if int(tech_data(id).grade) > library_max_grade():
		return "UI_TECH_GRADE_TOO_HIGH"
	if library.size() >= library_capacity():
		return "UI_LIBRARY_FULL"
	return ""


## 取得一本功法。收不下就轉手賣掉換靈石。回傳是否收進藏經閣。
func add_technique(id: String, source_key: String) -> bool:
	var why := library_block_reason(id)
	var t := tech_data(id)
	if why == "UI_TECH_OWNED":
		return false
	if why != "":
		var price_got := int(float(tech_grade_data(id).price) * 0.3)
		stones += price_got
		_add_log("LOG_TECH_SOLD", {"amount": price_got}, {"tech": t.name_key, "why": why})
		return false
	library.append(id)
	_add_log("LOG_TECH_GET", {}, {"tech": t.name_key, "src": source_key})
	return true


## 隨機挑一本還沒有的功法（品階不超過 max_grade）。
func random_technique(max_grade: int, demonic_ok: bool = true) -> String:
	var pool: Array = []
	for id in data.techniques.techniques:
		var t := tech_data(id)
		if library.has(id) or int(t.grade) > max_grade:
			continue
		if not demonic_ok and int(t.get("align_drift", 0)) < 0:
			continue
		pool.append(id)
	return "" if pool.is_empty() else pool[rng.randi_range(0, pool.size() - 1)]


func _refresh_books() -> void:
	book_offers.clear()
	var bs: Dictionary = data.market.bookshop
	for i in int(bs.offers):
		var id := random_technique(int(bs.max_grade))
		if id != "" and not book_offers.has(id):
			book_offers.append(id)


func book_price(id: String) -> int:
	return int(tech_grade_data(id).price)


func buy_book(i: int) -> bool:
	if i < 0 or i >= book_offers.size():
		return false
	var id: String = book_offers[i]
	if stones < book_price(id) or library_block_reason(id) != "":
		return false
	stones -= book_price(id)
	book_offers.remove_at(i)
	return add_technique(id, "SRC_BOOKSHOP")


# ───────────────────────── 掌門、信仰、氣運、龍脈 ─────────────────────────

func vein_level() -> int:
	var v: Dictionary = data.economy.vein
	var array_sum := 0
	for loc in built_locations_of("array"):
		array_sum += maxi(building_level(loc), 0)
	return mini(int(v.base) + array_sum, int(v.max))


func _master_day(events: Array[Dictionary]) -> void:
	var cfg: Dictionary = data.economy.master
	if master.injured_days > 0:
		master.injured_days -= 1  # 掌門養傷：待在議事大廳，不修煉
		master.location = "hall"
		return
	# 掌門在宗門裡四處走走：議事大廳、靜室、廣場，蓋好的祖師堂、藏經閣也會去
	if rng.randf() < 0.3:
		var spots: Array = ["hall", "plaza"]
		for loc in ["meditation", "temple", "library"]:
			if building_level(loc) > 0:
				spots.append(loc)
		master.location = spots[rng.randi_range(0, spots.size() - 1)]
	master.cultivation += float(cfg.daily_cultivation) * (0.5 + master.root / 100.0) * cultivation_mult(master)
	_practice_technique(master, 1.0)


func master_threshold() -> float:
	return breakthrough_threshold(master)


func master_can_break() -> bool:
	return master.cultivation >= master_threshold()


func master_break_chance(blessed: bool = false) -> float:
	var cfg: Dictionary = data.economy.master
	var c := float(cfg.breakthrough_base) + master.comprehension / 200.0 + fortune_bonus("breakthrough_div")
	if blessed:
		c += float(cfg.faith_bless_bonus)
	return clampf(c, 0.05, 0.98)


## 掌門突破。blessed = 花信仰請祖師保佑。
func master_breakthrough(blessed: bool) -> bool:
	var cfg: Dictionary = data.economy.master
	if not master_can_break():
		return false
	if blessed:
		if faith < float(cfg.faith_bless_cost):
			return false
		faith -= float(cfg.faith_bless_cost)
	if rng.randf() < master_break_chance(blessed):
		master.cultivation = 0.0
		master.realm += 1
		_add_log("LOG_MASTER_BREAK_OK", {}, {}, realm_label(master))
		for d in disciples:
			d.loyalty = clampf(d.loyalty + 2.0, 0.0, 100.0)
		return true
	master.cultivation *= float(cfg.fail_keep)
	_add_log("LOG_MASTER_BREAK_FAIL", {})
	return false


## 香火灌頂：花信仰換修為。
func master_infuse() -> bool:
	var cfg: Dictionary = data.economy.master
	if faith < float(cfg.faith_infuse_cost):
		return false
	faith -= float(cfg.faith_infuse_cost)
	master.cultivation += float(cfg.faith_infuse_amount)
	_add_log("LOG_MASTER_INFUSE", {"n": int(cfg.faith_infuse_amount)})
	return true


func master_level_cost(id: String) -> float:
	return float(data.economy.master.faith_level_cost) * (master.tech_level(id) + 1) * float(tech_grade_data(id).mult)


## 花信仰直接替掌門的功法升一層。
func master_level_technique(id: String) -> bool:
	if not library.has(id) or master.tech_level(id) >= int(data.techniques.max_level):
		return false
	var cost := master_level_cost(id)
	if faith < cost:
		return false
	faith -= cost
	var lv := master.tech_level(id)
	master.tech_levels[id] = lv + 1
	_add_log("LOG_MASTER_TECH_UP", {"n": lv + 1}, {"tech": tech_data(id).name_key})
	return true


## 每天的香火：忠誠夠高的弟子會去上香。
func faith_per_day() -> float:
	var f: Dictionary = data.economy.faith
	var total := 0.0
	for d in disciples:
		if d.is_away():
			continue
		total += maxf(d.loyalty - float(f.loyalty_floor), 0.0) / float(f.loyalty_span) * float(f.per_disciple)
	var mults: Array = f.temple_mult
	return total * float(mults[clampi(building_level("temple"), 0, mults.size() - 1)])


func _faith_day() -> void:
	faith += faith_per_day()


## 氣運對某件事的加減（偏離 50 越多影響越大）。
func fortune_bonus(div_key: String) -> float:
	return (fortune - 50.0) / float(data.economy.fortune[div_key])


func add_fortune(v: float) -> void:
	fortune = clampf(fortune + v, 0.0, 100.0)


func ritual_block_reason() -> String:
	var f: Dictionary = data.economy.faith
	if building_level("temple") <= 0:
		return "UI_NEED_TEMPLE"
	if total_days - last_ritual_day < int(f.ritual_cooldown):
		return "UI_RITUAL_COOLDOWN"
	if stones < int(f.ritual_cost):
		return "UI_NEED_STONES"
	return ""


func ritual_days_left() -> int:
	return maxi(int(data.economy.faith.ritual_cooldown) - (total_days - last_ritual_day), 0)


## 祖師堂祭典：花靈石，全宗心情、氣運上升。
func hold_ritual() -> bool:
	if ritual_block_reason() != "":
		return false
	var f: Dictionary = data.economy.faith
	stones -= int(f.ritual_cost)
	last_ritual_day = total_days
	add_fortune(float(f.ritual_fortune))
	for d in disciples:
		d.mood = clampf(d.mood + float(f.ritual_mood), 0.0, 100.0)
	_add_log("LOG_RITUAL", {})
	return true


# ───────────────────────── 市集 ─────────────────────────

func _init_market() -> void:
	for town in data.market.towns:
		demand[town] = {}
		saturation[town] = {}
		for p in data.market.products:
			demand[town][p] = 1.0
			saturation[town][p] = 0.0


func _market_month() -> void:
	var m: Dictionary = data.market
	for town in demand:
		for p in demand[town]:
			var v := float(demand[town][p]) + rng.randf_range(-float(m.demand_walk), float(m.demand_walk))
			demand[town][p] = clampf(v, float(m.demand_min), float(m.demand_max))
			saturation[town][p] = float(saturation[town][p]) * (1.0 - float(m.recover_per_month))


## 某城鎮某產品現在一單位賣多少靈石。
func price(town: String, product: String) -> float:
	var m: Dictionary = data.market
	var base := float(m.products[product].base) * float(m.towns[town].mult.get(product, 1.0))
	return base * float(demand[town][product]) * (1.0 - float(saturation[town][product]))


func trader_price(product: String) -> float:
	return price(String(data.market.trader_town), product) * float(data.market.trader_ratio)


## 倉庫裡能賣的東西（整數單位）。
func sellable_stock() -> Dictionary:
	var out := {}
	for p in data.market.products:
		var q := int(floor(float(stock.get(p, 0.0))))
		if q > 0:
			out[p] = q
	return out


## 在某城鎮賣掉一批貨：照單位逐一算價（越賣越便宜），回傳靈石。
func _sell_goods(town: String, goods: Dictionary, ratio: float = 1.0) -> int:
	var m: Dictionary = data.market
	var total := 0.0
	for p in goods:
		for i in int(goods[p]):
			total += price(town, p) * ratio
			saturation[town][p] = minf(float(saturation[town][p]) + float(m.saturation_per_unit), float(m.saturation_max))
	return int(round(total))


## 賣給上門收貨的商人：立刻拿錢，價格打折。
func sell_to_trader() -> int:
	var goods := sellable_stock()
	if goods.is_empty():
		return 0
	for p in goods:
		stock[p] = float(stock[p]) - int(goods[p])
	var got := int(round(_sell_goods(String(data.market.trader_town), goods, float(data.market.trader_ratio)) \
		* (1.0 + ElderRules.effect(self, "envoy", "trade_price"))))
	stones += got
	_add_log("LOG_SOLD_TRADER", {"amount": got})
	stones -= ElderRules.skim(self, "envoy", got)
	return got


## 能出門的行商。
func available_merchants() -> Array[Disciple]:
	var out: Array[Disciple] = []
	for d in disciples:
		if d.job == "merchant" and not d.is_away() and d.injured_days == 0 and d.punish_days == 0:
			out.append(d)
	return out


## 派行商帶著倉庫裡所有能賣的貨去某城鎮。
func send_caravan(disciple_id: int, town: String) -> bool:
	var d := get_disciple(disciple_id)
	var goods := sellable_stock()
	if d == null or goods.is_empty() or not available_merchants().has(d):
		return false
	for p in goods:
		stock[p] = float(stock[p]) - int(goods[p])
	d.errand = {"kind": "caravan", "town": town, "goods": goods}
	d.away_days = int(data.market.towns[town].days)
	_set_activity(d, "wander")
	_add_log("LOG_CARAVAN_GO", {"name": d.name}, {"town": data.market.towns[town].name_key})
	return true


func _resolve_caravan(d: Disciple, events: Array[Dictionary]) -> void:
	var m: Dictionary = data.market
	var town: String = d.errand.town
	var town_key: String = m.towns[town].name_key
	_set_activity(d, "rest")
	if rng.randf() < float(m.towns[town].rob_chance):
		d.injured_days = injury_days(d, int(m.robbed_injury_days))
		events.append(_add_log("LOG_CARAVAN_ROBBED", {"name": d.name}, {"town": town_key}))
		return
	var trade_mult := 1.0 + d.skill("trade") * float(data.talents.skill_output_bonus) + _tech_bonus(d, "craft", "trade")
	var got := int(round(_sell_goods(town, d.errand.goods) * trade_mult * (1.0 + ElderRules.effect(self, "envoy", "trade_price"))))
	d.skills["trade"] = minf(d.skill("trade") + float(data.talents.skill_growth) * int(m.towns[town].days), 100.0)
	if d.has_trait(String(m.skim_trait)) and rng.randf() < float(m.skim_chance):
		var skim := int(round(got * float(m.skim_ratio)))
		stones += got - skim
		d.mood = clampf(d.mood + 5.0, 0.0, 100.0)
		events.append(_add_log("LOG_CARAVAN_SKIM", {"name": d.name, "amount": got - skim, "skim": skim}, {"town": town_key}))
		return
	stones += got
	events.append(_add_log("LOG_CARAVAN_BACK", {"name": d.name, "amount": got}, {"town": town_key}))
	stones -= ElderRules.skim(self, "envoy", got)


# ───────────────────────── 任務榜 ─────────────────────────

func _refresh_missions() -> void:
	var ms: Dictionary = data.missions
	var dark_mult := 1.0 + maxf(-sect_alignment(), 0.0) / 100.0 * float(ms.dark_bias)
	var pool: Array = GameData.entries(ms.missions)
	mission_board.clear()
	for k in int(ms.board_size):
		var total := 0.0
		for id in pool:
			total += _mission_weight(id, dark_mult)
		var roll := rng.randf() * total
		for id in pool:
			roll -= _mission_weight(id, dark_mult)
			if roll <= 0.0:
				mission_board.append(id)
				pool.erase(id)
				break


func _mission_weight(id: String, dark_mult: float) -> float:
	var m: Dictionary = data.missions.missions[id]
	return float(m.weight) * (dark_mult if m.kind == "dark" else 1.0)


## 弟子出任務的戰力。
func mission_power(d: Disciple) -> float:
	var pw: Dictionary = data.missions.power
	var p := d.realm * float(pw.per_realm) + d.root * float(pw.per_root)
	for t in d.traits:
		p += float(pw.traits.get(t, 0))
	p += float(pw.jobs.get(d.job, 0))
	p += d.constitution * float(pw.get("per_constitution", 0.0)) + d.skill("combat") * float(pw.get("per_combat_skill", 0.0))
	p += _tech_bonus(d, "combat") + maxi(building_level("training"), 0) * float(pw.get("training_per_level", 0))
	p += float(data.talents.ambitions.get(d.ambition, {}).get("mission_power", 0))
	return p


# ───────────────────────── 兵器與武器鋪 ─────────────────────────

func weapon_data(id: String) -> Dictionary:
	return data.weapons.weapons.get(id, data.weapons.fists)


func weapon_offers(town: String) -> Array[String]:
	var out: Array[String] = []
	var shop: Dictionary = data.weapons.shop.get(town, {})
	if shop.is_empty():
		return out
	out.assign(shop.regular)
	var rotating: Array = shop.rotating
	if not rotating.is_empty():
		var elapsed := (year - 1) * 12 + month - 1
		out.append(String(rotating[posmod(elapsed, rotating.size())]))
	return out


func weapon_buy_price(id: String) -> int:
	return int(weapon_data(id).price)


func weapon_sell_price(id: String) -> int:
	return floori(weapon_buy_price(id) * float(data.weapons.feedback.sell_ratio))


func weapon_wallet(d: Disciple) -> int:
	return stones if d == master else d.personal_stones


func _pay_weapon(d: Disciple, delta: int) -> void:
	if d == master:
		stones += delta
	else:
		d.personal_stones += delta


func _can_manage_weapons(d: Disciple) -> bool:
	return d != null and (d == master or disciples.has(d)) and not d.is_away()


func buy_weapon(d: Disciple, town: String, id: String) -> bool:
	if not _can_manage_weapons(d) or not weapon_offers(town).has(id) or d.weapon_inventory.has(id):
		return false
	var price := weapon_buy_price(id)
	if weapon_wallet(d) < price:
		return false
	_pay_weapon(d, -price)
	d.weapon_inventory.append(id)
	d.weapon_id = id
	_log_weapon_deal(d, id, price, "LOG_WEAPON_BUY")
	return true


func sell_weapon(d: Disciple, id: String) -> bool:
	if not _can_manage_weapons(d) or not d.weapon_inventory.has(id) or not data.weapons.weapons.has(id):
		return false
	var price := weapon_sell_price(id)
	_pay_weapon(d, price)
	d.weapon_inventory.erase(id)
	if d.weapon_id == id:
		d.weapon_id = ""
	_log_weapon_deal(d, id, price, "LOG_WEAPON_SELL")
	return true


func _log_weapon_deal(d: Disciple, id: String, price: int, key: String) -> Dictionary:
	var translated := {"weapon": weapon_data(id).name_key}
	if d == master and d.name.is_empty():
		translated["name"] = "UI_MASTER"
	return _add_log(key, {"name": d.name, "price": price}, translated)


func equip_weapon(d: Disciple, id: String) -> bool:
	if not _can_manage_weapons(d) or (id != "" and (not d.weapon_inventory.has(id) or not data.weapons.weapons.has(id))):
		return false
	d.weapon_id = id
	return true


func set_weapon_auto_trade(d: Disciple, enabled: bool) -> void:
	if d != null and disciples.has(d):
		d.weapon_auto_trade = enabled


func _personal_weapon_score(d: Disciple, id: String) -> float:
	if id == "":
		return 0.0
	var w := weapon_data(id)
	var prefer: String = data.weapons.role_preference.get(d.job, ["sword", "saber", "staff", "spear"][posmod(d.id + d.constitution, 4)])
	return (float(w.damage) / float(w.cooldown)) + (float(w.reach) - 23.0) * 0.12 + (2.4 if w.kind == prefer else 0.0)


func _plan_weapon_trip(d: Disciple, events: Array[Dictionary]) -> bool:
	var cfg: Dictionary = data.weapons.feedback
	if not d.weapon_auto_trade or d.id == enforcer_id or total_days < int(cfg.start_day):
		return false
	if posmod(total_days + d.id * 3, int(cfg.check_days)) != 0 or total_days - d.last_weapon_trip < int(cfg.min_upgrade_days):
		return false
	var old := d.weapon_id if d.weapon_inventory.has(d.weapon_id) else ""
	var old_credit := weapon_sell_price(old)
	var current := _personal_weapon_score(d, old)
	var budget := d.personal_stones - int(cfg.personal_reserve) + old_credit
	var best := {}
	var best_value := -INF
	for town in data.weapons.shop:
		for id in weapon_offers(town):
			if d.weapon_inventory.has(id):
				continue
			var price := weapon_buy_price(id)
			var gain := _personal_weapon_score(d, id) - current
			if price > budget or gain < 1.8:
				continue
			var value := gain - price * (0.11 if d.has_trait("greedy") else 0.04)
			if value > best_value:
				best_value = value
				best = {"kind": "weapon_shop", "town": town, "id": id, "price": price, "old": old, "credit": old_credit}
	if best.is_empty():
		return false
	d.errand = best
	d.last_weapon_trip = total_days
	_set_activity(d, "wander", int(data.market.towns[best.town].days))
	events.append(_add_log("LOG_WEAPON_TRIP", {"name": d.name}, {"town": data.market.towns[best.town].name_key}))
	return true


func _resolve_weapon_trip(d: Disciple, events: Array[Dictionary]) -> void:
	_set_activity(d, "rest")
	var id := String(d.errand.get("id", ""))
	var old := String(d.errand.get("old", ""))
	if not data.weapons.weapons.has(id) or d.weapon_inventory.has(id):
		return
	var credit := int(d.errand.get("credit", 0)) if d.weapon_inventory.has(old) and old != "" else 0
	var price := int(d.errand.get("price", 0))
	if price <= 0 or d.personal_stones + credit < price:
		return
	# 先驗證整筆交易，再一次結算，避免賣了武器卻買不起新裝備。
	if credit > 0:
		d.weapon_inventory.erase(old)
		events.append(_log_weapon_deal(d, old, credit, "LOG_WEAPON_SELL"))
	d.personal_stones += credit - price
	d.weapon_inventory.append(id)
	d.weapon_id = id
	events.append(_log_weapon_deal(d, id, price, "LOG_WEAPON_BUY"))


## 根骨好的人傷得比較輕。
func injury_days(d: Disciple, base: int) -> int:
	return maxi(1, int(round(base * (1.3 - d.constitution / 100.0 * 0.6))))


func mission_chance(d: Disciple, mission_id: String) -> float:
	var ms: Dictionary = data.missions
	var diff := float(ms.missions[mission_id].difficulty)
	return clampf(0.5 + (mission_power(d) - diff) / float(ms.chance_scale) + fortune_bonus("mission_div"), float(ms.chance_min), float(ms.chance_max))


## 能派出去的人：在宗門、沒受傷、沒在受罰、不是執法長老。
func available_for_mission() -> Array[Disciple]:
	var out: Array[Disciple] = []
	for d in disciples:
		if not d.is_away() and d.injured_days == 0 and d.punish_days == 0 and d.id != enforcer_id:
			out.append(d)
	return out


func send_mission(disciple_id: int, board_index: int) -> bool:
	var d := get_disciple(disciple_id)
	if d == null or board_index < 0 or board_index >= mission_board.size() or not available_for_mission().has(d):
		return false
	var id: String = mission_board[board_index]
	var m: Dictionary = data.missions.missions[id]
	mission_board.remove_at(board_index)
	d.errand = {"kind": "mission", "id": id, "chance": mission_chance(d, id)}
	d.away_days = int(m.days)
	_set_activity(d, "wander")
	_add_log("LOG_MISSION_GO", {"name": d.name}, {"title": m.title})
	return true


func _resolve_mission(d: Disciple, events: Array[Dictionary]) -> void:
	var ms: Dictionary = data.missions
	var id: String = d.errand.id
	var m: Dictionary = ms.missions[id]
	_set_activity(d, "rest")
	if rng.randf() >= float(d.errand.chance):
		d.injured_days = injury_days(d, int(m.injury_days))
		d.mood = clampf(d.mood - 6.0, 0.0, 100.0)
		events.append(_add_log("LOG_MISSION_FAIL", {"name": d.name}, {"title": m.title}))
		return
	var spread := float(ms.reward_spread)
	var reward := int(round(float(m.reward) * rng.randf_range(1.0 - spread, 1.0 + spread)))
	stones += reward
	for p in m.get("reward_stock", {}):
		stock[p] = float(stock.get(p, 0.0)) + float(m.reward_stock[p])
	d.alignment = clampi(d.alignment + int(m.align), -100, 100)
	d.cultivation += 5.0
	d.mood = clampf(d.mood + 4.0, 0.0, 100.0)
	if m.get("grudge", false):
		grudge += 1
	add_fortune(float(data.economy.fortune.dark_ok if m.kind == "dark" else data.economy.fortune.bounty_ok))
	if rng.randf() < float(m.get("tech_loot", 0.0)):
		var tid := random_technique(2)
		if tid != "":
			events.append(_add_log("LOG_TECH_LOOT", {"name": d.name}, {"tech": tech_data(tid).name_key}))
			add_technique(tid, "SRC_LOOT")
	var key := "LOG_MISSION_OK_DARK" if m.kind == "dark" else "LOG_MISSION_OK"
	if reward <= 0:
		key = "LOG_MISSION_OK_GOODS"
	events.append(_add_log(key, {"name": d.name, "amount": reward}, {"title": m.title}))


func enforcer() -> Disciple:
	return get_disciple(enforcer_id)


## 執法長老的作風 id（strict / greedy / lazy / normal），由長老的個性決定。
func enforcer_style(d: Disciple = null) -> String:
	if d == null:
		d = enforcer()
	if d == null:
		return ""
	var cfg: Dictionary = data.economy.enforcer
	for style in cfg.style_priority:
		for t in cfg.styles[style].traits:
			if d.has_trait(t):
				return style
	return "normal"


func get_disciple(disciple_id: int) -> Disciple:
	for d in disciples:
		if d.id == disciple_id:
			return d
	return null


func set_founder_appearance(parts: Dictionary) -> bool:
	for slot in ["head", "body", "expression"]:
		if not data.appearances[slot + "_labels"].has(parts.get(slot, "")):
			return false
	master.appearance = {
		"head": parts.head, "body": parts.body, "expression": parts.expression,
	}
	return true


## 使用本門成員 ID，不接收外人資料或覆寫原有身分。
func rename_member(member_id: int, requested: String) -> String:
	var member := master if member_id == master.id else get_disciple(member_id)
	if member == null:
		return "UI_RENAME_NOT_MEMBER"
	for i in requested.length():
		var cp := requested.unicode_at(i)
		if cp < 32 or (cp >= 127 and cp <= 159) or cp in [0x00AD, 0x061C, 0x180E, 0xFEFF] \
				or (cp >= 0x200B and cp <= 0x200F) or (cp >= 0x2028 and cp <= 0x202E) \
				or (cp >= 0x2060 and cp <= 0x206F):
			return "UI_RENAME_INVALID"
	var first := 0
	var last := requested.length()
	while first < last and _is_name_space(requested.unicode_at(first)):
		first += 1
	while last > first and _is_name_space(requested.unicode_at(last - 1)):
		last -= 1
	var new_name := requested.substr(first, last - first)
	if new_name.is_empty():
		return "UI_RENAME_EMPTY"
	if new_name.length() > MEMBER_NAME_LIMIT:
		return "UI_RENAME_LONG"
	if new_name == member.name:
		return ""
	for d in disciples:
		if d != member and d.name.nocasecmp_to(new_name) == 0:
			return "UI_RENAME_DUPLICATE"
	if master != member and master.name.nocasecmp_to(new_name) == 0:
		return "UI_RENAME_DUPLICATE"
	var old_name := member.name
	member.name = new_name
	var translated := {"old": "UI_MASTER"} if old_name.is_empty() and member == master else {}
	_add_log("LOG_MEMBER_RENAMED", {"old": old_name, "new": new_name}, translated)
	return ""


func _is_name_space(cp: int) -> bool:
	return cp in NAME_SPACES or (cp >= 0x2000 and cp <= 0x200A)


# ───────────────────────── 每日推進 ─────────────────────────

## 推進一天，回傳這一天產生的事件。
func tick_day() -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if not pending_private_duel.is_empty():
		return events
	if bool(overlord_war.get("ready", false)):
		return events  # 敵軍兵臨山門，等玩家在備戰畫面決定
	_build_units = 0.0
	if not construction.is_empty():
		construction["builders"] = []  # 今天誰去工地，重新排
	for d in disciples:
		_update_disciple(d, events)
	_enforcer_patrol(events)
	_progress_construction(events)
	_building_mishaps(events)
	_master_day(events)
	_faith_day()
	fortune += (50.0 + StarRules.unlock(self, "fortune_base") - fortune) * float(data.economy.fortune.drift)
	_maintain_tournament_rewards(events)
	_maybe_draw_card(events)
	GrievanceRules.tick(self, events)
	OverlordRules.day(self, events)
	StarRules.day(self)  # 升星後鄰宗來道賀
	total_days += 1
	if day >= int(data.economy.days_per_month):
		events.append_array(_settle_month())  # 月結日誌蓋在當月最後一天
		day = 1
		month += 1
		if month > 12:
			month = 1
			year += 1
	else:
		day += 1
	events.append_array(_pending_fx)
	_pending_fx.clear()
	return events


func _update_disciple(d: Disciple, events: Array[Dictionary]) -> void:
	# 下山中：倒數，回來時抽結果
	if d.away_days > 0:
		d.away_days -= 1
		if d.away_days == 0:
			if d.errand.get("kind", "") == "caravan":
				_resolve_caravan(d, events)
			elif d.errand.get("kind", "") == "mission":
				_resolve_mission(d, events)
			elif d.errand.get("kind", "") == "weapon_shop":
				_resolve_weapon_trip(d, events)
			else:
				_resolve_wander(d, events)
			d.errand = {}
		return

	# 受傷：只能待在弟子房養傷
	if d.injured_days > 0:
		d.injured_days -= 1
		_set_activity(d, "rest")
		_apply_activity_effects(d, "rest")
		return

	# 受罰：關在弟子房抄門規、或去掃茅廁（掃茅廁算一點雜役產出）
	if d.punish_days > 0:
		d.punish_days -= 1
		_set_activity(d, "punished")
		_apply_activity_effects(d, "punished")
		if d.punish_loc == "plaza":
			stock["labor"] = float(stock.get("labor", 0.0)) + 0.5
		return

	if _plan_weapon_trip(d, events):
		return
	var previous := d.activity
	var chosen := choose_activity(d)
	_set_activity(d, chosen)
	_apply_activity_effects(d, chosen)

	if chosen == "work":
		d.month_work_days += 1
	elif chosen == "slack" or chosen == "sleep":
		d.month_slack_days += 1

	if chosen != previous:
		_maybe_log_activity(d, chosen, events)

	if d.watched_days > 0:
		d.watched_days -= 1
	if d.deter_days > 0:
		d.deter_days -= 1

	_check_breakthrough(d, events)


## 效用 AI：每個活動打分，取最高分。分數來源都在 data/activities.json 與 traits.json。
func choose_activity(d: Disciple) -> String:
	var acts: Dictionary = data.activities
	var best_id := "rest"
	var best_score := -INF
	var ai: Dictionary = data.economy.ai
	var noise := float(ai.noise)
	var pivot := float(ai.mood_pivot)
	for act_id in GameData.entries(acts):
		var a: Dictionary = acts[act_id]
		if act_id == "work" and d.job == "":
			continue
		if a.get("forced", false):
			continue
		if a.has("needs_building") and max_building_level(String(a.needs_building)) <= 0:
			continue
		var score := float(a.get("base", 0))
		var amb: Dictionary = data.talents.ambitions.get(d.ambition, {})
		if act_id == "work" and amb.get("job", "") == d.job and d.job != "":
			score += float(amb.get("work_bonus", 0))
		if amb.get("activity", "") == act_id:
			score += float(amb.get("activity_bonus", 0))
		# 心情低於 pivot 時，休閒活動加分、幹活減分
		score += float(a.get("mood_weight", 0.0)) * (pivot - d.mood)
		for t in d.traits:
			score += float(data.traits[t].modifiers.get(act_id, 0))
		if d.watched_days > 0:
			score += float(a.get("watched", 0))
		elif d.deter_days > 0:
			score += float(a.get("watched", 0)) * 0.6
		if enforcer_id >= 0 and data.economy.enforcer.catchable.has(act_id):
			if d.id != enforcer_id:
				score -= float(data.economy.enforcer.deter)
			elif enforcer_style(d) != "lazy":
				score -= float(data.economy.enforcer.elder_self_discipline)  # 長老要以身作則（懶散的除外）
		if unpaid:
			score += float(a.get("unpaid", 0))
		if d.cultivation >= breakthrough_threshold(d) * 0.8:
			score += float(a.get("near_breakthrough", 0))
		score += rng.randf_range(0.0, noise)
		if score > best_score:
			best_score = score
			best_id = act_id
	return best_id


func _set_activity(d: Disciple, act_id: String, known_trip_days: int = 0) -> void:
	d.activity = act_id
	var loc: String = data.activities[act_id].location
	if loc == "job":
		var job_id := effective_job(d)
		loc = data.jobs[job_id].location
		if job_id == "chores" and _claim_build_slot(d):
			loc = String(construction.loc)  # 今天去工地的雜役（最多 max_builders 名）
	elif loc == "punish":
		loc = d.punish_loc
	d.location = loc
	if act_id == "wander":
		var a: Dictionary = data.activities.wander
		d.away_days = known_trip_days if known_trip_days > 0 else rng.randi_range(int(a.min_days), int(a.max_days))


func _apply_activity_effects(d: Disciple, act_id: String) -> void:
	var a: Dictionary = data.activities[act_id]
	var mood_delta := float(a.get("mood", 0.0))
	var cult_gain := float(a.get("cultivation", 0.0))

	if act_id == "work":
		var job_id := effective_job(d)
		var job: Dictionary = data.jobs[job_id]
		var mult := 1.0
		for t in d.traits:
			mult *= float(data.traits[t].get("work_mult", 1.0))
		var loc: String = job.location
		var job_cult := float(job.get("cultivation", 0.0))
		if loc == "meditation":
			job_cult *= building_mult("meditation_mult", loc)
		elif loc == "gate":
			job_cult *= building_mult("gate_mult", loc)
		elif is_building_type(loc):
			mult *= building_mult("job_mult", loc) * crowding_mult(loc)
		var sk: String = job.get("skill", "")
		if sk != "":
			mult *= 1.0 + d.skill(sk) * float(data.talents.skill_output_bonus)
			mult *= 1.0 + _tech_bonus(d, "craft", sk)
			var grow := float(data.talents.skill_growth) * float(job.get("skill_mult", 1.0)) * (0.5 + d.comprehension / 100.0)
			if sk == "combat":
				grow *= building_mult("training_skill_mult", "training")
			d.skills[sk] = minf(d.skill(sk) + grow, 100.0)
		var product: String = job.get("product", "")
		if job_id == "chores" and _is_building_today(d):
			_build_units += mult  # 今天去工地的雜役負責施工（不產出雜役收入）
		elif product != "":
			var amount := float(job.daily_output) * mult
			stock[product] = float(stock.get(product, 0.0)) + amount
			_gain_fx(d, product, amount)
		stones += int(job.get("stones", 0))
		if int(job.get("stones", 0)) > 0:
			_gain_fx(d, "stones", float(job.stones))
		mood_delta += float(job.get("mood", 0.0))
		cult_gain += job_cult
	elif act_id == "self_cultivate":
		cult_gain *= building_mult("meditation_mult", "meditation")
	if a.has("skill"):
		var g := float(a.skill_gain) * (0.5 + d.comprehension / 100.0) * building_mult("training_skill_mult", "training") \
			* (1.0 + ElderRules.effect(self, "teaching", "skill_gain"))
		d.skills[a.skill] = minf(d.skill(a.skill) + g, 100.0)

	# 修練功法：在靜室修煉、偷練、閉關職司時累積功法進度
	if act_id == "self_cultivate" or (act_id == "work" and effective_job(d) == "cultivate"):
		_practice_technique(d, 1.0)
	cult_gain *= cultivation_mult(d)

	mood_delta += building_mult("dorm_mood", "dorm")

	# 心情會慢慢回到平常值，不完全靠摸魚回血；所以有人管的時候，幹活比例才拉得上來
	var ai: Dictionary = data.economy.ai
	mood_delta += (float(ai.mood_pivot) - d.mood) * float(ai.get("mood_regen", 0.0))
	d.mood = clampf(d.mood + mood_delta, 0.0, 100.0)
	d.cultivation += cult_gain * (0.5 + d.root / 100.0)
	_gain_fx(d, "cult", cult_gain * (0.5 + d.root / 100.0) / 3.0)  # 每累積約 3 點修為冒一次光


func _maybe_log_activity(d: Disciple, act_id: String, events: Array[Dictionary]) -> void:
	var on_act: Dictionary = data.events.on_activity
	# 被盯著還摸魚：一定記一筆
	if d.watched_days > 0 and act_id != "work":
		var ev := _add_log(_pick_line(data.events.caught_lines), {"name": d.name}, {"act": data.activities[act_id].name_key})
		events.append(ev)
		events.append({"type": "fx", "fx": "caught", "target": d.id, "catcher": -1})
		return
	if not on_act.has(act_id):
		return
	var cfg: Dictionary = on_act[act_id]
	if rng.randf() > float(cfg.log_chance):
		return
	var params := {"name": d.name, "other": _random_other(d).name}
	var tparams := {"job": data.jobs[d.job].name_key if d.job != "" else "UI_NO_JOB"}
	events.append(_add_log(_pick_line(cfg.lines), params, tparams))


## 執法長老巡邏：每天最多抓一個正在偷懶的人。長老自己在摸魚時就沒人巡。
func _enforcer_patrol(events: Array[Dictionary]) -> void:
	var e := enforcer()
	if e == null or e.is_away() or e.injured_days > 0:
		return
	var cfg: Dictionary = data.economy.enforcer
	var style: Dictionary = cfg.styles[enforcer_style(e)]
	if e.activity != "work":
		if cfg.catchable.has(e.activity) and rng.randf() < float(cfg.lazy_log_chance):
			events.append(_add_log(_pick_line(data.events.elder_slack_lines), {"elder": e.name}, {"act": data.activities[e.activity].verb_key}))
		return
	var suspects: Array[Disciple] = []
	for d in disciples:
		if d != e and not d.is_away() and d.job != "" and cfg.catchable.has(d.activity):
			suspects.append(d)
	if suspects.is_empty() or rng.randf() > float(cfg.catch_chance) * float(style.catch_mult):
		return
	var target: Disciple = suspects[rng.randi_range(0, suspects.size() - 1)]
	e.location = target.location  # 長老走到現場
	var verb: String = data.activities[target.activity].verb_key
	if enforcer_style(e) == "greedy" and rng.randf() < float(cfg.bribe_chance):
		e.mood = clampf(e.mood + 3.0, 0.0, 100.0)
		events.append(_add_log(_pick_line(data.events.bribe_lines), {"elder": e.name, "name": target.name}, {"act": verb}))
		return
	var rule := "lecture" if punishment == "latrine" and tournament_toilet_exempt(target.id) else punishment
	var pun: Dictionary = cfg.punishments[rule]
	target.mood = clampf(target.mood + float(pun.mood) * float(style.mood_mult), 0.0, 100.0)
	target.loyalty = clampf(target.loyalty + float(pun.loyalty), 0.0, 100.0)
	stones += int(pun.fine)
	target.deter_days = int(pun.deter_days)
	if int(pun.labor_days) > 0:
		target.punish_days = int(pun.labor_days)
		target.punish_loc = String(pun.labor_location)
	target.month_slack_days += 1
	events.append(_add_log(_pick_line(data.events.enforcer_catch_lines), {"elder": e.name, "name": target.name}, {"act": verb, "p": pun.name_key}))
	events.append({"type": "fx", "fx": "caught", "target": target.id, "catcher": e.id})


func _resolve_wander(d: Disciple, events: Array[Dictionary]) -> void:
	var outcomes: Array = data.events.wander_outcomes
	var total := 0.0
	for o in outcomes:
		total += float(o.weight)
	var roll := rng.randf() * total
	var picked: Dictionary = outcomes[0]
	for o in outcomes:
		roll -= float(o.weight)
		if roll <= 0.0:
			picked = o
			break
	var fx: Dictionary = picked.effects
	var amount := 0
	if fx.has("stones"):
		amount = absi(int(fx.stones))
		stones += int(fx.stones)
	if fx.has("herb"):
		stock["herb"] = float(stock.get("herb", 0.0)) + float(fx.herb)
	if fx.has("cultivation"):
		d.cultivation += float(fx.cultivation)
	if fx.has("mood"):
		d.mood = clampf(d.mood + float(fx.mood), 0.0, 100.0)
	if fx.has("injured"):
		d.injured_days = int(fx.injured)
	_set_activity(d, "rest")
	events.append(_add_log(picked.key, {"name": d.name, "amount": amount}))


func breakthrough_threshold(d: Disciple) -> float:
	return float(data.economy.cultivation.threshold_per_realm) * d.realm


func _check_breakthrough(d: Disciple, events: Array[Dictionary]) -> void:
	var cfg: Dictionary = data.economy.cultivation
	if d.realm > int(cfg.max_qi_layer):
		return
	if d.cultivation < breakthrough_threshold(d):
		return
	var chance := 0.5 + d.comprehension / 200.0 + fortune_bonus("breakthrough_div") + ElderRules.effect(self, "teaching", "breakthrough")
	if d.realm == int(cfg.max_qi_layer) and tournament_pill_boost.erase(d.id):
		chance = minf(0.97, chance + float(data.tournament.settings.pill_success_bonus))
		events.append(_add_log("LOG_TOURNAMENT_PILL_USED", {"name": d.name}))
	if rng.randf() < chance:
		d.cultivation = 0.0
		d.realm += 1
		d.mood = clampf(d.mood + 15.0, 0.0, 100.0)
		events.append(_add_log("LOG_BREAK_OK", {"name": d.name}, {}, realm_label(d)))
		events.append({"type": "fx", "fx": "breakthrough", "target": d.id})
	else:
		d.cultivation *= float(cfg.fail_keep_ratio)
		d.injured_days = int(cfg.fail_injured_days)
		events.append(_add_log("LOG_BREAK_FAIL", {"name": d.name}))


## 境界顯示用：回傳 {"realm": 翻譯 key + 參數}，由表現層組字。
func realm_label(d: Disciple) -> Dictionary:
	if d.realm > int(data.economy.cultivation.max_qi_layer):
		return {"realm": {"key": "UI_REALM_FOUNDATION", "params": {}}}
	return {"realm": {"key": "UI_REALM_QI", "params": {"n": d.realm}}}


# ───────────────────────── 月結 ─────────────────────────

func _settle_month() -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	var eco: Dictionary = data.economy
	var income := 0
	for product in stock.keys():
		if not eco.products.has(product) or not eco.products[product].get("auto_sell", false):
			continue  # 丹藥、靈草要自己拿去賣（市集）
		var qty := int(floor(float(stock[product])))
		income += qty * int(eco.products[product].price)
		stock[product] = float(stock[product]) - qty
	var salary := int(eco.salary_per_disciple) * disciples.size()
	stones += income - salary
	unpaid = stones < 0  # 欠薪只看月俸；貢金繳不出來記成上級的欠款（OverlordRules.month）
	var tribute := OverlordRules.month(self, events)

	for d in disciples:
		if unpaid:
			d.mood = clampf(d.mood - float(eco.unpaid_mood_penalty), 0.0, 100.0)
			d.loyalty = clampf(d.loyalty - float(eco.unpaid_loyalty_penalty), 0.0, 100.0)
		else:
			d.personal_stones += int(eco.salary_per_disciple)
			if d.mood >= 60.0:
				d.loyalty = clampf(d.loyalty + 2.0, 0.0, 100.0)
			elif d.mood < 30.0:
				d.loyalty = clampf(d.loyalty - 3.0, 0.0, 100.0)

	events.append(_add_log("LOG_MONTH" if vassal else "OV_LOG_MONTH_FREE", {
		"y": year, "m": month, "income": income, "salary": salary,
		"overlord": overlord_name, "tribute": tribute, "stones": stones,
	}))
	if unpaid:
		events.append(_add_log("LOG_UNPAID", {}))

	var slacker := _top_by(func(x: Disciple) -> int: return x.month_slack_days)
	if slacker != null and slacker.month_slack_days > 0:
		events.append(_add_log("LOG_MONTH_SLACKER", {"name": slacker.name, "n": slacker.month_slack_days}))
	var worker := _top_by(func(x: Disciple) -> int: return x.month_work_days)
	if worker != null and worker.month_work_days > 0:
		events.append(_add_log("LOG_MONTH_WORKER", {"name": worker.name, "n": worker.month_work_days}))

	for d in disciples:
		d.month_work_days = 0
		d.month_slack_days = 0

	_market_month()
	_refresh_missions()
	_refresh_books()
	SpyRules.month(self, events)  # 臥底動手、策反的幫忙、識破
	events.append({"type": "month", "income": income, "cost": salary + tribute, "stones": stones, "unpaid": unpaid})
	return events


# ───────────────────────── 工具 ─────────────────────────

func sect_alignment() -> int:
	if disciples.is_empty():
		return 0
	var total := 0
	for d in disciples:
		total += d.alignment
	return int(round(float(total) / disciples.size()))


func _roll_element() -> String:
	var els: Dictionary = data.talents.elements
	var total := 0.0
	for e in els:
		total += float(els[e].weight)
	var roll := rng.randf() * total
	for e in els:
		roll -= float(els[e].weight)
		if roll <= 0.0:
			return e
	return "metal"


## 舊存檔的弟子補上新屬性；新弟子也走這裡。
func _fill_new_fields(d: Disciple) -> void:
	if d.element == "":
		d.element = _roll_element()
		d.constitution = rng.randi_range(15, 90)
		var t: Dictionary = data.talents
		var sk: Array = GameData.entries(t.skills)
		for i in rng.randi_range(1, 2):
			d.skills[sk[rng.randi_range(0, sk.size() - 1)]] = rng.randf_range(2.0, float(t.start_skill_max))
		var ams: Array = GameData.entries(t.ambitions)
		d.ambition = ams[rng.randi_range(0, ams.size() - 1)]
	if d.technique == "" and not library.is_empty():
		d.technique = library[0]
		if d.tech_level(d.technique) == 0:
			d.tech_levels[d.technique] = 1


func _make_master() -> Disciple:
	var cfg: Dictionary = data.economy.master
	var m := Disciple.new()
	m.id = -1
	m.name = ""
	m.root = rng.randi_range(int(cfg.root[0]), int(cfg.root[1]))
	m.comprehension = rng.randi_range(int(cfg.comprehension[0]), int(cfg.comprehension[1]))
	m.constitution = rng.randi_range(int(cfg.constitution[0]), int(cfg.constitution[1]))
	m.element = _roll_element()
	m.realm = 3
	m.loyalty = 100.0
	m.mood = 80.0
	m.job = ""
	m.location = "hall"
	m.activity = "self_cultivate"
	m.technique = String(data.techniques.starting[0])
	m.tech_levels[m.technique] = 1
	return m


func _make_disciple(index: int) -> Disciple:
	var d := Disciple.new()
	d.id = index
	d.name = _pick(data.names.surnames) + _pick(data.names.given)
	while _name_taken(d.name):
		d.name = _pick(data.names.surnames) + _pick(data.names.given)
	var pool: Array = GameData.entries(data.traits)
	var trait_count := rng.randi_range(1, 2)
	while d.traits.size() < trait_count:
		var t: String = pool[rng.randi_range(0, pool.size() - 1)]
		if not d.traits.has(t) and not _traits_conflict(d.traits, t):
			d.traits.append(t)
	d.root = rng.randi_range(15, 90)
	d.comprehension = rng.randi_range(15, 90)
	d.mood = rng.randf_range(55.0, 85.0)
	d.loyalty = rng.randf_range(40.0, 75.0)
	d.alignment = rng.randi_range(-40, 40)
	d.cultivation = rng.randf_range(0.0, 30.0)
	_fill_new_fields(d)
	_set_disciple_base_appearance(d)
	return d


func _set_disciple_base_appearance(d: Disciple) -> void:
	var looks: Array = data.appearances.get("disciple_heads", [])
	if not looks.is_empty():
		var look_id: String = looks[posmod(d.look_index(), looks.size())]
		d.appearance = {"head": look_id, "body": look_id, "expression": "natural"}


## 開局隨便分好工作，玩家可以再改。保證第一個是靈農、第二個是煉丹師，讓月結有收入。
func _give_starting_jobs() -> void:
	var order := ["chores", "farmer", "alchemist", "chores", "guard"]
	for i in disciples.size():
		disciples[i].job = order[i % order.size()]


func _traits_conflict(existing: Array[String], t: String) -> bool:
	var pairs := [["diligent", "lazy"], ["timid", "brawler"]]
	for p in pairs:
		if p.has(t):
			for other in p:
				if other != t and existing.has(other):
					return true
	return false


func _name_taken(n: String) -> bool:
	if master != null and master.name == n:
		return true
	for d in disciples:
		if d.name == n:
			return true
	return false


func _random_other(d: Disciple) -> Disciple:
	if disciples.size() < 2:
		return d
	var other := d
	while other == d:
		other = disciples[rng.randi_range(0, disciples.size() - 1)]
	return other


func _top_by(metric: Callable) -> Disciple:
	var best: Disciple = null
	var best_v := -1
	for d in disciples:
		var v: int = metric.call(d)
		if v > best_v:
			best_v = v
			best = d
	return best


func _pick(arr: Array) -> Variant:
	return arr[rng.randi_range(0, arr.size() - 1)]


var _recent_lines: Array[String] = []

## 挑一句日誌文案，避開最近用過的幾句，免得同一個梗一直重複。
func _pick_line(lines: Array) -> String:
	var fresh: Array = lines.filter(func(k: String) -> bool: return not _recent_lines.has(k))
	var key: String = _pick(fresh if not fresh.is_empty() else lines)
	_recent_lines.append(key)
	if _recent_lines.size() > 8:
		_recent_lines.pop_front()
	return key


## nested：值本身是 {"key":..,"params":..} 的參數（例如境界），由表現層遞迴翻譯。
func _add_log(key: String, params: Dictionary, tparams: Dictionary = {}, nested: Dictionary = {}) -> Dictionary:
	var ev := {
		"type": "log", "key": key, "params": params, "tparams": tparams, "nested": nested,
		"y": year, "m": month, "d": day,
	}
	history.append(ev)
	if history.size() > MAX_LOG:
		history.pop_front()
	return ev


# ───────────────────────── 比武 ─────────────────────────

## 功法的實際耗法：預覽未學的功法時用第一層。
func duel_spell_cost(d: Disciple, id: String) -> int:
	var t := tech_data(id)
	var mana: Dictionary = data.duel.mp
	var lv := maxi(1, d.tech_level(id))
	var discount := minf(float(mana.discount_cap), float(lv - 1) * float(mana.discount_per_extra_level))
	var element := String(t.element)
	var affinity := float(mana.match_discount) if element != "" and element == d.element else 0.0
	return maxi(1, roundi(float(t.duel.cost) * (1.0 - discount) * (1.0 - affinity)))


## 把弟子（或掌門）變成比武用的鬥士字典（DuelSim 用）。
func duel_fighter(d: Disciple, talismans: int) -> Dictionary:
	var c: Dictionary = data.duel
	var techs: Dictionary = data.techniques.techniques
	var mana: Dictionary = c.mp
	var weapon := weapon_data(d.weapon_id)
	var cult_level := 0
	var extra_hp := 0.0
	var extra_mp := 0.0
	var extra_dodge := 0.0
	var mp_regen_mult := 1.0
	var move_speed_mult := 1.0
	var melee_dr := 0.0
	var block_dr := 0.0
	var extra_melee_dmg := 0.0
	var melee_dmg_mult := 1.0
	var melee_cd_mult := 1.0
	var melee_reach_bonus := 0.0
	var melee_mp_bonus := 0.0
	var heavy_every := 0
	var heavy_mult := 1.0
	var knockback := 0.0
	var slow_resist := 0.0
	var low_hp_regen_mult := 1.0
	var prefer_melee := false
	var feign_death := false
	var feign_heal := 0.0
	var bonus_talismans := 0
	var talisman_dmg_mult := 1.0

	for id in active_techniques(d):
		var lv := d.tech_level(id)
		if lv <= 0:
			continue
		var active := tech_data(id)
		if active.is_empty():
			continue
		if active.kind == "cultivate":
			cult_level = maxi(cult_level, lv)
		var mod: Dictionary = active.get("battle_modifiers", {})
		if mod.is_empty():
			continue
		var req_wk := String(mod.get("weapon_kind", ""))
		var wk_match := req_wk == "" or req_wk == String(weapon.kind)
		extra_hp += float(mod.get("hp_per_level", 0.0)) * lv
		extra_mp += float(mod.get("mp_per_level", 0.0)) * lv
		extra_dodge += float(mod.get("dodge_per_level", 0.0)) * lv
		mp_regen_mult += float(mod.get("mp_regen_per_level", 0.0)) * lv
		move_speed_mult += float(mod.get("move_speed_per_level", 0.0)) * lv
		melee_dr += float(mod.get("melee_dr_per_level", 0.0)) * lv
		extra_melee_dmg += float(mod.get("melee_dmg_per_level", 0.0)) * lv
		slow_resist = maxf(slow_resist, float(mod.get("slow_resist", 0.0)))
		low_hp_regen_mult = maxf(low_hp_regen_mult, float(mod.get("low_hp_regen_mult", 1.0)))
		if bool(mod.get("feign_death", false)):
			feign_death = true
			feign_heal = maxf(feign_heal, float(mod.get("feign_heal", 24.0)))
		bonus_talismans += int(mod.get("bonus_talismans", 0))
		talisman_dmg_mult += float(mod.get("talisman_dmg_mult", 0.0))
		if wk_match:
			if bool(mod.get("prefer_melee", false)):
				prefer_melee = true
			melee_dmg_mult += float(mod.get("weapon_dmg_mult", 0.0))
			if mod.has("weapon_cd_mult"):
				melee_cd_mult *= float(mod.get("weapon_cd_mult", 1.0))
			melee_reach_bonus += float(mod.get("weapon_reach_bonus", 0.0))
			melee_mp_bonus += float(mod.get("melee_mp_bonus", 0.0))
			if int(mod.get("heavy_every", 0)) > 0:
				heavy_every = int(mod.get("heavy_every", 0))
				heavy_mult = maxf(heavy_mult, float(mod.get("heavy_mult", 1.5)))
			knockback = maxf(knockback, float(mod.get("knockback", 0.0)))
			block_dr += float(mod.get("block_dr", 0.0))

	var spells: Array = []
	var basic: Dictionary = c.basic
	spells.append({"id": "basic", "kind": "bolt", "name_key": basic.name_key, "element": d.element,
		"damage": float(basic.damage) + d.realm * float(basic.per_realm), "cost": int(basic.cost),
		"cooldown": float(basic.cooldown), "speed": float(basic.speed), "radius": float(basic.radius)})
	for tid in d.tech_levels:
		var t: Dictionary = techs.get(tid, {})
		var lv := d.tech_level(tid)
		if not t.has("duel") or lv <= 0:
			continue
		var du: Dictionary = t.duel
		var sp := du.duplicate()
		var element := String(t.element)
		var growth := float(du.get("per_level", 0.0)) * lv
		var w_scale := float(du.get("uses_weapon_dmg", 0.0)) * float(weapon.damage)
		sp.merge({"id": tid, "name_key": t.name_key, "element": element,
			"cost": duel_spell_cost(d, tid),
			"damage": float(du.get("damage", 0.0)) + (growth if du.has("damage") else 0.0) + w_scale,
			"shield": float(du.get("shield", 0.0)) + (growth if du.has("shield") else 0.0),
			"heal": float(du.get("heal", 0.0)) + (growth if du.has("heal") else 0.0)}, true)
		spells.append(sp)
	var hp := float(c.hp.base) + d.constitution * float(c.hp.per_constitution) + d.realm * float(c.hp.per_realm) + extra_hp
	var mp := float(mana.base) + d.root * float(mana.per_root) + d.realm * float(mana.per_realm) + cult_level * float(mana.per_cultivate_level) + extra_mp
	var ml: Dictionary = c.melee
	var dg: Dictionary = c.dodge
	var base_melee := float(ml.base) + d.constitution * float(ml.per_constitution) + d.skill("combat") * float(ml.per_combat_skill) + d.realm * float(ml.per_realm) + float(weapon.damage) + extra_melee_dmg
	return {
		"id": d.id, "name": d.name, "hp": hp, "max_hp": hp, "mp": mp, "max_mp": mp, "talismans": talismans + bonus_talismans,
		"element": d.element, "spells": spells,
		"mp_regen": (float(mana.regen_base) + cult_level * float(mana.regen_per_cultivate_level)) * mp_regen_mult,
		"weapon_id": d.weapon_id, "weapon_kind": weapon.kind, "weapon_name_key": weapon.name_key,
		"melee_reach": float(weapon.reach) + melee_reach_bonus,
		"melee_interval": maxf(0.45, float(weapon.cooldown) * melee_cd_mult),
		"melee_dmg": base_melee * melee_dmg_mult,
		"dodge": minf(float(dg.max) + 0.15, float(dg.base) + d.comprehension * float(dg.per_comprehension) + extra_dodge),
		"foul_prone": d.has_trait("brawler") or d.alignment <= -30,
		"timid": d.has_trait("timid"),
		"move_speed_mult": move_speed_mult,
		"melee_dr": minf(0.45, melee_dr),
		"block_dr": minf(0.35, block_dr),
		"melee_mp_bonus": melee_mp_bonus,
		"heavy_every": heavy_every,
		"heavy_mult": heavy_mult,
		"knockback": knockback,
		"slow_resist": slow_resist,
		"low_hp_regen_mult": low_hp_regen_mult,
		"prefer_melee": prefer_melee,
		"feign_death": feign_death,
		"feign_heal": feign_heal,
		"talisman_dmg_mult": talisman_dmg_mult,
	}


## 能不能上台比武；可以回傳空字串，不行回傳原因 key。
func duel_block_reason(a: Disciple, b: Disciple, mode: String, ignore_cooldown: bool = false) -> String:
	if a == null or b == null or a == b:
		return "DUEL_NO_PAIR"
	for d in [a, b]:
		if d.is_away() or d.injured_days > 0 or d.punish_days > 0:
			return "DUEL_BUSY"
		if mode == "spar" and not ignore_cooldown and total_days - int(last_duel.get(d.id, -9999)) < int(data.duel.modes.spar.cooldown_days):
			return "DUEL_COOLDOWN"
	return ""


func duel_talisman_max(mode: String) -> int:
	return int(data.duel.modes[mode].talisman_max)


## 開打：從倉庫扣符，回傳 DuelSim（表現層自己逐步推進；無畫面用 run_to_end）。
func start_duel(a_id: int, b_id: int, mode: String, tal_a: int = 0, tal_b: int = 0, from_event: bool = false) -> DuelSim:
	var a := get_disciple(a_id)
	var b := get_disciple(b_id)
	if duel_block_reason(a, b, mode, from_event) != "":
		return null
	var have := int(floor(float(stock.get("talisman", 0.0))))
	var cap := duel_talisman_max(mode)
	tal_a = clampi(tal_a, 0, cap)
	tal_b = clampi(tal_b, 0, cap)
	tal_a = mini(tal_a, have)
	tal_b = mini(tal_b, have - tal_a)
	stock["talisman"] = float(stock.get("talisman", 0.0)) - tal_a - tal_b
	pending_duel = {}
	return DuelSim.new(duel_fighter(a, tal_a), duel_fighter(b, tal_b), mode, rng.randi(), data)


## 比武結束：結算心情、熟練度、受傷或死亡，寫日誌。回傳 {"dead": 死掉的弟子 id 或 -1}。
func finish_duel(duel: DuelSim) -> Dictionary:
	if not duel.over or (duel.mode == "private" and not GrievanceRules.begin_settlement(self, duel)):
		return {"dead": -1}
	var m: Dictionary = duel.mcfg
	var r: Dictionary = duel.result
	var w := get_disciple(int(duel.fighters[int(r.winner)].id))
	var l := get_disciple(int(duel.fighters[int(r.loser)].id))
	var out := {"dead": -1}
	if w == null or l == null:
		return out
	var lf: Dictionary = duel.fighters[int(r.loser)]
	var p := {"winner": w.name, "loser": l.name}
	var outcome := String(r.outcome)
	if duel.mode == "spar":
		last_duel[w.id] = total_days
		last_duel[l.id] = total_days
		_add_skill(w, "combat", float(m.skill_win))
		_add_skill(l, "combat", float(m.skill_lose))
		w.mood = clampf(w.mood + float(m.mood_win) + (4.0 if w.has_trait("brawler") else 0.0), 0.0, 100.0)
		l.mood = clampf(l.mood + float(m.mood_lose), 0.0, 100.0)
		if bool(r.get("foul", false)):
			l.injured_days = maxi(l.injured_days, injury_days(l, int(m.foul_injury_days)))
			_set_activity(l, "rest")
			w.mood = clampf(w.mood + float(m.foul_mood), 0.0, 100.0)
			w.loyalty = clampf(w.loyalty + float(m.foul_loyalty), 0.0, 100.0)
			w.alignment = clampi(w.alignment - 3, -100, 100)
			_add_log("LOG_DUEL_FOUL", p)
			record_grievance(l.id, w.id, "foul", "foul:%d:%d:%d" % [total_days, l.id, w.id])
		else:
			if float(lf.hp) / float(lf.max_hp) < float(m.injury_below):
				l.injured_days = maxi(l.injured_days, injury_days(l, int(m.injury_days)))
				_set_activity(l, "rest")
			_add_log("LOG_DUEL_TIMEOUT" if outcome == "timeout" else "LOG_DUEL_SPAR", p)
		return out
	# 生死格鬥
	match outcome:
		"timeout":
			_add_log("LOG_DUEL_TIMEOUT", p)
		"stopped":
			for d in [w, l]:
				d.loyalty = clampf(d.loyalty + float(m.stop_loyalty), 0.0, 100.0)
			for i in 2:
				var f: Dictionary = duel.fighters[i]
				var d := get_disciple(int(f.id))
				if float(f.hp) / float(f.max_hp) < 0.5:
					d.injured_days = maxi(d.injured_days, injury_days(d, int(m.stop_injury_days)))
					_set_activity(d, "rest")
			_add_log("LOG_DUEL_STOPPED", p)
		"spared":
			l.injured_days = maxi(l.injured_days, injury_days(l, int(m.spare_injury_days)))
			_set_activity(l, "rest")
			l.loyalty = clampf(l.loyalty + float(m.spare_loyalty_loser), 0.0, 100.0)
			w.mood = clampf(w.mood + float(m.spare_mood_winner), 0.0, 100.0)
			_add_skill(w, "combat", float(m.skill_win) * 0.5)
			_add_log("LOG_DUEL_SPARED", p)
		_:
			_add_skill(w, "combat", float(m.skill_win))
			w.alignment = clampi(w.alignment + int(m.align_win), -100, 100)
			_add_log("LOG_GR_PRIVATE_DEATH" if duel.mode == "private" else "LOG_DUEL_DEATH", p)
			remove_disciple(l)
			for d in disciples:
				d.mood = clampf(d.mood + float(m.mood_all), 0.0, 100.0)
				if d.has_trait("loyal") and d != w:
					d.loyalty = clampf(d.loyalty + float(m.loyalty_loyal), 0.0, 100.0)
			out.dead = l.id
	return out


func _add_skill(d: Disciple, id: String, amount: float) -> void:
	d.skills[id] = clampf(d.skill(id) + amount, 0.0, 100.0)


# ───────────────────────── 公開宗門大比 ─────────────────────────

func _tournament_in_progress() -> bool:
	return String(tournament.get("status", "")) == "active"


func _can_enter_tournament(d: Disciple) -> bool:
	return d != null and not d.is_away() and d.injured_days <= 0 and d.punish_days <= 0


func _foundation_claimants() -> Array[int]:
	var need_realm := int(data.economy.cultivation.max_qi_layer)
	var readiness := float(data.tournament.settings.pill_ready_ratio)
	var claimants: Array[Disciple] = []
	for d in disciples:
		if _can_enter_tournament(d) and d.realm == need_realm and d.cultivation >= breakthrough_threshold(d) * readiness:
			claimants.append(d)
	claimants.sort_custom(func(a: Disciple, b: Disciple) -> bool:
		return a.id < b.id if a.month_work_days == b.month_work_days else a.month_work_days > b.month_work_days)
	var ids: Array[int] = []
	for d in claimants:
		ids.append(d.id)
	return ids


func tournament_candidates(kind: String = "public") -> Array[int]:
	var candidates: Array[int] = []
	if kind == "pill":
		candidates.assign(_foundation_claimants())
	var need_realm := int(data.economy.cultivation.max_qi_layer)
	for d in disciples:
		if _can_enter_tournament(d) and (kind != "pill" or d.realm == need_realm) and not candidates.has(d.id):
			candidates.append(d.id)
	return candidates


func _card_tournament_seeds(kind: String) -> Array[int]:
	var seeds: Array[int] = []
	for key in ["target", "other"]:
		var id := int(pending_card.get(key, -1))
		if not tournament_candidates(kind).has(id) or seeds.has(id):
			return []
		seeds.append(id)
	return seeds


func can_start_tournament(kind: String = "public", entrants: Array = []) -> bool:
	if _tournament_in_progress() or not TournamentRules.KINDS.has(kind):
		return false
	if kind == "public" and (building_level("training") <= 0 or total_days - last_public_tournament_day < 30):
		return false
	if kind == "pill" and (foundation_pills != 1 or _foundation_claimants().size() < 2):
		return false
	var candidates := tournament_candidates(kind)
	if candidates.size() < TournamentRules.ENTRANT_COUNT or entrants.size() > TournamentRules.ENTRANT_COUNT:
		return false
	var seen := {}
	for uid in entrants:
		var id := int(uid)
		if not candidates.has(id) or seen.has(id):
			return false
		seen[id] = true
	return true


func start_tournament(kind: String = "public", entrants: Array = []) -> bool:
	if not can_start_tournament(kind, entrants):
		return false
	var picked: Array[int] = []
	picked.assign(entrants)
	for id in tournament_candidates(kind):
		if picked.size() >= TournamentRules.ENTRANT_COUNT:
			break
		if not picked.has(id):
			picked.append(id)
	if kind == "toilet" and entrants.size() == 2:
		# The two original rivals seed opposite semifinals.
		var second := picked[1]
		picked[1] = picked[2]
		picked[2] = second
	if kind == "pill":
		foundation_pills -= 1  # reserve the actual prize before the first match
	elif kind == "public":
		last_public_tournament_day = total_days
	_active_tournament_duel = null
	var seeds: Array[int] = [rng.randi(), rng.randi(), rng.randi()]
	tournament = TournamentRules.make(kind, picked, seeds)
	_add_log("LOG_TOURNAMENT_START", {}, {"kind": "UI_TOURN_KIND_" + kind.to_upper()})
	return true


func open_tournament_match() -> DuelSim:
	if _active_tournament_duel != null:
		return _active_tournament_duel
	while _tournament_in_progress():
		var bout: Dictionary = tournament.matches[int(tournament.round_index)]
		var a := get_disciple(int(bout.a))
		var b := get_disciple(int(bout.b))
		var a_available := _can_enter_tournament(a)
		var b_available := _can_enter_tournament(b)
		if not a_available or not b_available:
			var remaining := a.id if a_available else (b.id if b_available else -1)
			var forfeited := int(bout.b) if a_available else int(bout.a)
			_record_tournament_round(remaining, forfeited, true)
			continue
		var first := duel_fighter(a, 0)
		var second := duel_fighter(b, 0)
		first.foul_prone = false
		second.foul_prone = false
		_active_tournament_duel = DuelSim.new(first, second, "spar", int(bout.seed), data)
		return _active_tournament_duel
	return null


func finish_tournament_match(duel: DuelSim) -> bool:
	if not _tournament_in_progress() or duel == null or duel != _active_tournament_duel or not duel.over:
		return false
	var winner := int(duel.fighters[int(duel.result.winner)].id)
	var loser := int(duel.fighters[int(duel.result.loser)].id)
	_active_tournament_duel = null
	_record_tournament_round(winner, loser)
	return true


func _record_tournament_round(winner: int, loser: int, forfeit: bool = false) -> void:
	var round_number := int(tournament.round_index) + 1
	TournamentRules.record(tournament, winner, loser)
	var w := get_disciple(winner)
	var l := get_disciple(loser)
	if forfeit:
		_add_log("LOG_TOURNAMENT_FORFEIT", {"round": round_number})
	elif w != null and l != null:
		_add_log("LOG_TOURNAMENT_MATCH", {"winner": w.name, "loser": l.name, "round": round_number})
	if _tournament_in_progress():
		return
	var kind := String(tournament.kind)
	if w == null:
		if kind == "pill":
			foundation_pills += 1
		_add_log("LOG_TOURNAMENT_NO_WINNER", {})
		return
	_add_log("LOG_TOURNAMENT_CHAMPION", {"name": w.name}, {"kind": "UI_TOURN_KIND_" + kind.to_upper()})
	var cfg: Dictionary = data.tournament.settings
	_add_skill(w, "combat", float(cfg.skill_champion))
	w.mood = clampf(w.mood + float(cfg.mood_champion), 0.0, 100.0)
	if l != null and not forfeit:
		_add_skill(l, "combat", float(cfg.skill_finalist))
		l.mood = clampf(l.mood + float(cfg.mood_finalist), 0.0, 100.0)
	if kind == "toilet":
		tournament_exempt_until[w.id] = total_days + int(cfg.toilet_exempt_days)
		_add_log("LOG_TOURNAMENT_TOILET_PRIZE", {"name": w.name, "days": int(cfg.toilet_exempt_days)})
	elif kind == "pill":
		_award_foundation_pill(w.id)


func clear_tournament_result() -> void:
	if not _tournament_in_progress():
		tournament = {}


func tournament_toilet_exempt(id: int) -> bool:
	return total_days < int(tournament_exempt_until.get(id, -1))


func _award_foundation_pill(id: int) -> void:
	var d := get_disciple(id)
	if d == null:
		foundation_pills += 1
		return
	tournament_pill_boost[d.id] = true
	d.cultivation = maxf(d.cultivation, breakthrough_threshold(d))
	_add_log("LOG_TOURNAMENT_PILL_PRIZE", {"name": d.name})


func _maintain_tournament_rewards(events: Array[Dictionary]) -> void:
	var cfg: Dictionary = data.tournament.settings
	if built_locations_of("alchemy").is_empty() or total_days < int(cfg.pill_first_day) or foundation_pills != 0 or _tournament_in_progress():
		return
	if total_days - foundation_pill_crafted_day < int(cfg.pill_craft_cooldown):
		return
	var cost := float(cfg.pill_recipe_cost)
	if float(stock.get("pill", 0.0)) < cost or _foundation_claimants().size() < 2:
		return
	stock["pill"] -= cost
	foundation_pills = 1
	foundation_pill_crafted_day = total_days
	events.append(_add_log("LOG_TOURNAMENT_PILL_CRAFTED", {}))


## 弟子離開宗門（戰死）。職位、事件卡、比武紀錄一併清掉。
func remove_disciple(d: Disciple) -> void:
	if d == null:
		return
	if enforcer_id == d.id:
		enforcer_id = -1
	ElderRules.forget(self, d)
	if int(pending_card.get("target", -2)) == d.id or int(pending_card.get("other", -2)) == d.id:
		pending_card = {}
	last_duel.erase(d.id)
	GrievanceRules.remove(self, d.id)
	disciples.erase(d)


# ───────────────────────── 弟子恩怨 ─────────────────────────

func record_grievance(from_id: int, to_id: int, cause: String, incident: String, details: Dictionary = {}) -> bool:
	return GrievanceRules.record(self, from_id, to_id, cause, incident, details)


func grievance_rows(id: int) -> Array[Dictionary]:
	return GrievanceRules.rows(self, id)


func dismiss_grievance_alert() -> void:
	pending_grievance_alert = {}


func grievance_action_ok(from_id: int, to_id: int, action: String) -> bool:
	return GrievanceRules.action_ok(self, from_id, to_id, action)


func intervene_grievance(from_id: int, to_id: int, action: String) -> bool:
	return GrievanceRules.intervene(self, from_id, to_id, action)


func start_private_duel() -> DuelSim:
	return GrievanceRules.start_duel(self)


# ───────────────────────── 上級宗門（OverlordRules 的入口） ─────────────────────────

func overlord_relation_key() -> String:
	return OverlordRules.relation_key(self)


func pay_overlord_debt() -> bool:
	return OverlordRules.pay_debt(self)


func overlord_gift_block_reason() -> String:
	return OverlordRules.gift_block_reason(self)


func send_overlord_gift() -> bool:
	return OverlordRules.send_gift(self)


func set_tribute_withheld(on: bool) -> void:
	OverlordRules.set_withhold(self, on)


func buyout_cost() -> int:
	return OverlordRules.buyout_cost(self)


func buyout_block_reason() -> String:
	return OverlordRules.buyout_block_reason(self)


func buy_freedom() -> bool:
	return OverlordRules.buyout(self)


func independence_block_reason() -> String:
	return OverlordRules.independence_block_reason(self)


func declare_independence() -> bool:
	return OverlordRules.declare_independence(self)


func war_ready() -> bool:
	return bool(overlord_war.get("ready", false))


func war_days_left() -> int:
	return OverlordRules.war_days_left(self)


func war_estimate(master_join: bool) -> Dictionary:
	return OverlordRules.estimate(self, master_join)


func war_surrender_cost() -> int:
	return OverlordRules.surrender_cost(self)


func war_surrender() -> Dictionary:
	return OverlordRules.surrender(self)


func war_fight(master_join: bool) -> Dictionary:
	return OverlordRules.fight(self, master_join)


func master_can_fight() -> bool:
	return OverlordRules.master_can_fight(self)


# ───────────────────────── 工務／傳功／外務長老（ElderRules 的入口） ─────────────────────────

func appoint_elder(post: String, disciple_id: int) -> void:
	ElderRules.appoint(self, post, disciple_id)


func elder_post_of(d: Disciple) -> String:
	return ElderRules.post_of(self, d)


func elder_of(post: String) -> Disciple:
	return ElderRules.holder(self, post)


# ───────────────────────── 宗門升星（StarRules 的入口） ─────────────────────────

func star_checklist() -> Array[Dictionary]:
	return StarRules.checklist(self)


func star_block_reason() -> String:
	return StarRules.block_reason(self)


func promote_star() -> bool:
	return StarRules.promote(self)


# ───────────────────────── 畫面跳字（開羅式回饋） ─────────────────────────

## 累積弟子的零頭產出，滿 1 個就排一個跳字事件：{"type":"fx","fx":"gain","target":id,"item":產品或 "stones"／"cult","n":數量}。
func _gain_fx(d: Disciple, item: String, amount: float) -> void:
	if amount <= 0.0:
		return
	var key := "%d:%s" % [d.id, item]
	var acc := float(_gain_acc.get(key, 0.0)) + amount
	if acc >= 1.0:
		var n := int(floor(acc))
		acc -= n
		_pending_fx.append({"type": "fx", "fx": "gain", "target": d.id, "item": item, "n": n})
	_gain_acc[key] = acc
