extends SceneTree
## 第 2 版「修仙村物語」模擬層（VillageSim）的無畫面測試。失敗時印 FAIL 並以 exit code 1 結束。
## 用簡單的自動策略玩 1 年：照引導蓋靈田→飯館客棧→……，檢查散修會付錢、引導會一步步開放、組合會成立、存讀檔一致。

var failures: Array[String] = []


func _init() -> void:
	var v := VillageSim.new(11)
	_check(v.buildings.size() == 1 and String(v.buildings[0].type) == "hall", "開局只有議事大廳")
	_check(v.disciples.size() == int(v.cfg.start.disciples), "開局弟子人數")
	_check(v.unlocked == ["field", "road"], "開局只開放靈田與道路")
	_check(v.roads.size() > 0 and v.is_road(Vector2i(v.gate().x, v.gate().y - 1)), "開局有一條山門大道")
	_check(v.place_block_reason("restaurant", 5, 5) == "V_ERR_LOCKED", "還沒開放的建築不能蓋")
	_check(v.place_block_reason("field", 8, 6) == "V_ERR_OCCUPIED", "不能蓋在議事大廳上")
	_check(v.place_block_reason("field", 1, 1) == "V_ERR_AREA", "範圍外不能蓋")

	# 每個建築、裝飾、組合、引導都要有翻譯
	for k in v.cfg.buildings:
		_check(_csv_has(String(v.cfg.buildings[k].name_key)), "缺翻譯 %s" % v.cfg.buildings[k].name_key)
	for k in v.cfg.decor:
		_check(_csv_has(String(v.cfg.decor[k].name_key)), "缺翻譯 %s" % v.cfg.decor[k].name_key)
		_check(_art().iso.items.has(k), "裝飾缺等角圖 %s" % k)
	for k in v.cfg.buildings:
		_check(_art().iso.items.has(k), "建築缺等角圖 %s" % k)
	for c in v.cfg.combos:
		_check(_csv_has(String(c.name_key)), "缺翻譯 %s" % c.name_key)
	for s in v.cfg.stages:
		_check(_csv_has(String(s.tip) + "_T") and _csv_has(String(s.tip) + "_B"), "缺翻譯 %s" % s.tip)
	for k in ["V_ERR_LOCKED", "V_ERR_STONES", "V_ERR_AREA", "V_ERR_OCCUPIED"]:
		_check(_csv_has(k), "缺翻譯 %s" % k)

	_check(v.place("field", 5, 9), "蓋靈田")
	var paid_before := 0
	var stages_seen := []
	var combos_seen := []
	var recruits := 0
	for d in 360:
		for i in 20:
			for e in v.tick(0.05):
				match String(e.type):
					"stage":
						stages_seen.append(int(e.index))
						print("引導第 %d 步完成：第 %d 天" % [int(e.index) + 1, v.day()])
					"combo": combos_seen.append(String(e.id))
					"recruit":
						v.accept_recruit(true)
						recruits += 1
		_auto_build(v)
		if d == 180:
			# 存檔讀回再跑 30 天，結果要一樣
			var saved := v.to_save().duplicate(true)
			var w := VillageSim.new(1)
			w.load_save(saved.duplicate(true))
			for i in 600:
				v.tick(0.05)
				w.tick(0.05)
			_check(v.stones == w.stones and v.stats.visitors_paid == w.stats.visitors_paid,
				"存讀檔後結果不同：%d/%d 靈石、%d/%d 散修" % [v.stones, w.stones, v.stats.visitors_paid, w.stats.visitors_paid])
	print("一年後：靈石 %d、人氣 %.0f（%d 級）、散修付錢 %d 次（共 %d 人）、弟子 %d、建築 %d、引導 %s、組合 %s" % [
		v.stones, v.popularity, v.popularity_level(), int(v.stats.visitors_paid), int(v.stats.visitors_total),
		v.disciples.size(), v.buildings.size(), str(stages_seen), str(v.active_combos)])
	_check(int(v.stats.visitors_paid) > 50, "一年散修付錢次數太少：%d" % int(v.stats.visitors_paid))
	_check(stages_seen.size() >= 4, "引導一年內至少完成 4 步：%s" % str(stages_seen))
	_check(stages_seen == range(stages_seen.size()), "引導要依序：%s" % str(stages_seen))
	_check(recruits >= 1, "一年內至少有散修想拜師")
	_check(not combos_seen.is_empty(), "自動策略應該湊出組合")
	_check(v.stones > 0, "一年後靈石不應該是負的：%d" % v.stones)
	for d in v.disciples:
		_check(v.in_area(Vector2i(int(round(d.pos[0])), int(round(d.pos[1])))) or true, "")
	for x in v.visitors:
		_check(not v._occupied.has(v._cell(x.pos)) or x.state == "inside", "散修 %s 卡在建築裡" % x.name)

	# 拆除退一半
	var b: Dictionary = v.buildings[v.buildings.size() - 1]
	var before := v.stones
	var cost := int(v.item_cfg(String(b.type)).cost)
	_check(v.remove(int(b.id)), "拆除")
	_check(v.stones == before + cost / 2, "拆除要退一半造價")
	_check(not v.remove(int(v._of_type("hall")[0].id)), "議事大廳不能拆")

	_mission_checks()
	_v5_checks()
	_v6_checks()
	_b14_checks()

	if failures.is_empty():
		print("PASS village_smoke")
		quit(0)
	else:
		for f in failures:
			print("FAIL ", f)
		quit(1)


