class_name OverlordRules
extends RefCounted
## 上級宗門：附庸關係、不滿值、納貢與欠款、送禮、贖身、翻臉獨立、懲戒與守山門之戰、掌門戰敗緩衝。
## 規則見 GDD「外交與戰爭」→「第 2 階段先做的版本」與「戰敗緩衝」；數值在 data/overlord.json，戰報句型在 data/war.json。
## 全部是靜態函式，狀態放在 SectSim 的欄位（vassal、displeasure、tribute_now……都在 SAVE_FIELDS）。
## 模擬層不碰畫面，戰報回傳 {key, params} 讓表現層翻譯。


static func cfg(sim: RefCounted) -> Dictionary:
	return sim.data.overlord


# ───────────────────────── 關係與納貢 ─────────────────────────

## 關係名稱的翻譯 key（和睦／冷淡／不滿／震怒）。
static func relation_key(sim: RefCounted) -> String:
	for lv in cfg(sim).relation_levels:
		if sim.displeasure <= float(lv.max):
			return String(lv.key)
	return String(cfg(sim).relation_levels[-1].key)


static func add_displeasure(sim: RefCounted, v: float) -> void:
	sim.displeasure = clampf(sim.displeasure + v, 0.0, 100.0)


## 月結時繳貢金。回傳實際繳了多少（給月結日誌用）。沒繳的記成欠款、不滿值上升。
static func month(sim: RefCounted, events: Array[Dictionary]) -> int:
	if not sim.vassal:
		return 0
	var m: Dictionary = cfg(sim).monthly
	var due: int = sim.tribute_now
	var pay: int = 0
	if not sim.tribute_withheld:
		pay = clampi(sim.stones, 0, due)
	sim.stones -= pay
	var short := due - pay
	if short > 0:
		sim.tribute_debt += short
		add_displeasure(sim, float(m.unpaid_displeasure) * float(short) / float(maxi(due, 1)))
		events.append(sim._add_log("OV_LOG_DEBT", {"overlord": sim.overlord_name, "n": short, "debt": sim.tribute_debt}))
	else:
		add_displeasure(sim, -float(m.paid_relief) - ElderRules.effect(sim, "envoy", "monthly_relief"))
	if sim.displeasure >= float(cfg(sim).war.punish_at) and sim.overlord_war.is_empty():
		start_war(sim, "punish", events)
	return pay


static func pay_debt_amount(sim: RefCounted) -> int:
	return mini(sim.tribute_debt, maxi(sim.stones, 0))


## 補繳欠款（能繳多少繳多少）。
static func pay_debt(sim: RefCounted) -> bool:
	var n: int = pay_debt_amount(sim)
	if n <= 0 or not sim.vassal:
		return false
	sim.stones -= n
	sim.tribute_debt -= n
	var c := cfg(sim)
	add_displeasure(sim, -minf(float(n) * float(c.debt_relief_per_stone), float(c.debt_relief_max)))
	sim._add_log("OV_LOG_PAY_DEBT", {"overlord": sim.overlord_name, "n": n, "debt": sim.tribute_debt})
	return true


static func gift_block_reason(sim: RefCounted) -> String:
	var g: Dictionary = cfg(sim).gift
	if not sim.vassal:
		return "OV_NOT_VASSAL"
	if sim.total_days - sim.last_gift_day < int(g.cooldown_days):
		return "OV_GIFT_COOLDOWN"
	if sim.stones < int(g.cost):
		return "UI_NEED_STONES"
	return ""


static func send_gift(sim: RefCounted) -> bool:
	if gift_block_reason(sim) != "":
		return false
	var g: Dictionary = cfg(sim).gift
	sim.stones -= int(g.cost)
	sim.last_gift_day = sim.total_days
	add_displeasure(sim, -float(g.relief) * (1.0 + ElderRules.effect(sim, "envoy", "gift_relief")))
	sim._add_log("OV_LOG_GIFT", {"overlord": sim.overlord_name, "s": int(g.cost)})
	return true


static func set_withhold(sim: RefCounted, on: bool) -> void:
	if not sim.vassal or sim.tribute_withheld == on:
		return
	sim.tribute_withheld = on
	sim._add_log("OV_LOG_WITHHOLD" if on else "OV_LOG_RESUME", {"overlord": sim.overlord_name})


