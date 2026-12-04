extends SceneTree
## godot --headless --path game --script res://tests/grievance_smoke.gd

var failures: Array[String] = []


func _init() -> void:
	_test_ledgers()
	_test_story()
	_test_elder()
	_test_opening_and_settlement()
	for failure in failures:
		printerr("FAIL: ", failure)
	if failures.is_empty():
		print("GRIEVANCE PASS")
	quit(0 if failures.is_empty() else 1)


func _require(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)


func _key(a: Disciple, b: Disciple) -> String:
	return "%d:%d" % [a.id, b.id]


func _provoke(sim: SectSim, a: Disciple, b: Disciple) -> void:
	for i in 3:
		sim.record_grievance(a.id, b.id, "foul", "injury:%d" % i)
	sim.record_grievance(a.id, b.id, "unfair_punishment", "punishment:1")


func _test_ledgers() -> void:
	var sim := SectSim.new(420, 3)
	var a: Disciple = sim.disciples[0]
	var b: Disciple = sim.disciples[1]
	_require(sim.record_grievance(a.id, b.id, "brawl", "brawl:1"), "first issue")
	_require(not sim.record_grievance(a.id, b.id, "brawl", "brawl:1"), "no duplicate issue")
	var mild_key := _key(a, b)
	var initial := int(sim.disciple_grievances[mild_key].score)
	_require(not sim.disciple_grievances.has(_key(b, a)), "asymmetric ledger")
	sim.total_days = 7
	GrievanceRules.tick(sim, [])
	_require(int(sim.disciple_grievances[mild_key].score) == initial - 3, "minor decay after seven days")
	sim.total_days = 14
	GrievanceRules.tick(sim, [])
	_require(int(sim.disciple_grievances.get(mild_key, {}).get("score", 0)) == maxi(0, initial - 6), "weekly decay increments")
	_require(not sim.record_grievance(a.id, b.id, "brawl", "brawl:1"), "a decayed issue cannot be counted again")
	sim.record_grievance(b.id, a.id, "foul", "injury:1")
	var heavy := _key(b, a)
	var heavy_score := int(sim.disciple_grievances[heavy].score)
	sim.total_days = 40
	GrievanceRules.tick(sim, [])
	_require(int(sim.disciple_grievances[heavy].score) == heavy_score, "major grievances persist")
	var legacy := sim.to_save()
	for k in ["disciple_grievances", "grievance_incidents", "grievance_pair_orders", "pending_grievance_alert", "pending_private_duel"]:
		legacy.erase(k)
	var restored := SectSim.new(0, 1)
	_require(restored.load_save(legacy) and restored.disciple_grievances.is_empty(), "older saves load as empty ledger")


func _test_story() -> void:
	var sim := SectSim.new(421, 3)
	var a: Disciple = sim.disciples[0]
	var b: Disciple = sim.disciples[1]
	a.weapon_inventory.assign(["iron_saber"])
	a.weapon_id = "iron_saber"
	var source: Dictionary = sim.data.stories.events.grievance_weapon
	_require(source.options[0].has("text"), "UI card has standard text key")
	sim.last_card_day = 105 - posmod(a.id + b.id, 5)
	sim.pending_card = {"id": "grievance_weapon", "target": a.id, "other": b.id}
	sim.resolve_card(1)
	_require(a.weapon_id.is_empty() and not a.weapon_inventory.has("iron_saber"), "plausible true case takes the missing item")
	_require(not sim.grievance_action_ok(a.id, b.id, "compensate"), "cannot compensate on unverified lead")
	_require(sim.intervene_grievance(a.id, b.id, "investigate"), "investigate authentic lead")
	_require(sim.intervene_grievance(a.id, b.id, "compensate") and a.weapon_id == "iron_saber", "returns proven missing weapon")
	sim.total_days = 110
	sim.last_card_day = 114 - posmod(a.id + b.id, 5)
	sim.pending_card = {"id": "grievance_weapon", "target": a.id, "other": b.id}
	sim.resolve_card(2)
	_require(a.weapon_id == "iron_saber", "false rumor does not delete a weapon")
	_require(int(sim.disciple_grievances.get(_key(b, a), {}).get("score", 0)) >= 10, "unverified public blame creates reverse grievance")
	_require(sim.intervene_grievance(a.id, b.id, "investigate"), "investigation clears false rumor")
	_require(int(sim.disciple_grievances.get(_key(a, b), {}).get("score", 0)) < 12, "false rumor investigation eases suspicion")
	var fair := SectSim.new(423, 2)
	var d := fair.start_duel(fair.disciples[0].id, fair.disciples[1].id, "spar")
	for f in d.fighters:
		f.foul_prone = false
	d.run_to_end()
	fair.finish_duel(d)
	_require(fair.disciple_grievances.is_empty(), "fair martial loss adds nothing")


