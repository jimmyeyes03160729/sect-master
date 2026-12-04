extends SceneTree
## 自由地基「設施類型」與「地基 id」不能混用的回歸測試（Code Review 第 1～3 點），
## 另外檢查擁擠曲線（加人產出不會變少）與施工人數、遞補（第 4、5 點）。
## 情境：設施蓋在不同名的地基上、同名地基上蓋了別的設施、一座都沒蓋。
## 執行：godot --headless --path game --script res://tests/plot_type_ids_smoke.gd，最後要印出 PASS。
## 失敗時印 FAIL 並以 exit code 1 結束（不用 assert，免得失敗時卡住）。

var failures: Array[String] = []


func _init() -> void:
	var jm: Array = GameData.get_all().buildings.job_mult
	var dm: Array = GameData.get_all().buildings.dorm_mood

	# 1. 煉丹房蓋在 work_plot_1，名叫 alchemy 的地基空著：倍率與產出都要正常
	var a := _empty_sect()
	_put(a, "work_plot_1", "alchemy", 2)
	_near(a.building_mult("job_mult", "alchemy"), float(jm[2]), "煉丹房在 work_plot_1 的 job_mult")
	_check(a._job_location_ready("alchemist"), "煉丹房在 work_plot_1 時煉丹師應該能上班")
	var away := _pills_in_30_days(a)
	var home := _empty_sect()
	_put(home, "alchemy", "alchemy", 2)
	var same := _pills_in_30_days(home)
	_check(away > 0.0, "煉丹房不在同名地基時 30 天產出是 0")
	_check(absf(away - same) <= same * 0.25, "煉丹房換地基後產出差太多：%.1f vs %.1f" % [away, same])

	# 2. 名叫 alchemy 的地基蓋了 4 級煉器房，真正的煉丹房在 work_plot_1 是 1 級
	var b := _empty_sect()
	_put(b, "alchemy", "forge", 4)
	_put(b, "work_plot_1", "alchemy", 1)
	_near(b.building_mult("job_mult", "alchemy"), float(jm[1]), "煉丹房 1 級的 job_mult（同名地基是煉器房）")
	_near(b.building_mult("job_mult", "forge"), float(jm[4]), "煉器房 4 級的 job_mult")
	_check(b.max_building_level("alchemy") == 1, "max_building_level(alchemy) 應為 1，得到 %d" % b.max_building_level("alchemy"))
	_check(b.max_building_level("forge") == 4, "max_building_level(forge) 應為 4")
	_check(b.max_building_level("talisman") == 0, "沒蓋的設施 max_building_level 應為 0")

	# 3. 弟子房蓋在 work_plot_2（3 級），名叫 dorm 的地基空著；以及 dorm 地基上蓋了煉丹房、沒有弟子房
	var c := _empty_sect()
	_put(c, "work_plot_2", "dorm", 3)
	_near(c.building_mult("dorm_mood", "dorm"), float(dm[3]), "弟子房在 work_plot_2 的 dorm_mood")
	var d := _empty_sect()
	_put(d, "dorm", "alchemy", 4)
	_near(d.building_mult("dorm_mood", "dorm"), float(dm[0]), "沒有弟子房時的 dorm_mood")
	_check(d.max_building_level("dorm") == 0, "dorm 地基蓋了煉丹房，max_building_level(dorm) 應為 0")

	# 4. 站位：在 alchemy 地基上蓋煉器房的雜役要去工地，不是去 work_plot_1 的煉丹房
	var e := _empty_sect()
	_put(e, "work_plot_1", "alchemy", 1)
	e.stones = 9999
	_check(e.start_build_typed("alchemy", "forge"), "應能在 alchemy 地基開工蓋煉器房")
	var builder := e.get_disciple(int(e.construction.get("builder_id", -1)))
	_check(builder != null, "開工後要有施工雜役")
	if builder != null:
		e._set_activity(builder, "work")
		_check(builder.location == "alchemy", "施工雜役的 location 應是工地地基 id")
		_check(e.stand_location(builder) == "alchemy", "施工雜役應站在工地（alchemy 地基），得到 %s" % e.stand_location(builder))
	var worker: Disciple = null
	for x in e.disciples:
		if builder == null or x.id != builder.id:
			worker = x
			break
	worker.job = "alchemist"
	e._set_activity(worker, "work")
	_check(e.stand_location(worker) == "work_plot_1", "煉丹師應站在 work_plot_1 的煉丹房，得到 %s" % e.stand_location(worker))
	# 休養地點是 dorm，但一座弟子房都沒有、dorm 地基上蓋的是煉丹房：不能走進煉丹房
	var f := _empty_sect()
	_put(f, "dorm", "alchemy", 2)
	var rester: Disciple = f.disciples[0]
	f._set_activity(rester, "rest")
	_check(f.stand_location(rester) == "plaza", "沒有弟子房時休養的人應去廣場，得到 %s" % f.stand_location(rester))
	# 同類兩座：依弟子編號分散
	var g := _empty_sect()
	_put(g, "alchemy", "alchemy", 1)
	_put(g, "work_plot_3", "alchemy", 1)
	var spots := {}
	for x in g.disciples:
		x.job = "alchemist"
		g._set_activity(x, "work")
		spots[g.stand_location(x)] = true
	_check(spots.size() == 2, "兩座煉丹房時，煉丹師應分散到兩座，得到 %s" % [spots.keys()])

	# 5. 擁擠：1 座 1 級煉丹房（2 個工位），1～20 人的總產出要一路不減，而且超員後每多一人加得越來越少
	var h := _empty_sect()
	_put(h, "alchemy", "alchemy", 1)
	var last_total := 0.0
	var last_gain := 99.0
	for n in range(1, 21):
		for i in h.disciples.size():
			h.disciples[i].job = "alchemist" if i < n else "chores"
		while h.disciples.size() < n:
			h.disciples.append(_clone(h, h.disciples.size()))
			h.disciples[-1].job = "alchemist"
		var total := float(h.workers_at("alchemy")) * h.crowding_mult("alchemy")
		var gain := total - last_total
		_check(total >= last_total - 0.0001, "擁擠：%d 人總產出 %.3f 比 %d 人 %.3f 少" % [n, total, n - 1, last_total])
		if n > 3:
			_check(gain <= last_gain + 0.0001, "擁擠：超員後每多一人的增加量應遞減（%d 人）" % n)
		last_gain = gain
		last_total = total

	# 6. 施工：每天最多 max_builders 名雜役去工地；排到的人受傷時其他雜役遞補，工地照樣有進度
	var k := _empty_sect()
	k.stones = 9999
	for x in k.disciples:
		x.job = "chores"
	_check(k.start_build_typed("work_plot_1", "alchemy"), "應能開工")
	k.construction.need = 9999.0
	var cap := k.max_builders()
	var max_seen := 0
	for i in 20:
		k.tick_day()
		max_seen = maxi(max_seen, (k.construction.get("builders", []) as Array).size())
	_check(max_seen <= cap, "同一天去工地的雜役超過 max_builders（%d > %d）" % [max_seen, cap])
	_check(cap < 2 or max_seen == cap, "20 天內應該有幾天湊滿 %d 名雜役施工，最多只有 %d" % [cap, max_seen])
	var done_before := float(k.construction.done)
	for x in k.disciples:
		if x.id in k.construction.get("builders", []):
			x.injured_days = 30  # 今天排到的人都受傷
	for i in 10:
		k.tick_day()
	_check(float(k.construction.done) > done_before, "排到的雜役受傷後沒有人遞補，工地 10 天沒進度")

	if failures.is_empty():
		print("PLOT TYPE IDS PASS")
		quit(0)
	else:
		for msg in failures:
			print("FAIL: ", msg)
		quit(1)


func _empty_sect() -> SectSim:
	var s := SectSim.new(11, 6)
	for loc in s.levels:
		s.levels[loc] = 0
	s.levels["hall"] = 4
	s.plot_types = {}
	s.construction = {}
	return s


func _put(s: SectSim, loc: String, btype: String, lv: int) -> void:
	s.levels[loc] = lv
	if s.is_free_plot(loc):
		s.plot_types[loc] = btype


func _pills_in_30_days(s: SectSim) -> float:
	for x in s.disciples:
		x.job = "alchemist"
	var before := float(s.stock.get("pill", 0.0))
	for i in 30:
		s.tick_day()
	return float(s.stock.get("pill", 0.0)) - before


func _clone(s: SectSim, idx: int) -> Disciple:
	var d := Disciple.new()
	d.load_save(s.disciples[0].to_save())
	d.id = 1000 + idx
	return d


func _check(ok: bool, msg: String) -> void:
	if not ok:
		failures.append(msg)


func _near(got: float, want: float, what: String) -> void:
	if absf(got - want) > 0.001:
		failures.append("%s：應為 %s，得到 %s" % [what, want, got])