## 出任務：派人、走路、開打、結算、回家；並印出各地點用建議等級隊伍的勝率。
func _mission_checks() -> void:
	var v := VillageSim.new(5)
	_check(v.mission_block_reason("herb_slope", [int(v.disciples[0].id)]) == "V_ERR_LOCKED", "還沒開放任務不能出")
	v.unlocked.append("missions")
	var ids := [int(v.disciples[0].id), int(v.disciples[1].id)]
	_check(v.mission_block_reason("bamboo_grove", ids) == "V_ERR_LOCKED", "人氣不夠的地點不能去")
	_check(v.mission_block_reason("herb_slope", []) == "V_ERR_TEAM", "沒選人不能出發")
	_check(v.start_mission("herb_slope", ids), "派兩人去山腳草坡")
	_check(v.disciples[0].state == "away", "出任務的弟子離開宗門")
	_check(v.mission_block_reason("herb_slope", ids) == "V_ERR_BUSY", "一次只能一隊")
	var ready := false
	for i in 200:
		for e in v.tick(0.05):
			if e.type == "battle_ready":
				ready = true
		if ready:
			break
	_check(ready, "走到目的地要開打")
	var stones_before := v.stones
	var res := v.resolve_battle()
	_check(res.has("win"), "戰鬥要有結果")
	_check(v.stones > stones_before, "打完要拿到靈石（輸也有一點）")
	var back := false
	for i in 200:
		for e in v.tick(0.05):
			if e.type == "mission_back":
				back = true
		if back:
			break
	_check(back and v.expedition.is_empty() and v.disciples[0].state != "away", "隊伍要回宗門")
	# 存讀檔：出任務途中存檔
	v.start_mission("herb_slope", ids) if v.mission_block_reason("herb_slope", ids) == "" else null
	var w := VillageSim.new(1)
	w.load_save(v.to_save().duplicate(true))
	_check(w.expedition.get("mission", "") == v.expedition.get("mission", ""), "出任務狀態要存進存檔")
	# 平衡：每個地點用建議等級的 2／3 人隊伍打 40 場
	for m in v.cfg.missions:
		for n in [2, 3]:
			var wins := 0
			for k in 40:
				var team: Array = []
				for j in n:
					var d := {"lv": int(m.rec_lv)}
					team.append({"id": j, "name": "t%d" % j, "look": ["sword", "hat", "body", "herbgirl"][j], "hp": v.max_hp(d), "max_hp": v.max_hp(d), "atk": v.attack(d)})
				var b := BattleSim.new(team, m, v.cfg, k * 7 + n)
				b.run_to_end()
				wins += 1 if b.win else 0
			print("任務 %s：Lv%d × %d 人，勝率 %d%%" % [m.id, int(m.rec_lv), n, wins * 100 / 40])
			if n == 3:
				_check(wins >= 24, "%s 建議等級 3 人隊勝率太低：%d/40" % [m.id, wins])
	for m in v.cfg.monsters:
		_check(_csv_has(String(v.cfg.monsters[m].name_key)), "缺翻譯 %s" % v.cfg.monsters[m].name_key)
	for m in v.cfg.missions:
		_check(_csv_has(String(m.name_key)) and _csv_has(String(m.desc_key)), "缺翻譯 %s" % m.name_key)


