extends SceneTree
## Run: godot --headless --path game -s res://tests/tournament_smoke.gd

var failures: Array[String] = []


func _check(result: bool, label: String) -> void:
	if not result:
		failures.append(label)


func _run_bracket(sim: SectSim) -> int:
	var bouts := 0
	while sim.tournament.get("status", "") == "active" and bouts < 3:
		var duel := sim.open_tournament_match()
		if duel == null:
			break
		_check(duel.mode == "spar" and not duel.mcfg.allow_evil, "public matches always spar")
		_check(not duel.fighters[0].foul_prone and not duel.fighters[1].foul_prone, "public bracket bars fouls")
		_check(not sim.finish_tournament_match(duel), "cannot finish while a match is live")
		duel.run_to_end()
		_check(duel.over and not duel.result.foul, "nonlethal match reaches a fair outcome")
		_check(sim.finish_tournament_match(duel), "match settles once")
		_check(not sim.finish_tournament_match(duel), "duplicate settlement rejected")
		bouts += 1
	return bouts


func _pill_sim() -> SectSim:
	var sim := SectSim.new(1121)
	sim.levels["alchemy"] = 1
	for d in sim.disciples:
		d.realm = int(sim.data.economy.cultivation.max_qi_layer)
		d.cultivation = sim.breakthrough_threshold(d) * 0.7
		d.month_work_days = d.id
	sim.foundation_pills = 1
	sim.pending_card = {"id": "foundation_scarce", "target": sim.disciples[-1].id, "other": sim.disciples[-2].id}
	return sim


func _initialize() -> void:
	var sim := SectSim.new(9120)
	_check(not sim.start_tournament(), "public tournament needs a built arena")
	sim.levels["training"] = 1
	_check(not sim.start_tournament("public", [0, 0]), "duplicate entrant rejected")
	_check(sim.start_tournament(), "public tournament starts in training grounds")
	_check(not sim.start_tournament(), "cannot replace running bracket")
	_check(sim.tournament.entrants.size() == 4 and sim.tournament.matches.size() == 3, "four disciples enter three matches")
	var initial := sim.open_tournament_match()
	var saved := sim.to_save()
	var rival := SectSim.new(13)
	_check(rival.load_save(saved), "saved in-progress bracket restores")
	var reopened := rival.open_tournament_match()
	_check(initial != null and reopened != null and initial.run_to_end() == reopened.run_to_end(), "seeded match resumes deterministically")
	_check(sim.finish_tournament_match(initial), "original semifinal completes")
	_check(rival.finish_tournament_match(reopened), "restored semifinal completes")
	_check(_run_bracket(sim) == 2 and _run_bracket(rival) == 2, "second semifinal and final play")
	_check(sim.tournament == rival.tournament and sim.tournament.status == "finished", "save/reload preserves complete bracket")
	_check(sim.disciples.size() == 5 and sim.last_duel.is_empty(), "fair bouts never kill or apply standalone duel cooldown")
	_check(sim.tournament.matches[2].a == sim.tournament.matches[0].winner and sim.tournament.matches[2].b == sim.tournament.matches[1].winner, "semifinal winners advance")
	sim.clear_tournament_result()
	_check(sim.tournament.is_empty() and not sim.start_tournament(), "finished result clears but cooldown persists")
	sim.total_days += 30
	_check(sim.can_start_tournament(), "public cooldown ends after a month")

	var toilet := SectSim.new(419)
	toilet.pending_card = {"id": "brawl", "target": 0, "other": 1}
	var opts: Array = toilet.data.stories.events.brawl.options
	_check(opts.size() == 4 and toilet.card_option_ok(3), "existing latrine card offers a four-person bracket")
	_check(not toilet.resolve_card(3).is_empty() and toilet.tournament.kind == "toilet" and toilet.tournament.matches[0].a == 0 and toilet.tournament.matches[1].a == 1, "the rival pair seed opposite semifinals")
	_check(_run_bracket(toilet) == 3, "Latrine Cup plays all three bouts")
	var champion := int(toilet.tournament.winner)
	_check(toilet.tournament_toilet_exempt(champion), "champion really gains latrine exemption")
	toilet.total_days += 29
	_check(toilet.tournament_toilet_exempt(champion), "exemption remains on day 29")
	toilet.total_days += 1
	_check(not toilet.tournament_toilet_exempt(champion), "exemption expires after 30 days")

	var contribution := _pill_sim()
	var expected := int(contribution.disciples[-1].id)
	_check(contribution.card_option_ok(0) and not contribution.resolve_card(0).is_empty(), "contribution policy can award pill")
	_check(contribution.foundation_pills == 0 and contribution.tournament_pill_boost.has(expected), "highest contribution receives the actual pill")
	var recipient := contribution.get_disciple(expected)
	_check(recipient.cultivation >= contribution.breakthrough_threshold(recipient), "pill prepares the recipient for a real breakthrough")
	var breakthrough_logs: Array[Dictionary] = []
	contribution._check_breakthrough(recipient, breakthrough_logs)
	_check(not contribution.tournament_pill_boost.has(expected), "one-shot pill is spent on the attempt")
	var hold := _pill_sim()
	hold.resolve_card(2)
	_check(hold.foundation_pills == 1 and hold.tournament.is_empty(), "reserving the last pill keeps the exact stock")
	hold.foundation_pills = 0
	hold.total_days = 45
	hold.stock["pill"] = 3.0
	var manufacture_logs: Array[Dictionary] = []
	hold._maintain_tournament_rewards(manufacture_logs)
	_check(hold.foundation_pills == 1 and float(hold.stock.pill) == 0.0, "alchemist can generate actual limited stock")

	var pill := _pill_sim()
	var card: Dictionary = pill.data.stories.events.foundation_scarce
	_check(pill._card_cast(card).get("target", -1) == pill.disciples[-1].id, "stock and cultivation unlock the real card")
	_check(pill.card_option_ok(1) and not pill.resolve_card(1).is_empty(), "same-realm tournament is legal")
	_check(pill.foundation_pills == 0 and pill.tournament_pill_boost.is_empty(), "reserve one pill until final")
	_check(_run_bracket(pill) == 3 and pill.tournament_pill_boost.size() == 1 and pill.tournament_pill_boost.has(pill.tournament.winner), "one and only one champion gets the pill")
	var short := _pill_sim()
	short.disciples[0].realm -= 1
	short.disciples[1].realm -= 1
	_check(not short.card_option_ok(1) and short.card_option_ok(0) and short.card_option_ok(2), "not enough same-realm entrants leaves the other two policies")
	var forfeited := _pill_sim()
	forfeited.resolve_card(1)
	for d in forfeited.disciples:
		d.away_days = 3
	_check(forfeited.open_tournament_match() == null and forfeited.foundation_pills == 1 and forfeited.tournament.status == "finished", "all-forfeit final returns the pill to stock")

	for failure in failures:
		push_error(failure)
	if failures.is_empty():
		print("PASS — public brackets and story rewards")
	quit(0 if failures.is_empty() else 1)