func _test_elder() -> void:
	var sim := SectSim.new(422, 4)
	var a: Disciple = sim.disciples[0]
	var b: Disciple = sim.disciples[1]
	var elder: Disciple = sim.disciples[2]
	sim.appoint_enforcer(elder.id)
	elder.activity = "work"
	a.loyalty = 85
	b.loyalty = 85
	sim.record_grievance(a.id, b.id, "foul", "injury:1")
	sim.record_grievance(a.id, b.id, "foul", "injury:2")
	sim.record_grievance(a.id, b.id, "brawl", "brawl:1")
	var key := _key(a, b)
	var score := int(sim.disciple_grievances[key].score)
	for i in 30:
		if posmod(i * 631 + a.id * 89 + b.id * 419 + elder.id * 223, 1000) >= 800:
			sim.total_days = i
			break
	GrievanceRules.tick(sim, [])
	_require(int(sim.disciple_grievances[key].score) > score and a.loyalty < 85, "poor mediation may add grievance and reduce trust")
	var after := int(sim.disciple_grievances[key].score)
	sim.total_days += 3
	GrievanceRules.tick(sim, [])
	_require(int(sim.disciple_grievances[key].score) == after, "elder cooldown covers same pair")


func _test_opening_and_settlement() -> void:
	var sim := SectSim.new(425, 3)
	var a: Disciple = sim.disciples[0]
	var b: Disciple = sim.disciples[1]
	var c: Disciple = sim.disciples[2]
	a.realm = 2
	b.realm = 4
	a.alignment = -60
	a.location = "plaza"
	b.location = "plaza"
	c.location = "gate"
	sim.total_days = 20
	_provoke(sim, a, b)
	GrievanceRules.tick(sim, [])
	_require(not sim.pending_grievance_alert.is_empty() and bool(sim.pending_grievance_alert.get("high", false)), "85 queues actionable high warning")
	_require(sim.pending_private_duel.is_empty(), "no instant combat on warning day")
	sim.dismiss_grievance_alert()
	GrievanceRules.tick(sim, [])
	_require(sim.pending_private_duel.is_empty(), "dismissal cannot skip minimum day")
	sim.total_days = 21
	GrievanceRules.tick(sim, [])
	_require(not sim.pending_private_duel.is_empty(), "next-day unwitnessed meeting can start private encounter")
	if sim.pending_private_duel.is_empty():
		return
	_require(sim.intervene_grievance(a.id, b.id, "separate") and sim.pending_private_duel.is_empty(), "master may separate before private duel starts")
	sim.total_days = 22
	GrievanceRules.tick(sim, [])
	_require(sim.pending_private_duel.is_empty(), "separation prevents the meeting without reducing grief")
	sim.stock.artifact = 1
	_require(sim.intervene_grievance(a.id, b.id, "ward") and b.private_ward and float(sim.stock.artifact) == 0.0, "ward is equipped once from existing artifact stock")
	sim.total_days = 30
	a.location = "plaza"
	b.location = "plaza"
	GrievanceRules.tick(sim, [])
	var duel := sim.start_private_duel()
	_require(duel != null, "encounter can resume after separation ends")
	if duel == null:
		return
	_require(bool(duel.opening.blocked) and not b.private_ward and float(duel.opening.mp_loss) == 0.0, "protective artifact nullifies one opening")
	_require(not sim.intervene_grievance(a.id, b.id, "separate") and duel.master_stop().is_empty(), "no intervention after start")
	var restored := SectSim.new(0, 1)
	_require(restored.load_save(sim.to_save()), "pending started duel can be saved")
	var replay := restored.start_private_duel()
	if replay == null:
		failures.append("saved duel may not be replayed")
		return
	_require(replay.seed_identity == duel.seed_identity and replay.opening == duel.opening, "save/load does not reroll encounter")
	var result := replay.run_to_end(true)
	_require(result.get("outcome", "") == "ko" and replay.paused_for.is_empty(), "private duel is real combat with no surrender or mercy")
	var settled := restored.finish_duel(replay)
	var dead := int(settled.dead)
	_require(dead >= 0 and restored.get_disciple(dead) == null and restored.disciples.size() == 2, "loser removed on settlement")
	_require(int(restored.finish_duel(replay).dead) == -1 and restored.disciples.size() == 2, "private death settles exactly once")

	for approach in ["ambush", "spirit_rot"]:
		for seed_value in 12:
			var cap_duel := DuelSim.new(sim.duel_fighter(a, 0), sim.duel_fighter(b, 0), "private", seed_value, sim.data)
			cap_duel.apply_private_opening(approach, 1, false, false)
			var target: Dictionary = cap_duel.fighters[1]
			var opening := cap_duel.opening
			_require(float(opening.hp_loss) <= float(target.max_hp) * 0.2 and float(opening.mp_loss) <= float(target.max_mp) * 0.3, "opening caps")
			_require((float(opening.hp_loss) == 0.0 or float(opening.mp_loss) == 0.0) and float(target.hp) >= 1.0, "no stacking or instant death")
	var defender := DuelSim.new(sim.duel_fighter(a, 0), sim.duel_fighter(b, 0), "private", 5, sim.data)
	defender.apply_private_opening("ambush", 100, true, true)
	_require(bool(defender.opening.blocked) and not bool(defender.opening.ward_spent), "matching defense preserves unused ward")