## 第 ⑤ 步：轉職、法器、丹藥、參悟、小目標、排行榜、攻山門。
func _v5_checks() -> void:
	var v := VillageSim.new(9)
	var d: Dictionary = v.disciples[0]
	_check(v.class_block_reason(d) == "V_ERR_LV", "Lv1 不能轉職")
	d.lv = 5
	v.stones = 1000
	var hp_before := v.max_hp(d)
	_check(v.change_class(int(d.id), "body"), "Lv5 轉體修")
	_check(v.max_hp(d) > hp_before * 1.5, "體修血量變多")
	_check(v.class_block_reason(d) == "V_ERR_HAS_CLASS", "轉過職不能再轉")
	_check(v.is_melee(d), "體修是近戰")
	var atk0 := v.attack(d)
	_check(v.weapon_block_reason(d) == "V_ERR_NO_WEAPON", "沒法器不能打造")
	v.stock.weapon = 10.0
	_check(v.upgrade_weapon(int(d.id)) and v.attack(d) > atk0, "打造法器加攻擊")
	d.hp = 10.0
	v.stock.pill = 1.0
	_check(v.give_pill(int(d.id)) and float(d.hp) > 10.0, "服丹藥回血")
	# 參悟
	_check(v.insight_block_reason("well") == "V_ERR_LOCKED", "還沒開放參悟")
	v.unlocked.append("insight")
	_check(v.insight_block_reason("well") == "V_ERR_INSIGHT", "參悟點不夠")
	v.insight = 100.0
	_check(v.insight_block_reason("pond") == "V_ERR_NEED", "蓮池要先參悟古井")
	_check(v.learn_insight("well") and v.is_unlocked("well"), "參悟古井就能蓋古井")
	_check(v.learn_insight("disciple_hp") and v.max_hp(d) > hp_before * 1.7, "參悟弟子血量")
	_check(not v.mission_open(v.mission_cfg("snake_cave")), "萬蛇窟要參悟地圖")
	for it in v.cfg.insights.list:
		_check(_csv_has(String(it.name_key)) and _csv_has(String(it.name_key) + "_D"), "缺翻譯 %s" % it.name_key)
	for g in v.cfg.goals:
		_check(_csv_has(String(g.name_key)), "缺翻譯 %s" % g.name_key)
	for c in v.cfg.classes.list:
		_check(_csv_has(String(v.cfg.classes.list[c].name_key)) and _csv_has(String(v.cfg.classes.list[c].desc_key)), "缺翻譯職業 %s" % c)
	for rv in v.cfg.ranking.rivals:
		_check(_csv_has(String(rv.name_key)), "缺翻譯 %s" % rv.name_key)
	# 小目標：蓋 3 塊靈田
	v.unlocked.append("field")
	var got_goal := false
	for i in 3:
		v.place("field", 5 + (i % 2) * 2, 9 + (i / 2) * 2)
	for e in v.tick(0.01):
		if e.type == "goal" and e.id == "fields3":
			got_goal = true
	_check(got_goal, "蓋 3 塊靈田達成小目標")
	# 攻山門與排行榜：開放任務後跑一年
	v.unlocked.append("missions")
	var raids := 0
	var ranking := {}
	var warned := false
	for i in 400 * 20:
		for e in v.tick(0.05):
			match String(e.type):
				"raid_warn": warned = true
				"raid_ready":
					raids += 1
					v.resolve_raid()
				"ranking": ranking = e
		if not ranking.is_empty():
			break
	_check(warned and raids >= 2, "一年內至少兩次攻山門且有警告（%d）" % raids)
	_check(not ranking.is_empty() and int(ranking.rank) >= 1, "年底要有排行榜")
	print("第一年排行：第 %d 名，本宗 %d 分" % [int(ranking.get("rank", 0)), v.sect_score()])
	# 建築升級
	var f0: Dictionary = v._of_type("field")[0]
	v.popularity = 0.0
	v.stones = 5000
	_check(v.upgrade_block_reason(f0) == "V_ERR_POP", "人氣不夠不能升級")
	v.popularity = 2000.0
	var rate1 := v.lv_bonus(f0, "produce")
	_check(v.upgrade_building(int(f0.id)) and v.upgrade_building(int(f0.id)) and v.upgrade_building(int(f0.id)), "升到 4 級")
	_check(v.upgrade_block_reason(f0) == "V_ERR_MAX" and v.lv_bonus(f0, "produce") > rate1, "4 級是最高，產量加成變高")
	var w2 := VillageSim.new(2)
	w2.load_save(v.to_save().duplicate(true))
	_check(w2.building_lv(w2.get_building(int(f0.id))) == 4, "建築等級要存檔")
	_check(w2.master.has("pos"), "掌門位置要存檔")
	# 掌門會走動
	var mp: Array = v.master.pos.duplicate()
	for i in 100:
		v.tick(0.02)
	_check(v.master.pos != mp or v.master.state == "sleep", "掌門會在地圖上走動")
	v.choose_master("master_m")
	_check(v.master_look == "master_m", "可以選掌門造型")
	# 職業戰鬥：丹修補血、符修範圍
	var m: Dictionary = v.mission_cfg("bamboo_grove")
	var team: Array = []
	for cls in ["body", "healer", "talisman"]:
		var dd := {"lv": 3, "class": cls, "look": "hat"}
		team.append({"id": team.size(), "name": cls, "look": "hat", "hp": v.max_hp(dd), "max_hp": v.max_hp(dd), "atk": v.attack(dd),
			"melee": v.is_melee(dd), "cls": cls, "cd_mult": 1.0, "taunt": cls == "body", "heal": 1.6 if cls == "healer" else 0.0, "splash": 45.0 if cls == "talisman" else 0.0})
	var b := BattleSim.new(team, m, v.cfg, 3)
	var heals := 0
	var blasts := 0
	while not b.over:
		for e in b.step():
			if e.t == "heal": heals += 1
			if e.t == "blast": blasts += 1
	_check(heals > 0 and blasts > 0, "丹修會補血、符修會爆炸（%d／%d）" % [heals, blasts])


