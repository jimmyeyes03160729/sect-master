extends SceneTree
## 自由擴建地基煙霧測試：
## - 工坊空地可自由蓋複數座煉丹房／煉器房／符籙堂／弟子房
## - 靈土空地可自由蓋複數座靈田／靈獸園／聚靈陣
## - 同類設施倍率正確疊加（最高級＋每多一座 × extra_building_bonus）
## - 弟子房容量與聚靈陣龍脈等級正確累加
## - 拆除退還 50% 靈石、重置地基
## - 存檔讀回後 plot_types 與倍率一致

func _init() -> void:
	var sim := SectSim.new(12345, 6)
	sim.stones = 5000
	sim.levels["hall"] = 3

	assert(sim.is_free_plot("work_plot_1"), "work_plot_1 should be free plot")
	assert(sim.is_free_plot("agro_plot_1"), "agro_plot_1 should be free plot")
	assert(sim.is_free_plot("alchemy"), "alchemy plot should now be unified free workshop plot")
	assert(not sim.is_free_plot("hall"), "hall should remain fixed core plot")
	assert(not sim.start_build("work_plot_1"), "unnamed free plot cannot use start_build without type")
	assert(not sim.start_build_typed("work_plot_1", "field"), "work_plot_1 should reject field")
	assert(not sim.start_build_typed("agro_plot_1", "alchemy"), "agro_plot_1 should reject alchemy")

	# 蓋原本的煉丹房（1 級）
	assert(sim.start_build("alchemy"), "should start fixed alchemy")
	_finish_build(sim)
	var m1 := sim.building_mult("job_mult", "alchemy")
	assert(absf(m1 - 1.0) < 0.001, "1x Lv1 alchemy should be 1.0, got %s" % m1)

	# 在 work_plot_1 加蓋第二座煉丹房（1 級）
	assert(sim.start_build_typed("work_plot_1", "alchemy"), "should build alchemy on work_plot_1")
	_finish_build(sim)
	assert(sim.plot_type("work_plot_1") == "alchemy", "plot_type should be alchemy")
	assert(sim.building_count("alchemy") == 2, "should have 2 alchemy buildings")
	var m2 := sim.building_mult("job_mult", "alchemy")
	var exp_m2 := 1.0 + 1.0 * float(sim.data.buildings.extra_building_bonus)
	assert(absf(m2 - exp_m2) < 0.001, "2x Lv1 alchemy should be %s, got %s" % [exp_m2, m2])

	# 升級 work_plot_1 到 2 級
	assert(sim.start_build("work_plot_1"), "should upgrade built free plot")
	_finish_build(sim)
	var m2_up := sim.building_mult("job_mult", "alchemy")
	var jm: Array = sim.data.buildings.job_mult
	var bonus := float(sim.data.buildings.extra_building_bonus)
	var exp_m2_up := float(jm[2]) + float(jm[1]) * bonus
	assert(absf(m2_up - exp_m2_up) < 0.001, "Lv2 + Lv1 alchemy should be %s, got %s" % [exp_m2_up, m2_up])

	# 在 work_plot_2 加蓋第二座弟子房，驗證容量累加
	var base_cap := sim.capacity()
	assert(sim.start_build_typed("work_plot_2", "dorm"), "should build dorm on work_plot_2")
	_finish_build(sim)
	assert(sim.capacity() > base_cap, "extra dorm should increase capacity: %d -> %d" % [base_cap, sim.capacity()])

	# 在 agro_plot_1 與 agro_plot_2 加蓋複數靈田
	assert(sim.start_build("field"), "should build fixed field")
	_finish_build(sim)
	assert(sim.start_build_typed("agro_plot_1", "field"), "should build 2nd field")
	_finish_build(sim)
	assert(sim.start_build_typed("agro_plot_2", "field"), "should build 3rd field")
	_finish_build(sim)
	assert(sim.building_count("field") == 3, "should have 3 fields")
	var f_mult := sim.building_mult("job_mult", "field")
	var exp_f := 1.0 + 2.0 * float(sim.data.buildings.extra_building_bonus)
	assert(absf(f_mult - exp_f) < 0.001, "3x Lv1 field should be %s, got %s" % [exp_f, f_mult])

	# 存檔讀回驗證
	var snap := sim.to_save()
	var sim2 := SectSim.new(1, 5)
	assert(sim2.load_save(snap), "load_save should succeed")
	assert(sim2.plot_type("work_plot_1") == "alchemy", "loaded plot_type should match")
	assert(sim2.building_count("field") == 3, "loaded field count should be 3")
	assert(absf(sim2.building_mult("job_mult", "alchemy") - m2_up) < 0.001, "loaded alchemy mult should match")

	# 拆除驗證
	var before_stones := sim.stones
	var expected_refund := sim.demolish_refund("work_plot_1")
	assert(expected_refund > 0, "refund should be positive")
	assert(sim.demolish_plot("work_plot_1"), "demolish should succeed")
	assert(sim.stones == before_stones + expected_refund, "stones should include refund")
	assert(sim.building_level("work_plot_1") == 0, "demolished plot level should be 0")
	assert(sim.plot_type("work_plot_1") == "", "demolished plot type should be empty")
	assert(sim.building_count("alchemy") == 1, "alchemy count should drop back to 1")
	assert(not sim.demolish_plot("hall"), "fixed core plot cannot be demolished")

	# 1A) 軟工位與擁擠懲罰驗證：1 座 Lv1 煉丹房有 2 個工位，塞 4 個人會擁擠降效
	assert(sim.work_slots_for("alchemy") == 2, "1x Lv1 alchemy should have 2 slots")
	for i in range(4):
		sim.assign_job(sim.disciples[i].id, "alchemist")
	assert(sim.workers_at("alchemy") == 4, "should have 4 alchemists")
	var per := float(sim.data.buildings.crowding_mult_per_extra)
	var want_c := (2.0 + per + per * per) / 4.0
	assert(absf(sim.crowding_mult("alchemy") - want_c) < 0.001, "4 workers in 2 slots should average %s, got %s" % [want_c, sim.crowding_mult("alchemy")])

	# 3) 同類多座自動甲／乙編號
	assert(sim.plot_suffix_key("field") == "NUM_1", "first field should be NUM_1")
	assert(sim.plot_suffix_key("agro_plot_1") == "NUM_2", "second field should be NUM_2")
	assert(sim.plot_suffix_key("alchemy") == "", "single alchemy should have no suffix")

	# 1) 弟子房拆除超住防呆 + 2) 升級預覽容量不倒退
	assert(sim.capacity_after_upgrade("work_plot_2") > sim.capacity(), "dorm upgrade preview should increase total capacity")
	assert(sim.capacity_after_upgrade("dorm") > sim.capacity(), "fixed dorm upgrade preview should increase total capacity")
	while sim.disciples.size() <= base_cap:
		sim.recruit(sim.make_candidate("walkin"))
	assert(sim.demolish_block_reason("work_plot_2") == "UI_DEMOLISH_DORM_IN_USE", "should block dorm demolish when overcrowded")
	assert(not sim.demolish_plot("work_plot_2"), "demolish_plot should refuse overcrowded dorm")

	# 3) 事件卡條件 max_building_level 涵蓋自由地基
	assert(sim.demolish_plot("alchemy"), "unified alchemy plot can be demolished")
	assert(sim.start_build_typed("work_plot_1", "alchemy"), "rebuild alchemy on free plot")
	_finish_build(sim)
	assert(sim.max_building_level("alchemy") == 1, "max_building_level should include free plot alchemy")

	# 4) 龍脈滿級後禁止白花靈石蓋/升聚靈陣
	sim.levels["hall"] = 4
	sim.plot_types["array"] = "array"
	sim.levels["array"] = 4
	assert(sim.vein_level() == int(sim.data.economy.vein.max), "vein should be at max")
	assert(sim.build_block_reason("agro_plot_3", "array") == "UI_VEIN_MAX", "should block extra array at max vein")
	assert(not sim.start_build_typed("agro_plot_3", "array"), "start_build_typed should reject array at max vein")

	print("FREE PLOTS PASS — multi-build, stacking, save/load, demolish & 4 edge-case guards verified")
	quit()


func _finish_build(sim: SectSim) -> void:
	assert(not sim.construction.is_empty(), "expected active construction")
	sim.construction.done = float(sim.construction.need)
	sim._build_units = 1.0
	var evs: Array[Dictionary] = []
	sim._progress_construction(evs)
	assert(sim.construction.is_empty(), "construction should finish")
