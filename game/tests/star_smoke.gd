extends SceneTree
## 宗門升星（1 星升 2 星）的無畫面測試。失敗時印 FAIL 並以 exit code 1 結束。

var failures: Array[String] = []


func _init() -> void:
	var s := SectSim.new(7)
	_check(s.star == 1, "開局是 1 星")
	_check(s.star_block_reason() == "STAR_NOT_READY", "開局條件不足不能升星")
	_check(not s.promote_star(), "條件不足時升星要失敗")
	for c in s.star_checklist():
		_check(_csv_has(String(c.key)), "缺翻譯 key：%s" % c.key)

	# 1 星宗門的建築最高 3 級
	s.levels["hall"] = 3
	s.stones = 9999
	_check(s.build_block_reason("hall") == "UI_NEED_STAR", "1 星時議事大廳不能升到 4 級（%s）" % s.build_block_reason("hall"))

	_meet_all(s)
	var reasons := []
	for c in s.star_checklist():
		if not c.ok:
			reasons.append(c.key)
	_check(s.star_block_reason() == "", "條件都達成後應可升星：%s" % str(reasons))
	var cap_before := s.capacity()
	var stones_before := s.stones
	_check(s.promote_star(), "升星成功")
	_check(s.star == 2, "升星後是 2 星")
	_check(s.stones == stones_before - int(s.data.stars.levels["2"].need.stones), "升星大典要扣靈石")
	_check(String(s.pending_card.get("id", "")) == "star_ceremony", "升星後跳升星大典卡")
	_check(s.capacity() > cap_before, "2 星後弟子房床位變多（%d → %d）" % [cap_before, s.capacity()])
	_check(s.build_block_reason("hall") != "UI_NEED_STAR", "2 星後可以蓋到 4 級")
	_check(s.star_block_reason() == "STAR_MAX", "目前資料只有到 2 星")
	s.resolve_card(1)

	# 鄰宗道賀：到日子會跳卡
	var saw_visit := false
	for i in 90:
		s.tick_day()
		if String(s.pending_card.get("id", "")) == "star_visitors":
			saw_visit = true
			break
		if not s.pending_card.is_empty():
			var ok_opts: Array[int] = []
			for j in s.data.stories.events[s.pending_card.id].options.size():
				if s.card_option_ok(j):
					ok_opts.append(j)
			if ok_opts.is_empty():
				s.pending_card = {}
			else:
				s.resolve_card(ok_opts[0])
	_check(saw_visit, "升星後 90 天內鄰宗要來道賀")

	# 存檔
	var s2 := SectSim.new(1)
	s2.load_save(s.to_save())
	_check(s2.star == 2, "存檔讀回後還是 2 星")

	# 氣運基準：2 星後每天往 60 拉
	s2.fortune = 50.0
	for i in 400:
		s2.fortune += (50.0 + StarRules.unlock(s2, "fortune_base") - s2.fortune) * float(s2.data.economy.fortune.drift)
	_check(s2.fortune > 58.0, "2 星的氣運基準較高（%.1f）" % s2.fortune)

	if failures.is_empty():
		print("STAR PASS")
		quit(0)
	else:
		for m in failures:
			print("FAIL: ", m)
		quit(1)


func _meet_all(s: SectSim) -> void:
	var n: Dictionary = s.data.stars.levels["2"].need
	s.vassal = false
	s.master.realm = int(n.master_realm)
	for b in n.buildings:
		s.levels[b] = int(n.buildings[b])
		s.plot_types[b] = b
	s.levels["dorm"] = 4
	s.plot_types["dorm"] = "dorm"
	while s.disciples.size() < int(n.disciples):
		s.recruit(s.make_candidate("orphan"), 0.0)
	for i in int(n.skilled):
		s.disciples[i].realm = int(n.skilled_realm)
	s.stones = 2000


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
