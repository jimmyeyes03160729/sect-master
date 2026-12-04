extends SceneTree
## 存檔覆蓋與救援測試（Code Review 第 7 點）：連續存兩次要能蓋掉舊檔；正式存檔不見時要能讀回暫存檔。
## 會寫 user:// 的存檔，所以只在 application/config/name 以 sect-save-qa- 開頭的隔離專案副本執行，
## 不會碰到真正的存檔。失敗時印 FAIL 並以 exit code 1 結束。

var failures: Array[String] = []


func _init() -> void:
	if not String(ProjectSettings.get_setting("application/config/name")).begins_with("sect-save-qa-"):
		push_error("Run in an isolated project copy with an app name beginning sect-save-qa-.")
		quit(1)
		return
	SaveGame.delete()
	var a := SectSim.new(5, 5)
	_check(SaveGame.save(a), "第一次存檔失敗")
	a.stones = 4321
	_check(SaveGame.save(a), "第二次存檔（覆蓋舊檔）失敗")
	var b := SectSim.new(6, 5)
	_check(SaveGame.load_into(b) and b.stones == 4321, "讀回的不是最新存檔")
	_check(not FileAccess.file_exists(SaveGame.TMP_PATH), "存完後不該留下暫存檔")
	# 模擬「刪掉舊檔後、改名前當掉」：只剩暫存檔
	a.stones = 777
	var f := FileAccess.open(SaveGame.TMP_PATH, FileAccess.WRITE)
	f.store_var(a.to_save())
	f.close()
	DirAccess.open("user://").remove(SaveGame.PATH.get_file())
	_check(SaveGame.exists(), "只剩暫存檔時 exists() 應為 true")
	var c := SectSim.new(7, 5)
	_check(SaveGame.load_into(c) and c.stones == 777, "只剩暫存檔時讀不回來")
	SaveGame.delete()
	_check(not SaveGame.exists(), "delete() 後兩個檔都應該刪掉")
	if failures.is_empty():
		print("SAVE REPLACE PASS")
		quit(0)
	else:
		for m in failures:
			print("FAIL: ", m)
		quit(1)


func _check(ok: bool, msg: String) -> void:
	if not ok:
		failures.append(msg)
