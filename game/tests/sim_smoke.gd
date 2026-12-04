extends SceneTree
## 無畫面模擬測試：跑幾局一年份的宗門，檢查數值合理、沒有錯誤。
## 執行：godot --headless --path game --script res://tests/sim_smoke.gd

const RUNS := 20
const DAYS := 360


func _init() -> void:
	var failures: Array[String] = []
	var act_count := {}
	var total_logs := 0
	var end_stones: Array[int] = []

	for run in RUNS:
		var sim := SectSim.new(1000 + run)
		_prebuild(sim, 1)
		if sim.disciples.size() != 5:
			failures.append("run %d: 弟子數不是 5" % run)
		for i in DAYS:
			var events := _tick(sim)
			for ev in events:
				if ev.type == "log":
					total_logs += 1
					if TranslationServer.translate(ev.key) == ev.key and not _csv_has(ev.key):
						failures.append("缺翻譯 key：%s" % ev.key)
			for d in sim.disciples:
				act_count[d.activity] = act_count.get(d.activity, 0) + 1
				if d.mood < 0.0 or d.mood > 100.0:
					failures.append("run %d: %s 心情超出範圍" % [run, d.name])
		end_stones.append(sim.stones)
		if sim.year != 2 or sim.month != 1 or sim.day != 1:
			failures.append("run %d: 日期錯誤 %d/%d/%d" % [run, sim.year, sim.month, sim.day])

	var total_acts := 0
	for k in act_count:
		total_acts += act_count[k]
	print("── 活動比例（%d 局 × %d 天 × 5 人）──" % [RUNS, DAYS])
	var keys := act_count.keys()
	keys.sort()
	for k in keys:
		print("  %-16s %5.1f%%" % [k, 100.0 * act_count[k] / total_acts])
	print("── 一年後靈石：", end_stones)
	print("── 日誌總數：%d（平均每局每月 %.1f 筆）" % [total_logs, float(total_logs) / RUNS / 12.0])

	var work_ratio := float(act_count.get("work", 0)) / total_acts
	if work_ratio < 0.35 or work_ratio > 0.85:
		failures.append("幹活比例 %.2f 不在 0.35~0.85" % work_ratio)
	if act_count.get("slack", 0) == 0:
		failures.append("一整年都沒人摸魚，不夠好笑")

	# 執法長老：每局任命一位，輪流換罰法，檢查有抓到人、翻譯齊全、偷懶比例下降
	var pun_ids: Array = GameData.entries(SectSim.new(1).data.economy.enforcer.punishments)
	var enf_work := 0
	var enf_total := 0
	var catches := 0
	var styles := {}
	var enf_acts := {}
	for run in RUNS:
		var sim := SectSim.new(5000 + run)
		_prebuild(sim, 1)
		sim.appoint_enforcer(run % 5)
		sim.set_punishment(pun_ids[run % pun_ids.size()])
		styles[sim.enforcer_style()] = styles.get(sim.enforcer_style(), 0) + 1
		for i in DAYS:
			for ev in _tick(sim):
				if ev.type == "fx" and ev.fx == "caught":
					catches += 1
					if sim.get_disciple(ev.target) == null:
						failures.append("fx 的 target 找不到")
				if ev.type == "log" and not _csv_has(ev.key):
					failures.append("缺翻譯 key：%s" % ev.key)
				if ev.type == "log":
					for k in ev.tparams:
						if not _csv_has(ev.tparams[k]):
							failures.append("缺翻譯 key：%s" % ev.tparams[k])
			if sim.unpaid:
				enf_acts["_unpaid_days"] = enf_acts.get("_unpaid_days", 0) + 1
			for d in sim.disciples:
				if d.id == sim.enforcer_id:
					continue
				enf_total += 1
				enf_acts[d.activity] = enf_acts.get(d.activity, 0) + 1
				if d.activity == "work" or d.activity == "punished":
					enf_work += 1
	# 對照組：同樣種子、同一位弟子不算，但沒有任命長老
	var base_work := 0
	var base_total := 0
	for run in RUNS:
		var sim := SectSim.new(5000 + run)
		_prebuild(sim, 1)
		sim.assign_job(run % 5, "chores")
		for i in DAYS:
			_tick(sim)
			for d in sim.disciples:
				if d.id == run % 5:
					continue
				base_total += 1
				if d.activity == "work":
					base_work += 1
	work_ratio = float(base_work) / base_total
	var enf_ratio := float(enf_work) / enf_total
	print("── 有執法長老時：幹活＋受罰 %.1f%%（沒有時 %.1f%%），一年共抓到 %d 次，作風分布 %s" % [100.0 * enf_ratio, 100.0 * work_ratio, catches, styles])
	print("   活動：", enf_acts)
	if catches < RUNS * 6:
		failures.append("執法長老一年抓不到幾個人（%d）" % catches)
	if enf_ratio <= work_ratio:
		failures.append("有執法長老反而更偷懶")

	# 新開局：只有破議事大廳。用簡單的「玩家」策略自動蓋房子，檢查第一年撐得下去、蓋得起來
	var built_month := []
	var unpaid_months := 0
	var new_end: Array[int] = []
	var final_levels := {}
	var order := ["field", "alchemy", "dorm", "hall", "temple", "library", "meditation", "alchemy", "field", "dorm", "array", "training", "forge", "meditation", "gate"]
	for run in RUNS:
		var sim := SectSim.new(9000 + run)
		var first_two := -1
		for i in DAYS:
			if sim.construction.is_empty():
				for loc in order:
					var c: Dictionary = sim.build_cost(loc)
					var reserve := 0 if sim.building_level(loc) == 0 and (loc == "field" or loc == "alchemy") else 60
					if not c.is_empty() and sim.build_block_reason(loc) == "" and sim.stones >= int(c.stones) + reserve:
						sim.start_build(loc)
						break
			for ev in _tick(sim):
				if ev.type == "log":
					if not _csv_has(ev.key):
						failures.append("缺翻譯 key：%s" % ev.key)
					for k in ev.tparams:
						if not _csv_has(ev.tparams[k]):
							failures.append("缺翻譯 key：%s" % ev.tparams[k])
				if ev.type == "month" and ev.unpaid:
					unpaid_months += 1
			if first_two < 0 and sim.building_level("field") > 0 and sim.building_level("alchemy") > 0:
				first_two = i
		built_month.append(first_two)
		new_end.append(sim.stones)
		for loc in sim.levels:
			final_levels[loc] = final_levels.get(loc, 0) + sim.levels[loc]
		if first_two < 0 or first_two > 75:
			failures.append("run %d: 新開局兩個半月內蓋不起靈田和煉丹房（第 %d 天）" % [run, first_two])
	for loc in final_levels:
		final_levels[loc] = snappedf(float(final_levels[loc]) / RUNS, 0.1)
	print("── 新開局：靈田＋煉丹房蓋好在第幾天 ", built_month)
	print("   一年後靈石 ", new_end, "，欠薪月數合計 ", unpaid_months, "，平均建築等級 ", final_levels)
	if unpaid_months > RUNS * 2:
		failures.append("新開局太常發不出薪水（%d 個月）" % unpaid_months)

	# 招收弟子：收徒大會＋事件，蓋好弟子房後人數要能長上去、不能超過容量
	var grown: Array[int] = []
	for run in RUNS:
		var sim := SectSim.new(12000 + run)
		_prebuild(sim, 1)
		sim.levels["dorm"] = 3
		sim.stones = 500
		for i in DAYS:
			if sim.fair_block_reason() == "":
				sim.hold_fair()
				while not sim.fair_candidates.is_empty() and sim.has_room():
					sim.fair_pick(0)
				sim.fair_close()
			_tick(sim)
			if sim.disciples.size() > sim.capacity():
				failures.append("run %d: 弟子人數超過弟子房容量" % run)
				break
		grown.append(sim.disciples.size())
		var ids := {}
		for d in sim.disciples:
			if ids.has(d.id):
				failures.append("run %d: 弟子 id 重複" % run)
			ids[d.id] = true
	print("── 招收：弟子房 3 級、每次收徒大會都收，一年後人數 ", grown)
	if grown.min() < 10:
		failures.append("招收一年後人數太少")

	# 行商：派去青石城賣一批貨，看結果分布（賣到錢／被私吞／遇劫）
	var trade := {}
	var trade_amounts: Array[int] = []
	for run in RUNS:
		var sim := SectSim.new(15000 + run)
		sim.assign_job(0, "merchant")
		sim.stock["pill"] = 20.0
		sim.stock["herb"] = 30.0
		var before := sim.stones
		if not sim.send_caravan(0, "city"):
			failures.append("行商派不出去")
			continue
		for i in 10:
			for ev in sim.tick_day():
				if ev.type == "log" and String(ev.key).begins_with("LOG_CARAVAN_") and ev.key != "LOG_CARAVAN_GO":
					trade[ev.key] = trade.get(ev.key, 0) + 1
					if ev.params.has("amount"):
						trade_amounts.append(int(ev.params.amount))
	print("── 行商去青石城（20 丹藥＋30 靈草）：", trade, " 金額 ", trade_amounts.slice(0, 8))
	var trader_sim := SectSim.new(1)
	trader_sim.stock["pill"] = 20.0
	trader_sim.stock["herb"] = 30.0
	print("   同一批貨直接賣收貨商人：", trader_sim.sell_to_trader(), " 靈石")
	print("── 任務：派出 ", missions_sent, " 次，結果 ", mission_results)
	print("── 上級宗門戰事（隨機策略）：", war_results)

	# 存檔：跑半年存起來、讀回另一個 sim，兩邊再各跑半年，結果要一模一樣（含亂數）
	var sa := SectSim.new(777)
	sa.start_build("field")
	for i in 180:
		sa.tick_day()
	var saved := sa.to_save()
	var sb := SectSim.new(1)
	if not sb.load_save(saved):
		failures.append("存檔讀不回來")
	else:
		for i in 180:
			sa.tick_day()
			sb.tick_day()
		var a_sum := "%d/%d/%d %d %s %s" % [sa.year, sa.month, sa.day, sa.stones, sa.levels, sa.disciples.map(func(d: Disciple) -> String: return "%s%.3f%s" % [d.name, d.mood, d.activity])]
		var b_sum := "%d/%d/%d %d %s %s" % [sb.year, sb.month, sb.day, sb.stones, sb.levels, sb.disciples.map(func(d: Disciple) -> String: return "%s%.3f%s" % [d.name, d.mood, d.activity])]
		if a_sum != b_sum:
			failures.append("讀檔後結果跟沒存檔的不一樣：\n  %s\n  %s" % [a_sum, b_sum])
		else:
			print("── 存檔讀回後再跑半年，結果一致 ✓")

	# JSON 品階是數字，品階表的 key 是整數字串；驗證修練、信仰與買賣都查得到。
	var ts := SectSim.new(7)
	var book_ids := ["tuna", "qingmu", "shuiyue", "taishang"]
	var prices := [60, 150, 400, 1000]
	var multipliers := [1.0, 1.6, 2.4, 3.5]
	for i in book_ids.size():
		var id: String = book_ids[i]
		var next_level := ts.master.tech_level(id) + 1
		if ts.book_price(id) != prices[i] or ts.tech_grade_data(id).get("name_key", "") != "TG_%d" % (i + 1):
			failures.append("功法品階／價格錯誤：" + id)
		if not is_equal_approx(ts.tech_need(ts.master, id), float(ts.data.techniques.level_base) * next_level * multipliers[i]):
			failures.append("功法升層所需進度錯誤：" + id)
		if not is_equal_approx(ts.master_level_cost(id), float(ts.data.economy.master.faith_level_cost) * next_level * multipliers[i]):
			failures.append("掌門信仰消耗錯誤：" + id)
	var starting_stones := ts.stones
	if ts.add_technique("qingmu", "SRC_BOOKSHOP") or ts.stones != starting_stones + 45:
		failures.append("藏經閣收不了的功法未依品階折價")
	ts.book_offers = ["lieyan"]
	starting_stones = ts.stones
	if not ts.buy_book(0) or not ts.library.has("lieyan") or ts.stones != starting_stones - 60:
		failures.append("書鋪購買沒有正確扣款／收錄")
	var level_before := ts.master.tech_level("tuna")
	ts.master.tech_progress = ts.tech_need(ts.master, "tuna")
	ts.tick_day()
	if ts.master.tech_level("tuna") != level_before + 1:
		failures.append("掌門每日修練未讓吐納訣升層")

	_test_duel_mana(failures)
	_test_weapon_system(failures)

	# 比武：點到為止不能死人、生死格鬥一定分出生死（或饒命／叫停）、強的人大多會贏、結算後人數正確
	for mode in ["spar", "death"]:
		var outcomes := {}
		var stronger_wins := 0
		var total_time := 0.0
		var n := 200
		for i in n:
			var ds := SectSim.new(5000 + i, 6)
			var a: Disciple = ds.disciples[0]
			var b: Disciple = ds.disciples[1]
			a.realm = 1
			b.realm = 1
			if i % 2 == 0:
				a.realm = 6
				a.tech_levels["lieyan"] = 3
			else:
				b.realm = 6
				b.tech_levels["leiting"] = 2
			ds.stock["talisman"] = 4.0
			var duel := ds.start_duel(a.id, b.id, mode, 2, 2)
			if duel == null:
				failures.append("比武開不起來")
				break
			if ds.stock["talisman"] != 0.0:
				failures.append("比武沒有扣符")
			duel.run_to_end(i % 3 == 0)
			total_time += float(duel.result.time)
			outcomes[duel.result.outcome] = int(outcomes.get(duel.result.outcome, 0)) + 1
			var strong := 0 if i % 2 == 0 else 1
			if int(duel.result.winner) == strong:
				stronger_wins += 1
			var before := ds.disciples.size()
			var res := ds.finish_duel(duel)
			var _ev := ds.history[-1]
			if not _csv_has(String(_ev.key)):
				failures.append("比武日誌 key 不在翻譯表：" + String(_ev.key))
			if mode == "spar" and (int(res.dead) >= 0 or ds.disciples.size() != before):
				failures.append("點到為止死人了")
			if mode == "death" and duel.result.outcome == "ko" and ds.disciples.size() != before - 1:
				failures.append("生死格鬥輸的人沒有除名")
			a.injured_days = 0
			ds.disciples[2].injured_days = 0
			if mode == "spar" and ds.duel_block_reason(a, ds.disciples[2], "spar") != "DUEL_COOLDOWN":
				failures.append("點到為止沒有冷卻")
		print("── 比武（%s）：平均 %.1f 秒，強者勝 %d／%d，結局 %s" % [mode, total_time / n, stronger_wins, n, outcomes])
		if stronger_wins < n * 0.75:
			failures.append("比武強弱差太多還常輸（%s）" % mode)

	var all_ids: Array = GameData.entries(GameData.get_all().stories.events)
	var never: Array = all_ids.filter(func(i: String) -> bool: return not card_count.has(i))
	var total_cards := 0
	for k in card_count:
		total_cards += card_count[k]
	print("── 事件卡：共出現 %d 次（%d 種／%d 種），沒出現過的：%s" % [total_cards, card_count.size(), all_ids.size(), never])
	failures.append_array(card_failures)
	if never.size() > all_ids.size() / 3:
		failures.append("太多事件從來沒出現（%d 個）" % never.size())

	# 印一局的日誌樣本，人工看好不好笑
	var sample := SectSim.new(42)
	for i in 60:
		sample.tick_day()
	print("── 樣本日誌（種子 42，前 60 天）──")
	for ev in sample.history:
		print("  %d/%d  %s" % [ev.m, ev.d, _render(ev)])

	if failures.is_empty():
		print("PASS")
		quit(0)
	else:
		for f in failures.slice(0, 20):
			print("FAIL: ", f)
		quit(1)


