class_name DuelSim
extends RefCounted
## 比武（一對一自動戰鬥）的模擬：純資料，不碰畫面，可以無畫面跑到結束。
## 表現層每 cfg.step 秒呼叫一次 step()，讀 fighters／projectiles 畫圖，並用回傳的事件放特效。
##
## 鬥士（字典）：
##   id, name, side(0/1), pos(Vector2), vel(Vector2), hp, max_hp, mp, max_mp, talismans,
##   element, spells[{id, kind, name_key, element, damage, cost, cooldown, speed, radius, shield, drain, cd}],
##   melee_dmg, melee_cd, dodge, shield, act_cd, strafe(1/-1), strafe_t, foul_prone, timid, desperate
## 飛行物：{owner, pos, target, damage, element, speed, radius, kind("bolt"/"drain"/"talisman"), drain, dodged, life}
## 事件：
##   {"t":"cast","who",spell,kind}  {"t":"hit","who"(被打的人),dmg,element,src}  {"t":"dodge","who"}
##   {"t":"shield","who",amount}  {"t":"lightning","who"(被劈的人)}  {"t":"slash","who"(出刀的人)}
##   {"t":"talisman","who"}  {"t":"blast","pos"}  {"t":"desperate","who"}  {"t":"beg","who"}
##   {"t":"surrender","who"}  {"t":"foul","who"(下黑手的人)}  {"t":"ko","who"}  {"t":"over"}

const BODY_R := 10.0

var cfg: Dictionary
var mode: String = "spar"
var mcfg: Dictionary
var rng := RandomNumberGenerator.new()
var fighters: Array = []
var projectiles: Array = []
var time: float = 0.0
var over: bool = false
var result: Dictionary = {}       ## {"winner": 0/1/-1, "loser": 0/1/-1, "outcome": surrender/ko/spared/stopped/timeout, "foul": bool}
var paused_for: String = ""       ## "beg" = 有人跪地求饒，等掌門決定（answer_beg）
var beg_by: int = -1
var _begged: Array = [false, false]


## a、b 是 SectSim.duel_fighter() 產生的鬥士字典。
func _init(a: Dictionary, b: Dictionary, duel_mode: String, seed_value: int, data: Dictionary) -> void:
	cfg = data.duel
	mode = duel_mode
	mcfg = cfg.modes[mode]
	rng.seed = seed_value
	var size := float(cfg.arena)
	a.side = 0
	b.side = 1
	a.pos = Vector2(size * 0.5, size * 0.78)
	b.pos = Vector2(size * 0.5, size * 0.22)
	for f in [a, b]:
		f.vel = Vector2.ZERO
		f.shield = 0.0
		f.act_cd = 0.8 + rng.randf() * 0.4
		f.melee_cd = 0.0
		f.strafe = 1 if rng.randf() < 0.5 else -1
		f.strafe_t = 1.0 + rng.randf() * 2.0
		f.desperate = false
		for s in f.spells:
			s.cd = rng.randf() * 0.5
		if not bool(mcfg.allow_evil):
			f.spells = f.spells.filter(func(s: Dictionary) -> bool: return not bool(s.get("evil", false)))
	fighters = [a, b]


func center() -> Vector2:
	return Vector2(float(cfg.arena), float(cfg.arena)) * 0.5


func ring_radius() -> float:
	return float(cfg.arena) * 0.5 - 18.0


## 推進一步，回傳這一步的事件。
func step() -> Array:
	var ev: Array = []
	if over or paused_for != "":
		return ev
	var dt := float(cfg.step)
	time += dt
	for f in fighters:
		f.mp = minf(float(f.max_mp), float(f.mp) + float(cfg.mp_regen) * dt)
		f.act_cd = float(f.act_cd) - dt
		f.melee_cd = float(f.melee_cd) - dt
		for s in f.spells:
			s.cd = float(s.cd) - dt
	for i in 2:
		_move(fighters[i], fighters[1 - i], dt)
	for i in 2:
		if over:
			break
		_act(fighters[i], fighters[1 - i], ev)
	_move_projectiles(dt, ev)
	var limit := float(cfg.time_limit) * (1.0 if mode == "spar" else 6.0)
	if not over and time >= limit:
		var r0 := float(fighters[0].hp) / float(fighters[0].max_hp)
		var r1 := float(fighters[1].hp) / float(fighters[1].max_hp)
		var w := 0 if r0 >= r1 else 1
		_finish(w, "timeout", ev)
	return ev


## 跑到結束（無畫面用）。beg_policy：有人求饒時要不要饒（true 饒、false 繼續）。
func run_to_end(beg_spare: bool = false) -> Dictionary:
	var guard := 0
	while not over and guard < 20000:
		if paused_for == "beg":
			answer_beg(beg_spare)
		step()
		guard += 1
	return result


## 有沒有遠程手段（法力夠放任何一招攻擊，或還有符）。
func has_ranged(f: Dictionary) -> bool:
	if int(f.talismans) > 0:
		return true
	for s in f.spells:
		if s.kind != "shield" and float(f.mp) >= float(s.cost):
			return true
	return false


