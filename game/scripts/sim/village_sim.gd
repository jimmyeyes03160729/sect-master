class_name VillageSim
extends RefCounted
## 第 2 版「修仙村物語」的模擬層（GDD「第 2 版：開羅式改版」）。
## 不碰畫面節點：tick(dt) 推進時間（單位：天），回傳事件陣列；畫面依 buildings／visitors／disciples 的位置畫圖。
## 數值全部在 data/village.json；存檔用 to_save()／load_save()（VillageSave 寫進 user://village_save.dat）。
##
## 座標：格子 (x, y)，等角畫面上 +x 往右下、+y 往左下；角色位置是浮點格座標。

const SAVE_FIELDS := ["time", "stones", "popularity", "stage", "unlocked", "area", "buildings", "next_id",
	"stock", "visitors", "disciples", "master_look", "stats", "active_combos", "pending_recruit", "rng_state", "names_used", "expedition",
	"insight", "insights_done", "goals_done", "combos_seen", "next_raid", "raid", "master"]

var data: Dictionary
var cfg: Dictionary
var rng := RandomNumberGenerator.new()

var time := 0.0                 ## 經過幾天（浮點）；整數部分是第幾天
var stones := 0
var popularity := 0.0
var stage := 0                  ## 引導式開局進行到第幾步（cfg.stages 的索引）
var unlocked: Array = []        ## 已開放的建築／裝飾 id（"expand" 代表可以開墾）
var area: Array = []            ## 可蓋房的範圍 [x, y, w, h]
var buildings: Array = []       ## [{id, type, x, y, size, cat("building"/"decor")}]
var next_id := 1
var stock: Dictionary = {"herb": 0.0, "pill": 0.0, "weapon": 0.0}
var visitors: Array = []        ## [{id, name, look, pos:[x,y], path:[[x,y]...], wants:[], budget, spent, sat, state, timer, target}]
var disciples: Array = []       ## [{id, name, look, pos, path, state, timer, target, job}]
var master_look := "master_old"
var stats: Dictionary = {"visitors_paid": 0, "stones_earned": 0, "recruits": 0, "visitors_total": 0}
var active_combos: Array = []
var pending_recruit: Dictionary = {}   ## 想拜師的散修（等玩家決定）
var rng_state := 0
var names_used: Array = []
var insight := 0.0               ## 參悟點
var insights_done: Array = []    ## 已參悟的項目 id
var goals_done: Array = []       ## 已達成的小目標 id
var combos_seen: Array = []      ## 觸發過的組合（第一次觸發給參悟點、小目標用）
var next_raid := -1              ## 下一次妖獸攻山門是第幾天（-1 = 還沒排）
var raid: Dictionary = {}        ## 攻山門進行中：{state:"battle", team, seed, tier, hp_mult}
var master: Dictionary = {}     ## 掌門在地圖上：{pos, path, state, timer}（沒有數值，只是晃來晃去摸魚）
var expedition: Dictionary = {} ## 出任務中：{mission, team:[弟子 id], state("travel"／"battle"／"return"), at(到達或回來的時間), seed, result}

var _astar := AStarGrid2D.new()
var _occupied: Dictionary = {}  ## Vector2i -> building id
var _events: Array[Dictionary] = []
var _acc: Dictionary = {}       ## 零頭產出（跳字用）


func _init(seed_value: int = 0) -> void:
	data = GameData.get_all()
	cfg = data.village
	rng.seed = seed_value if seed_value != 0 else int(Time.get_unix_time_from_system())
	stones = int(cfg.start.stones)
	area = cfg.grid.start_area.duplicate()
	unlocked = cfg.start_unlocked.duplicate()
	master_look = String(cfg.start.master_look)
	var h: Array = cfg.start.hall
	_add_building("hall", int(h[0]), int(h[1]))
	for i in int(cfg.start.disciples):
		_add_disciple(_random_look(), _new_name())
	var hd := door_of(_of_type("hall")[0])
	master = {"pos": [float(hd.x), float(hd.y)], "path": [], "state": "idle", "timer": 0.0}
	_rebuild_grid()


# ───────────────────────── 時間 ─────────────────────────

func day() -> int:
	return int(floor(time))


func hour() -> float:
	return time - floor(time)  ## 0～1，一天裡的時刻


## 推進 dt 天。回傳這段時間發生的事件（跳字、組合、開放新東西、拜師……）。
func tick(dt: float) -> Array[Dictionary]:
	var before := day()
	time += dt
	if day() != before:
		_new_day()
	_tick_visitors(dt)
	_tick_disciples(dt)
	_tick_master(dt)
	_tick_expedition()
	_check_stage()
	_check_goals()
	rng_state = rng.state
	var out := _events.duplicate()
	_events.clear()
	return out


func _new_day() -> void:
	var v: Dictionary = cfg.visitors
	var expect := (float(v.per_day_base) + float(v.per_day_per_level) * popularity_level() + total_appeal() * float(v.per_appeal)) * (1.0 + float(insight_bonus("visitors")))
	var n := int(floor(expect)) + (1 if rng.randf() < expect - floor(expect) else 0)
	for i in n:
		if visitors.size() < int(v.max_on_map):
			_spawn_visitor()
	for d in disciples:  # 受傷的弟子每天回血
		if not is_away(d):
			d.hp = minf(float(d.get("hp", max_hp(d))) + max_hp(d) * float(cfg.combat.regen_per_day), max_hp(d))
	_check_raid()
	if day() % 360 == 0 and day() > 0:
		_year_ranking()
	if day() % 30 == 0:
		var pay := disciples.size() * int(cfg.disciples.salary)
		stones -= pay
		_events.append({"type": "month", "salary": pay})


# ───────────────────────── 建造 ─────────────────────────