func _test_duel_mana(failures: Array[String]) -> void:
	var sim := SectSim.new(581)
	var a: Disciple = sim.disciples[0]
	var b: Disciple = sim.disciples[1]
	a.element = "fire"
	a.technique = "tuna"
	a.tech_levels = {"tuna": 2, "lieyan": 5}
	var f := sim.duel_fighter(a, 0)
	if sim.duel_spell_cost(a, "lieyan") != 10:
		failures.append("烈焰掌未同時套用熟練與同靈根折扣")
	a.tech_levels["qingmu"] = 5
	if sim.duel_fighter(a, 0).max_mp != f.max_mp:
		failures.append("未主修的修煉功法不應增加法力")
	a.technique = "qingmu"
	var higher := sim.duel_fighter(a, 0)
	if float(higher.max_mp) - float(f.max_mp) != 21.0 or float(higher.mp_regen) <= float(f.mp_regen):
		failures.append("主修層數沒有增加法力或回氣")

	a.technique = "lieyan"
	a.tech_levels = {"lieyan": 2, "hanshuang": 2, "qingteng": 2, "leiting": 2, "duohun": 2, "jingang": 2}
	var d := sim.start_duel(a.id, b.id, "spar")
	if d == null:
		failures.append("功法測試無法開啟比武")
		return
	var user: Dictionary = d.fighters[0]
	var target: Dictionary = d.fighters[1]
	if user.spells.any(func(sp: Dictionary) -> bool: return sp.kind == "drain"):
		failures.append("點到為止沒有禁用奪魂")
	target.dodge = 0.0
	for kind in ["fireball", "lightning", "ice_shard", "heal", "shield"]:
		var spells: Array = user.spells.filter(func(sp: Dictionary) -> bool: return sp.kind == kind)
		if spells.size() != 1:
			failures.append("缺少比武招式：" + kind)
			continue
		var spell: Dictionary = spells[0]
		user.mp = user.max_mp
		user.hp = float(user.max_hp) * 0.4
		target.hp = target.max_hp
		d.projectiles.clear()
		var events: Array = []
		var initial_mp := float(user.mp)
		d._begin_cast(user, target, spell, events)
		if not is_equal_approx(float(user.mp), initial_mp - float(spell.cost)) or user.cast.is_empty() or not d.projectiles.is_empty():
			failures.append("功法未先扣法力再起手：" + kind)
		user.cast.left = 0.0
		d._act(user, target, events)
		match kind:
			"fireball", "ice_shard":
				if d.projectiles.is_empty():
					failures.append("飛行招式未生成：" + kind)
					continue
				var shot: Dictionary = d.projectiles[0]
				shot.pos = target.pos
				d._move_projectiles(0.0, events)
				if float(target.hp) >= float(target.max_hp) or (kind == "ice_shard" and float(target.slow) <= 0.0):
					failures.append("飛行招式未結算傷害或冰緩：" + kind)
			"lightning":
				if float(target.hp) >= float(target.max_hp):
					failures.append("落雷起手完成後沒有命中")
			"heal":
				if float(user.hp) <= float(user.max_hp) * 0.4 or float(user.hp) > float(user.max_hp):
					failures.append("回春沒有在最大生命值內正確補血")
			"shield":
				if float(user.shield) <= 0.0:
					failures.append("金剛訣沒有產生護盾")

	var death := sim.start_duel(a.id, b.id, "death")
	var drainer: Dictionary = death.fighters[0]
	var victim: Dictionary = death.fighters[1]
	victim.dodge = 0.0
	var drains: Array = drainer.spells.filter(func(sp: Dictionary) -> bool: return sp.kind == "drain")
	if drains.size() != 1:
		failures.append("生死格鬥未解鎖奪魂")
	else:
		drainer.hp = float(drainer.max_hp) * 0.5
		drainer.mp = 20.0
		var target_mp := float(victim.mp)
		death._release(drainer, victim, drains[0], [])
		var shot: Dictionary = death.projectiles[0]
		shot.pos = victim.pos
		death._move_projectiles(0.0, [])
		if float(drainer.mp) <= 20.0 or float(victim.mp) >= target_mp or float(drainer.hp) <= float(drainer.max_hp) * 0.5:
			failures.append("奪魂未吸取法力及生命")
	user.mp = 0.0
	if d.has_ranged(user):
		failures.append("零法力且無符時應進入近戰")
	user.mp = float(sim.data.duel.basic.cost)
	if d.has_ranged(user):
		failures.append("近戰回氣不能剛夠基礎彈就退開")
	user.mp = float(sim.data.duel.mp.reengage_mp)
	if not d.has_ranged(user):
		failures.append("法力回到再交戰門檻後應可回到遠程")