# ───────────────────────── 贖身與翻臉 ─────────────────────────

static func buyout_cost(sim: RefCounted) -> int:
	return sim.tribute_now * int(cfg(sim).buyout.tribute_months) + sim.tribute_debt


static func buyout_block_reason(sim: RefCounted) -> String:
	if not sim.vassal:
		return "OV_NOT_VASSAL"
	if not sim.overlord_war.is_empty():
		return "OV_AT_WAR"
	if sim.displeasure > float(cfg(sim).buyout.max_displeasure):
		return "OV_TOO_ANGRY"
	if sim.stones < buyout_cost(sim):
		return "UI_NEED_STONES"
	return ""


static func buyout(sim: RefCounted) -> bool:
	if buyout_block_reason(sim) != "":
		return false
	var cost: int = buyout_cost(sim)
	sim.stones -= cost
	_become_free(sim)
	sim._add_log("OV_LOG_BUYOUT", {"overlord": sim.overlord_name, "s": cost})
	return true


static func independence_block_reason(sim: RefCounted) -> String:
	if not sim.vassal:
		return "OV_NOT_VASSAL"
	if not sim.overlord_war.is_empty():
		return "OV_AT_WAR"
	if sim.total_days < sim.independence_retry_day:
		return "OV_RETRY_LATER"
	return ""


static func declare_independence(sim: RefCounted) -> bool:
	if independence_block_reason(sim) != "":
		return false
	sim.displeasure = 100.0
	var events: Array[Dictionary] = []
	start_war(sim, "independence", events)
	return true


static func _become_free(sim: RefCounted) -> void:
	sim.vassal = false
	sim.tribute_debt = 0
	sim.tribute_withheld = false
	sim.displeasure = 0.0


# ───────────────────────── 戰爭 ─────────────────────────

## 宣戰（懲戒或獨立決戰）：先產生敵軍名單，warning_days 天後抵達。
static func start_war(sim: RefCounted, kind: String, events: Array[Dictionary]) -> void:
	var w: Dictionary = cfg(sim).war
	var ec: Dictionary = w.enemy_count
	var ep: Dictionary = w.enemy_power
	var count: int = mini(int(ec.base) + sim.total_days / int(ec.per_days), int(ec.max))
	var base: float = float(ep.base) + float(ep.per_year) * sim.total_days / 360.0
	if kind == "independence":
		count += int(ec.independence_extra)
		base *= float(ep.independence_mult)
	var titles: Array = cfg(sim).enemy_titles
	var enemies: Array = []
	for i in count:
		var p: float = base * sim.rng.randf_range(float(ep.spread[0]), float(ep.spread[1]))
		# 帶頭的是長老（戰力 +20%），第二位是內門弟子（+10%），其餘外門弟子
		var tier: int = 2 if i == 0 else (1 if i == 1 else 0)
		var boost: float = 1.2 if tier == 2 else (1.1 if tier == 1 else 1.0)
		enemies.append({"name": sim._pick(sim.data.names.surnames) + sim._pick(sim.data.names.given),
			"title": titles[mini(tier, titles.size() - 1)], "power": p * boost})
	sim.overlord_war = {"kind": kind, "arrive_day": sim.total_days + int(w.warning_days), "ready": false, "enemies": enemies}
	var key := "OV_LOG_DECLARE" if kind == "independence" else "OV_LOG_WARN"
	events.append(sim._add_log(key, {"overlord": sim.overlord_name, "n": int(w.warning_days), "count": count}))


## 每天呼叫：敵軍到了就標記 ready，等玩家在備戰畫面決定（這段期間 tick_day 不推進）。
static func day(sim: RefCounted, events: Array[Dictionary]) -> void:
	var war: Dictionary = sim.overlord_war
	if war.is_empty() or bool(war.ready):
		return
	if sim.total_days >= int(war.arrive_day):
		war.ready = true
		events.append(sim._add_log("OV_LOG_ARRIVE", {"overlord": sim.overlord_name, "count": war.enemies.size()}))
		events.append({"type": "war"})


static func war_days_left(sim: RefCounted) -> int:
	if sim.overlord_war.is_empty():
		return -1
	return maxi(int(sim.overlord_war.arrive_day) - sim.total_days, 0)


