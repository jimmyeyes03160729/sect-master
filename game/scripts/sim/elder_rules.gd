class_name ElderRules
extends RefCounted
## 工務、傳功、外務長老（執法長老另在 SectSim：enforcer_id）。
## 規則見 GDD「長老」；數值在 data/elders.json。狀態只有 SectSim.elders（職位 → 弟子 id，在 SAVE_FIELDS）。
## 一位弟子同時只能擔任一個長老職位（含執法長老）。


static func cfg(sim: RefCounted) -> Dictionary:
	return sim.data.elders


static func posts(sim: RefCounted) -> Array:
	return GameData.entries(cfg(sim).posts)


## 這個職位的長老（沒有任命回傳 null）。
static func holder(sim: RefCounted, post: String) -> Disciple:
	return sim.get_disciple(int(sim.elders.get(post, -1)))


## 這位弟子擔任哪個長老職位（工務／傳功／外務；執法長老回傳 "enforcer"；都不是回傳 ""）。
static func post_of(sim: RefCounted, d: Disciple) -> String:
	if d == null:
		return ""
	if d.id == sim.enforcer_id:
		return "enforcer"
	for p in sim.elders:
		if int(sim.elders[p]) == d.id:
			return String(p)
	return ""


## 任命；同一個人再按一次就卸任。原本這個職位的人、以及這個人原本的長老職位都會卸下，改回雜役。
static func appoint(sim: RefCounted, post: String, disciple_id: int) -> void:
	if not cfg(sim).posts.has(post):
		return
	var d: Disciple = sim.get_disciple(disciple_id)
	if d == null:
		return
	var old := holder(sim, post)
	if old == d:
		dismiss(sim, d)
		return
	if old != null:
		dismiss(sim, old)
	dismiss(sim, d)  # 他原本的長老職位（含執法長老）
	sim.elders[post] = d.id
	d.job = String(cfg(sim).posts[post].job)
	sim._add_log("LOG_ELDER_APPOINT", {"name": d.name}, {"post": cfg(sim).posts[post].name_key})


## 卸下這位弟子的長老職位（任何一種），改回雜役。
static func dismiss(sim: RefCounted, d: Disciple) -> void:
	if d == null:
		return
	if d.id == sim.enforcer_id:
		sim.appoint_enforcer(d.id)  # 再按一次＝卸任
		return
	for p in sim.elders.keys():
		if int(sim.elders[p]) == d.id:
			sim.elders.erase(p)
			d.job = "chores"
			sim._add_log("LOG_ELDER_DISMISS", {"name": d.name}, {"post": cfg(sim).posts[p].name_key})


## 弟子被除名、改派一般職司時呼叫：只清掉紀錄，不寫日誌。
static func forget(sim: RefCounted, d: Disciple) -> void:
	for p in sim.elders.keys():
		if int(sim.elders[p]) == d.id:
			sim.elders.erase(p)


static func style(sim: RefCounted, d: Disciple) -> String:
	var c := cfg(sim)
	for s in c.style_priority:
		for t in c.styles[s].traits:
			if d.has_trait(t):
				return String(s)
	return "normal"


## 長老能力倍率（不含作風）：境界、悟性、相關技藝。
static func ability(sim: RefCounted, post: String, d: Disciple) -> float:
	var q: Dictionary = cfg(sim).quality
	var best := 0.0
	for sk in cfg(sim).posts[post].skills:
		best = maxf(best, d.skill(String(sk)))
	var v := float(q.base) + d.realm * float(q.per_realm) + d.comprehension * float(q.per_comprehension) + best * float(q.per_skill)
	return clampf(v, float(q.min), float(q.max))


## 這個職位目前的效果倍率：沒人、不在宗門、受傷或受罰時是 0。
static func power(sim: RefCounted, post: String) -> float:
	var d := holder(sim, post)
	if d == null or d.is_away() or d.injured_days > 0 or d.punish_days > 0:
		return 0.0
	return ability(sim, post, d) * float(cfg(sim).styles[style(sim, d)].mult)


## 某項效果的實際數值（elders.json 該職位的值 × 效果倍率）。
static func effect(sim: RefCounted, post: String, key: String) -> float:
	var p := power(sim, post)
	if p <= 0.0:
		return 0.0
	return float(cfg(sim)[post].get(key, 0.0)) * p


## 有沒有在崗位上（給「多派一名雜役」這種不吃倍率的效果用）。
static func on_duty(sim: RefCounted, post: String) -> bool:
	return power(sim, post) > 0.0


## 貪財的長老揩油：回傳被私吞的靈石（0 表示這次沒有）。
static func skim(sim: RefCounted, post: String, amount: int) -> int:
	var d := holder(sim, post)
	if d == null or not on_duty(sim, post) or style(sim, d) != "greedy" or amount <= 0:
		return 0
	var c: Dictionary = cfg(sim)[post]
	if sim.rng.randf() >= float(c.get("skim_chance", 0.0)):
		return 0
	var n := maxi(int(round(amount * float(c.get("skim_ratio", 0.0)))), 1)
	d.mood = clampf(d.mood + 3.0, 0.0, 100.0)
	sim._add_log("LOG_ELDER_SKIM", {"name": d.name, "s": n}, {"post": cfg(sim).posts[post].name_key})
	return n