func _move(f: Dictionary, foe: Dictionary, dt: float) -> void:
	var to: Vector2 = foe.pos - f.pos
	var dist := to.length()
	var dir := to / maxf(dist, 0.001)
	var want := Vector2.ZERO
	f.strafe_t = float(f.strafe_t) - dt
	if float(f.strafe_t) <= 0.0:
		f.strafe = -int(f.strafe)
		f.strafe_t = 1.2 + rng.randf() * 2.2
	if has_ranged(f):
		var keep := float(cfg.keep_distance)
		var side := Vector2(-dir.y, dir.x) * float(f.strafe)
		if dist < keep - 20.0:
			want = -dir * 0.8 + side * 0.6
		elif dist > keep + 30.0:
			want = dir * 0.8 + side * 0.4
		else:
			want = side
	else:
		if dist > float(cfg.melee_range):
			want = dir
	var speed := float(cfg.move_speed) * (1.15 if not has_ranged(f) else 1.0)
	f.vel = want.normalized() * speed if want.length() > 0.01 else Vector2.ZERO
	f.pos = f.pos + f.vel * dt
	var off: Vector2 = f.pos - center()
	if off.length() > ring_radius():
		f.pos = center() + off.normalized() * ring_radius()
		f.strafe = -int(f.strafe)


func _act(f: Dictionary, foe: Dictionary, ev: Array) -> void:
	if float(f.act_cd) > 0.0:
		return
	var dist: float = (foe.pos - f.pos).length()
	# 護體：血少於八成、沒有護盾時優先開
	for s in f.spells:
		if s.kind == "shield" and float(s.cd) <= 0.0 and float(f.mp) >= float(s.cost) and float(f.shield) <= 0.0 \
				and float(f.hp) < float(f.max_hp) * 0.8:
			_spend(f, s)
			f.shield = float(s.shield)
			ev.append({"t": "shield", "who": f.side, "amount": s.shield})
			ev.append({"t": "cast", "who": f.side, "spell": s.name_key, "kind": "shield"})
			return
	# 攻擊招式：挑傷害最高、冷卻好了、法力夠的
	var best: Dictionary = {}
	for s in f.spells:
		if s.kind == "shield" or float(s.cd) > 0.0 or float(f.mp) < float(s.cost):
			continue
		if best.is_empty() or float(s.damage) > float(best.damage):
			best = s
	if not best.is_empty() and dist > float(cfg.melee_range) * 0.6:
		_spend(f, best)
		ev.append({"t": "cast", "who": f.side, "spell": best.name_key, "kind": best.kind})
		if best.kind == "lightning":
			ev.append({"t": "lightning", "who": foe.side})
			_damage(f, foe, float(best.damage), String(best.element), "lightning", ev)
		else:
			projectiles.append({"owner": f.side, "pos": f.pos, "target": foe.side, "damage": float(best.damage),
				"element": best.element, "speed": float(best.speed), "radius": float(best.radius),
				"kind": "drain" if best.kind == "drain" else "bolt", "drain": float(best.get("drain", 0.0)),
				"dodged": false, "life": 4.0})
		return
	# 丟符
	var tal: Dictionary = cfg.talisman
	if int(f.talismans) > 0 and dist > float(cfg.melee_range):
		f.talismans = int(f.talismans) - 1
		f.act_cd = float(tal.cooldown)
		ev.append({"t": "talisman", "who": f.side})
		projectiles.append({"owner": f.side, "pos": f.pos, "target": foe.side, "damage": float(tal.damage),
			"element": "", "speed": float(tal.speed), "radius": float(tal.radius), "kind": "talisman",
			"drain": 0.0, "dodged": false, "life": 4.0})
		return
	# 近戰
	if dist <= float(cfg.melee_range) + 4.0 and float(f.melee_cd) <= 0.0:
		f.melee_cd = float(cfg.melee.cooldown)
		f.act_cd = 0.3
		ev.append({"t": "slash", "who": f.side})
		_damage(f, foe, float(f.melee_dmg), "", "melee", ev)


func _spend(f: Dictionary, s: Dictionary) -> void:
	f.mp = float(f.mp) - float(s.cost)
	s.cd = float(s.cooldown)
	f.act_cd = 0.5