## 守山的弟子：在宗門裡、沒受傷、沒在受罰的人。
static func defenders(sim: RefCounted) -> Array:
	var out: Array = []
	for d in sim.disciples:
		if not d.is_away() and d.injured_days <= 0:
			out.append(d)
	return out


static func master_can_fight(sim: RefCounted) -> bool:
	return sim.master != null and sim.master.injured_days <= 0


## 守方加成：山門等級、龍脈、符籙（只預估，不扣符）。
static func defense_mult(sim: RefCounted, talismans: int) -> float:
	var w: Dictionary = cfg(sim).war
	return 1.0 + maxi(sim.building_level("gate"), 0) * float(w.gate_bonus_per_level) \
		+ sim.vein_level() * float(w.vein_bonus_per_level) + talismans * float(w.talisman_bonus_each)


static func talismans_to_use(sim: RefCounted) -> int:
	return mini(int(floor(float(sim.stock.get("talisman", 0.0)))), int(cfg(sim).war.talisman_max))


## 備戰畫面的估計：{ours, theirs, ratio, key（勝算提示）, count_ours, count_theirs}。
static func estimate(sim: RefCounted, master_join: bool) -> Dictionary:
	var ours := 0.0
	var n: int = 0
	for d in defenders(sim):
		ours += sim.mission_power(d)
		n += 1
	if master_join and master_can_fight(sim):
		ours += sim.mission_power(sim.master)
		n += 1
	ours *= defense_mult(sim, talismans_to_use(sim))
	var theirs := 0.0
	for e in sim.overlord_war.get("enemies", []):
		theirs += float(e.power)
	var ratio: float = ours / maxf(theirs, 1.0)
	var est: Dictionary = cfg(sim).war.estimate
	var key := "OV_EST_SURE" if ratio >= float(est.sure) else ("OV_EST_EVEN" if ratio >= float(est.even) else "OV_EST_GRIM")
	return {"ours": ours, "theirs": theirs, "ratio": ratio, "key": key, "count_ours": n,
		"count_theirs": sim.overlord_war.get("enemies", []).size()}


static func surrender_cost(sim: RefCounted) -> int:
	var s: Dictionary = cfg(sim).war.surrender
	var cost := maxi(int(s.min), int(maxi(sim.stones, 0) * float(s.stones_ratio)))
	return int(round(cost * (1.0 - minf(ElderRules.effect(sim, "envoy", "surrender_cut"), 0.6))))  # 外務長老談判


## 投降賠款：付不出的部分記成欠款。獨立決戰投降＝放棄獨立。
static func surrender(sim: RefCounted) -> Dictionary:
	var war: Dictionary = sim.overlord_war
	if war.is_empty() or not bool(war.ready):
		return {}
	var s: Dictionary = cfg(sim).war.surrender
	var cost: int = surrender_cost(sim)
	var pay: int = mini(cost, maxi(sim.stones, 0))
	sim.stones -= pay
	sim.tribute_debt += cost - pay
	sim.displeasure = float(s.displeasure)
	sim.tribute_now += int(s.tribute_add)
	if String(war.kind) == "independence":
		sim.independence_retry_day = sim.total_days + int(cfg(sim).independence.retry_cooldown_days)
	sim.overlord_war = {}
	sim._add_log("OV_LOG_SURRENDER", {"overlord": sim.overlord_name, "s": cost})
	return {"result": "surrender", "cost": cost}