func item_cfg(type: String) -> Dictionary:
	if cfg.buildings.has(type):
		return cfg.buildings[type]
	return cfg.decor.get(type, {})


func is_decor(type: String) -> bool:
	return cfg.decor.has(type)


func is_unlocked(type: String) -> bool:
	return type in unlocked


## 能不能在 (x, y) 放 type：回傳 "" 或原因的翻譯 key。
func place_block_reason(type: String, x: int, y: int) -> String:
	var c := item_cfg(type)
	if c.is_empty() or not is_unlocked(type):
		return "V_ERR_LOCKED"
	if stones < int(c.cost):
		return "V_ERR_STONES"
	var s := int(c.size)
	for dx in s:
		for dy in s:
			var p := Vector2i(x + dx, y + dy)
			if not in_area(p):
				return "V_ERR_AREA"
			if _occupied.has(p):
				return "V_ERR_OCCUPIED"
	return ""


func in_area(p: Vector2i) -> bool:
	return p.x >= int(area[0]) and p.y >= int(area[1]) and p.x < int(area[0]) + int(area[2]) and p.y < int(area[1]) + int(area[3])


func place(type: String, x: int, y: int) -> bool:
	if place_block_reason(type, x, y) != "":
		return false
	stones -= int(item_cfg(type).cost)
	var b := _add_building(type, x, y)
	_rebuild_grid()
	_events.append({"type": "built", "id": b.id, "btype": type})
	_update_combos()
	return true


func remove(id: int) -> bool:
	for i in buildings.size():
		if int(buildings[i].id) == id and String(buildings[i].type) != "hall":
			var b: Dictionary = buildings[i]
			stones += int(int(item_cfg(String(b.type)).cost) * 0.5)  # 拆除退一半
			buildings.remove_at(i)
			_rebuild_grid()
			_update_combos()
			return true
	return false


func building_at(p: Vector2i) -> Dictionary:
	if not _occupied.has(p):
		return {}
	return get_building(int(_occupied[p]))


func get_building(id: int) -> Dictionary:
	for b in buildings:
		if int(b.id) == id:
			return b
	return {}


func _add_building(type: String, x: int, y: int) -> Dictionary:
	var b := {"id": next_id, "type": type, "x": x, "y": y, "size": int(item_cfg(type).size), "cat": "decor" if is_decor(type) else "building"}
	next_id += 1
	buildings.append(b)
	return b


func building_lv(b: Dictionary) -> int:
	return int(b.get("lv", 1))


## 升級加成：(等級-1) × 每級加成。
func lv_bonus(b: Dictionary, key: String) -> float:
	return (building_lv(b) - 1) * float(cfg.upgrade[key])


func upgrade_cost(b: Dictionary) -> int:
	var lv := building_lv(b)
	if lv >= int(cfg.upgrade.max):
		return -1
	return int(item_cfg(String(b.type)).cost) * int(cfg.upgrade.cost_mult[lv - 1])


func upgrade_block_reason(b: Dictionary) -> String:
	if String(b.get("cat", "")) == "decor":
		return "V_ERR_DECOR"
	var c := upgrade_cost(b)
	if c < 0:
		return "V_ERR_MAX"
	if popularity_level() < int(cfg.upgrade.need_pop[building_lv(b)]):
		return "V_ERR_POP"
	if stones < c:
		return "V_ERR_STONES"
	return ""


func upgrade_building(id: int) -> bool:
	var b := get_building(id)
	if b.is_empty() or upgrade_block_reason(b) != "":
		return false
	stones -= upgrade_cost(b)
	b.lv = building_lv(b) + 1
	_events.append({"type": "upgraded", "id": id, "lv": b.lv})
	return true


func expand_cost() -> int:
	var costs: Array = cfg.expand.costs
	var times := int((int(area[2]) - int(cfg.grid.start_area[2])) / (2 * int(cfg.expand.step)))
	return int(costs[times]) if times < costs.size() else -1


## 開墾：可蓋範圍往四周各擴 step 格。
func expand() -> bool:
	var c := expand_cost()
	if c < 0 or stones < c or not is_unlocked("expand"):
		return false
	stones -= c
	var s := int(cfg.expand.step)
	area = [maxi(int(area[0]) - s, 0), maxi(int(area[1]) - s, 0),
		mini(int(area[2]) + 2 * s, int(cfg.grid.w)), mini(int(area[3]) + 2 * s, int(cfg.grid.h))]
	_events.append({"type": "expand"})
	return true


## 建築門口：佔地左下邊（+y 方向）正中間外面那一格；被擋住就找旁邊空的。
func door_of(b: Dictionary) -> Vector2i:
	var s := int(b.size)
	var cands := [Vector2i(int(b.x) + s / 2, int(b.y) + s), Vector2i(int(b.x) + s, int(b.y) + s / 2),
		Vector2i(int(b.x) - 1, int(b.y) + s / 2), Vector2i(int(b.x) + s / 2, int(b.y) - 1)]
	for p in cands:
		if _walkable(p):
			return p
	return cands[0]


