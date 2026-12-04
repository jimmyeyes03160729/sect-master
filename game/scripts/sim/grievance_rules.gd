class_name GrievanceRules
extends RefCounted
## Directional, save-backed grievances. Story truth stays in simulation, not visible rows.


static func _pair(from_id: int, to_id: int) -> String:
	return "%d:%d" % [from_id, to_id]


static func _order(a: int, b: int) -> String:
	return _pair(mini(a, b), maxi(a, b))


static func _cfg(sim: RefCounted) -> Dictionary:
	return sim.data.grievances


static func _entry(sim: RefCounted, from_id: int, to_id: int) -> Dictionary:
	return sim.disciple_grievances.get(_pair(from_id, to_id), {})


static func _pair_state(sim: RefCounted, a: int, b: int) -> Dictionary:
	var key := _order(a, b)
	if not sim.grievance_pair_orders.has(key):
		sim.grievance_pair_orders[key] = {}
	return sim.grievance_pair_orders[key]


static func _write(sim: RefCounted, key: String, row: Dictionary) -> void:
	if int(row.score) <= 0:
		sim.disciple_grievances.erase(key)
		return
	sim.disciple_grievances[key] = row


static func _clue(row: Dictionary) -> Dictionary:
	var causes: Array = row.get("causes", [])
	for n in range(causes.size() - 1, -1, -1):
		if not causes[n].get("resolved", false):
			return causes[n]
	return {}


static func _repairable(row: Dictionary, require_verified: bool) -> Dictionary:
	var causes: Array = row.get("causes", [])
	for n in range(causes.size() - 1, -1, -1):
		var c: Dictionary = causes[n]
		if c.get("resolved", false):
			continue
		if not require_verified and not c.get("verified", false):
			return c
		if require_verified and c.get("verified", false) and c.get("truth", "") == "true":
			return c
	return {}


static func _has_major(row: Dictionary) -> bool:
	for c in row.get("causes", []):
		if bool(c.get("major", false)) and not bool(c.get("resolved", false)):
			return true
	return false


static func record(sim: RefCounted, from_id: int, to_id: int, cause: String, incident: String, details: Dictionary = {}) -> bool:
	var a: Disciple = sim.get_disciple(from_id)
	var b: Disciple = sim.get_disciple(to_id)
	var cfg := _cfg(sim)
	if a == null or b == null or a == b or incident.is_empty() or not cfg.causes.has(cause):
		return false
	var key := _pair(from_id, to_id)
	var incident_key := key + ":" + incident
	if sim.grievance_incidents.has(incident_key):
		return false
	sim.grievance_incidents[incident_key] = true
	var now: int = sim.total_days
	var row: Dictionary = sim.disciple_grievances.get(key, {
		"from": from_id, "to": to_id, "score": 0, "causes": [], "stages": 0,
		"last_conflict": now, "last_decay": now, "high_day": -1, "high_warning_day": -1
	})
	var c: Dictionary = cfg.causes[cause].duplicate(true)
	c.merge(details, true)
	c["kind"] = cause
	c["day"] = now
	c["resolved"] = false
	var bonus := 1 if a.has_trait("brawler") else (-1 if a.has_trait("timid") else 0)
	if cause == "elder_failure" or cause == "unfair_punishment":
		bonus = 0
	row.causes.append(c)
	row.score = clampi(int(row.score) + int(c.amount) + bonus, 0, 100)
	row.last_conflict = now
	row.last_decay = now
	if int(row.score) >= int(cfg.thresholds.private) and int(row.high_day) < 0:
		row.high_day = now
	_write(sim, key, row)
	return true


static func _delta(sim: RefCounted, row: Dictionary, delta: int) -> void:
	var thresholds: Dictionary = _cfg(sim).thresholds
	row.score = clampi(int(row.score) + delta, 0, 100)
	if int(row.score) < int(thresholds.private):
		row.high_day = -1
		row.high_warning_day = -1
	if int(row.score) < int(thresholds.warning):
		row.stages = mini(int(row.stages), 2)
	if int(row.score) < int(thresholds.complaint):
		row.stages = mini(int(row.stages), 1)
	if int(row.score) < int(thresholds.cold):
		row.stages = 0
	_write(sim, _pair(int(row.from), int(row.to)), row)


static func _rows_less(a: Dictionary, b: Dictionary) -> bool:
	return int(a.score) > int(b.score)


