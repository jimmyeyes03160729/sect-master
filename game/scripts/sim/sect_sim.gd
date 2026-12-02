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
const SAVE_VERSION := 1
## 存檔要保存的欄位（弟子另外處理）
const SAVE_FIELDS := [
	"day", "month", "year", "total_days", "stones", "stock", "overlord_name", "unpaid",
	"history", "enforcer_id", "punishment", "levels", "construction", "_recent_lines",
	"pending_card", "last_card_day", "card_seen", "fair_candidates", "last_fair_day",
	"demand", "saturation", "mission_board", "grudge",
	"library", "book_offers", "faith", "fortune", "vein_element", "last_ritual_day",
	"last_duel", "pending_duel",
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
var punishment: String = ""         ## 門規罰法（economy.json 的 enforcer.punishments）
var levels: Dictionary = {}         ## 建築等級：地點 id → 0~4（0 = 空地基）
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
	# 新版加的建築，舊存檔沒有的話補上初始等級
	for loc in data.buildings.plots:
		if not levels.has(loc):
			levels[loc] = int(data.buildings.plots[loc].start)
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


## 這塊地基蓋到下一級要多少：{"stones", "work"}；已滿級回傳空字典。
func build_cost(loc: String) -> Dictionary:
	var lv := building_level(loc)
	var b: Dictionary = data.buildings
	if lv < 0 or lv >= int(b.max_level):
		return {}
	var c: Dictionary = b.costs[lv]
	var m := float(b.plots[loc].cost_mult)
	return {"stones": int(round(float(c.stones) * m)), "work": float(c.work) * m}


## 能不能開工：可以回傳 ""，不行回傳原因的翻譯 key（UI_MAX_LEVEL / UI_NEED_HALL / UI_NEED_STONES / UI_ONE_AT_A_TIME）。
func build_block_reason(loc: String) -> String:
	var lv := building_level(loc)
	if lv < 0:
		return "UI_MAX_LEVEL"
	if lv >= int(data.buildings.max_level):
		return "UI_MAX_LEVEL"
	if not construction.is_empty():
		return "UI_ONE_AT_A_TIME"
	if loc != "hall" and lv + 1 > building_level("hall"):
		return "UI_NEED_HALL"
	if stones < int(build_cost(loc).stones):
		return "UI_NEED_STONES"
	return ""


## 開工（蓋新的或升級）。先付靈石，雜役上工才會推進。
func start_build(loc: String) -> bool:
	if build_block_reason(loc) != "":
		return false
	var cost := build_cost(loc)
	var lv := building_level(loc)
	stones -= int(cost.stones)
	construction = {"loc": loc, "target": lv + 1, "done": 0.0, "need": float(cost.work)}
	var loc_key: String = data.map.locations[loc].name_key
	if lv == 0:
		_add_log("LOG_BUILD_START", {}, {"loc": loc_key})
	else:
		_add_log("LOG_UPGRADE_START", {}, {"loc": loc_key, "lv": data.buildings.level_keys[lv + 1]})
	return true


## 某地點的建築倍率（buildings.json 的 job_mult / meditation_mult …）。
func building_mult(table: String, loc: String) -> float:
	var arr: Array = data.buildings[table]
	return float(arr[clampi(building_level(loc), 0, arr.size() - 1)])


## 實際在做的職司：上班地點還沒蓋的人，先去打雜（有工地就去幫忙蓋）。
func effective_job(d: Disciple) -> String:
	if d.job != "" and not _job_location_ready(d.job):
		return "chores"
	return d.job


func _job_location_ready(job_id: String) -> bool:
	var loc: String = data.jobs[job_id].location
	return not levels.has(loc) or building_level(loc) > 0


func _progress_construction(events: Array[Dictionary]) -> void:
	if construction.is_empty():
		return
	var loc: String = construction.loc
	var loc_key: String = data.map.locations[loc].name_key
	if _build_units <= 0.0:
		if rng.randf() < float(data.buildings.stall_log_chance):
			events.append(_add_log(_pick_line(data.events.stall_lines), {}, {"loc": loc_key}))
		return
	construction.done = float(construction.done) + _build_units
	if float(construction.done) >= float(construction.need):
		levels[loc] = int(construction.target)
		construction = {}
		events.append(_add_log("LOG_BUILD_DONE", {}, {"loc": loc_key, "lv": data.buildings.level_keys[levels[loc]]}))
		events.append({"type": "building", "loc": loc, "level": levels[loc]})


## 破爛（1 級）的建築偶爾出事：漏雨、掉茅草、鬧老鼠……全宗心情小扣。
func _building_mishaps(events: Array[Dictionary]) -> void:
	var b: Dictionary = data.buildings
	for loc in levels:
		if int(levels[loc]) != 1 or rng.randf() >= float(b.mishap_chance):
			continue
		var victim: Disciple = disciples[rng.randi_range(0, disciples.size() - 1)]
		add_fortune(float(data.economy.fortune.mishap))
		for d in disciples:
			d.mood = clampf(d.mood + float(b.mishap_mood), 0.0, 100.0)
		events.append(_add_log(_pick_line(data.events.mishap_lines), {"name": victim.name}, {"loc": data.map.locations[loc].name_key}))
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
		if building_level(loc) < int(need.level_min[loc]):
			return {}
	for loc in need.get("level_max", {}):
		if building_level(loc) > int(need.level_max[loc]):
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
	var tf: Dictionary = ev.get("target", {})
	var cands: Array[Disciple] = []
	for d in disciples:
		if d.is_away() or d.injured_days > 0:
			continue
		if tf.has("trait") and not d.has_trait(tf.trait):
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
		cands.append(d)
	if cands.is_empty():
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
	}