func _walkable(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < int(cfg.grid.w) and p.y < int(cfg.grid.h) and not _occupied.has(p)


func _rebuild_grid() -> void:
	_occupied.clear()
	for b in buildings:
		for dx in int(b.size):
			for dy in int(b.size):
				_occupied[Vector2i(int(b.x) + dx, int(b.y) + dy)] = int(b.id)
	_astar.region = Rect2i(0, 0, int(cfg.grid.w), int(cfg.grid.h))
	_astar.cell_size = Vector2(1, 1)
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	_astar.update()
	for p in _occupied:
		_astar.set_point_solid(p, true)


func find_path(from: Vector2i, to: Vector2i) -> Array:
	if not _walkable(to) or not _walkable(from):
		return []
	var pts := _astar.get_id_path(from, to)
	var out: Array = []
	for p in pts:
		out.append([p.x, p.y])
	return out


# ───────────────────────── 吸引力與組合 ─────────────────────────

func total_appeal() -> float:
	var a := 0.0
	for b in buildings:
		a += float(item_cfg(String(b.type)).get("appeal", 0)) + lv_bonus(b, "appeal")
	for cid in active_combos:
		a += float(_combo(cid).get("effect", {}).get("appeal", 0))
	return a


func combo_bonus(key: String) -> float:
	var v := 0.0
	for cid in active_combos:
		v += float(_combo(cid).get("effect", {}).get(key, 0))
	return v


func _combo(cid: String) -> Dictionary:
	for c in cfg.combos:
		if String(c.id) == cid:
			return c
	return {}


## 檢查哪些組合成立：組合要的每一種都在場，且彼此相鄰（佔地往外 combo_range 格內有碰到）。
func _update_combos() -> void:
	var now: Array = []
	for c in cfg.combos:
		var needs: Array = c.needs
		var first: Array = _of_type(String(needs[0]))
		var ok := false
		for a in first:
			var all := true
			for k in range(1, needs.size()):
				var near := false
				for b in _of_type(String(needs[k])):
					if _adjacent(a, b):
						near = true
						break
				if not near:
					all = false
					break
			if all:
				ok = true
				break
		if ok:
			now.append(String(c.id))
	for cid in now:
		if cid not in active_combos:
			_events.append({"type": "combo", "id": cid, "name_key": _combo(cid).name_key})
			if cid not in combos_seen:
				combos_seen.append(cid)
				insight += float(cfg.insights.per_combo)
	active_combos = now


func _of_type(type: String) -> Array:
	var out: Array = []
	for b in buildings:
		if String(b.type) == type:
			out.append(b)
	return out


func _adjacent(a: Dictionary, b: Dictionary) -> bool:
	var r := int(cfg.combo_range)
	var ax0 := int(a.x) - r
	var ay0 := int(a.y) - r
	var ax1 := int(a.x) + int(a.size) + r
	var ay1 := int(a.y) + int(a.size) + r
	return int(b.x) < ax1 and int(b.x) + int(b.size) > ax0 and int(b.y) < ay1 and int(b.y) + int(b.size) > ay0


# ───────────────────────── 人氣 ─────────────────────────

func popularity_level() -> int:
	var levels: Array = cfg.popularity.levels
	var lv := 0
	for i in levels.size():
		if popularity >= float(levels[i]):
			lv = i
	return lv + 1


func popularity_progress() -> float:
	var levels: Array = cfg.popularity.levels
	var i := popularity_level() - 1
	if i + 1 >= levels.size():
		return 1.0
	return clampf((popularity - float(levels[i])) / (float(levels[i + 1]) - float(levels[i])), 0.0, 1.0)


func _add_popularity(v: float) -> void:
	var before := popularity_level()
	popularity += v
	if popularity_level() > before:
		_events.append({"type": "popularity_up", "level": popularity_level()})


# ───────────────────────── 散修 ─────────────────────────

func gate() -> Vector2i:
	return Vector2i(int(cfg.grid.gate[0]), int(cfg.grid.gate[1]))


func _spawn_visitor() -> void:
	var v: Dictionary = cfg.visitors
	var wants: Array = []
	for w in v.wants:
		if rng.randf() < float(v.want_chance):
			wants.append(String(w))
	if wants.is_empty():
		wants.append("eat")
	var budget := int((rng.randi_range(int(v.budget[0]), int(v.budget[1])) + int(v.budget_per_level) * (popularity_level() - 1)) * (1.0 + float(insight_bonus("budget"))))
	var vis := {"id": next_id, "name": _new_name(), "look": _random_look(), "pos": [float(gate().x), float(gate().y)],
		"path": [], "wants": wants, "budget": budget, "spent": 0, "sat": 50.0, "state": "walk", "timer": 0.0, "target": -1}
	next_id += 1
	visitors.append(vis)
	stats.visitors_total = int(stats.visitors_total) + 1
	_next_visitor_goal(vis)


## 散修決定下一站：還有想做的事就找提供那項服務的店，都沒有就回山門離開。
func _next_visitor_goal(vis: Dictionary) -> void:
	while not vis.wants.is_empty():
		var want: String = vis.wants.pop_front()
		var shop := _find_shop(want, vis)
		if not shop.is_empty():
			vis.target = int(shop.id)
			_walk_to(vis, door_of(shop))
			vis.state = "walk"
			return
		vis.sat = float(vis.sat) - 6.0  # 想做的事沒得做，有點失望
	vis.target = -2  # 回山門
	_walk_to(vis, gate())
	vis.state = "leave"


func _find_shop(service: String, vis: Dictionary) -> Dictionary:
	var best := {}
	var best_d := INF
	var here := _cell(vis.pos)
	for b in buildings:
		var c := item_cfg(String(b.type))
		if String(c.get("kind", "")) != "shop" or String(c.get("service", "")) != service:
			continue
		if int(c.price) > int(vis.budget) - int(vis.spent):
			continue
		if c.has("stock") and float(stock.get(String(c.stock), 0.0)) < 1.0:
			continue
		var d := here.distance_squared_to(door_of(b))
		if d < best_d:
			best_d = d
			best = b
	return best


func _tick_visitors(dt: float) -> void:
	var speed := float(cfg.visitors.speed)
	for vis in visitors.duplicate():
		if vis.state == "inside":
			vis.timer = float(vis.timer) - dt
			if float(vis.timer) <= 0.0:
				_next_visitor_goal(vis)
			continue
		if _move_along(vis, speed * dt):
			if vis.state == "leave":
				_visitor_leaves(vis)
			else:
				_visitor_arrives(vis)


func _visitor_arrives(vis: Dictionary) -> void:
	var b := get_building(int(vis.target))
	if b.is_empty():
		_next_visitor_goal(vis)
		return
	var c := item_cfg(String(b.type))
	var price := int(round(int(c.price) * (1.0 + combo_bonus("price") + float(insight_bonus("price")) + lv_bonus(b, "price"))))
	if c.has("stock"):
		if float(stock.get(String(c.stock), 0.0)) < 1.0:
			_next_visitor_goal(vis)
			return
		stock[c.stock] = float(stock[c.stock]) - 1.0
	if c.has("uses") and float(stock.get(String(c.uses), 0.0)) >= 0.5:
		stock[c.uses] = float(stock[c.uses]) - 0.5
		vis.sat = float(vis.sat) + 4.0  # 用了自家靈草，特別好吃
	stones += price
	vis.spent = int(vis.spent) + price
	vis.sat = minf(float(vis.sat) + float(c.get("appeal", 0)) * 2.0 + _decor_near(b) * 1.5, 100.0)
	stats.visitors_paid = int(stats.visitors_paid) + 1
	stats.stones_earned = int(stats.stones_earned) + price
	_add_popularity(price * float(cfg.popularity.per_coin))
	_events.append({"type": "fx", "fx": "pay", "who": "visitor", "id": int(vis.id), "n": price})
	vis.state = "inside"
	vis.timer = 0.4 if String(c.service) == "lodge" else 0.12


func _visitor_leaves(vis: Dictionary) -> void:
	visitors.erase(vis)
	_add_popularity(float(vis.sat) * float(cfg.popularity.per_sat))
	var v: Dictionary = cfg.visitors
	if float(vis.sat) >= float(v.recruit_sat) and pending_recruit.is_empty() and free_beds() > 0 and rng.randf() < float(v.recruit_chance):
		pending_recruit = {"name": vis.name, "look": vis.look, "sat": vis.sat}
		_events.append({"type": "recruit", "name": vis.name})


## 附近（佔地往外 2 格內）的裝飾吸引力總和。
func _decor_near(b: Dictionary) -> float:
	var s := 0.0
	for d in buildings:
		if String(d.cat) == "decor" and absi(int(d.x) - int(b.x)) <= int(b.size) + 2 and absi(int(d.y) - int(b.y)) <= int(b.size) + 2:
			s += float(item_cfg(String(d.type)).appeal)
	return s


func free_beds() -> int:
	var beds := 2  # 議事大廳擠得下兩個
	for b in buildings:
		var bc := item_cfg(String(b.type))
		beds += int(bc.get("beds", 0))
		if String(bc.get("kind", "")) == "dorm":
			beds += int(float(insight_bonus("beds"))) + int(lv_bonus(b, "beds"))
	return beds - disciples.size()


func accept_recruit(yes: bool) -> void:
	if pending_recruit.is_empty():
		return
	if yes and free_beds() > 0:
		_add_disciple(String(pending_recruit.look), String(pending_recruit.name))
		stats.recruits = int(stats.recruits) + 1
		_events.append({"type": "joined", "name": pending_recruit.name})
	pending_recruit = {}


# ───────────────────────── 弟子 ─────────────────────────

func _add_disciple(look: String, name: String) -> Dictionary:
	var h := door_of(_of_type("hall")[0]) if not _of_type("hall").is_empty() else gate()
	var d := {"id": next_id, "name": name, "look": look, "pos": [float(h.x), float(h.y)], "path": [], "state": "idle", "timer": 0.0, "target": -1,
		"lv": 1, "exp": 0}
	d.hp = max_hp(d)
	next_id += 1
	disciples.append(d)
	return d


## 弟子每過一陣子重新決定：晚上睡覺、有時摸魚、其他時間去生產建築上工（每座有工位上限）。
func _tick_disciples(dt: float) -> void:
	var c: Dictionary = cfg.disciples
	for d in disciples:
		if is_away(d):
			continue
		if d.state in ["walk_work", "walk_idle"]:
			if _move_along(d, float(c.speed) * dt):
				d.state = "work" if d.state == "walk_work" else "slack"
				d.timer = 0.2 + rng.randf() * 0.15
			continue
		d.timer = float(d.timer) - dt
		if d.state == "work":
			_produce(d, dt)
		if float(d.timer) > 0.0:
			continue
		var h := hour()
		if h >= float(c.sleep_hours[0]):
			d.state = "sleep"
			d.timer = 1.0 - h + 0.02
			continue
		if rng.randf() < float(c.slack_chance):
			var p := _random_free_near(_cell(d.pos), 3)
			_walk_to(d, p)
			d.state = "walk_idle"
			continue
		var job := _pick_job(d)
		if job.is_empty():
			d.state = "slack"
			d.timer = 0.2
			continue
		d.target = int(job.id)
		_walk_to(d, door_of(job))
		d.state = "walk_work"


func _pick_job(d: Dictionary) -> Dictionary:
	var counts: Dictionary = {}
	for o in disciples:
		if o != d and o.state in ["work", "walk_work"]:
			counts[int(o.target)] = int(counts.get(int(o.target), 0)) + 1
	var best := {}
	for b in buildings:
		var bc := item_cfg(String(b.type))
		if String(bc.get("kind", "")) != "produce":
			continue
		if int(counts.get(int(b.id), 0)) >= int(bc.get("workers", 2)) + int(lv_bonus(b, "workers")):
			continue
		if int(d.target) == int(b.id):
			return b  # 原本的工作還有位子就繼續
		if best.is_empty():
			best = b
	return best


func _produce(d: Dictionary, dt: float) -> void:
	var b := get_building(int(d.target))
	if b.is_empty():
		return
	var c := item_cfg(String(b.type))
	var amount := float(c.rate) * dt * (1.0 + combo_bonus("produce") + float((insight_bonus("produce") as Dictionary).get(String(b.type), 0.0)) + lv_bonus(b, "produce"))
	if String(c.product) == "insight":
		amount *= 1.0 + combo_bonus("train")  # 靜心問道：靜室＋藏經閣
	if c.has("uses"):
		var need := amount * 0.5
		if float(stock.get(String(c.uses), 0.0)) < need:
			return
		stock[c.uses] = float(stock[c.uses]) - need
	var p := String(c.product)
	if p == "insight":
		insight += amount
	else:
		stock[p] = float(stock.get(p, 0.0)) + amount
	var key := "%d:%s" % [int(d.id), p]
	var acc := float(_acc.get(key, 0.0)) + amount
	if acc >= 1.0:
		acc -= 1.0
		_events.append({"type": "fx", "fx": "gain", "who": "disciple", "id": int(d.id), "item": p, "n": 1})
	_acc[key] = acc


# ───────────────────────── 出任務（GDD「出任務：競技場自動戰鬥」）─────────────────────────

func max_hp(d: Dictionary) -> float:
	var c: Dictionary = cfg.combat
	var base := float(c.hp_base) + float(c.hp_per_lv) * (int(d.get("lv", 1)) - 1)
	return round(base * float(class_cfg(d).get("hp", 1.0)) * (1.0 + float(insight_bonus("hp"))))


func attack(d: Dictionary) -> float:
	var c: Dictionary = cfg.combat
	var base := float(c.atk_base) + float(c.atk_per_lv) * (int(d.get("lv", 1)) - 1)
	var weapon := 1.0 + float(cfg.classes.weapon_atk) * int(d.get("weapon", 0))
	return base * float(class_cfg(d).get("atk", 1.0)) * weapon * (1.0 + float(insight_bonus("atk")))


# ───────────────────────── 轉職、法器、丹藥（GDD「弟子轉職與裝備」）─────────────────────────

func class_cfg(d: Dictionary) -> Dictionary:
	return cfg.classes.list.get(String(d.get("class", "")), {})


func is_melee(d: Dictionary) -> bool:
	var c := class_cfg(d)
	if not c.is_empty():
		return bool(c.melee)
	return String(d.look) in cfg.combat.melee_looks


func class_block_reason(d: Dictionary) -> String:
	if String(d.get("class", "")) != "":
		return "V_ERR_HAS_CLASS"
	if int(d.get("lv", 1)) < int(cfg.classes.class_lv):
		return "V_ERR_LV"
	if stones < int(cfg.classes.class_cost):
		return "V_ERR_STONES"
	if is_away(d):
		return "V_ERR_AWAY"
	return ""


func change_class(id: int, cls: String) -> bool:
	var d := get_disciple(id)
	if d.is_empty() or not cfg.classes.list.has(cls) or class_block_reason(d) != "":
		return false
	var ratio := float(d.get("hp", max_hp(d))) / max_hp(d)
	stones -= int(cfg.classes.class_cost)
	d["class"] = cls
	d.hp = max_hp(d) * ratio
	stats.class_changed = int(stats.get("class_changed", 0)) + 1
	_events.append({"type": "class", "name": d.name, "class": cls})
	return true


func weapon_cost(d: Dictionary) -> int:
	return int(d.get("weapon", 0)) + 1


func weapon_block_reason(d: Dictionary) -> String:
	if int(d.get("weapon", 0)) >= int(cfg.classes.weapon_max):
		return "V_ERR_MAX"
	if float(stock.get("weapon", 0.0)) < weapon_cost(d):
		return "V_ERR_NO_WEAPON"
	return ""


func upgrade_weapon(id: int) -> bool:
	var d := get_disciple(id)
	if d.is_empty() or weapon_block_reason(d) != "":
		return false
	stock.weapon = float(stock.weapon) - weapon_cost(d)
	d.weapon = int(d.get("weapon", 0)) + 1
	return true


func pill_block_reason(d: Dictionary) -> String:
	if float(stock.get("pill", 0.0)) < 1.0:
		return "V_ERR_NO_PILL"
	if float(d.get("hp", 0)) >= max_hp(d):
		return "V_ERR_FULL_HP"
	return ""


func give_pill(id: int) -> bool:
	var d := get_disciple(id)
	if d.is_empty() or pill_block_reason(d) != "":
		return false
	stock.pill = float(stock.pill) - 1.0
	d.hp = minf(float(d.hp) + max_hp(d) * float(cfg.classes.pill_heal), max_hp(d))
	return true


# ───────────────────────── 參悟（GDD「參悟解鎖」）─────────────────────────

func insight_cfg(iid: String) -> Dictionary:
	for it in cfg.insights.list:
		if String(it.id) == iid:
			return it
	return {}


## 參悟加成：數值類回傳總和；produce 回傳 {建築類型: 加成}。
func insight_bonus(key: String) -> Variant:
	var total: Variant = {} if key == "produce" else 0.0
	for iid in insights_done:
		var e: Dictionary = insight_cfg(String(iid)).get("effect", {})
		if not e.has(key):
			continue
		if key == "produce":
			for t in e.produce:
				total[t] = float(total.get(t, 0.0)) + float(e.produce[t])
		else:
			total = float(total) + float(e[key])
	return total


func insight_block_reason(iid: String) -> String:
	var it := insight_cfg(iid)
	if it.is_empty() or not is_unlocked("insight"):
		return "V_ERR_LOCKED"
	if iid in insights_done:
		return "V_ERR_DONE"
	if it.has("need") and String(it.need) not in insights_done:
		return "V_ERR_NEED"
	if insight < float(it.cost):
		return "V_ERR_INSIGHT"
	return ""


func learn_insight(iid: String) -> bool:
	if insight_block_reason(iid) != "":
		return false
	var it := insight_cfg(iid)
	insight -= float(it.cost)
	insights_done.append(iid)
	if it.effect.has("unlock") and String(it.effect.unlock) not in unlocked:
		unlocked.append(String(it.effect.unlock))
	for d in disciples:  # 血量加成要馬上反映
		d.hp = minf(float(d.get("hp", 0)), max_hp(d))
	_events.append({"type": "insight", "id": iid})
	return true


# ───────────────────────── 小目標 ─────────────────────────

func goal_progress(g: Dictionary) -> int:
	match String(g.kind):
		"build": return _of_type(String(g.type)).size()
		"combos": return combos_seen.size()
		"missions_won": return int(stats.get("missions_won", 0))
		"disciples": return disciples.size()
		"decor": return buildings.filter(func(b: Dictionary) -> bool: return String(b.cat) == "decor").size()
		"class_changed": return int(stats.get("class_changed", 0))
		"weapon_lv":
			var m := 0
			for d in disciples:
				m = maxi(m, int(d.get("weapon", 0)))
			return m
		"raids_won": return int(stats.get("raids_won", 0))
		"pop_level": return popularity_level()
	return 0


func current_goal() -> Dictionary:
	for g in cfg.goals:
		if String(g.id) not in goals_done:
			return g
	return {}


func _check_goals() -> void:
	for g in cfg.goals:
		if String(g.id) in goals_done or goal_progress(g) < int(g.n):
			continue
		goals_done.append(String(g.id))
		stones += int(g.reward.get("stones", 0))
		insight += float(g.reward.get("insight", 0))
		_events.append({"type": "goal", "id": g.id, "name_key": g.name_key, "n": g.n, "reward": g.reward})


# ───────────────────────── 年度排行榜 ─────────────────────────

func sect_score() -> int:
	var r: Dictionary = cfg.ranking
	var lv := 0
	for d in disciples:
		lv += int(d.get("lv", 1))
	return int(popularity) + lv * int(r.lv_w) + int(stats.get("year_wins", 0)) * int(r.win_w) + buildings.size() * int(r.bld_w)


## 今年的排行榜：[{name_key／me, score}]，由高到低。
func ranking_table(year: int) -> Array:
	var r: Dictionary = cfg.ranking
	var rr := RandomNumberGenerator.new()
	rr.seed = year * 7919 + 17
	var rows: Array = [{"me": true, "score": sect_score()}]
	for rv in r.rivals:
		rows.append({"name_key": rv.name_key, "score": int(float(rv.base) * pow(float(rv.growth), year - 1) * rr.randf_range(0.9, 1.1))})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.score) > int(b.score))
	return rows