func _move_projectiles(dt: float, ev: Array) -> void:
	var keep: Array = []
	for p in projectiles:
		if over:
			break
		var foe: Dictionary = fighters[int(p.target)]
		p.life = float(p.life) - dt
		var vel: Vector2
		if bool(p.dodged):
			vel = p.vel
		else:
			var to: Vector2 = foe.pos - p.pos
			vel = to.normalized() * float(p.speed)
			p.vel = vel
		p.pos = p.pos + vel * dt
		if not bool(p.dodged) and (foe.pos - p.pos).length() <= float(p.radius) + BODY_R:
			var owner: Dictionary = fighters[int(p.owner)]
			if p.kind != "talisman" and rng.randf() < float(foe.dodge):
				p.dodged = true
				ev.append({"t": "dodge", "who": foe.side})
				# 閃身：往旁邊跳一步
				var side := Vector2(-p.vel.y, p.vel.x).normalized() * 14.0 * (1.0 if rng.randf() < 0.5 else -1.0)
				foe.pos = foe.pos + side
				keep.append(p)
				continue
			if p.kind == "talisman":
				ev.append({"t": "blast", "pos": p.pos})
			var dealt := _damage(owner, foe, float(p.damage), String(p.element), String(p.kind), ev)
			if p.kind == "drain" and dealt > 0.0:
				owner.hp = minf(float(owner.max_hp), float(owner.hp) + dealt * float(p.drain))
				var stolen := minf(float(foe.mp), dealt * 0.5)
				foe.mp = float(foe.mp) - stolen
				owner.mp = minf(float(owner.max_mp), float(owner.mp) + stolen)
			continue
		var off: Vector2 = p.pos - center()
		if float(p.life) > 0.0 and off.length() < float(cfg.arena) * 0.6:
			keep.append(p)
	projectiles = keep if not over else []


## 五行相剋倍率。
func element_mult(atk: String, def: String) -> float:
	var alias: Dictionary = cfg.element_alias
	atk = String(alias.get(atk, atk))
	def = String(alias.get(def, def))
	if atk == "":
		return 1.0
	if atk == "thunder":
		return float(cfg.thunder_mult)
	var counter: Dictionary = cfg.counter
	if String(counter.get(atk, "")) == def:
		return float(cfg.counter_mult)
	if String(counter.get(def, "")) == atk:
		return float(cfg.countered_mult)
	return 1.0


## 結算一次傷害，回傳真的扣到生命的量。
func _damage(src: Dictionary, dst: Dictionary, base: float, element: String, kind: String, ev: Array) -> float:
	var dmg := base * float(mcfg.damage_mult) * element_mult(element, String(dst.element)) * rng.randf_range(0.85, 1.15)
	if bool(src.desperate):
		dmg *= float(mcfg.get("desperate_mult", 1.0))
	if float(dst.shield) > 0.0:
		var absorbed := minf(float(dst.shield), dmg)
		dst.shield = float(dst.shield) - absorbed
		dmg -= absorbed
	dst.hp = maxf(0.0, float(dst.hp) - dmg)
	ev.append({"t": "hit", "who": dst.side, "dmg": dmg, "element": element, "src": kind})
	_check_state(dst, src, ev)
	return dmg


func _check_state(f: Dictionary, foe: Dictionary, ev: Array) -> void:
	var ratio := float(f.hp) / float(f.max_hp)
	if mode == "spar":
		if ratio <= float(mcfg.surrender_at):
			ev.append({"t": "surrender", "who": f.side})
			var foul := bool(foe.foul_prone) and rng.randf() < float(mcfg.foul_chance)
			if foul:
				var extra := float(f.max_hp) * float(mcfg.foul_damage)
				f.hp = maxf(1.0, float(f.hp) - extra)
				ev.append({"t": "foul", "who": foe.side})
				ev.append({"t": "hit", "who": f.side, "dmg": extra, "element": "", "src": "foul"})
			result.foul = foul
			_finish(foe.side, "surrender", ev)
		return
	if float(f.hp) <= 0.0:
		ev.append({"t": "ko", "who": f.side})
		_finish(foe.side, "ko", ev)
		return
	if not bool(f.desperate) and ratio <= float(mcfg.desperate_at):
		f.desperate = true
		ev.append({"t": "desperate", "who": f.side})
	if bool(f.timid) and not _begged[f.side] and ratio <= float(mcfg.beg_at):
		_begged[f.side] = true
		if rng.randf() < float(mcfg.beg_chance):
			paused_for = "beg"
			beg_by = f.side
			projectiles = []
			ev.append({"t": "beg", "who": f.side})


## 掌門決定要不要饒過求饒的人。
func answer_beg(spare: bool) -> Array:
	var ev: Array = []
	if paused_for != "beg":
		return ev
	paused_for = ""
	if spare:
		_finish(1 - beg_by, "spared", ev)
	return ev


## 掌門出手叫停（只有生死格鬥能用）。
func master_stop() -> Array:
	var ev: Array = []
	if over:
		return ev
	paused_for = ""
	var r0 := float(fighters[0].hp) / float(fighters[0].max_hp)
	var r1 := float(fighters[1].hp) / float(fighters[1].max_hp)
	_finish(0 if r0 >= r1 else 1, "stopped", ev)
	return ev


func _finish(winner: int, outcome: String, ev: Array) -> void:
	over = true
	projectiles = []
	result.winner = winner
	result.loser = 1 - winner
	result.outcome = outcome
	result.time = time
	if not result.has("foul"):
		result.foul = false
	ev.append({"t": "over"})