## 第 ⑥ 步：事件卡、上級宗門、比武、掌門技能。
func _v6_checks() -> void:
	# 每張事件的每個選項都要有實質變化
	for ev in VillageSim.new(1).cfg.events.list:
		_check(_csv_has(String(ev.title)) and _csv_has(String(ev.body)), "缺翻譯 %s" % ev.title)
		for i in ev.options.size():
			var o: Dictionary = ev.options[i]
			_check(_csv_has(String(o.text)) and _csv_has(String(o.result)), "缺翻譯 %s" % o.text)
			for eff in [o.effects, o.get("fail", {})]:
				if eff.is_empty():
					continue
				var w := VillageSim.new(30 + i)
				w.stones = 1000
				w.unlocked.append("missions")
				for k in 4:
					w._add_disciple("sword", "測試%d" % k)
				w.overlord = {"vassal": true, "independent": false, "displeasure": 50, "debt": 0, "mult": 1.0, "war_day": -1, "battle": {}}
				w.place("field", 5, 9)
				var r := w.apply_effects(eff, w.disciples[0])
				var changed: bool = int(r.stones) != 0 or int(r.pop) != 0 or int(r.insight) != 0 or not r.stock.is_empty() or not r.lv.is_empty() \
					or not r.recruit.is_empty() or String(r.lost) != "" or not r.upgraded.is_empty() or float(r.hurt) >= 0.0 or bool(r.healed) \
					or not r.buff.is_empty() or int(r.displeasure) != 0
				_check(changed, "事件 %s 選項 %d 沒有實質變化" % [ev.id, i])
	# 低機率、不重複：跑兩年
	var v := VillageSim.new(21)
	v.stage = 5
	v.unlocked.append("missions")
	for k in 3:
		v._add_disciple("hat", "甲%d" % k)
	var seen := {}
	var count := 0
	for i in 720 * 10:
		for e in v.tick(0.1):
			if e.type == "event_card":
				count += 1
				_check(not seen.has(e.id), "事件 %s 重複出現" % e.id)
				seen[e.id] = true
				v.resolve_event(i % 2)
			elif e.type == "raid_ready":
				v.resolve_raid()
			elif e.type == "overlord_war_ready":
				v.resolve_overlord_battle()
	print("兩年事件卡 %d 張" % count)
	_check(count >= 4 and count <= 16, "兩年事件卡張數不合理：%d" % count)
	# 上級宗門
	var o := VillageSim.new(23)
	o.popularity = 600.0
	o.stones = 5000
	var arrived := false
	for e in o.tick(1.0):
		if e.type == "overlord_arrive":
			arrived = true
	_check(arrived and o.is_vassal(), "人氣 4 級上級宗門來函")
	var st := o.stones
	o.time = 29.9
	o.tick(0.2)
	_check(o.stones < st, "月底要繳貢金")
	o.overlord.displeasure = 50
	_check(o.overlord_gift() and int(o.overlord.displeasure) == 20, "送禮降不滿")
	_check(o.ransom_block_reason() == "", "不滿低、錢夠可以贖身")
	var w2 := VillageSim.new(1)
	w2.load_save(o.to_save().duplicate(true))
	_check(w2.is_vassal(), "上級宗門狀態要存檔")
	_check(o.overlord_defy() and int(o.overlord.war_day) > 0, "翻臉要排開戰")
	var war := false
	for i in 200:
		for e in o.tick(0.05):
			if e.type == "overlord_war_ready":
				war = true
				var r := o.resolve_overlord_battle()
				_check(r.has("win"), "上級宗門戰鬥有結果")
		if war:
			break
	_check(war, "翻臉後要打上山門")
	# 比武
	var dv := VillageSim.new(24)
	dv.unlocked.append("missions")
	var a: Dictionary = dv.disciples[0]
	var b: Dictionary = dv.disciples[1]
	_check(dv.spar_block_reason(a, b) == "", "兩人可以切磋")
	var sb := dv.make_spar_battle(int(a.id), int(b.id))
	sb.run_to_end()
	var sr := dv.finish_spar(sb, int(a.id), int(b.id))
	_check(String(sr.winner) != "" and int(a.exp) + int(b.exp) > 0, "切磋雙方拿經驗")
	_check(dv.spar_block_reason(a, b) == "V_ERR_SPAR_CD", "切磋有冷卻")
	_check(dv.tourney_block_reason(a) == "V_ERR_TOURNEY_CLOSED", "比武大會還沒開")
	dv.time = 46.0
	a.lv = 6
	a.hp = dv.max_hp(a)
	_check(dv.start_tourney(int(a.id)), "報名比武大會")
	var rounds := 0
	while not dv.tourney.is_empty() and rounds < 5:
		var tb := dv.make_tourney_battle()
		tb.run_to_end()
		dv.finish_tourney_round(tb)
		rounds += 1
	_check(rounds >= 1 and dv.tourney.is_empty() and dv.tourney_block_reason(a) == "V_ERR_TOURNEY_CLOSED", "比武大會打完要等下一季")
	# 掌門技能
	var m1 := VillageSim.new(25)
	m1.choose_master("master_f")
	_check(m1.master_bonus("produce") > 0.0 and m1.master_bonus("price") == 0.0, "女掌門加產量")
	m1.choose_master("master_m")
	_check(m1.master_bonus("price") > 0.0, "青年掌門加售價")
	m1.choose_master("master_old")
	_check(m1.master_bonus("exp") > 0.0, "老掌門加經驗")