## 開打。回傳戰報：{kind, result("win"/"lose"), lines:[{key, params}], deaths:[弟子 id], buffer: 戰敗緩衝種類或 ""}
static func fight(sim: RefCounted, master_join: bool) -> Dictionary:
	var war: Dictionary = sim.overlord_war
	if war.is_empty() or not bool(war.ready):
		return {}
	var w: Dictionary = cfg(sim).war
	var kind := String(war.kind)
	var ov: String = sim.overlord_name
	var lines: Array = []
	var ours: Array = []
	for d in defenders(sim):
		ours.append({"d": d, "p": sim.mission_power(d), "m": false, "down": false, "fled": false})
	var master_in := master_join and master_can_fight(sim)
	if master_in:
		ours.append({"d": sim.master, "p": sim.mission_power(sim.master), "m": true, "down": false, "fled": false})
	var foes: Array = []
	for e in war.enemies:
		foes.append({"name": String(e.name), "title": String(e.title), "p": float(e.power), "down": false})
	var tal: int = talismans_to_use(sim)
	sim.stock["talisman"] = float(sim.stock.get("talisman", 0.0)) - tal
	var mult: float = defense_mult(sim, tal)

	lines.append(_line(sim, "opening_" + kind, {"overlord": ov, "n": foes.size()}))
	if sim.building_level("gate") >= 2:
		lines.append(_line(sim, "gate", {}))
	if sim.vein_level() >= 2:
		lines.append(_line(sim, "array", {}))
	if tal > 0:
		lines.append(_line(sim, "talisman", {"n": tal}))
	if master_in:
		lines.append(_line(sim, "master_join", {}))

	var k := float(w.decisiveness)
	var ko_ours: Array = []
	for r in int(w.rounds):
		if r == 0:
			for o in ours:
				if not o.m and o.d.has_trait("timid") and sim.rng.randf() < float(w.flee_chance_timid):
					o.fled = true
					o.d.mood = clampf(o.d.mood - 10.0, 0.0, 100.0)
					o.d.loyalty = clampf(o.d.loyalty - 5.0, 0.0, 100.0)
					lines.append(_line(sim, "flee", {"name": o.d.name}))
		var a := ours.filter(func(x: Dictionary) -> bool: return not x.down and not x.fled)
		var b := foes.filter(func(x: Dictionary) -> bool: return not x.down)
		if a.is_empty() or b.is_empty():
			break
		lines.append({"key": "WAR_ROUND", "params": {"n": r + 1}})
		_shuffle(sim, a)
		_shuffle(sim, b)
		# 掌門有上陣就去打對面最強的人
		for i in a.size():
			if a[i].m:
				var mi: Dictionary = a[i]
				a.remove_at(i)
				a.push_front(mi)
				var strongest := 0
				for j in b.size():
					if float(b[j].p) > float(b[strongest].p):
						strongest = j
				var top: Dictionary = b[strongest]
				b.remove_at(strongest)
				b.push_front(top)
				break
		var pairs := mini(a.size(), b.size())
		var assist_a: Array = []
		var assist_b: Array = []
		assist_a.resize(pairs)
		assist_b.resize(pairs)
		assist_a.fill(0.0)
		assist_b.fill(0.0)
		for i in range(pairs, a.size()):
			assist_a[(i - pairs) % pairs] += float(a[i].p) * 0.5
		for i in range(pairs, b.size()):
			assist_b[(i - pairs) % pairs] += float(b[i].p) * 0.5
		for i in pairs:
			var o: Dictionary = a[i]
			var f: Dictionary = b[i]
			var po: float = (float(o.p) + float(assist_a[i])) * mult * sim.rng.randf_range(float(w.noise[0]), float(w.noise[1]))
			var pf: float = (float(f.p) + float(assist_b[i])) * sim.rng.randf_range(float(w.noise[0]), float(w.noise[1]))
			var prob: float = pow(po, k) / (pow(po, k) + pow(pf, k))
			var ep := {"enemy": String(f.name), "etitle": String(f.title)}
			if sim.rng.randf() < prob:
				f.down = true
				if o.m:
					lines.append(_line(sim, "master_win", ep))
				elif float(f.p) > float(o.p) * float(w.upset_ratio):
					o.d.cultivation += sim.breakthrough_threshold(o.d) * float(w.upset_cult_ratio)
					lines.append(_line(sim, "upset", ep.merged({"name": o.d.name})))
				else:
					lines.append(_line(sim, "win", ep.merged({"name": o.d.name})))
			else:
				o.down = true
				ko_ours.append(o)
				lines.append(_line(sim, "master_lose" if o.m else "lose", ep.merged({"name": o.d.name})))

	# 勝負：一方全倒；都還有人就比剩下的戰力
	var left_a := ours.filter(func(x: Dictionary) -> bool: return not x.down and not x.fled)
	var left_b := foes.filter(func(x: Dictionary) -> bool: return not x.down)
	var won: bool
	if left_b.is_empty():
		won = true
	elif left_a.is_empty():
		won = false
	else:
		var sa := 0.0
		for x in left_a:
			sa += float(x.p) * mult
		var sb := 0.0
		for x in left_b:
			sb += float(x.p)
		won = sa >= sb
		lines.append(_line(sim, "timeout", {}))

	# 傷亡
	var deaths: Array = []
	var death_chance := float(w.death_chance) * (1.0 if won else float(w.death_chance_lost_mult))
	var master_down := false
	for o in ko_ours:
		if o.m:
			master_down = true
			continue
		var d: Disciple = o.d
		if sim.rng.randf() < death_chance:
			var shield := _find_shield(sim, ours, d, deaths)
			if shield != null and sim.rng.randf() < float(w.shield_chance_loyal):
				lines.append(_line(sim, "shield", {"name": d.name, "other": shield.name}))
				deaths.append(shield.id)
				d.injured_days = maxi(d.injured_days, sim.injury_days(d, int(w.injury_days[1])))
				sim._set_activity(d, "rest")
				continue
			lines.append(_line(sim, "death", {"name": d.name}))
			deaths.append(d.id)
			continue
		d.injured_days = maxi(d.injured_days, sim.injury_days(d, sim.rng.randi_range(int(w.injury_days[0]), int(w.injury_days[1]))))
		sim._set_activity(d, "rest")

	var enemies_down := foes.filter(func(x: Dictionary) -> bool: return x.down).size()
	var buffer := ""
	if won:
		_apply_win(sim, kind, enemies_down, lines)
		if master_down:
			sim.master.injured_days = maxi(sim.master.injured_days, int(w.master_ko_when_won_days))
	else:
		_apply_lose(sim, kind, lines)
		if master_down:
			buffer = _defeat_buffer(sim, lines)
	var death_names: Array = []
	if sim.last_war_rescuer_dead != "":
		death_names.append(sim.last_war_rescuer_dead)
		sim.last_war_rescuer_dead = ""
	for id in deaths:
		var dead: Disciple = sim.get_disciple(int(id))
		if dead != null:
			death_names.append(dead.name)
			sim._add_log("OV_LOG_DEATH", {"name": dead.name})
			sim.remove_disciple(dead)
	if not deaths.is_empty():
		for d in sim.disciples:
			d.mood = clampf(d.mood + float(w.lose.death_mood_all), 0.0, 100.0)
	sim.overlord_war = {}
	var report := {"kind": kind, "result": "win" if won else "lose", "lines": lines, "deaths": deaths, "death_names": death_names,
		"buffer": buffer, "enemies_down": enemies_down, "enemy_count": foes.size()}
	sim.last_war_report = report
	sim._add_log("OV_LOG_WIN" if won else "OV_LOG_LOSE", {"overlord": sim.overlord_name, "n": enemies_down, "dead": deaths.size()})
	return report