func _test_weapon_system(failures: Array[String]) -> void:
	var sim := SectSim.new(7001, 2)
	var a: Disciple = sim.disciples[0]
	var b: Disciple = sim.disciples[1]
	var public_funds := sim.stones
	if sim.weapon_data(a.weapon_id).kind != "fist" or sim.buy_weapon(a, "town", "training_sword"):
		failures.append("新弟子應未裝備，也不能用公款自動代付")
		return
	a.personal_stones = 20
	if not sim.buy_weapon(a, "town", "training_sword") or a.personal_stones != 12 or sim.stones != public_funds:
		failures.append("弟子買武器沒有單獨扣私房靈石")
		return
	if sim.buy_weapon(a, "town", "training_sword") or not sim.equip_weapon(a, "") or a.weapon_id != "" or not sim.equip_weapon(a, "training_sword"):
		failures.append("武器重複購買或卸裝切換異常")
	if not sim.buy_weapon(sim.master, "town", "bamboo_staff") or sim.stones != public_funds - 10:
		failures.append("掌門武器未正確裝備或扣款")
	if not sim.sell_weapon(sim.master, "bamboo_staff") or sim.master.weapon_id != "" or sim.stones != public_funds - 10 + sim.weapon_sell_price("bamboo_staff"):
		failures.append("賣掉掌門裝備後未還原拳頭或折抵")
	a.personal_stones = 100
	a.job = "guard"
	sim.total_days = 90
	public_funds = sim.stones
	if not sim._plan_weapon_trip(a, []) or not a.is_away() or String(a.errand.kind) != "weapon_shop":
		failures.append("武器升級沒有觸發弟子自行逛店")
		return
	var old_id := a.weapon_id
	var replacement := String(a.errand.id)
	var expected_stones := a.personal_stones - int(a.errand.price) + int(a.errand.credit)
	var saved := sim.to_save()
	var fresh := SectSim.new(7002, 2)
	if not fresh.load_save(saved):
		failures.append("武器外出舊存檔載入失敗")
		return
	var loaded := fresh.get_disciple(a.id)
	for i in loaded.away_days:
		fresh._update_disciple(loaded, [])
	if loaded.weapon_id != replacement or loaded.weapon_inventory.has(old_id) or loaded.personal_stones != expected_stones or fresh.stones != public_funds:
		failures.append("武器外出交易結算、個人資產或途中存檔異常")
	fresh.set_weapon_auto_trade(loaded, false)
	fresh.total_days = 720
	if fresh._plan_weapon_trip(loaded, []):
		failures.append("關閉自主買賣後仍跑去武器鋪")

	b.weapon_inventory.append("ash_spear")
	sim.equip_weapon(b, "ash_spear")
	var melee := sim.duel_fighter(b, 0)
	var unarmed := sim.duel_fighter(Disciple.new(), 0)
	if melee.weapon_kind != "spear" or float(melee.melee_reach) <= float(unarmed.melee_reach):
		failures.append("槍與徒手沒有不同的攻擊距離")
	a.away_days = 0
	var duel := sim.start_duel(b.id, a.id, "spar")
	if duel == null:
		failures.append("沒有開始測試用比武")
		return
	var fighter: Dictionary = duel.fighters[0]
	var target: Dictionary = duel.fighters[1]
	fighter.mp = 0.0
	fighter.pos = Vector2(120.0, 100.0)
	target.pos = Vector2(155.0, 100.0)
	fighter.act_cd = 0.0
	var events: Array = []
	fighter.talismans = 1
	fighter.mp = float(fighter.max_mp)
	for spell in fighter.spells:
		spell.cd = 1.0
	duel._act(fighter, target, events)
	if not events.is_empty() or int(fighter.talismans) != 1:
		failures.append("功法只是冷卻時不應浪費符")
	fighter.mp = 0.0
	duel._act(fighter, target, events)
	if events.size() != 1 or String(events[0].t) != "talisman":
		failures.append("仍有符時不能優先近戰")
	fighter.act_cd = 0.0
	events.clear()
	duel._act(fighter, target, events)
	if events.is_empty() or events[0].get("weapon_kind", "") != "spear" or events[0].get("weapon_id", "") != "ash_spear":
		failures.append("符與法力用完沒有用上裝備的槍")
	fighter.pos = target.pos - Vector2(15.0, 0.0)
	fighter.act_cd = 0.0
	fighter.melee_cd = 0.0
	fighter.mp = 0.0
	fighter.weapon_id = ""
	fighter.weapon_kind = "fist"
	fighter.weapon_name_key = "WEAPON_FISTS"
	events.clear()
	duel._act(fighter, target, events)
	if events.is_empty() or events[0].get("weapon_kind", "") != "fist" or events[0].get("weapon_id", "?") != "":
		failures.append("徒手時沒有拳頭攻擊事件")