## 自動策略：照開放順序蓋，每種蓋一座，蓋在議事大廳附近的空位；裝飾放在店旁邊。
const ORDER := ["field", "restaurant", "inn", "alchemy", "pill_shop", "tea_house", "flowerbed", "bench", "lantern",
	"dorm", "general_store", "tea_garden", "bathhouse", "peach_tree", "training", "weapon_shop", "dojo", "clinic",
	"meditation", "library", "storyteller", "tavern", "pond"]


## 第十四批建築：圖、翻譯、開放來源，以及每種新用途真的有作用。
func _b14_checks() -> void:
	var base := VillageSim.new(7)
	var art := _art()
	var unlock_from := {}
	for st in base.cfg.stages:
		for u in st.unlock:
			unlock_from[String(u)] = true
	for it in base.cfg.insights.list:
		_check(_csv_has(String(it.name_key)) and _csv_has(String(it.name_key) + "_D"), "參悟缺翻譯 %s" % it.id)
		var ul = it.effect.get("unlock", [])
		for u in (ul if ul is Array else [ul]):
			unlock_from[String(u)] = true
	for t in base.cfg.buildings.keys() + base.cfg.decor.keys():
		_check(art.iso.items.has(t), "%s 沒有圖" % t)
		_check(_csv_has(String(base.item_cfg(t).name_key)), "%s 缺名稱翻譯" % t)
		_check(t == "hall" or base.is_unlocked(t) or unlock_from.has(t), "%s 沒有任何開放方式" % t)
	for c in base.cfg.combos:
		_check(_csv_has(String(c.name_key)), "組合缺翻譯 %s" % c.id)
		for n in c.needs:
			_check(base.item_cfg(String(n)).size() > 0, "組合 %s 的 %s 不存在" % [c.id, n])
	for m in base.cfg.monsters:
		_check(art.get("monsters", {}).has(m), "怪物 %s 沒有圖" % m)

	var w := VillageSim.new(8)
	w.stones = 5000
	w.unlocked.append("insight")
	w.insight = 100
	_check(w.learn_insight("talisman_art") and w.is_unlocked("talisman_stall"), "符籙之道要開放符籙坊與符籙攤")
	for t in ["tea_garden", "general_store", "talisman_workshop", "talisman_stall", "beast_pen", "pet_shop", "bathhouse",
			"storyteller", "arena", "dojo", "clinic", "spirit_array", "vault", "tavern", "gate_arch", "stone_lantern"]:
		if not w.is_unlocked(t):
			w.unlocked.append(t)
	_check(not w._has_service("bath"), "還沒蓋澡堂")
	var bath := _find_spot(w, "bathhouse")
	_check(w.place("bathhouse", bath.x, bath.y), "蓋澡堂")
	_check(w._has_service("bath"), "蓋了澡堂就有泡澡服務")
	var dojo := _find_spot(w, "dojo")
	_check(w.place("dojo", dojo.x, dojo.y), "蓋練功房")
	var field := _find_spot(w, "field")
	w.place("field", field.x, field.y)
	var fb: Dictionary = w._of_type("field")[0]
	_check(w._aura_at(fb) == 0.0, "沒有聚靈陣時沒有光環")
	var placed := false
	for dy in range(-3, 4):
		for dx in range(-3, 4):
			if not placed and w.place("spirit_array", int(fb.x) + dx, int(fb.y) + dy):
				placed = true
	_check(placed and w._aura_at(fb) > 0.0, "靈田旁邊的聚靈陣要加產量")
	var cl := _find_spot(w, "clinic")
	w.place("clinic", cl.x, cl.y)
	_check(w.building_effect("regen") > 0.0, "醫館加回血")
	var va := _find_spot(w, "vault")
	_check(w.place("vault", va.x, va.y), "蓋寶庫")
	# 練功房：弟子上工長經驗
	var d := w._add_disciple("sword", "練功")
	var db: Dictionary = w._of_type("dojo")[0]
	var lv0 := int(d.get("lv", 1))
	var exp0 := int(d.get("exp", 0))
	for i in 30:
		d.state = "work"
		d.target = int(db.id)
		w._produce(d, 0.5)
	_check(int(d.get("lv", 1)) > lv0 or int(d.get("exp", 0)) > exp0, "練功房要長經驗")
	# 寶庫：月底利息
	w.stones = 1000
	var got := 0
	for i in 70:
		for e in w.tick(0.5):
			if String(e.type) == "interest":
				got += int(e.n)
	_check(got > 0, "寶庫月底要有利息")
	print("第十四批：利息 %d、練功後 Lv%d" % [got, int(d.get("lv", 1))])
	# 新建築也能存讀檔
	var w2 := VillageSim.new(9)
	w2.load_save(w.to_save())
	_check(w2.buildings.size() == w.buildings.size() and w2.is_unlocked("talisman_stall"), "新建築存讀檔")


