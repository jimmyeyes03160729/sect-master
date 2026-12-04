class_name TournamentRules
extends RefCounted
## 純資料：兩場準決賽、勝者會師決賽。不寫入畫面或宗門的其他狀態。

const ENTRANT_COUNT := 4
const KINDS := ["public", "toilet", "pill"]


static func make(kind: String, entrants: Array[int], seeds: Array[int]) -> Dictionary:
	return {
		"kind": kind, "status": "active", "entrants": entrants.duplicate(), "round_index": 0,
		"matches": [
			{"a": entrants[0], "b": entrants[1], "winner": -1, "loser": -1, "seed": seeds[0]},
			{"a": entrants[2], "b": entrants[3], "winner": -1, "loser": -1, "seed": seeds[1]},
			{"a": -1, "b": -1, "winner": -1, "loser": -1, "seed": seeds[2]},
		],
		"winner": -1, "runner_up": -1
	}


static func record(bracket: Dictionary, winner: int, loser: int) -> void:
	var i := int(bracket.round_index)
	var match_data: Dictionary = bracket.matches[i]
	match_data.winner = winner
	match_data.loser = loser
	if i < 2:
		var final_match: Dictionary = bracket.matches[2]
		final_match["a" if i == 0 else "b"] = winner
	else:
		bracket.status = "finished"
		bracket.winner = winner
		bracket.runner_up = loser
	bracket.round_index = i + 1
