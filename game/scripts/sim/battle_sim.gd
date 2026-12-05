class_name BattleSim
extends RefCounted
## 出任務的競技場自動戰鬥（GDD「出任務：競技場自動戰鬥」）：我方弟子 vs 三波怪物（最後一波有頭目）。
## 座標是圓形場地的平面座標（x 右、y 下，我方在下、怪物在上）；畫面用等角視角把 y 壓成一半。
## 純資料、不碰畫面；表現層每 cfg.step 秒呼叫一次 step()，讀 units／bolts 畫圖，用回傳的事件放特效。
## 也可以 run_to_end() 直接算完（「跳到結果」「回宗門」、無畫面測試）。
##
## 單位（字典）：side(0 我方／1 怪物), kind("disciple"／怪物 id), id(弟子 id), name, look, shape, color, tint,
##   pos(Vector2), hp, max_hp, atk, cd, cd_max, range, speed, ranged, r, boss, ko, gone, act("", "slash", "cast", "hit"), act_t, slack_t
## 事件：{"t":"slash","who"} {"t":"cast","who"} {"t":"hit","who"(被打的),"dmg","crit"} {"t":"ko","who"}
##       {"t":"slack","who"} {"t":"wave","n","boss"} {"t":"over","win"}

var cfg: Dictionary
var mission: Dictionary
var monsters: Dictionary
var rng := RandomNumberGenerator.new()
var units: Array = []
var bolts: Array = []           ## {pos, target, dmg, crit, speed, side, color}
var time := 0.0
var wave := -1                  ## 目前第幾波（0 起算）；-1 = 還沒開始
var wave_count := 0
var _pause := 0.0
var over := false
var win := false
var kills: Dictionary = {}      ## 怪物 id -> 打倒幾隻
var exp_gained := 0


## team：VillageSim.battle_team() 產生的弟子字典陣列。
func _init(team: Array, mission_cfg: Dictionary, village_cfg: Dictionary, seed_value: int) -> void:
	cfg = village_cfg.combat
	monsters = village_cfg.monsters
	mission = mission_cfg
	rng.seed = seed_value
	wave_count = mission.enemy_waves.size() if mission.has("enemy_waves") else mission.waves.size() + 1
	var size := float(cfg.arena)
	for i in team.size():
		units.append(_fighter(team[i], 0, Vector2(size * (0.5 + (i - (team.size() - 1) / 2.0) * 0.16), size * 0.8)))
	_pause = 0.6


## 人類鬥士（弟子或對手宗門的人）：d 是 VillageSim.team_of() 格式的字典。
func _fighter(d: Dictionary, side: int, pos: Vector2) -> Dictionary:
	var melee: bool = bool(d.melee) if d.has("melee") else String(d.look) in cfg.melee_looks
	var c: Dictionary = cfg.melee if melee else cfg.caster
	return {"side": side, "kind": "disciple" if side == 0 else "rival", "id": int(d.get("id", -1)), "name": String(d.name), "look": String(d.look),
		"shape": "human", "color": "#ffffff", "tint": "", "named": true, "pos": pos,
		"hp": float(d.hp), "max_hp": float(d.max_hp), "atk": float(d.atk) * float(c.mult),
		"cd": 0.5 + rng.randf() * 0.5, "cd_max": float(c.cd) * float(d.get("cd_mult", 1.0)), "range": float(c.range), "speed": float(c.speed),
		"ranged": not melee, "r": 11.0, "boss": false, "ko": float(d.hp) <= 0.0, "gone": false, "act": "", "act_t": 0.0, "slack_t": 0.0,
		"cls": String(d.get("cls", "")), "taunt": bool(d.get("taunt", false)), "heal": float(d.get("heal", 0.0)), "splash": float(d.get("splash", 0.0)),
		"exp": int(d.get("exp_value", 0))}


func alive(side: int) -> Array:
	return units.filter(func(u: Dictionary) -> bool: return int(u.side) == side and not u.ko and not u.gone)