func card_tparams() -> Dictionary:
	var loc := String(construction.get("loc", "hall"))
	return {"loc": data.map.locations[loc].name_key}


## 選項能不能選（錢或庫存不夠就不行）。
func card_option_ok(i: int) -> bool:
	var opt: Dictionary = data.stories.events[pending_card.id].options[i]
	var cost := int(opt.get("cost", 0))
	if cost > 0 and stones < cost:
		return false
	for p in opt.get("need_stock", {}):
		if float(stock.get(p, 0.0)) < float(opt.need_stock[p]):
			return false
	if opt.get("effects", {}).get("recruit", false) and not has_room():
		return false
	return true


## 玩家選了第 i 個選項：結算效果、寫日誌。回傳 {"result": 結果文字 key, "ok": 成功與否}。
func resolve_card(i: int) -> Dictionary:
	if pending_card.is_empty():
		return {}
	var ev: Dictionary = data.stories.events[pending_card.id]
	var opt: Dictionary = ev.options[i]
	stones -= int(opt.get("cost", 0))
	for p in opt.get("need_stock", {}):
		stock[p] = float(stock.get(p, 0.0)) - float(opt.need_stock[p])
	var ok := true
	if opt.has("chance") or opt.has("chance_stat"):
		var pct := float(opt.get("chance", 0.5))
		var t := get_disciple(int(pending_card.target))
		if opt.has("chance_stat") and t != null:
			pct = float(t.get(String(opt.chance_stat))) / 100.0
		ok = rng.randf() < pct
	var fx: Dictionary = opt.get("effects", {}) if ok else opt.get("fail_effects", {})
	_apply_card_effects(fx)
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
	add_fortune(float(fx.get("fortune", 0)))
	faith += float(fx.get("faith", 0))
	if fx.has("technique"):
		var tid := String(fx.technique)
		if tid.begins_with("random:"):
			tid = random_technique(int(tid.get_slice(":", 1)))
		if tid != "":
			add_technique(tid, "SRC_EVENT")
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


# ───────────────────────── 招收弟子 ─────────────────────────