func _year_ranking() -> void:
	var year := day() / 360
	var rows := ranking_table(year)
	var rank := 0
	for i in rows.size():
		if rows[i].get("me", false):
			rank = i
	var rw: Dictionary = cfg.ranking.rewards[mini(rank, cfg.ranking.rewards.size() - 1)]
	stones += int(rw.stones)
	_add_popularity(float(rw.pop))
	stats.year_wins = 0
	_events.append({"type": "ranking", "year": year, "rows": rows, "rank": rank + 1, "reward": rw})


# ───────────────────────── 妖獸攻山門 ─────────────────────────

func _check_raid() -> void:
	var rc: Dictionary = cfg.raids
	if not is_unlocked("missions"):
		return
	if next_raid < 0:
		next_raid = day() + int(rc.first_after)
		return
	if day() == next_raid - int(rc.warn):
		_events.append({"type": "raid_warn", "days": int(rc.warn)})
	if day() < next_raid or not raid.is_empty():
		return
	next_raid = day() + int(rc.interval)
	var pool := disciples.filter(func(d: Dictionary) -> bool: return not is_away(d))
	pool.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("lv", 1)) > int(b.get("lv", 1)))
	var ids: Array = []
	for d in pool.slice(0, 4):
		d.hp = maxf(float(d.get("hp", 0)), max_hp(d) * 0.3)  # 守山門的人至少有三成血
		ids.append(int(d.id))
	var year := day() / 360 + 1
	raid = {"state": "battle", "team": ids, "seed": rng.randi(), "tier": mini(year - 1, rc.tiers.size() - 1),
		"hp_mult": 1.0 + float(rc.hp_per_year) * (year - 1)}
	if ids.is_empty():
		_apply_raid_result(false, 0, {})
		return
	_events.append({"type": "raid_ready"})