## 推進一步（cfg.step 秒）。
func step() -> Array[Dictionary]:
	var ev: Array[Dictionary] = []
	if over:
		return ev
	var dt := float(cfg.step)
	time += dt
	if _pause > 0.0:
		_pause -= dt
		if _pause <= 0.0:
			_spawn_wave(ev)
		_tick_bolts(dt, ev)
		return ev
	for u in units:
		if u.ko or u.gone:
			continue
		u.act_t = maxf(float(u.act_t) - dt, 0.0)
		if float(u.act_t) <= 0.0:
			u.act = ""
		if float(u.slack_t) > 0.0:
			u.slack_t = float(u.slack_t) - dt
			continue
		_act(u, dt, ev)
	_tick_bolts(dt, ev)
	if alive(0).is_empty():
		_finish(false, ev)
	elif alive(1).is_empty():
		if wave + 1 >= wave_count:
			_finish(true, ev)
		else:
			_pause = float(cfg.wave_pause)
	elif time >= float(cfg.time_limit):
		_finish(false, ev)
	return ev


func run_to_end() -> void:
	var guard := 0
	while not over and guard < 100000:
		step()
		guard += 1


func _spawn_wave(ev: Array[Dictionary]) -> void:
	wave += 1
	if mission.has("enemy_waves"):  # 對手是人（上級宗門、比武）
		var people: Array = mission.enemy_waves[wave]
		var sz := float(cfg.arena)
		for i in people.size():
			units.append(_fighter(people[i], 1, Vector2(sz * (0.5 + (i - (people.size() - 1) / 2.0) * 0.18), sz * 0.22)))
		ev.append({"t": "wave", "n": wave + 1, "boss": false})
		return
	var ids: Array = mission.waves[wave] if wave < mission.waves.size() else mission.boss
	var size := float(cfg.arena)
	for i in ids.size():
		var m: Dictionary = monsters[String(ids[i])]
		units.append({"side": 1, "kind": String(ids[i]), "id": -1, "name": String(m.name_key), "look": String(m.get("look", "")),
			"shape": String(m.shape), "color": String(m.get("color", "#ffffff")), "tint": String(m.get("tint", "")),
			"pos": Vector2(size * (0.5 + (i - (ids.size() - 1) / 2.0) * 0.2), size * (0.2 + rng.randf() * 0.05)),
			"hp": float(m.hp) * float(mission.get("hp_mult", 1.0)), "max_hp": float(m.hp) * float(mission.get("hp_mult", 1.0)), "atk": float(m.atk), "cd": 0.8 + rng.randf() * 0.6, "cd_max": float(m.cd),
			"range": float(cfg.caster.range) if bool(m.get("ranged", false)) else float(cfg.melee.range) + float(m.r) - 11.0,
			"speed": float(m.speed), "ranged": bool(m.get("ranged", false)), "r": float(m.r), "boss": bool(m.get("boss", false)),
			"ko": false, "gone": false, "act": "", "act_t": 0.0, "slack_t": 0.0, "taunt": false, "heal": 0.0, "splash": 0.0})
	ev.append({"t": "wave", "n": wave + 1, "boss": wave >= mission.waves.size()})


func _act(u: Dictionary, dt: float, ev: Array[Dictionary]) -> void:
	if float(u.heal) > 0.0 and float(u.cd) - dt <= 0.0:
		var hurt := _most_hurt(int(u.side))
		if not hurt.is_empty():  # 丹修：隊友血少時補血
			u.cd = float(u.cd_max)
			u.act = "cast"
			u.act_t = 0.35
			var amount := float(u.atk) * float(u.heal)
			hurt.hp = minf(float(hurt.hp) + amount, float(hurt.max_hp))
			ev.append({"t": "heal", "who": units.find(hurt), "by": units.find(u), "amount": int(round(amount))})
			return
	var target := _nearest(u)
	if target.is_empty():
		return
	var to: Vector2 = target.pos - u.pos
	var dist := to.length() - float(target.r)
	u.cd = float(u.cd) - dt
	if dist > float(u.range):
		u.pos += to.normalized() * float(u.speed) * dt  # 走過去
	elif u.ranged and dist < float(u.range) * 0.55:
		u.pos -= to.normalized() * float(u.speed) * 0.6 * dt  # 遠程的人保持距離
	_separate(u)
	_clamp(u)
	if dist > float(u.range) + 4.0 or float(u.cd) > 0.0:
		return
	u.cd = float(u.cd_max) * (0.9 + rng.randf() * 0.2)
	if int(u.side) == 0 and rng.randf() < float(cfg.slack_chance):
		u.slack_t = float(cfg.slack_time)  # 弟子戰鬥中也會摸魚
		ev.append({"t": "slack", "who": units.find(u)})
		return
	var crit := rng.randf() < float(cfg.crit_chance)
	var dmg := float(u.atk) * (0.85 + rng.randf() * 0.3) * (float(cfg.crit_mult) if crit else 1.0)
	if u.ranged:
		u.act = "cast"
		u.act_t = 0.35
		bolts.append({"pos": u.pos, "target": units.find(target), "dmg": dmg, "crit": crit, "speed": float(cfg.caster.bolt_speed), "side": int(u.side),
			"splash": float(u.splash), "cls": String(u.get("cls", ""))})
		ev.append({"t": "cast", "who": units.find(u)})
	else:
		u.act = "slash"
		u.act_t = 0.3
		ev.append({"t": "slash", "who": units.find(u)})
		_damage(target, dmg, crit, ev)