## 弟子房等級決定最多住幾人。
func capacity() -> int:
	var caps: Array = data.buildings.dorm_capacity
	return int(caps[clampi(building_level("dorm"), 0, caps.size() - 1)])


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


## 某人身上某類功法的加成（只算他正在修練的那本）。
func _tech_bonus(d: Disciple, kind: String, skill_id: String = "") -> float:
	if d.technique == "" or not data.techniques.techniques.has(d.technique):
		return 0.0
	var t := tech_data(d.technique)
	if t.kind != kind:
		return 0.0
	if kind == "craft" and String(t.get("skill", "")) != skill_id:
		return 0.0
	return float(t.per_level) * d.tech_level(d.technique)


## 修為倍率：龍脈、靈根屬性對上龍脈、修煉類功法。
func cultivation_mult(d: Disciple) -> float:
	var v: Dictionary = data.economy.vein
	var m := 1.0 + float(v.per_level) * vein_level()
	if d.element == vein_element:
		m *= float(v.element_bonus)
	return m * (1.0 + _tech_bonus(d, "cultivate"))


func tech_need(d: Disciple, id: String) -> float:
	var t := tech_data(id)
	return float(data.techniques.level_base) * (d.tech_level(id) + 1) * float(data.techniques.grades[str(t.grade)].mult)


## 累積功法進度，滿了升一層；魔功會把人拉向偏魔。回傳是否升層。
func _practice_technique(d: Disciple, amount: float) -> bool:
	if d.technique == "" or not data.techniques.techniques.has(d.technique):
		return false
	var t := tech_data(d.technique)
	var lv := d.tech_level(d.technique)
	if int(t.get("align_drift", 0)) != 0 and rng.randf() < 0.1:
		d.alignment = clampi(d.alignment + int(t.align_drift), -100, 100)
	if lv >= int(data.techniques.max_level):
		return false
	var gain := amount * (0.5 + d.comprehension / 100.0)
	if String(t.element) != "" and String(t.element) == d.element:
		gain *= float(data.techniques.element_match)
	d.tech_progress += gain
	if d.tech_progress < tech_need(d, d.technique):
		return false
	d.tech_progress = 0.0
	d.tech_levels[d.technique] = lv + 1
	if d.id >= 0:
		_add_log("LOG_TECH_UP", {"name": d.name, "n": lv + 1}, {"tech": t.name_key})
	else:
		_add_log("LOG_MASTER_TECH_UP", {"n": lv + 1}, {"tech": t.name_key})
	return true


## 換修練的功法（進度歸零，但已學會的層數保留）。
func set_technique(d: Disciple, id: String) -> void:
	if d == null or not library.has(id) or d.technique == id:
		return
	d.technique = id
	d.tech_progress = 0.0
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
		var price_got := int(float(data.techniques.grades[str(t.grade)].price) * 0.3)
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
	return int(data.techniques.grades[str(tech_data(id).grade)].price)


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
	return mini(int(v.base) + maxi(building_level("array"), 0), int(v.max))


func _master_day(events: Array[Dictionary]) -> void:
	var cfg: Dictionary = data.economy.master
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
	var t := tech_data(id)
	return float(data.economy.master.faith_level_cost) * (master.tech_level(id) + 1) * float(data.techniques.grades[str(t.grade)].mult)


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
	var got := _sell_goods(String(data.market.trader_town), goods, float(data.market.trader_ratio))
	stones += got
	_add_log("LOG_SOLD_TRADER", {"amount": got})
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
	var got := int(round(_sell_goods(town, d.errand.goods) * trade_mult))
	d.skills["trade"] = minf(d.skill("trade") + float(data.talents.skill_growth) * int(m.towns[town].days), 100.0)
	if d.has_trait(String(m.skim_trait)) and rng.randf() < float(m.skim_chance):
		var skim := int(round(got * float(m.skim_ratio)))
		stones += got - skim
		d.mood = clampf(d.mood + 5.0, 0.0, 100.0)
		events.append(_add_log("LOG_CARAVAN_SKIM", {"name": d.name, "amount": got - skim, "skim": skim}, {"town": town_key}))
		return
	stones += got
	events.append(_add_log("LOG_CARAVAN_BACK", {"name": d.name, "amount": got}, {"town": town_key}))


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


