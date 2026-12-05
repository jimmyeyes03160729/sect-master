extends SceneTree
## 工務／傳功／外務長老（GDD「長老」一節第 2 階段版本）的無畫面測試。
## 失敗時印 FAIL 並以 exit code 1 結束。

var failures: Array[String] = []


func _init() -> void:
	_test_appoint_rules()
	_test_works()
	_test_teaching()
	_test_envoy()
	_test_styles()
	_test_save()
	if failures.is_empty():
		print("ELDER PASS")
		quit(0)
	else:
		for m in failures:
			print("FAIL: ", m)
		quit(1)


# ── 任命、卸任、一人一職、一職一人、改派或除名會清掉職位
func _test_appoint_rules() -> void:
	var s := _sect(11)
	var a := s.disciples[0]
	var b := s.disciples[1]
	s.appoint_elder("works", a.id)
	_check(s.elder_of("works") == a and a.job == "works_elder", "任命工務長老後職位與職司要對上")
	s.appoint_elder("teaching", a.id)
	_check(s.elder_of("works") == null and s.elder_of("teaching") == a, "同一人換職位時要卸下原本的職位")
	s.appoint_elder("teaching", b.id)
	_check(s.elder_of("teaching") == b and a.job == "chores", "職位換人時舊的人要回去打雜")
	s.appoint_enforcer(b.id)
	_check(s.elder_of("teaching") == null and s.enforcer_id == b.id, "改任執法長老要卸下傳功長老")
	s.appoint_elder("envoy", a.id)
	s.assign_job(a.id, "alchemist")
	_check(s.elder_of("envoy") == null, "改派一般職司要卸下外務長老")
	s.appoint_elder("envoy", a.id)
	s.appoint_elder("envoy", a.id)
	_check(s.elder_of("envoy") == null, "再按一次任命同一職位＝卸任")
	s.appoint_elder("envoy", a.id)
	s.remove_disciple(a)
	_check(s.elder_of("envoy") == null and not s.elders.has("envoy"), "弟子除名後職位要空出來")
	_check(s.effective_job(b) == "enforcer", "長老職司不應被改成打雜")


# ── 工務長老：施工更快、多一名雜役
func _test_works() -> void:
	var plain := _build_days(21, false)
	var with_elder := _build_days(21, true)
	_check(with_elder < plain, "有工務長老施工應該更快（%d 天 vs %d 天）" % [with_elder, plain])
	var s := _sect(21)
	var base := s.max_builders()
	s.appoint_elder("works", _calm(s, 0).id)
	_check(s.max_builders() == base + 1, "工務長老在崗時多派一名雜役")
	print("  工務長老：蓋煉丹房 %d 天 → %d 天" % [plain, with_elder])


func _build_days(seed_value: int, elder: bool) -> int:
	var s := _sect(seed_value)
	s.levels["hall"] = 3
	s.levels["alchemy"] = 1
	s.stones = 5000
	if elder:
		s.appoint_elder("works", _calm(s, 0).id)
	for d in s.disciples:
		if s.elder_post_of(d) == "" and d.id != s.enforcer_id:
			s.assign_job(d.id, "chores")
	if not s.start_build("alchemy"):
		failures.append("測試用的煉丹房升級開不了工")
		return 0
	for i in 400:
		s.tick_day()
		s.pending_card = {}
		if s.construction.is_empty():
			return i + 1
	return 400


# ── 傳功長老：修煉倍率提高（掌門不吃）
func _test_teaching() -> void:
	var s := _sect(31)
	var d := s.disciples[2]
	var before := s.cultivation_mult(d)
	var m_before := s.cultivation_mult(s.master)
	s.appoint_elder("teaching", _calm(s, 0).id)
	_check(s.cultivation_mult(d) > before, "傳功長老應該提高弟子修煉速度")
	_check(is_equal_approx(s.cultivation_mult(s.master), m_before), "傳功長老不影響掌門")


