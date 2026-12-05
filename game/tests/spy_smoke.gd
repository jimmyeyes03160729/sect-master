extends SceneTree
## 臥底（上級宗門、黑道）的無畫面測試。失敗時印 FAIL 並以 exit code 1 結束；另外印出識破速度給人看。

var failures: Array[String] = []


func _init() -> void:
	_test_roll()
	_test_sabotage_and_detect()
	_test_handle()
	_test_turned_helps()
	_test_exchange_card()
	_test_save()
	_report()
	if failures.is_empty():
		print("SPY PASS")
		quit(0)
	else:
		for m in failures:
			print("FAIL: ", m)
		quit(1)


# ── 招收時擲骰：沒有上級也沒仇就不會有臥底；孤兒不會是臥底；黑道要有仇
func _test_roll() -> void:
	var s := _sect(1)
	s.vassal = false
	s.grudge = 0
	var n := 0
	for i in 300:
		if s.make_candidate("bought").get("spy", "") != "":
			n += 1
	_check(n == 0, "沒有上級宗門也沒結仇時不應有臥底（%d）" % n)
	s.grudge = 2
	var gang := 0
	var orphan := 0
	for i in 600:
		if String(s.make_candidate("bought").get("spy", "")) == "gang":
			gang += 1
		if String(s.make_candidate("orphan").get("spy", "")) != "":
			orphan += 1
	_check(gang > 0, "黑道結仇後人牙子賣的人裡應該有黑道臥底")
	_check(orphan == 0, "孤兒不應該是臥底")
	var s2 := _sect(2)
	s2.vassal = true
	var ov := 0
	for i in 200:
		if String(s2.make_candidate("envoy").get("spy", "")) == "overlord":
			ov += 1
	_check(ov > 80, "上級送來的交流弟子大多是上級的臥底（%d/200）" % ov)


# ── 臥底每月動手、累積嫌疑，最後被識破並跳出「抓到臥底」卡
func _test_sabotage_and_detect() -> void:
	var s := _sect(3)
	s.vassal = true
	var d := s.disciples[1]
	d.spy = "overlord"
	d.loyalty = 30.0
	var start_disp := s.displeasure
	var found_month := -1
	for m in 36:
		_run_month(s)
		if s.pending_card.get("id", "") == "spy_caught":
			found_month = m + 1
			break
	_check(found_month > 0, "上級臥底三年內一直沒被識破")
	_check(d.spy_suspicion > 0, "臥底應該動過手（嫌疑累積）")
	_check(s.displeasure > start_disp or _has_log(s, "LOG_SPY_STEAL"), "上級臥底應該造成走漏或失竊")
	_check(int(s.pending_card.get("target", -1)) == d.id, "抓到臥底的卡主角要是那位臥底")


# ── 三種處置
func _test_handle() -> void:
	for action in ["expel", "turn", "harsh", "flee"]:
		var s := _sect(4)
		s.vassal = true
		var d := s.disciples[1]
		d.spy = "overlord"
		d.spy_known = true
		var n := s.disciples.size()
		var disp := s.displeasure
		var stones := s.stones
		SpyRules.handle(s, d, action)
		match action:
			"expel":
				_check(s.disciples.size() == n - 1 and s.displeasure > disp, "逐出臥底要除名、上級更不滿")
			"turn":
				_check(s.disciples.size() == n and d.spy_turned, "策反後臥底留下且標成已策反")
			"harsh":
				_check(s.disciples.size() == n - 1 and s.disciples[0].deter_days > 0, "殺雞儆猴後全宗不敢偷懶")
			"flee":
				_check(s.disciples.size() == n - 1 and s.stones < stones, "策反失敗臥底要捲款逃走")


# ── 策反的上級臥底每月讓不滿下降，不再搞破壞
func _test_turned_helps() -> void:
	var s := _sect(5)
	s.vassal = true
	s.displeasure = 50.0
	var d := s.disciples[1]
	d.spy = "overlord"
	d.spy_known = true
	d.spy_turned = true
	var events: Array[Dictionary] = []
	SpyRules.month(s, events)
	_check(s.displeasure < 50.0, "策反的臥底應該讓上級不滿下降")
	_check(s.pending_card.is_empty(), "已策反的臥底不應再跳抓臥底的卡")


# ── 交流弟子事件：收下後多一人，而且看不出是臥底
func _test_exchange_card() -> void:
	var s := _sect(6)
	s.vassal = true
	s.total_days = 200
	s.levels["dorm"] = 3
	s.plot_types["dorm"] = "dorm"
	var ok := false
	for i in 30:
		s.pending_card = {}
		if s.trigger_card("overlord_exchange") and s.pending_card.has("cand"):
			ok = true
			break
	_check(ok, "交流弟子事件要帶一位候選人")
	if ok:
		var n := s.disciples.size()
		s.resolve_card(0)
		_check(s.disciples.size() == n + 1, "收下交流弟子後人數 +1")
		var newest: Disciple = s.disciples[s.disciples.size() - 1]
		_check(not newest.spy_known, "交流弟子剛入門時不應已被識破")


func _test_save() -> void:
	var s := _sect(7)
	s.disciples[1].spy = "gang"
	s.disciples[1].spy_suspicion = 3
	var s2 := SectSim.new(1)
	s2.load_save(s.to_save())
	_check(s2.disciples[1].spy == "gang" and s2.disciples[1].spy_suspicion == 3, "存檔讀回後臥底身分還在")


# ── 平衡：有沒有執法長老，平均幾個月識破
func _report() -> void:
	for with_enforcer in [false, true]:
		var total := 0
		var runs := 20
		for r in runs:
			var s := _sect(100 + r)
			s.vassal = true
			var d := s.disciples[1]
			d.spy = "overlord"
			d.loyalty = 40.0
			if with_enforcer:
				s.appoint_enforcer(s.disciples[2].id)
			var months := 60
			for m in 60:
				_run_month(s)
				if d.spy_known:
					months = m + 1
					break
			total += months
		print("  臥底平均 %.1f 個月被識破（%s）" % [total / 20.0, "有執法長老" if with_enforcer else "沒有長老"])


func _run_month(s: SectSim) -> void:
	var events: Array[Dictionary] = []
	SpyRules.month(s, events)


func _has_log(s: SectSim, key: String) -> bool:
	for h in s.history:
		if String(h.get("key", "")) == key:
			return true
	return false


func _sect(seed_value: int) -> SectSim:
	var s := SectSim.new(seed_value)
	s.stones = 500
	return s


func _check(ok: bool, msg: String) -> void:
	if not ok:
		failures.append(msg)