func _tick_bolts(dt: float, ev: Array[Dictionary]) -> void:
	for b in bolts.duplicate():
		var t: Dictionary = units[int(b.target)]
		if t.ko or t.gone:
			bolts.erase(b)
			continue
		var to: Vector2 = t.pos - b.pos
		var mv := float(b.speed) * dt
		if to.length() <= mv + float(t.r):
			bolts.erase(b)
			_damage(t, float(b.dmg), bool(b.crit), ev)
			if float(b.get("splash", 0.0)) > 0.0:  # 符修：符咒爆炸，旁邊的怪也挨一半
				ev.append({"t": "blast", "pos": t.pos})
				for o in units:
					if o != t and int(o.side) == int(t.side) and not o.ko and not o.gone and (o.pos - t.pos).length() <= float(b.splash):
						_damage(o, float(b.dmg) * 0.5, false, ev)
		else:
			b.pos = b.pos + to.normalized() * mv


func _damage(t: Dictionary, dmg: float, crit: bool, ev: Array[Dictionary]) -> void:
	t.hp = maxf(float(t.hp) - dmg, 0.0)
	if t.act == "":
		t.act = "hit"
		t.act_t = 0.25
	var idx := units.find(t)
	ev.append({"t": "hit", "who": idx, "dmg": int(round(dmg)), "crit": crit})
	if float(t.hp) <= 0.0:
		t.ko = true
		ev.append({"t": "ko", "who": idx})
		if int(t.side) == 1:
			kills[t.kind] = int(kills.get(t.kind, 0)) + 1
			exp_gained += int(monsters[t.kind].exp) if monsters.has(t.kind) else int(t.get("exp", 0))


## 血量低於六成、最需要補的隊友。
func _most_hurt(side: int) -> Dictionary:
	var best := {}
	var low := 0.6
	for o in units:
		if int(o.side) != side or o.ko or o.gone:
			continue
		var r := float(o.hp) / float(o.max_hp)
		if r < low:
			low = r
			best = o
	return best


func _nearest(u: Dictionary) -> Dictionary:
	if int(u.side) == 1:  # 怪物優先打體修
		for o in units:
			if int(o.side) == 0 and bool(o.get("taunt", false)) and not o.ko and not o.gone:
				return o
	var best := {}
	var bd := INF
	for o in units:
		if int(o.side) == int(u.side) or o.ko or o.gone:
			continue
		var d: float = (o.pos - u.pos).length_squared()
		if d < bd:
			bd = d
			best = o
	return best


## 同一邊的人不要疊在一起。
func _separate(u: Dictionary) -> void:
	for o in units:
		if o == u or o.ko or o.gone or int(o.side) != int(u.side):
			continue
		var d: Vector2 = u.pos - o.pos
		var min_d := float(u.r) + float(o.r) + 2.0
		if d.length() < min_d:
			var push := (d.normalized() if d.length() > 0.01 else Vector2(rng.randf() - 0.5, 0).normalized()) * (min_d - d.length()) * 0.5
			u.pos = u.pos + push


## 場地是圓的（畫面上用等角視角壓扁成橢圓），出界就拉回圓內。
func _clamp(u: Dictionary) -> void:
	var c := Vector2.ONE * float(cfg.arena) * 0.5
	var lim := float(cfg.arena) * 0.5 - float(u.r) - 4.0
	var d: Vector2 = u.pos - c
	if d.length() > lim:
		u.pos = c + d.normalized() * lim


func _finish(won: bool, ev: Array[Dictionary]) -> void:
	over = true
	win = won
	bolts.clear()
	ev.append({"t": "over", "win": won})


## 戰後每位弟子剩下的血量：{弟子 id: hp}
func team_hp() -> Dictionary:
	var out := {}
	for u in units:
		if int(u.side) == 0:
			out[int(u.id)] = float(u.hp)
	return out
