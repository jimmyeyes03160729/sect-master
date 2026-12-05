class_name StarRules
extends RefCounted
## 宗門升星（GDD「修煉境界與宗門升星」第 2 階段版本）。
## 靜態函式，狀態是 SectSim 的 star 與 star_visit_day，數值在 data/stars.json。


static func cfg(sim: RefCounted) -> Dictionary:
	return sim.data.stars


## 下一個星級的設定；已經是最高星（資料裡沒有下一級）回傳空字典。
static func next_level(sim: RefCounted) -> Dictionary:
	return cfg(sim).levels.get(str(int(sim.star) + 1), {})


## 逐條檢查升星條件：[{key, params, ok}]，畫面照順序列出打勾或打叉。
static func checklist(sim: RefCounted) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var lv := next_level(sim)
	if lv.is_empty():
		return out
	var n: Dictionary = lv.need
	if n.has("master_realm"):
		out.append({"key": "STAR_NEED_MASTER", "params": {"realm": "UI_REALM_FOUNDATION" if int(n.master_realm) > int(sim.data.economy.cultivation.max_qi_layer) else "UI_REALM_QI", "n": int(n.master_realm)},
			"ok": sim.master.realm >= int(n.master_realm)})
	if n.has("disciples"):
		out.append({"key": "STAR_NEED_DISCIPLES", "params": {"n": int(n.disciples), "have": sim.disciples.size()},
			"ok": sim.disciples.size() >= int(n.disciples)})
	if n.has("skilled"):
		var c := 0
		for d in sim.disciples:
			if d.realm >= int(n.skilled_realm):
				c += 1
		out.append({"key": "STAR_NEED_SKILLED", "params": {"n": int(n.skilled), "lv": int(n.skilled_realm), "have": c},
			"ok": c >= int(n.skilled)})
	for btype in n.get("buildings", {}):
		var need_lv := int(n.buildings[btype])
		var have: int = sim.max_building_level(String(btype))
		out.append({"key": "STAR_NEED_BUILDING", "params": {"b": sim.data.map.locations[btype].name_key, "lv": need_lv, "have": maxi(have, 0)},
			"ok": have >= need_lv})
	if n.get("independent", false):
		out.append({"key": "STAR_NEED_FREE", "params": {"overlord": sim.overlord_name}, "ok": not sim.vassal})
	if n.has("stones"):
		out.append({"key": "STAR_NEED_STONES", "params": {"n": int(n.stones)}, "ok": sim.stones >= int(n.stones)})
	return out


## 可以升星回傳 ""，不行回傳原因 key（STAR_MAX：已是最高星；STAR_NOT_READY：條件沒滿）。
static func block_reason(sim: RefCounted) -> String:
	if next_level(sim).is_empty():
		return "STAR_MAX"
	for c in checklist(sim):
		if not c.ok:
			return "STAR_NOT_READY"
	return ""


## 升星：付大典費用、星級 +1、排鄰宗來訪、跳升星大典事件卡。
static func promote(sim: RefCounted) -> bool:
	if block_reason(sim) != "":
		return false
	var lv := next_level(sim)
	sim.stones -= int(lv.need.get("stones", 0))
	sim.star += 1
	var v: Array = lv.get("visit_days", [])
	if v.size() == 2:
		sim.star_visit_day = sim.total_days + sim.rng.randi_range(int(v[0]), int(v[1]))
	sim._add_log("LOG_STAR_UP", {"star": sim.star})
	if sim.pending_card.is_empty():
		sim.trigger_card("star_ceremony")
	return true


## 每天：到了鄰宗來訪的日子就跳道賀卡（有別的卡在等就隔天再試）。
static func day(sim: RefCounted) -> void:
	if sim.star_visit_day > 0 and sim.total_days >= sim.star_visit_day and sim.pending_card.is_empty():
		sim.star_visit_day = -1
		sim.trigger_card("star_visitors")


## 目前星級各項解鎖累加（1 星以下沒有）。
static func unlock(sim: RefCounted, key: String) -> float:
	var total := 0.0
	for s in range(2, int(sim.star) + 1):
		total += float(cfg(sim).levels.get(str(s), {}).get("unlock", {}).get(key, 0))
	return total


## 目前星級的建築最高等級。
static func max_building_level(sim: RefCounted) -> int:
	var m := int(cfg(sim).base_max_building_level)
	for s in range(2, int(sim.star) + 1):
		m = maxi(m, int(cfg(sim).levels.get(str(s), {}).get("unlock", {}).get("max_building_level", m)))
	return mini(m, int(sim.data.buildings.max_level))


## 蓋到第 lv 級要幾星（給畫面顯示「要先升到 N 星」）。
static func star_for_building_level(sim: RefCounted, lv: int) -> int:
	if lv <= int(cfg(sim).base_max_building_level):
		return 1
	var keys: Array = cfg(sim).levels.keys()
	keys.sort_custom(func(a, b): return int(a) < int(b))
	for k in keys:
		if int(cfg(sim).levels[k].get("unlock", {}).get("max_building_level", 0)) >= lv:
			return int(k)
	return int(sim.star) + 1