var _csv_keys: Dictionary = {}


var card_count := {}
var card_failures: Array[String] = []


var missions_sent := 0
var war_results := {}
var mission_results := {}


## 推進一天；有事件卡就隨機選一個能選的選項，並檢查文字 key 都在翻譯表裡。
## 也模擬玩家的基本經營：每 15 天把貨賣給收貨商人；每月中挑最有把握的人接一個委託。
func _tick(sim: SectSim) -> Array[Dictionary]:
	if sim.total_days % 15 == 14:
		sim.sell_to_trader()
	if sim.total_days % 30 == 12 and not sim.mission_board.is_empty():
		var best: Disciple = null
		var best_p := 0.0
		var mid: String = sim.mission_board[0]
		for d in sim.available_for_mission():
			if sim.mission_chance(d, mid) > best_p:
				best_p = sim.mission_chance(d, mid)
				best = d
		if best != null and best_p >= 0.5 and sim.send_mission(best.id, 0):
			missions_sent += 1
	var events := sim.tick_day()
	for ev in events:
		if ev.type == "log" and String(ev.key).begins_with("LOG_MISSION_"):
			mission_results[ev.key] = mission_results.get(ev.key, 0) + 1
	for ev in events:
		if ev.type != "card":
			continue
		var id: String = sim.pending_card.id
		card_count[id] = card_count.get(id, 0) + 1
		var card: Dictionary = sim.data.stories.events[id]
		var keys := [card.title, card.body]
		var choices: Array[int] = []
		for i in card.options.size():
			var o: Dictionary = card.options[i]
			keys.append(o.text)
			keys.append(o.result)
			if o.has("fail_result"):
				keys.append(o.fail_result)
			if sim.card_option_ok(i):
				choices.append(i)
		for k in keys:
			if not _csv_has(k):
				card_failures.append("事件 %s 缺翻譯 key：%s" % [id, k])
		if choices.is_empty():
			card_failures.append("事件 %s 一個選項都不能選" % id)
			sim.pending_card = {}
		else:
			sim.resolve_card(choices[sim.rng.randi_range(0, choices.size() - 1)])
	# 上級宗門兵臨山門：畫面會停下來等玩家選，這裡隨機選「迎戰（掌門隨機出不出戰）」或「投降」
	if sim.war_ready():
		var r: Dictionary
		if sim.rng.randf() < 0.8:
			r = sim.war_fight(sim.rng.randf() < 0.5)
		else:
			r = sim.war_surrender()
		var tag := String(r.get("kind", "")) + ":" + String(r.get("result", "")) + (("/" + String(r.buffer)) if String(r.get("buffer", "")) != "" else "")
		war_results[tag] = int(war_results.get(tag, 0)) + 1
		for line in r.get("lines", []):
			if not _csv_has(String(line.key)):
				card_failures.append("戰報缺翻譯 key：%s" % line.key)
		# 掌門被俘時會直接跳「贖回掌門」事件卡
		if not sim.pending_card.is_empty():
			var choices: Array[int] = []
			for i in sim.data.stories.events[sim.pending_card.id].options.size():
				if sim.card_option_ok(i):
					choices.append(i)
			if choices.is_empty():
				card_failures.append("事件 %s 一個選項都不能選" % sim.pending_card.id)
				sim.pending_card = {}
			else:
				sim.resolve_card(choices[sim.rng.randi_range(0, choices.size() - 1)])
	# The visual entry blocks time until the public bracket is resolved; do the same in headless balance runs.
	for _round in 3:
		if not sim._tournament_in_progress():
			break
		var public_match := sim.open_tournament_match()
		if public_match == null:
			break
		public_match.run_to_end()
		sim.finish_tournament_match(public_match)
	return events


## 平衡測試用：直接把所有建築設成某個等級（模擬中期的宗門）。
func _prebuild(sim: SectSim, lv: int) -> void:
	for loc in sim.levels:
		sim.levels[loc] = lv


func _csv_has(key: String) -> bool:
	if _csv_keys.is_empty():
		var f := FileAccess.open("res://i18n/strings.csv", FileAccess.READ)
		while f and not f.eof_reached():
			var row := f.get_csv_line()
			if row.size() > 0:
				_csv_keys[row[0]] = row[1] if row.size() > 1 else ""
	return _csv_keys.has(key)


func _render(ev: Dictionary) -> String:
	_csv_has("")
	var text: String = _csv_keys.get(ev.key, ev.key)
	var p: Dictionary = ev.params.duplicate()
	for k in ev.tparams:
		p[k] = _csv_keys.get(ev.tparams[k], ev.tparams[k])
	for k in ev.nested:
		var n: Dictionary = ev.nested[k]
		p[k] = String(_csv_keys.get(n.key, n.key)).format(n.params)
	return text.format(p)