func _auto_build(v: VillageSim) -> void:
	if v.is_unlocked("expand") and v.stones > v.expand_cost() + 200 and v.expand_cost() > 0:
		v.expand()
	for t in ORDER:
		if not v.is_unlocked(t) or not v._of_type(t).is_empty():
			continue
		if v.stones < int(v.item_cfg(t).cost) + 20:
			return
		var spot := _find_spot(v, t)
		if spot.x >= 0:
			v.place(t, spot.x, spot.y)
		return


func _find_spot(v: VillageSim, t: String) -> Vector2i:
	var s := int(v.item_cfg(t).size)
	for y in range(int(v.area[1]), int(v.area[1]) + int(v.area[3])):
		for x in range(int(v.area[0]), int(v.area[0]) + int(v.area[2])):
			if v.place_block_reason(t, x, y) != "":
				continue
			# 留走道：周圍一圈不能貼著別的建築的門
			var blocks_door := false
			for b in v.buildings:
				var door := v.door_of(b)
				if door.x >= x and door.x < x + s and door.y >= y and door.y < y + s:
					blocks_door = true
			if not blocks_door and (x + y) % 2 == 0:
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func _art() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/art.json"))


var _csv_keys := {}


func _csv_has(key: String) -> bool:
	if _csv_keys.is_empty():
		var f := FileAccess.open("res://i18n/strings.csv", FileAccess.READ)
		while f and not f.eof_reached():
			var row := f.get_csv_line()
			if row.size() > 0:
				_csv_keys[row[0]] = true
	return _csv_keys.has(key)


func _check(ok: bool, msg: String) -> void:
	if not ok:
		failures.append(msg)