func raid_mission() -> Dictionary:
	var t: Dictionary = cfg.raids.tiers[int(raid.get("tier", 0))]
	return {"id": "raid", "name_key": "V_RAID", "scene": "gate", "waves": t.waves, "boss": t.boss, "hp_mult": float(raid.get("hp_mult", 1.0))}


func make_raid_battle() -> BattleSim:
	return BattleSim.new(team_of(raid.team), raid_mission(), cfg, int(raid.seed))


func finish_raid(b: BattleSim) -> Dictionary:
	if raid.is_empty():
		return {}
	return _apply_raid_result(b.win, b.exp_gained, b.team_hp())


func resolve_raid() -> Dictionary:
	var b := make_raid_battle()
	b.run_to_end()
	return finish_raid(b)


func _apply_raid_result(win: bool, exp_gain: int, hp: Dictionary) -> Dictionary:
	var rc: Dictionary = cfg.raids
	var res := {"mission": "raid", "raid": true, "win": win, "stones": 0, "items": {}, "exp": exp_gain, "pop": 0, "insight": 0, "lvups": []}
	if win:
		res.stones = int(rc.win.stones) * (day() / 360 + 1)
		res.insight = int(rc.win.insight)
		res.pop = int(rc.win.pop)
		stones += res.stones
		insight += res.insight
		_add_popularity(float(res.pop))
		stats.raids_won = int(stats.get("raids_won", 0)) + 1
	else:
		res.stones = -int(maxi(stones, 0) * float(rc.lose_stone_share))
		res.pop = -int(rc.lose_pop)
		stones += res.stones
		popularity = maxf(popularity - float(rc.lose_pop), 0.0)
	_apply_team_result(raid.get("team", []), hp, exp_gain, res)
	raid = {}
	_events.append({"type": "raid_done", "result": res})
	return res


