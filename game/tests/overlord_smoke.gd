extends SceneTree
## 上級宗門與守山門之戰（GDD「外交與戰爭」第 2 階段版本）的無畫面測試。
## 失敗時印 FAIL 並以 exit code 1 結束；另外印出勝率、傷亡等平衡數字給人看。

var failures: Array[String] = []
var _csv: Dictionary = {}


func _init() -> void:
	_load_csv()
	_test_withhold_to_war()
	_test_surrender()
	_test_buyout()
	_test_independence()
	_test_captured_card()
	_test_save_mid_war()
	_balance_report()
	if failures.is_empty():
		print("OVERLORD PASS")
		quit(0)
	else:
		for m in failures:
			print("FAIL: ", m)
		quit(1)


# ── 暫緩納貢 → 欠款與不滿上升 → 滿 100 宣戰 → 預告天數後兵臨山門、時間停住
func _test_withhold_to_war() -> void:
	var s := _sect(1)
	s.set_tribute_withheld(true)
	var announced := -1
	for i in 400:
		s.tick_day()
		s.pending_card = {}
		if announced < 0 and not s.overlord_war.is_empty():
			announced = s.total_days
		if s.war_ready():
			break
	_check(s.tribute_debt > 0, "暫緩納貢後應該有欠款")
	_check(announced >= 0, "暫緩納貢一直不繳，不滿值滿了卻沒有宣戰")
	_check(s.war_ready(), "宣戰後敵軍一直沒有抵達")
	if s.war_ready():
		_check(s.total_days - announced >= int(s.data.overlord.war.warning_days) - 1, "敵軍抵達得比預告還快")
		var day_before := s.total_days
		s.tick_day()
		s.tick_day()
		_check(s.total_days == day_before, "兵臨山門、玩家還沒決定時，時間不應該往前走")
		var est := s.war_estimate(false)
		_check(est.key in ["OV_EST_SURE", "OV_EST_EVEN", "OV_EST_GRIM"], "勝算提示 key 不對：%s" % est.key)
		_check(int(est.count_theirs) == s.overlord_war.enemies.size(), "敵方人數估計不對")
		var r := s.war_fight(true)
		_check(r.has("result") and not r.lines.is_empty(), "開打後沒有戰報")
		for line in r.get("lines", []):
			_check(_csv.has(String(line.key)), "戰報缺翻譯 key：%s" % line.key)
		_check(s.overlord_war.is_empty(), "打完仗戰事應該清空")
		_check(s.tribute_debt == 0 or r.result == "win", "打輸後欠款應該一筆勾銷")
		_check(s.displeasure < 100.0, "打完仗不滿值應該回落")


func _test_surrender() -> void:
	var s := _sect(2)
	s.stones = 400
	_force_war(s, "punish")
	var cost := s.war_surrender_cost()
	var tribute_before := s.tribute_now
	var r := s.war_surrender()
	_check(r.get("result", "") == "surrender", "投降沒有成功")
	_check(s.stones == 400 - cost, "投降賠款金額不對")
	_check(s.tribute_now == tribute_before + int(s.data.overlord.war.surrender.tribute_add), "投降後貢金應該增加")
	_check(is_equal_approx(s.displeasure, float(s.data.overlord.war.surrender.displeasure)), "投降後不滿值不對")
	_check(s.overlord_war.is_empty(), "投降後戰事應該結束")


func _test_buyout() -> void:
	var s := _sect(3)
	s.displeasure = 90.0
	s.stones = 99999
	_check(s.buyout_block_reason() == "OV_TOO_ANGRY", "不滿太高時應該不肯談贖身")
	s.displeasure = 20.0
	s.tribute_debt = 15
	var cost := s.buyout_cost()
	_check(cost == s.tribute_now * int(s.data.overlord.buyout.tribute_months) + 15, "贖身價錢不對")
	_check(s.buy_freedom(), "條件都符合卻贖身失敗")
	_check(not s.vassal and s.tribute_debt == 0, "贖身後應該不是附庸、欠款清零")
	var before := s.stones
	var paid_month := false
	for i in 31:
		for ev in s.tick_day():
			if ev.type == "log" and ev.key == "OV_LOG_MONTH_FREE":
				paid_month = true
		s.pending_card = {}
	_check(paid_month, "贖身後的月結應該用「不用再納貢」的日誌")
	_check(s.buyout_block_reason() == "OV_NOT_VASSAL" and s.independence_block_reason() == "OV_NOT_VASSAL", "已經自由還能贖身或翻臉")
	_check(not s.trigger_card("overlord_raise"), "已經不是附庸，上級加價事件不該出現")


func _test_independence() -> void:
	# 打贏：用很強的宗門
	var s := _sect(4)
	for d in s.disciples:
		d.realm = 25
	_check(s.declare_independence(), "應該可以翻臉")
	_check(String(s.overlord_war.kind) == "independence", "翻臉後的戰事種類不對")
	_ready_now(s)
	var r := s.war_fight(false)
	_check(r.result == "win", "超強宗門打獨立決戰竟然輸了")
	_check(not s.vassal, "打贏獨立決戰應該擺脫附庸")
	# 打輸：很弱的宗門
	var w := _sect(5)
	for d in w.disciples:
		d.realm = 1
		d.root = 10
		d.constitution = 10
	var tribute_before := w.tribute_now
	w.declare_independence()
	_ready_now(w)
	var r2 := w.war_fight(false)
	_check(r2.result == "lose", "很弱的宗門打獨立決戰竟然贏了")
	_check(w.vassal, "打輸獨立決戰不該擺脫附庸")
	var expect := int(round((tribute_before + int(w.data.overlord.war.lose.tribute_add)) * float(w.data.overlord.independence.lose_tribute_mult)))
	_check(w.tribute_now == expect, "打輸獨立決戰後貢金應為 %d，得到 %d" % [expect, w.tribute_now])
	_check(w.independence_block_reason() == "OV_RETRY_LATER", "打輸後應該要等一陣子才能再翻臉")
	_check(r2.buffer == "", "掌門沒上陣，不該有戰敗緩衝")