static func _apply_win(sim: RefCounted, kind: String, enemies_down: int, lines: Array) -> void:
	var win: Dictionary = cfg(sim).war.win
	sim.stones += enemies_down * int(win.loot_per_enemy)
	for d in sim.disciples:
		d.mood = clampf(d.mood + float(win.mood_all), 0.0, 100.0)
	if kind == "independence":
		_become_free(sim)
		for d in sim.disciples:
			d.mood = clampf(d.mood + float(win.independence_mood), 0.0, 100.0)
			d.loyalty = clampf(d.loyalty + float(win.independence_loyalty), 0.0, 100.0)
		sim.add_fortune(float(win.independence_fortune))
		lines.append(_line(sim, "victory_independence", {"overlord": sim.overlord_name}))
	else:
		sim.displeasure = float(win.displeasure)
		lines.append(_line(sim, "victory_punish", {"overlord": sim.overlord_name, "n": enemies_down, "s": enemies_down * int(win.loot_per_enemy)}))


static func _apply_lose(sim: RefCounted, kind: String, lines: Array) -> void:
	var lose: Dictionary = cfg(sim).war.lose
	var taken: int = int(maxi(sim.stones, 0) * float(lose.stones_ratio))
	sim.stones -= taken
	for p in lose.stock_items:
		sim.stock[p] = float(sim.stock.get(p, 0.0)) * (1.0 - float(lose.stock_ratio))
	sim.tribute_debt = 0
	sim.tribute_withheld = false
	sim.tribute_now += int(lose.tribute_add)
	sim.displeasure = float(lose.displeasure)
	for d in sim.disciples:
		d.mood = clampf(d.mood + float(lose.mood_all), 0.0, 100.0)
	if kind == "independence":
		var ind: Dictionary = cfg(sim).independence
		sim.tribute_now = int(round(sim.tribute_now * float(ind.lose_tribute_mult)))
		sim.displeasure = float(ind.lose_displeasure)
		sim.independence_retry_day = sim.total_days + int(ind.retry_cooldown_days)
	lines.append(_line(sim, "defeat", {"overlord": sim.overlord_name, "s": taken}))