## 戰後：血量、經驗、升級（出任務與攻山門共用）。
func _apply_team_result(ids: Array, hp: Dictionary, exp_gain: int, res: Dictionary) -> void:
	for id in ids:
		var d := get_disciple(int(id))
		if d.is_empty():
			continue
		if hp.has(int(id)):
			d.hp = maxf(float(hp[int(id)]), 1.0)
		d.exp = int(d.get("exp", 0)) + exp_gain
		while int(d.exp) >= exp_to_next(d):
			d.exp = int(d.exp) - exp_to_next(d)
			d.lv = int(d.get("lv", 1)) + 1
			d.hp = minf(float(d.hp) + float(cfg.combat.hp_per_lv), max_hp(d))
			res.lvups.append({"name": d.name, "lv": d.lv})


func exp_to_next(d: Dictionary) -> int:
	return int(cfg.combat.exp_per_lv) * int(d.get("lv", 1))


func is_away(d: Dictionary) -> bool:
	return String(d.state) == "away"


func get_disciple(id: int) -> Dictionary:
	for d in disciples:
		if int(d.id) == id:
			return d
	return {}


func mission_cfg(mid: String) -> Dictionary:
	for m in cfg.missions:
		if String(m.id) == mid:
			return m
	return {}


func mission_open(m: Dictionary) -> bool:
	if m.has("need_insight") and String(m.need_insight) not in insights_done:
		return false
	return popularity_level() >= int(m.need_pop)