static func _visible(sim: RefCounted, row: Dictionary) -> Dictionary:
	var score := int(row.score)
	var thresholds: Dictionary = _cfg(sim).thresholds
	var key := "GR_RISK_COLD"
	if score >= int(thresholds.private):
		key = "GR_RISK_PRIVATE"
	elif score >= int(thresholds.warning):
		key = "GR_RISK_WARNING"
	elif score >= int(thresholds.complaint):
		key = "GR_RISK_COMPLAINT"
	var order: Dictionary = sim.grievance_pair_orders.get(_order(int(row.from), int(row.to)), {})
	return {"from": int(row.from), "to": int(row.to), "score": score, "risk_key": key,
		"clue_key": String(_clue(row).get("clue", "GR_CLUE_UNKNOWN")),
		"separated_days": maxi(0, int(order.get("until", 0)) - int(sim.total_days)),
		"high": score >= int(thresholds.private)}


static func rows(sim: RefCounted, id: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw: Dictionary in sim.disciple_grievances.values():
		if (id < 0 or id == int(raw.from) or id == int(raw.to)) and int(raw.score) >= int(_cfg(sim).thresholds.cold):
			out.append(_visible(sim, raw))
	out.sort_custom(_rows_less)
	return out


static func _actors(sim: RefCounted, row: Dictionary) -> Dictionary:
	var a: Disciple = sim.get_disciple(int(row.from))
	var b: Disciple = sim.get_disciple(int(row.to))
	return {"name": a.name if a != null else "", "other": b.name if b != null else ""}


static func card_cast(sim: RefCounted, kind: String) -> Dictionary:
	# Start with believable pairs: real quarrels, not random soup. This consumes no RNG from other cards.
	var candidates: Array = []
	for row: Dictionary in sim.disciple_grievances.values():
		var a: Disciple = sim.get_disciple(int(row.from))
		var b: Disciple = sim.get_disciple(int(row.to))
		if not _present(a) or not _present(b) or int(row.score) >= int(_cfg(sim).thresholds.private):
			continue
		if kind == "weapon" and a.weapon_id.is_empty():
			continue
		if kind == "rescue" and int(row.score) < int(_cfg(sim).thresholds.cold):
			continue
		candidates.append(row)
	if candidates.is_empty():
		return {}
	candidates.sort_custom(_rows_less)
	return {"target": int(candidates[0].from), "other": int(candidates[0].to)}


static func record_card(sim: RefCounted, opt: int) -> void:
	var card: Dictionary = sim.pending_card
	var id := String(card.get("id", ""))
	var a: Disciple = sim.get_disciple(int(card.get("target", -1)))
	var b: Disciple = sim.get_disciple(int(card.get("other", -1)))
	if a == null or b == null or a == b:
		return
	var incident := "%s:%d" % [id, sim.last_card_day]
	match id:
		"brawl":
			if opt == 2: # Joint chores and a reconciliation; do not manufacture a new grudge.
				for pair in [[a.id, b.id], [b.id, a.id]]:
					var existing := _entry(sim, pair[0], pair[1])
					if not existing.is_empty():
						_delta(sim, existing, -14)
			else:
				var cause := "unfair_punishment" if opt == 0 else "brawl"
				record(sim, a.id, b.id, cause, incident)
				record(sim, b.id, a.id, cause, incident)
		"grievance_credit":
			if record(sim, a.id, b.id, "credit", incident) and opt == 0:
				intervene(sim, a.id, b.id, "investigate")
				var row := _entry(sim, a.id, b.id)
				if not row.is_empty():
					var recovered := _repairable(row, true)
					if not recovered.is_empty() and recovered.get("kind", "") == "credit":
						recovered.resolved = true
					_delta(sim, row, -18)
			elif opt == 2:
				intervene(sim, a.id, b.id, "punish")
		"grievance_weapon":
			if a.weapon_id.is_empty() or not a.weapon_inventory.has(a.weapon_id):
				return
			var real := posmod(int(sim.last_card_day) + a.id + b.id, 5) < (4 if b.has_trait("greedy") else 2)
			var item := a.weapon_id
			if not record(sim, a.id, b.id, "weapon_loss" if real else "weapon_rumor", incident,
					{"weapon": item if real else ""}):
				return
			if real:
				a.weapon_inventory.erase(item)
				a.weapon_id = ""
			if opt == 0:
				intervene(sim, a.id, b.id, "investigate")
				if real:
					intervene(sim, a.id, b.id, "compensate")
			elif opt == 2:
				intervene(sim, a.id, b.id, "punish")
		"grievance_rescue":
			var row := _entry(sim, a.id, b.id)
			var token := _pair(a.id, b.id) + ":" + incident
			if opt != 0 or row.is_empty() or sim.grievance_incidents.has(token):
				return
			sim.grievance_incidents[token] = true
			_delta(sim, row, -24)

		"death_pact":
			if opt == 2:
				for pair in [[a, b], [b, a]]:
					var existing := _entry(sim, pair[0].id, pair[1].id)
					if not existing.is_empty():
						intervene(sim, pair[0].id, pair[1].id, "separate")


static func _present(d: Disciple) -> bool:
	return d != null and not d.is_away() and d.injured_days == 0 and d.punish_days == 0


static func _battle_pending(sim: RefCounted, a: int, b: int) -> bool:
	var p: Dictionary = sim.pending_private_duel
	return not p.is_empty() and _order(int(p.from), int(p.to)) == _order(a, b)


static func action_ok(sim: RefCounted, a: int, b: int, action: String) -> bool:
	var row := _entry(sim, a, b)
	if row.is_empty():
		return false
	if _battle_pending(sim, a, b) and (action != "separate" or sim.pending_private_duel.has("ward")):
		return false
	var source: Disciple = sim.get_disciple(a)
	var opponent: Disciple = sim.get_disciple(b)
	if source == null or opponent == null:
		return false
	var state: Dictionary = sim.grievance_pair_orders.get(_order(a, b), {})
	var markers: Dictionary = state.get("manual", {})
	var now: int = sim.total_days
	if now < int(markers.get(action, -1)):
		return false
	match action:
		"separate":
			return now >= int(state.get("until", 0))
		"investigate":
			return not _repairable(row, false).is_empty()
		"punish":
			return not _clue(row).is_empty()
		"compensate":
			var clue := _repairable(row, true)
			return not clue.is_empty() and (not String(clue.get("weapon", "")).is_empty() or int(sim.stones) >= int(_cfg(sim).compensation_stones))
		"ward":
			return not opponent.private_ward and float(sim.stock.get("artifact", 0.0)) >= 1.0
		_:
			return false


static func intervene(sim: RefCounted, a: int, b: int, action: String) -> bool:
	if not action_ok(sim, a, b, action):
		return false
	var row := _entry(sim, a, b)
	var state := _pair_state(sim, a, b)
	var cfg := _cfg(sim)
	var now: int = sim.total_days
	var source: Disciple = sim.get_disciple(a)
	var opponent: Disciple = sim.get_disciple(b)
	var params := _actors(sim, row)
	if not state.has("manual"):
		state.manual = {}
	state.manual[action] = now + int(cfg.manual_repeat_days)
	match action:
		"separate":
			state.until = now + int(cfg.separation_days)
			if _battle_pending(sim, a, b):
				sim.pending_private_duel = {}
			sim._add_log("LOG_GR_SEPARATE", params)
		"investigate":
			var c := _repairable(row, false)
			c.verified = true
			if c.truth == "false":
				c.resolved = true
				_delta(sim, row, -24)
				sim._add_log("LOG_GR_FALSE", params)
			else:
				c.clue = "GR_CLUE_PROVEN"
				sim._add_log("LOG_GR_PROVEN", params)
		"compensate":
			var c := _repairable(row, true)
			var item := String(c.get("weapon", ""))
			if not item.is_empty():
				if not source.weapon_inventory.has(item):
					source.weapon_inventory.append(item)
				if source.weapon_id.is_empty():
					source.weapon_id = item
				sim._add_log("LOG_GR_RETURNED", params, {"weapon": sim.weapon_data(item).name_key})
			else:
				sim.stones -= int(cfg.compensation_stones)
				sim._add_log("LOG_GR_COMPENSATED", params)
			c.resolved = true
			_delta(sim, row, -20 if item.is_empty() else -25)
		"punish":
			var c := _clue(row)
			if not bool(c.get("verified", false)) or String(c.get("truth", "")) == "false":
				record(sim, b, a, "unfair_punishment", "public:%d" % now)
				opponent.loyalty = maxf(0.0, opponent.loyalty - float(cfg.loyalty_loss))
				sim._add_log("LOG_GR_UNFAIR", params)
			else:
				_delta(sim, row, -10)
				sim._add_log("LOG_GR_PROPORTIONATE", params)
		"ward":
			sim.stock.artifact = maxf(0.0, float(sim.stock.artifact) - 1.0)
			opponent.private_ward = true
			sim._add_log("LOG_GR_WARD", params)
	return true


static func _same_pair(p: Dictionary, a: int, b: int) -> bool:
	return not p.is_empty() and _order(int(p.from), int(p.to)) == _order(a, b)


static func _apply_separation(sim: RefCounted, a: Disciple, b: Disciple, state: Dictionary) -> bool:
	if int(sim.total_days) >= int(state.get("until", 0)):
		return false
	if _present(a) and _present(b) and a.location == b.location:
		# An alternate station prevents the two models from gathering at one spot.
		var stations := ["plaza", "gate", "hall"]
		var choices: Array = stations.filter(func(s: String) -> bool: return s != a.location)
		a.location = String(choices[0])
	return true


static func _may_meet(sim: RefCounted, a: Disciple, b: Disciple) -> bool:
	if a.location != b.location or a.location.is_empty():
		return false
	var n := 0
	for d: Disciple in sim.disciples:
		if _present(d) and d.location == a.location:
			n += 1
	return n <= int(_cfg(sim).encounter_limit)


static func _elder(sim: RefCounted, row: Dictionary, a: Disciple, b: Disciple, state: Dictionary, events: Array[Dictionary]) -> void:
	var elder: Disciple = sim.enforcer()
	var cfg := _cfg(sim)
	var now: int = sim.total_days
	if not _present(elder) or not _present(a) or not _present(b) or elder == a or elder == b or elder.activity != "work":
		return
	if now < int(state.get("elder_cooldown", -1)):
		return
	if int(row.score) >= int(cfg.thresholds.private) and int(state.get("protected_high_day", -2)) != int(row.high_day):
		state.until = maxi(int(state.get("until", 0)), now + int(cfg.separation_days))
		state.elder_cooldown = now + int(cfg.mediation_days)
		state.protected_high_day = int(row.high_day)
		events.append(sim._add_log("LOG_GR_ELDER_SEPARATE", _actors(sim, row)))
		return
	if int(row.score) < int(cfg.thresholds.complaint) or minf(a.loyalty, b.loyalty) < float(cfg.elder_min_trust):
		return
	var c := _repairable(row, true)
	if c.is_empty():
		return
	state.elder_cooldown = now + int(cfg.mediation_days)
	var chance := float(cfg.elder_success_base)
	if sim.enforcer_style(elder) == "greedy":
		chance -= 0.22
	var roll := float(posmod(now * 631 + a.id * 89 + b.id * 419 + elder.id * 223, 1000)) / 1000.0
	if roll < chance:
		_delta(sim, row, -int(cfg.elder_success_relief))
		events.append(sim._add_log("LOG_GR_ELDER_OK", _actors(sim, row)))
	else:
		a.loyalty = maxf(0.0, a.loyalty - float(cfg.loyalty_loss))
		b.loyalty = maxf(0.0, b.loyalty - float(cfg.loyalty_loss))
		record(sim, a.id, b.id, "elder_failure", "elder:%d" % now)
		events.append(sim._add_log("LOG_GR_ELDER_FAIL", _actors(sim, row)))


static func tick(sim: RefCounted, events: Array[Dictionary]) -> void:
	var cfg := _cfg(sim)
	var now: int = sim.total_days
	var all: Array = sim.disciple_grievances.values()
	all.sort_custom(_rows_less)
	for row: Dictionary in all:
		var a: Disciple = sim.get_disciple(int(row.from))
		var b: Disciple = sim.get_disciple(int(row.to))
		if a == null or b == null:
			# Existing IDs are removed on death; this also repairs hand-edited/older saves.
			sim.disciple_grievances.erase(_pair(int(row.from), int(row.to)))
			continue
		var quiet := int(cfg.minor_decay.quiet_days)
		if not _has_major(row) and now - maxi(int(row.last_conflict), int(row.last_decay)) >= quiet:
			row.last_decay = now
			_delta(sim, row, -int(cfg.minor_decay.weekly_loss))
		var score := int(row.score)
		if score < int(cfg.thresholds.cold):
			continue
		if int(row.stages) < 1:
			row.stages = 1
			events.append(sim._add_log("LOG_GR_COLD", _actors(sim, row)))
		if score >= int(cfg.thresholds.complaint) and int(row.stages) < 2:
			row.stages = 2
			events.append(sim._add_log("LOG_GR_COMPLAINT", _actors(sim, row)))
		var urgent := score >= int(cfg.thresholds.private)
		if score >= int(cfg.thresholds.warning) and (int(row.stages) < 3 or (urgent and int(row.high_warning_day) < 0)) and sim.pending_grievance_alert.is_empty():
			row.stages = 3
			if urgent:
				row.high_warning_day = now
			sim.pending_grievance_alert = _visible(sim, row)
			events.append({"type": "grievance_alert"})
			events.append(sim._add_log("LOG_GR_WARNING", _actors(sim, row)))
		var state := _pair_state(sim, a.id, b.id)
		_elder(sim, row, a, b, state, events)
		if _apply_separation(sim, a, b, state):
			continue
		if int(row.score) < int(cfg.thresholds.private) or int(row.high_warning_day) < 0 or not sim.pending_private_duel.is_empty():
			continue
		var notice := maxi(int(row.high_day), int(row.high_warning_day))
		if now - notice < int(cfg.minimum_high_notice_days) or _same_pair(sim.pending_grievance_alert, a.id, b.id):
			continue
		if not _present(a) or not _present(b) or not sim.pending_card.is_empty() or not sim.pending_duel.is_empty() or sim._tournament_in_progress():
			continue
		if int(row.last_conflict) <= notice and not _may_meet(sim, a, b):
			continue
		var approach := "challenge"
		if a.realm < b.realm:
			approach = "spirit_rot" if a.alignment < -25 or a.has_trait("greedy") else "ambush"
		elif a.realm != b.realm and not a.has_trait("brawler"):
			approach = "ambush"
		sim.pending_private_duel = {"from": a.id, "to": b.id, "approach": approach, "seed": sim.rng.randi()}
		events.append({"type": "private_duel"})
		break


static func start_duel(sim: RefCounted) -> DuelSim:
	var p: Dictionary = sim.pending_private_duel
	if p.is_empty():
		return null
	var a: Disciple = sim.get_disciple(int(p.from))
	var b: Disciple = sim.get_disciple(int(p.to))
	if a == null or b == null or a == b:
		sim.pending_private_duel = {}
		return null
	var first := not p.has("ward")
	if first:
		p.ward = b.private_ward if p.approach != "challenge" else false
	var cfg: Dictionary = _cfg(sim).opening
	var duel := DuelSim.new(sim.duel_fighter(a, 0), sim.duel_fighter(b, 0), "private", int(p.seed), sim.data)
	var tech := String(cfg.rot_defense) if p.approach == "spirit_rot" else String(cfg.ambush_defense)
	duel.apply_private_opening(String(p.approach), b.comprehension, bool(p.ward), b.tech_level(tech) >= int(cfg.defense_grade))
	if first:
		if bool(duel.opening.ward_spent):
			b.private_ward = false
		var actor := {"name": a.name, "other": b.name}
		sim._add_log("LOG_GR_PRIVATE_START", actor)
	return duel


static func begin_settlement(sim: RefCounted, duel: DuelSim) -> bool:
	var p: Dictionary = sim.pending_private_duel
	if p.is_empty() or duel.result.get("outcome", "") != "ko":
		return false
	if int(p.from) != int(duel.fighters[0].id) or int(p.to) != int(duel.fighters[1].id) or int(p.seed) != duel.seed_identity:
		return false
	sim.pending_private_duel = {}
	return true


static func remove(sim: RefCounted, id: int) -> void:
	for key: String in sim.disciple_grievances.keys():
		var row: Dictionary = sim.disciple_grievances[key]
		if int(row.from) == id or int(row.to) == id:
			sim.disciple_grievances.erase(key)
	for key: String in sim.grievance_pair_orders.keys():
		if key.get_slice(":", 0).to_int() == id or key.get_slice(":", 1).to_int() == id:
			sim.grievance_pair_orders.erase(key)
	for prop in ["pending_grievance_alert", "pending_private_duel"]:
		var p: Dictionary = sim.get(prop)
		if not p.is_empty() and (int(p.from) == id or int(p.to) == id):
			sim.set(prop, {})
