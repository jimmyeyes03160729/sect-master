extends SceneTree
## Run only in an isolated project with a separate application name/save path.

var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, detail: String) -> void:
	if not ok:
		failures.append(detail)


func _press(where: Node, label: String) -> bool:
	for b: Button in where.find_children("*", "Button", true, false):
		if b.text == label and not b.disabled:
			b.pressed.emit()
			return true
	return false


func _run() -> void:
	if not String(ProjectSettings.get_setting("application/config/name")).begins_with("sect-rename-"):
		push_error("Run in an isolated project copy with an app name beginning sect-rename-.")
		quit(1)
		return
	var main := preload("res://scripts/view/main.gd").new()
	main.run_founder_setup = false
	root.add_child(main)
	await process_frame
	main.speed = 0
	var sim: SectSim = main.sim
	var master: Disciple = sim.master
	var d: Disciple = sim.disciples[0]
	var other: Disciple = sim.disciples[1]
	var old_name := d.name
	var other_name := other.name
	var overlord := sim.overlord_name
	var initial_master := master.name
	var initial_weapon := d.weapon_id
	var member_id := d.id
	sim._add_log("LOG_RECRUIT", {"name": old_name}, {"src": "UI_MASTER"})
	var historical: Dictionary = sim.history.back()
	_check(sim.rename_member(999999, "外門") == "UI_RENAME_NOT_MEMBER", "nonmember IDs cannot be renamed")
	_check(sim.rename_member(d.id, "甲\u202E乙") == "UI_RENAME_INVALID", "bidi control rejected")
	_check(sim.rename_member(d.id, "甲\n乙") == "UI_RENAME_INVALID", "line break rejected")
	_check(sim.rename_member(d.id, "　  ") == "UI_RENAME_EMPTY", "Unicode blank rejected")
	main._set_tab(0)
	var row: Button
	for b: Button in main._list_box.get_children():
		if b.get_meta("id", -1) == d.id:
			row = b
			break
	row.pressed.emit()
	_check(main._card.visible and main._selected_id == d.id, "roster opens disciple card")
	_check(_press(main._card_box, tr("UI_RENAME")), "disciple card provides rename action")
	var input: LineEdit = main._event_box.find_children("*", "LineEdit", true, false).front() as LineEdit
	input.text = "甲".repeat(13)
	_check(_press(main._event_box, tr("UI_RENAME_SAVE")), "submit long input")
	_check(main._event_panel.visible and d.name == old_name, "long name blocks save and keeps form")
	input.text = other_name
	_press(main._event_box, tr("UI_RENAME_SAVE"))
	_check(main._event_panel.visible and d.name == old_name, "duplicate name blocks save")
	input.text = "無須改名"
	_check(_press(main._event_box, tr("UI_RENAME_CANCEL")), "cancel button closes modal")
	_check(not main._event_panel.visible and d.name == old_name, "cancel leaves original name in memory")
	_press(main._card_box, tr("UI_RENAME"))
	input = main._event_box.find_children("*", "LineEdit", true, false).front() as LineEdit
	input.text = "　[img]甲 "
	_press(main._event_box, tr("UI_RENAME_SAVE"))
	_check(not main._event_panel.visible and d.name == "[img]甲", "trim name at both ends and apply literally")
	_check((row.find_child("Name", true, false) as Label).text == d.name, "disciple name updates roster")
	_check(main._sprites[d.id].display_name == d.name, "disciple map name updates")
	_check(main._log_view.get_parsed_text().contains("[img]甲"), "player's bracket text is not interpreted as BBCode")
	_check(historical.params.name == old_name, "historical log retains original name")
	_check(d.id == member_id and d.weapon_id == initial_weapon and other.name == other_name, "rename preserves identity and neighboring characters")
	var master_row: Button = main._list_box.get_child(0)
	master_row.pressed.emit()
	_check(main._master_open and master.name == initial_master, "roster opens master card")
	_check(_press(main._card_box, tr("UI_RENAME")), "master card provides rename action")
	input = main._event_box.find_children("*", "LineEdit", true, false).front() as LineEdit
	input.text = "陶雲生竹下飲茶劍修太長老"
	input.text_submitted.emit(input.text)
	_check(master.name == "陶雲生竹下飲茶劍修太長老" and master_row.text.contains(master.name) and main._master_sprite.display_name == master.name, "master rename through Enter updates roster and map")
	var loaded := SectSim.new(1)
	_check(SaveGame.load_into(loaded), "rename UI autosaves actual disk file")
	_check(loaded.master.name == master.name and loaded.master.id == master.id and loaded.get_disciple(member_id).name == d.name, "both names survive disk load under stable IDs")
	_check(loaded.overlord_name == overlord, "external sect name is unaffected")
	for detail in failures:
		push_error(detail)
	if failures.is_empty():
		print("PASS — character cards rename master and disciples, retaining names on disk")
	quit(0 if failures.is_empty() else 1)