## 能不能派這些弟子出這個任務：回傳 "" 或原因的翻譯 key。
func mission_block_reason(mid: String, ids: Array) -> String:
	var m := mission_cfg(mid)
	if m.is_empty() or not is_unlocked("missions") or not mission_open(m):
		return "V_ERR_LOCKED"
	if not expedition.is_empty():
		return "V_ERR_BUSY"
	if ids.is_empty() or ids.size() > 4:
		return "V_ERR_TEAM"
	for id in ids:
		var d := get_disciple(int(id))
		if d.is_empty() or is_away(d):
			return "V_ERR_TEAM"
		if float(d.get("hp", 1)) < max_hp(d) * 0.3:
			return "V_ERR_HURT"
	return ""


func start_mission(mid: String, ids: Array) -> bool:
	if mission_block_reason(mid, ids) != "":
		return false
	for id in ids:
		var d := get_disciple(int(id))
		d.state = "away"
		d.path = []
		d.pos = [float(gate().x), float(gate().y)]
	expedition = {"mission": mid, "team": ids.duplicate(), "state": "travel", "at": time + float(mission_cfg(mid).travel), "seed": rng.randi()}
	_events.append({"type": "mission_start", "mission": mid})
	return true


func _tick_expedition() -> void:
	if expedition.is_empty():
		return
	if expedition.state == "travel" and time >= float(expedition.at):
		expedition.state = "battle"  # 到了：等畫面開競技場（或測試直接 resolve）
		_events.append({"type": "battle_ready", "mission": expedition.mission})
	elif expedition.state == "return" and time >= float(expedition.at):
		for id in expedition.team:
			var d := get_disciple(int(id))
			if not d.is_empty():
				d.state = "idle"
				d.timer = 0.0
				d.pos = [float(gate().x), float(gate().y)]
		_events.append({"type": "mission_back", "mission": expedition.mission})
		expedition = {}


## 出戰名單（給 BattleSim）：弟子 id、名字、外觀、目前血量、最大血量、攻擊。
func battle_team() -> Array:
	return team_of(expedition.get("team", []))


func team_of(ids: Array) -> Array:
	var out: Array = []
	for id in ids:
		var d := get_disciple(int(id))
		if d.is_empty():
			continue
		var c := class_cfg(d)
		out.append({"id": int(d.id), "name": d.name, "look": d.look, "hp": float(d.get("hp", max_hp(d))), "max_hp": max_hp(d), "atk": attack(d),
			"melee": is_melee(d), "cls": String(d.get("class", "")), "cd_mult": float(c.get("cd", 1.0)), "taunt": bool(c.get("taunt", false)),
			"heal": float(c.get("heal", 0.0)), "splash": float(c.get("splash", 0.0))})
	return out


func make_battle() -> BattleSim:
	return BattleSim.new(battle_team(), mission_cfg(String(expedition.mission)), cfg, int(expedition.seed))