# ── 掌門被俘：跳贖金事件卡，四個選項的效果
func _test_captured_card() -> void:
	var outcomes := {}
	for opt in 4:
		var s := _sect(10 + opt)
		s.data = s.data.duplicate(true)
		s.data.overlord.defeat_buffer.weights = {"captured": 1}
		for d in s.disciples:
			d.realm = 1
			d.root = 5
		s.master.realm = 1
		s.stones = 5000
		s.library.append("lieyan")
		_force_war(s, "punish")
		var r := s.war_fight(true)
		if r.result != "lose" or r.buffer != "captured":
			continue  # 這一局掌門剛好沒倒下或打贏了
		_check(s.pending_card.get("id", "") == "master_captured", "掌門被俘卻沒跳贖金事件")
		_check(s.ransom_due > 0 and s.card_option_cost(0) == s.ransom_due, "贖金選項的花費不對")
		_check(s.master.injured_days > 0, "被贖回的掌門應該帶傷")
		var people := s.disciples.size()
		var lib := s.library.size()
		var tribute := s.tribute_now
		var stones := s.stones
		if not s.card_option_ok(opt):
			continue
		s.resolve_card(opt)
		match opt:
			0:
				_check(s.stones == stones - s.ransom_due, "付贖金的金額不對")
			1:
				_check(s.library.size() == lib - 1, "交出功法後藏經閣應該少一本")
			2:
				_check(s.disciples.size() == people - 1, "交出人質後弟子應該少一位")
			3:
				_check(s.tribute_now > tribute, "被迫臣服後貢金應該加重")
		outcomes[opt] = true
	_check(outcomes.size() >= 2, "贖金事件的選項大多沒測到（%s）" % [outcomes.keys()])


func _test_save_mid_war() -> void:
	var s := _sect(20)
	_force_war(s, "punish")
	var saved := s.to_save()
	var t := SectSim.new(1)
	_check(t.load_save(saved), "戰事中存檔讀不回來")
	_check(t.war_ready() and t.overlord_war.enemies.size() == s.overlord_war.enemies.size(), "讀檔後戰事狀態不見了")
	var a := s.war_fight(false)
	var b := t.war_fight(false)
	_check(a.result == b.result and a.lines.size() == b.lines.size(), "讀檔後同一場仗打出不同結果")


# ── 平衡數字：放著跑到某一天才開戰，看勝率與傷亡
func _balance_report() -> void:
	for setup in [[120, "punish", false], [120, "punish", true], [360, "punish", false], [360, "punish", true], [540, "independence", true]]:
		var wins := 0
		var deaths := 0
		var buffers := {}
		var n := 30
		for i in n:
			var s := _sect(100 + i)
			for d in range(int(setup[0])):
				s.tick_day()
				s.pending_card = {}
				s.pending_private_duel = {}
				if s.war_ready():
					s.overlord_war = {}
			_force_war(s, String(setup[1]))
			var r := s.war_fight(bool(setup[2]))
			if r.result == "win":
				wins += 1
			deaths += r.deaths.size()
			if r.buffer != "":
				buffers[r.buffer] = int(buffers.get(r.buffer, 0)) + 1
		print("── 第 %d 天的%s（掌門%s）：勝 %d／%d，平均戰死 %.2f 人，戰敗緩衝 %s" % [setup[0],
			"懲戒戰" if setup[1] == "punish" else "獨立決戰", "上陣" if setup[2] else "不上陣", wins, n, float(deaths) / n, buffers])
		if setup[1] == "punish" and float(deaths) / n > 1.0:
			failures.append("懲戒戰平均戰死超過 1 人，太血腥了")


func _sect(seed_value: int) -> SectSim:
	var s := SectSim.new(seed_value)
	for loc in s.levels:
		if int(s.levels[loc]) == 0 and not s.is_free_plot(loc):
			s.levels[loc] = 1
	for loc in ["alchemy", "field", "dorm"]:
		s.levels[loc] = 1
		s.plot_types[loc] = loc
	return s


func _force_war(s: SectSim, kind: String) -> void:
	var events: Array[Dictionary] = []
	OverlordRules.start_war(s, kind, events)
	_ready_now(s)


func _ready_now(s: SectSim) -> void:
	s.overlord_war.arrive_day = s.total_days
	s.overlord_war.ready = true


func _load_csv() -> void:
	var f := FileAccess.open("res://i18n/strings.csv", FileAccess.READ)
	while not f.eof_reached():
		var row := f.get_csv_line()
		if row.size() > 0:
			_csv[row[0]] = true


func _check(ok: bool, msg: String) -> void:
	if not ok:
		failures.append(msg)
