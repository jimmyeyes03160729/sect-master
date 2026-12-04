class_name SaveGame
extends RefCounted
## 單一存檔：自動覆寫、不提供讀檔重來（企劃書已定）。
## 存在 user://（手機是 App 私有資料夾；網頁版是瀏覽器的 IndexedDB）。
## 用 Godot 原生的 store_var 格式，整數、小數、字典、陣列的型別都能原樣保存。

const PATH := "user://sect_save.dat"
const TMP_PATH := "user://sect_save.tmp"


static func exists() -> bool:
	return FileAccess.file_exists(PATH) or FileAccess.file_exists(TMP_PATH)


## 先寫到暫存檔再改名，寫到一半當機也不會弄壞舊存檔。
static func save(sim: SectSim) -> bool:
	var f := FileAccess.open(TMP_PATH, FileAccess.WRITE)
	if f == null:
		push_warning("存檔失敗：%s" % error_string(FileAccess.get_open_error()))
		return false
	f.store_var(sim.to_save())
	f.close()
	var dir := DirAccess.open("user://")
	if dir == null:
		return false
	# 大多數平台改名會直接蓋掉舊檔（不會出現沒有存檔的空窗）；蓋不掉的平台才先刪舊檔再改名
	if dir.rename(TMP_PATH.get_file(), PATH.get_file()) == OK:
		return true
	if dir.file_exists(PATH.get_file()):
		dir.remove(PATH.get_file())
	var ok := dir.rename(TMP_PATH.get_file(), PATH.get_file()) == OK
	if not ok:
		push_warning("存檔改名失敗，最新存檔留在 %s" % TMP_PATH)
	return ok


## 讀進 sim；沒有存檔或讀不了回傳 false。
static func load_into(sim: SectSim) -> bool:
	if not exists():
		return false
	# 正式存檔不見（刪掉舊檔後、改名前當掉）時，改讀暫存檔
	var path := PATH if FileAccess.file_exists(PATH) else TMP_PATH
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var v: Variant = f.get_var()
	f.close()
	if not (v is Dictionary):
		return false
	return sim.load_save(v)


static func delete() -> void:
	var dir := DirAccess.open("user://")
	if dir == null:
		return
	for p in [PATH, TMP_PATH]:
		if dir.file_exists(p.get_file()):
			dir.remove(p.get_file())