## 戰鬥打完：結算獎勵、經驗、血量，弟子踏上歸途。回傳結算內容（給結算卡顯示）。
func finish_battle(b: BattleSim) -> Dictionary:
	if expedition.is_empty() or expedition.state != "battle":
		return {}
	var m := mission_cfg(String(expedition.mission))
	var res := {"mission": m.id, "win": b.win, "stones": 0, "items": {}, "exp": 0, "pop": 0, "lvups": []}
	var share := 1.0 if b.win else float(cfg.combat.lose_stone_share)
	res.stones = int(round(int(m.reward.get("stones", 0)) * share))
	stones += res.stones
	if b.win:
		for k in m.reward:
			if k != "stones":
				stock[k] = float(stock.get(k, 0.0)) + float(m.reward[k])
				res.items[k] = m.reward[k]
		res.pop = int(m.pop)
		_add_popularity(float(m.pop))
	res.exp = b.exp_gained + (int(m.exp) if b.win else 0)
	if b.win:
		res.insight = int(cfg.insights.per_mission_win)
		insight += res.insight
		stats.missions_won = int(stats.get("missions_won", 0)) + 1
		stats.year_wins = int(stats.get("year_wins", 0)) + 1
	_apply_team_result(expedition.team, b.team_hp(), res.exp, res)
	expedition.state = "return"
	expedition.at = time + float(m.travel) * 0.5
	expedition.result = res
	_events.append({"type": "mission_done", "result": res})
	return res


## 無畫面時直接打完（測試、或畫面選擇「回宗門」）。
func resolve_battle() -> Dictionary:
	var b := make_battle()
	b.run_to_end()
	return finish_battle(b)


# ───────────────────────── 掌門 ─────────────────────────

func choose_master(look: String) -> void:
	if look in cfg.start.master_looks:
		master_look = look


## 掌門只是在宗門裡晃：散步、坐著摸魚、晚上睡覺。
func _tick_master(dt: float) -> void:
	if master.is_empty():
		return
	var mc: Dictionary = cfg.master
	if master.state == "walk":
		if _move_along(master, float(mc.speed) * dt):
			master.state = "slack" if rng.randf() < float(mc.slack_chance) else "idle"
			master.timer = 0.15 + rng.randf() * 0.25
		return
	master.timer = float(master.timer) - dt
	if float(master.timer) > 0.0:
		return
	if hour() >= float(cfg.disciples.sleep_hours[0]):
		master.state = "sleep"
		master.timer = 1.0 - hour() + 0.03
		return
	var halls := _of_type("hall")
	var base := door_of(halls[0]) if not halls.is_empty() else gate()
	_walk_to(master, _random_free_near(base, int(mc.wander)))
	master.state = "walk"


# ───────────────────────── 走路 ─────────────────────────

func _cell(pos: Array) -> Vector2i:
	return Vector2i(int(round(float(pos[0]))), int(round(float(pos[1]))))


func _walk_to(who: Dictionary, to: Vector2i) -> void:
	var path := find_path(_cell(who.pos), to)
	if path.size() > 0:
		path.pop_front()
	who.path = path


## 沿路徑前進 dist 格；走到終點回傳 true。
func _move_along(who: Dictionary, dist: float) -> bool:
	var path: Array = who.path
	while dist > 0.0 and not path.is_empty():
		var tgt := Vector2(float(path[0][0]), float(path[0][1]))
		var cur := Vector2(float(who.pos[0]), float(who.pos[1]))
		var d := cur.distance_to(tgt)
		if d <= dist:
			who.pos = [tgt.x, tgt.y]
			dist -= d
			path.pop_front()
		else:
			var n := cur + (tgt - cur) / d * dist
			who.pos = [n.x, n.y]
			dist = 0.0
	return path.is_empty()


func _random_free_near(c: Vector2i, r: int) -> Vector2i:
	for i in 12:
		var p := c + Vector2i(rng.randi_range(-r, r), rng.randi_range(-r, r))
		if _walkable(p) and in_area(p):
			return p
	return c


# ───────────────────────── 引導式開局 ─────────────────────────

func _check_stage() -> void:
	var stages: Array = cfg.stages
	if stage >= stages.size():
		return
	var g: Dictionary = stages[stage].goal
	var done := false
	if g.has("build"):
		done = not _of_type(String(g.build)).is_empty()
	elif g.has("visitors_paid"):
		done = int(stats.visitors_paid) >= int(g.visitors_paid)
	elif g.has("stones_earned"):
		done = int(stats.stones_earned) >= int(g.stones_earned)
	elif g.has("recruits"):
		done = int(stats.recruits) >= int(g.recruits)
	elif g.has("popularity_level"):
		done = popularity_level() >= int(g.popularity_level)
	if done:
		for u in stages[stage].unlock:
			if u not in unlocked:
				unlocked.append(u)
		_events.append({"type": "stage", "index": stage, "tip": stages[stage].tip, "unlock": stages[stage].unlock})
		stage += 1


func current_goal_key() -> Dictionary:
	var stages: Array = cfg.stages
	if stage >= stages.size():
		return {}
	return stages[stage].goal


# ───────────────────────── 雜項 ─────────────────────────

func _random_look() -> String:
	var pool: Array = cfg.visitors.looks
	return String(pool[rng.randi() % pool.size()]) if not pool.is_empty() else "sword"


func _new_name() -> String:
	for i in 20:
		var n := String(data.names.surnames[rng.randi() % data.names.surnames.size()]) + String(data.names.given[rng.randi() % data.names.given.size()])
		if n not in names_used:
			names_used.append(n)
			return n
	return String(data.names.surnames[0]) + str(next_id)


func to_save() -> Dictionary:
	var out := {}
	for f in SAVE_FIELDS:
		out[f] = get(f)
	return out


func load_save(d: Dictionary) -> void:
	for f in SAVE_FIELDS:
		if d.has(f):
			set(f, d[f])
	rng.state = rng_state
	if master.is_empty():
		var hd := door_of(_of_type("hall")[0]) if not _of_type("hall").is_empty() else gate()
		master = {"pos": [float(hd.x), float(hd.y)], "path": [], "state": "idle", "timer": 0.0}
	for dd in disciples:  # 舊存檔沒有等級與血量
		if not dd.has("lv"):
			dd.lv = 1
			dd.exp = 0
		if not dd.has("hp"):
			dd.hp = max_hp(dd)
	_rebuild_grid()
	_update_combos()
	_events.clear()