## 掌門戰敗緩衝：依權重抽一種。被俘會跳「贖回掌門」事件卡。
static func _defeat_buffer(sim: RefCounted, lines: Array) -> String:
	var db: Dictionary = cfg(sim).defeat_buffer
	var weights: Dictionary = db.weights
	var total := 0.0
	for k in weights:
		total += float(weights[k])
	var roll: float = sim.rng.randf() * total
	var pick := "injured"
	for k in weights:
		roll -= float(weights[k])
		if roll <= 0.0:
			pick = String(k)
			break
	var m: Disciple = sim.master
	match pick:
		"injured":
			m.injured_days = maxi(m.injured_days, int(db.injured_days))
			lines.append(_line(sim, "buffer_injured", {}))
		"captured":
			var r: Dictionary = db.ransom
			sim.ransom_due = maxi(int(r.min), sim.tribute_now * int(r.tribute_months))
			m.injured_days = maxi(m.injured_days, int(db.captured_injury_days))
			lines.append(_line(sim, "buffer_captured", {"overlord": sim.overlord_name}))
			sim.trigger_card("master_captured")
		"rescued":
			var best: Disciple = null
			for d in sim.disciples:
				if best == null or d.loyalty > best.loyalty:
					best = d
			m.injured_days = maxi(m.injured_days, int(db.rescued_master_days))
			if best == null:
				lines.append(_line(sim, "buffer_injured", {}))
				return "injured"
			if sim.rng.randf() < float(db.rescuer_death_chance):
				lines.append(_line(sim, "buffer_rescued_dead", {"name": best.name}))
				sim._add_log("OV_LOG_DEATH", {"name": best.name})
				sim.last_war_rescuer_dead = best.name
				sim.remove_disciple(best)
			else:
				best.loyalty = clampf(best.loyalty + 10.0, 0.0, 100.0)
				lines.append(_line(sim, "buffer_rescued", {"name": best.name}))
		"realm_drop":
			m.realm = maxi(m.realm - 1, 1)
			m.cultivation = 0.0
			lines.append(_line(sim, "buffer_realm_drop", {}))
		"subjugated":
			sim.tribute_now = int(round(sim.tribute_now * float(db.subjugated_tribute_mult)))
			lines.append(_line(sim, "buffer_subjugated", {"overlord": sim.overlord_name}))
	return pick


## 忠誠高、還站著（或沒受重傷）的同門，替倒下的人擋刀。
static func _find_shield(sim: RefCounted, ours: Array, victim: Disciple, deaths: Array) -> Disciple:
	var w: Dictionary = cfg(sim).war
	for o in ours:
		var d: Disciple = o.d
		if o.m or d == victim or d.id in deaths or o.fled:
			continue
		if d.loyalty >= float(w.shield_min_loyalty) and (d.has_trait("loyal") or d.loyalty >= 90.0):
			return d
	return null


## 戰報一行：從 war.json 的句型池隨機挑一個 key。
static func _line(sim: RefCounted, kind: String, params: Dictionary) -> Dictionary:
	var pool: Array = sim.data.war.lines.get(kind, [])
	if pool.is_empty():
		return {"key": "WAR_" + kind.to_upper(), "params": params}
	return {"key": String(pool[sim.rng.randi_range(0, pool.size() - 1)]), "params": params}


static func _shuffle(sim: RefCounted, arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j: int = sim.rng.randi_range(0, i)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
