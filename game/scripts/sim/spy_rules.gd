class_name SpyRules
extends RefCounted
## 臥底（GDD「長老」一節後的臥底段落）：上級宗門或黑道派人混進宗門。
## 靜態函式，狀態放在 Disciple 的 spy／spy_known／spy_turned／spy_suspicion，數值在 data/spies.json。
## 模擬層：不碰畫面，只寫日誌與觸發事件卡。


static func cfg(sim: RefCounted) -> Dictionary:
	return sim.data.spies


## 產生候選人時擲骰：回傳 "overlord"、"gang" 或 ""。
static func roll_faction(sim: RefCounted, source: String) -> String:
	var c := cfg(sim)
	var chance := float(c.recruit_chance.get(source, 0.0))
	if chance <= 0.0 or sim.rng.randf() >= chance:
		return ""
	var w: Dictionary = c.faction_weight
	var wo := 0.0
	if sim.vassal:
		wo = float(w.overlord_base) + float(sim.displeasure) * float(w.overlord_per_displeasure)
	var wg := float(sim.grudge) * float(w.gang_per_grudge)
	if source == "envoy":
		return "overlord" if sim.vassal else ""  # 上級送來的交流弟子只會是上級的人
	if wo + wg <= 0.0:
		return ""
	return "overlord" if sim.rng.randf() * (wo + wg) < wo else "gang"


## 已識破、還沒處置（等事件卡）的臥底。
static func exposed_pending(sim: RefCounted) -> Disciple:
	for d in sim.disciples:
		if d.spy != "" and d.spy_known and not d.spy_turned and not d.is_away():
			return d
	return null


## 月結：沒被識破的臥底動手；策反的臥底反過來幫忙；檢查有沒有人被識破。
static func month(sim: RefCounted, events: Array[Dictionary]) -> void:
	var m: Dictionary = cfg(sim).month
	for d in sim.disciples.duplicate():
		if d.spy == "" or d.is_away():
			continue
		if d.spy_turned:
			_help(sim, d, m, events)
			continue
		if d.spy_known:
			continue
		if sim.rng.randf() < float(m.act_chance):
			_sabotage(sim, d, m, events)
		_detect(sim, d, events)
	if sim.pending_card.is_empty() and exposed_pending(sim) != null:
		sim.trigger_card("spy_caught")


static func _pick(sim: RefCounted, table: Dictionary) -> String:
	var total := 0.0
	for k in table:
		total += float(table[k])
	var r: float = sim.rng.randf() * total
	for k in table:
		r -= float(table[k])
		if r <= 0.0:
			return String(k)
	return String(table.keys()[0])


static func _sabotage(sim: RefCounted, d: Disciple, m: Dictionary, events: Array[Dictionary]) -> void:
	var act := _pick(sim, m[d.spy])
	if act == "sabotage" and sim.construction.is_empty():
		act = "steal"
	d.spy_suspicion += 1
	match act:
		"leak":
			var n := float(m.leak_displeasure)
			OverlordRules.add_displeasure(sim, n)
			events.append(sim._add_log("LOG_SPY_LEAK", {"overlord": sim.overlord_name, "n": int(n)}))
		"steal":
			var s := clampi(int(maxi(sim.stones, 0) * float(m.steal_ratio)), int(m.steal_min), int(m.steal_max))
			s = mini(s, maxi(sim.stones, 0))
			if s <= 0:
				return
			sim.stones -= s
			events.append(sim._add_log("LOG_SPY_STEAL", {"n": s}))
		"stock":
			var best := ""
			for p in sim.stock:
				if float(sim.stock[p]) >= 1.0 and (best == "" or float(sim.stock[p]) > float(sim.stock[best])):
					best = String(p)
			if best == "":
				return
			var n := maxi(int(float(sim.stock[best]) * float(m.stock_ratio)), 1)
			sim.stock[best] = float(sim.stock[best]) - n
			events.append(sim._add_log("LOG_SPY_STOCK", {"n": n}, {"item": "PRODUCT_" + best.to_upper()}))
		"sabotage":
			sim.construction.done = maxf(float(sim.construction.done) - float(sim.construction.need) * float(m.sabotage_ratio), 0.0)
			events.append(sim._add_log("LOG_SPY_SABOTAGE", {}))


