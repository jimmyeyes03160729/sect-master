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
		if sim.disciples.size() != 5:
			failures.append("run %d: 弟子數不是 5" % run)
		for i in DAYS:
			var events := sim.tick_day()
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


var _csv_keys: Dictionary = {}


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
