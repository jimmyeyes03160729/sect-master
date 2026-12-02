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
		d.injured_days = int(m.robbed_injury_days)
		events.append(_add_log("LOG_CARAVAN_ROBBED", {"name": d.name}, {"town": town_key}))
		return
	var got := _sell_goods(town, d.errand.goods)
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
	return p


func mission_chance(d: Disciple, mission_id: String) -> float:
	var ms: Dictionary = data.missions
	var diff := float(ms.missions[mission_id].difficulty)
	return clampf(0.5 + (mission_power(d) - diff) / float(ms.chance_scale), float(ms.chance_min), float(ms.chance_max))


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
		d.injured_days = int(m.injury_days)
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
		var score := float(a.get("base", 0))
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
	var chance := 0.5 + d.comprehension / 200.0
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