static func _help(sim: RefCounted, d: Disciple, m: Dictionary, events: Array[Dictionary]) -> void:
	if d.spy == "overlord" and sim.vassal:
		OverlordRules.add_displeasure(sim, float(m.turned_displeasure))
		events.append(sim._add_log("LOG_SPY_HELP_OV", {"name": d.name, "overlord": sim.overlord_name}))
	elif d.spy == "gang" and sim.grudge > 0 and sim.rng.randf() < float(m.turned_grudge_chance):
		sim.grudge -= 1
		events.append(sim._add_log("LOG_SPY_HELP_GANG", {"name": d.name}))


## 識破機率：基本＋累積嫌疑＋執法長老＋外務長老；忠誠很高的會自己招認。
static func detect_chance(sim: RefCounted, d: Disciple) -> float:
	var c: Dictionary = cfg(sim).detect
	var p := float(c.base) + d.spy_suspicion * float(c.per_suspicion)
	var e: Disciple = sim.enforcer()
	if e != null and not e.is_away() and e.injured_days <= 0 and e != d:
		p += float(c.enforcer)
	p += float(c.envoy) * ElderRules.power(sim, "envoy")
	return minf(p, float(c.max))


static func _detect(sim: RefCounted, d: Disciple, events: Array[Dictionary]) -> void:
	var c: Dictionary = cfg(sim).detect
	if d.loyalty >= float(c.confess_loyalty) and sim.rng.randf() < float(c.confess_chance):
		d.spy_known = true
		events.append(sim._add_log("LOG_SPY_CONFESS", {"name": d.name}))
		return
	if sim.rng.randf() < detect_chance(sim, d):
		d.spy_known = true
		events.append(sim._add_log("LOG_SPY_FOUND", {"name": d.name}, {"side": side_key(d)}))


static func side_key(d: Disciple) -> String:
	return "SPY_SIDE_OVERLORD" if d.spy == "overlord" else "SPY_SIDE_GANG"


## 事件卡「抓到臥底」的處置（effects 的 "spy" 值）。
static func handle(sim: RefCounted, d: Disciple, action: String) -> void:
	if d == null or d.spy == "":
		return
	var h: Dictionary = cfg(sim).handle
	match action:
		"expel":
			if d.spy == "overlord":
				OverlordRules.add_displeasure(sim, float(h.expel_displeasure))
			sim._add_log("LOG_SPY_EXPEL", {"name": d.name})
			sim.remove_disciple(d)
		"turn":
			d.spy_turned = true
			d.loyalty = clampf(d.loyalty + 20.0, 0.0, 100.0)
			sim._add_log("LOG_SPY_TURNED", {"name": d.name})
		"flee":
			var s := mini(int(maxi(sim.stones, 0) * float(h.flee_stones_ratio)), int(h.flee_stones_max))
			sim.stones -= s
			sim._add_log("LOG_SPY_FLED", {"name": d.name, "n": s})
			sim.remove_disciple(d)
		"harsh":
			if d.spy == "overlord":
				OverlordRules.add_displeasure(sim, float(h.harsh_displeasure))
			sim._add_log("LOG_SPY_HARSH", {"name": d.name})
			sim.remove_disciple(d)
			for o in sim.disciples:
				o.deter_days = maxi(o.deter_days, int(h.harsh_deter))
				o.mood = clampf(o.mood + float(h.harsh_mood_all), 0.0, 100.0)
				o.alignment = clampi(o.alignment + int(h.harsh_align_all), -100, 100)