# ── 外務長老：賣貨更多、送禮消更多氣、投降賠款更少、談判選項成功率加成
func _test_envoy() -> void:
	var plain := _sell(41, false)
	var with_elder := _sell(41, true)
	_check(with_elder > plain, "外務長老應該提高賣給收貨商人的收入（%d vs %d）" % [with_elder, plain])
	var s := _sect(42)
	s.displeasure = 80.0
	s.send_overlord_gift()
	var relief_plain := 80.0 - s.displeasure
	var s2 := _sect(42)
	s2.appoint_elder("envoy", _calm(s2, 0).id)
	s2.displeasure = 80.0
	s2.send_overlord_gift()
	var relief_elder := 80.0 - s2.displeasure
	_check(relief_elder > relief_plain, "外務長老送禮應該消更多不滿（%.1f vs %.1f）" % [relief_elder, relief_plain])
	s.stones = 1000
	s2.stones = 1000
	_check(s2.war_surrender_cost() < s.war_surrender_cost(), "外務長老應該讓投降賠款變少")
	var opt_found := false
	var evs: Variant = s.data.stories.events
	for ev in (evs.values() if evs is Dictionary else evs):
		for o in ev.options:
			if String(o.get("bonus", "")) == "envoy":
				opt_found = true
	_check(opt_found, "討價還價選項要標 bonus=envoy")
	print("  外務長老：賣貨 %d → %d，送禮消氣 %.1f → %.1f" % [plain, with_elder, relief_plain, relief_elder])


func _sell(seed_value: int, elder: bool) -> int:
	var s := _sect(seed_value)
	if elder:
		s.appoint_elder("envoy", _calm(s, 0).id)
	s.stock["pill"] = 20.0
	s.stock["herb"] = 20.0
	return s.sell_to_trader()


# ── 作風：敷衍的比較弱；貪財的會揩油並寫日誌
func _test_styles() -> void:
	var s := _sect(51)
	var d := _calm(s, 0)
	s.appoint_elder("envoy", d.id)
	var normal := ElderRules.power(s, "envoy")
	d.traits.assign(["lazy"])
	var lazy := ElderRules.power(s, "envoy")
	_check(lazy < normal, "敷衍了事的長老效果要比較弱")
	d.traits.assign(["greedy"])
	var total := 0
	for i in 200:
		total += ElderRules.skim(s, "envoy", 100)
	_check(total > 0, "貪財的長老應該會揩油")
	var logged := false
	for h in s.history:
		if String(h.get("key", "")) == "LOG_ELDER_SKIM":
			logged = true
	_check(logged, "揩油要寫進日誌")
	d.injured_days = 5
	_check(not ElderRules.on_duty(s, "envoy") and ElderRules.effect(s, "envoy", "trade_price") == 0.0, "受傷的長老效果暫停")


# ── 存檔讀回後職位還在
func _test_save() -> void:
	var s := _sect(61)
	s.appoint_elder("works", s.disciples[0].id)
	s.appoint_elder("envoy", s.disciples[1].id)
	var s2 := SectSim.new(1)
	s2.load_save(s.to_save())
	_check(s2.elder_of("works") != null and s2.elder_of("works").id == s.disciples[0].id, "存檔讀回後工務長老還在")
	_check(s2.elder_of("envoy") != null, "存檔讀回後外務長老還在")


## 找一個沒有作風個性（勤奮、貪財、懶惰）的弟子，讓測試結果不受作風影響；必要時清掉個性。
func _calm(s: SectSim, idx: int) -> Disciple:
	var d := s.disciples[idx]
	d.traits.assign([])
	d.injured_days = 0
	d.punish_days = 0
	return d


func _sect(seed_value: int) -> SectSim:
	var s := SectSim.new(seed_value)
	for loc in s.levels:
		if int(s.levels[loc]) == 0 and not s.is_free_plot(loc):
			s.levels[loc] = 1
	for loc in ["alchemy", "field", "dorm"]:
		s.levels[loc] = 1
		s.plot_types[loc] = loc
	return s


func _check(ok: bool, msg: String) -> void:
	if not ok:
		failures.append(msg)