# ───────────────────────── 每日推進 ─────────────────────────

## 推進一天，回傳這一天產生的事件。
func tick_day() -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	_build_units = 0.0
	for d in disciples:
		_update_disciple(d, events)
	_enforcer_patrol(events)
	_progress_construction(events)
	_building_mishaps(events)
	_master_day(events)
	_faith_day()
	fortune += (50.0 - fortune) * float(data.economy.fortune.drift)
	_maybe_draw_card(events)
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
		if a.has("needs_building") and building_level(String(a.needs_building)) <= 0:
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


func _set_activity(d: Disciple, act_id: String) -> void:
	d.activity = act_id
	var loc: String = data.activities[act_id].location
	if loc == "job":
		var job_id := effective_job(d)
		loc = data.jobs[job_id].location
		if job_id == "chores" and not construction.is_empty():
			loc = String(construction.loc)  # 雜役到工地上工
	elif loc == "punish":
		loc = d.punish_loc
	d.location = loc
	if act_id == "wander":
		var a: Dictionary = data.activities.wander
		d.away_days = rng.randi_range(int(a.min_days), int(a.max_days))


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
		elif levels.has(loc):
			mult *= building_mult("job_mult", loc)
		var sk: String = job.get("skill", "")
		if sk != "":
			mult *= 1.0 + d.skill(sk) * float(data.talents.skill_output_bonus)
			mult *= 1.0 + _tech_bonus(d, "craft", sk)
			var grow := float(data.talents.skill_growth) * float(job.get("skill_mult", 1.0)) * (0.5 + d.comprehension / 100.0)
			if sk == "combat":
				grow *= building_mult("training_skill_mult", "training")
			d.skills[sk] = minf(d.skill(sk) + grow, 100.0)
		var product: String = job.get("product", "")
		if job_id == "chores" and not construction.is_empty():
			_build_units += mult  # 有工地時，雜役去蓋房子（不產出雜役收入）
		elif product != "":
			stock[product] = float(stock.get(product, 0.0)) + float(job.daily_output) * mult
		stones += int(job.get("stones", 0))
		mood_delta += float(job.get("mood", 0.0))
		cult_gain += job_cult
	elif act_id == "self_cultivate":
		cult_gain *= building_mult("meditation_mult", "meditation")
	if a.has("skill"):
		var g := float(a.skill_gain) * (0.5 + d.comprehension / 100.0) * building_mult("training_skill_mult", "training")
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
	var pun: Dictionary = cfg.punishments[punishment]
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
	var chance := 0.5 + d.comprehension / 200.0 + fortune_bonus("breakthrough_div")
	if rng.randf() < chance:
		d.cultivation = 0.0
		d.realm += 1
		d.mood = clampf(d.mood + 15.0, 0.0, 100.0)
		events.append(_add_log("LOG_BREAK_OK", {"name": d.name}, {}, realm_label(d)))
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
	var tribute := int(eco.tribute)
	stones += income - salary - tribute
	unpaid = stones < 0

	for d in disciples:
		if unpaid:
			d.mood = clampf(d.mood - float(eco.unpaid_mood_penalty), 0.0, 100.0)
			d.loyalty = clampf(d.loyalty - float(eco.unpaid_loyalty_penalty), 0.0, 100.0)
		elif d.mood >= 60.0:
			d.loyalty = clampf(d.loyalty + 2.0, 0.0, 100.0)
		elif d.mood < 30.0:
			d.loyalty = clampf(d.loyalty - 3.0, 0.0, 100.0)

	events.append(_add_log("LOG_MONTH", {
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
	return d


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

## 把弟子（或掌門）變成比武用的鬥士字典（DuelSim 用）。
func duel_fighter(d: Disciple, talismans: int) -> Dictionary:
	var c: Dictionary = data.duel
	var techs: Dictionary = data.techniques.techniques
	var cult_levels := 0
	var spells: Array = []
	var basic: Dictionary = c.basic
	spells.append({"id": "basic", "kind": "bolt", "name_key": basic.name_key, "element": d.element,
		"damage": float(basic.damage) + d.realm * float(basic.per_realm), "cost": float(basic.cost),
		"cooldown": float(basic.cooldown), "speed": float(basic.speed), "radius": float(basic.radius)})
	for tid in d.tech_levels:
		if not techs.has(tid):
			continue
		var t: Dictionary = techs[tid]
		var lv := d.tech_level(tid)
		if t.kind == "cultivate":
			cult_levels += lv
		if not t.has("duel") or lv <= 0:
			continue
		var du: Dictionary = t.duel
		var sp := {"id": tid, "kind": du.kind, "name_key": t.name_key,
			"element": String(t.element) if String(t.element) != "" else d.element,
			"cost": float(du.cost), "cooldown": float(du.cooldown), "evil": bool(du.get("evil", false)),
			"speed": float(du.get("speed", 0)), "radius": float(du.get("radius", 6)), "drain": float(du.get("drain", 0)),
			"damage": float(du.get("damage", 0)) + float(du.get("per_level", 0)) * lv * (1.0 if du.kind != "shield" else 0.0),
			"shield": float(du.get("shield", 0)) + float(du.get("per_level", 0)) * lv * (1.0 if du.kind == "shield" else 0.0)}
		spells.append(sp)
	var hp := float(c.hp.base) + d.constitution * float(c.hp.per_constitution) + d.realm * float(c.hp.per_realm)
	var mp := float(c.mp.base) + d.root * float(c.mp.per_root) + d.realm * float(c.mp.per_realm) + cult_levels * float(c.mp.per_cultivate_level)
	var ml: Dictionary = c.melee
	var dg: Dictionary = c.dodge
	return {
		"id": d.id, "name": d.name, "hp": hp, "max_hp": hp, "mp": mp, "max_mp": mp, "talismans": talismans,
		"element": d.element, "spells": spells,
		"melee_dmg": float(ml.base) + d.constitution * float(ml.per_constitution) + d.skill("combat") * float(ml.per_combat_skill) + d.realm * float(ml.per_realm),
		"dodge": minf(float(dg.max), float(dg.base) + d.comprehension * float(dg.per_comprehension)),
		"foul_prone": d.has_trait("brawler") or d.alignment <= -30,
		"timid": d.has_trait("timid"),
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
		else:
			if float(lf.hp) / float(lf.max_hp) < float(m.injury_below):
				l.injured_days = maxi(l.injured_days, injury_days(l, int(m.injury_days)))
				_set_activity(l, "rest")
			_add_log("LOG_DUEL_TIMEOUT" if outcome == "timeout" else "LOG_DUEL_SPAR", p)
		return out
	# 生死格鬥
	match outcome:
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
			_add_log("LOG_DUEL_DEATH", p)
			remove_disciple(l)
			for d in disciples:
				d.mood = clampf(d.mood + float(m.mood_all), 0.0, 100.0)
				if d.has_trait("loyal") and d != w:
					d.loyalty = clampf(d.loyalty + float(m.loyalty_loyal), 0.0, 100.0)
			out.dead = l.id
	return out


func _add_skill(d: Disciple, id: String, amount: float) -> void:
	d.skills[id] = clampf(d.skill(id) + amount, 0.0, 100.0)


## 弟子離開宗門（戰死）。職位、事件卡、比武紀錄一併清掉。
func remove_disciple(d: Disciple) -> void:
	if d == null:
		return
	if enforcer_id == d.id:
		enforcer_id = -1
	if int(pending_card.get("target", -2)) == d.id or int(pending_card.get("other", -2)) == d.id:
		pending_card = {}
	last_duel.erase(d.id)
	disciples.erase(d)
