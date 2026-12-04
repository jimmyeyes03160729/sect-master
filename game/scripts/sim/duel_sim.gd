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
var _grievance_cfg: Dictionary = {}
var opening: Dictionary = {}
var seed_identity: int = 0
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
var _first_side := 0


## a、b 是 SectSim.duel_fighter() 產生的鬥士字典。
func _init(a: Dictionary, b: Dictionary, duel_mode: String, seed_value: int, data: Dictionary) -> void:
	cfg = data.duel
	_grievance_cfg = data.get("grievances", {}).get("opening", {})
	seed_identity = seed_value
	mode = duel_mode
	mcfg = cfg.modes[mode]
	rng.seed = seed_value
	var size := float(cfg.arena)
	_first_side = rng.randi_range(0, 1)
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
		f.cast = {}
		f.slow = 0.0
		f.haste = 0.0
		f.thorns = 0.0
		f.melee_hits = 0
		f.feign_used = false
		f.feign_t = 0.0
		f.recovering = false
		for s in f.spells:
			s.cd = rng.randf() * 0.5
		if not bool(mcfg.allow_evil):
			f.spells = f.spells.filter(func(s: Dictionary) -> bool: return not bool(s.get("evil", false)))
	fighters = [a, b]


## Abstract, mutually exclusive opening penalties; there is no real-world mechanism.
func apply_private_opening(approach: String, awareness: int, ward: bool, defense: bool) -> void:
	if mode != "private" or not opening.is_empty():
		return
	opening = {"approach": approach, "detected": false, "blocked": false, "ward_spent": false, "hp_loss": 0.0, "mp_loss": 0.0}
	if approach != "ambush" and approach != "spirit_rot":
		return
	var a: Dictionary = fighters[0]
	var b: Dictionary = fighters[1]
	var chance := clampf((awareness - int(_grievance_cfg.detect_midpoint)) * float(_grievance_cfg.detect_per_point) + 0.30, 0.05, 0.85)
	opening.detected = rng.randf() < chance
	opening.blocked = defense or ward
	opening.ward_spent = ward and not defense
	if bool(opening.detected):
		a.act_cd = maxf(float(a.act_cd), float(b.act_cd) + 0.6)
	elif not bool(opening.blocked):
		a.act_cd = minf(float(a.act_cd), 0.4)
	if bool(opening.blocked):
		return
	var scale := float(_grievance_cfg.noticed_damage_factor) if opening.detected else 1.0
	if approach == "ambush":
		opening.hp_loss = minf(maxf(0.0, float(b.hp) - 1.0), floorf(float(b.max_hp) * float(_grievance_cfg.ambush_hp_limit) * scale))
		b.hp = maxf(1.0, float(b.hp) - float(opening.hp_loss))
	else:
		opening.mp_loss = minf(float(b.mp), floorf(float(b.max_mp) * float(_grievance_cfg.rot_mana_limit) * scale))
		b.mp = maxf(0.0, float(b.mp) - float(opening.mp_loss))


func center() -> Vector2:
	return Vector2(float(cfg.arena), float(cfg.arena)) * 0.5


func ring_radius() -> float:
	return float(cfg.ring_radius)


## 推進一步，回傳這一步的事件。
func step() -> Array:
	var ev: Array = []
	if over or paused_for != "":
		return ev
	var dt := float(cfg.step)
	time += dt
	var reckoning := mode == "private" and time >= float(mcfg.reckoning_at)
	for f in fighters:
		if reckoning:
			f.mp = 0.0
			f.talismans = 0
			f.shield = 0.0
			f.thorns = 0.0
		else:
			var regen := float(f.mp_regen)
			if float(f.hp) / float(f.max_hp) <= 0.40:
				regen *= float(f.get("low_hp_regen_mult", 1.0))
			f.mp = minf(float(f.max_mp), float(f.mp) + regen * dt)
		f.act_cd = float(f.act_cd) - dt
		f.melee_cd = float(f.melee_cd) - dt
		f.slow = maxf(0.0, float(f.slow) - dt)
		f.haste = maxf(0.0, float(f.haste) - dt)
		f.feign_t = maxf(0.0, float(f.feign_t) - dt)
		for s in f.spells:
			s.cd = float(s.cd) - dt
	for i in 2:
		_move(fighters[i], fighters[1 - i], dt)
	for n in 2:
		if over or paused_for != "":
			break
		var i := (_first_side + n) % 2
		_act(fighters[i], fighters[1 - i], ev)
	_first_side = 1 - _first_side
	if not over and paused_for == "":
		_move_projectiles(dt, ev)
	var limit := float(cfg.time_limit) * (1.0 if mode == "spar" else 6.0)
	if not over and mode != "private" and time >= limit:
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


## 有沒有遠程手段（法力能負擔攻擊，或還有符）；修兵器基本功者會主動近身。
func has_ranged(f: Dictionary) -> bool:
	if bool(f.get("prefer_melee", false)):
		f.recovering = false
		return false
	if int(f.talismans) > 0 or _has_attack_mana(f):
		f.recovering = false
		return true
	f.recovering = true
	return false


func _has_attack_mana(f: Dictionary) -> bool:
	if bool(f.recovering) and int(f.talismans) == 0 and float(f.mp) < minf(float(cfg.mp.reengage_mp), float(f.max_mp)):
		return false
	for s in f.spells:
		if not _is_support(s) and float(f.mp) >= float(s.cost):
			return true
	return false


func _is_support(s: Dictionary) -> bool:
	return s.kind == "shield" or s.kind == "heal" or s.kind == "blink_back"


func _move(f: Dictionary, foe: Dictionary, dt: float) -> void:
	if not f.cast.is_empty() or float(f.get("feign_t", 0.0)) > 0.0:
		f.vel = Vector2.ZERO
		return
	var to: Vector2 = foe.pos - f.pos
	var dist := to.length()
	var dir := to / maxf(dist, 0.001)
	var want := Vector2.ZERO
	f.strafe_t = float(f.strafe_t) - dt
	if float(f.strafe_t) <= 0.0:
		f.strafe = -int(f.strafe)
		f.strafe_t = 1.2 + rng.randf() * 2.2
	var ranged := has_ranged(f)
	if ranged:
		var keep := float(cfg.keep_distance)
		var side := Vector2(-dir.y, dir.x) * float(f.strafe)
		if dist < keep - 20.0:
			want = -dir * 0.8 + side * 0.6
		elif dist > keep + 30.0:
			want = dir * 0.8 + side * 0.4
		else:
			want = side
	else:
		var reach := float(f.get("melee_reach", cfg.melee_range))
		if dist > reach:
			want = dir
			# 用精確步距停在本人的武器射程內，不必穿過對手才出手。
			want *= minf((dist - reach + 1.0) / maxf(1.0, float(cfg.move_speed) * dt), 1.0)
	var speed := float(cfg.move_speed) * float(f.get("move_speed_mult", 1.0)) * (1.0 if ranged else 1.15) * (0.57 if float(f.slow) > 0.0 else 1.0) * (1.35 if float(f.get("haste", 0.0)) > 0.0 else 1.0)
	f.vel = (want.normalized() if ranged else want) * speed if want.length() > 0.01 else Vector2.ZERO
	f.pos = f.pos + f.vel * dt
	var off: Vector2 = f.pos - center()
	if off.length() > ring_radius():
		f.pos = center() + off.normalized() * ring_radius()
		f.strafe = -int(f.strafe)


func _act(f: Dictionary, foe: Dictionary, ev: Array) -> void:
	if float(f.get("feign_t", 0.0)) > 0.0:
		return
	if not f.cast.is_empty():
		f.cast.left = float(f.cast.left) - float(cfg.step)
		if float(f.cast.left) <= 0.001:
			var spell: Dictionary = f.cast.spell
			f.cast = {}
			_release(f, foe, spell, ev)
		return
	if float(f.act_cd) > 0.0:
		return
	var dist: float = (foe.pos - f.pos).length()
	for sp in f.spells:
		if not _is_support(sp) or not _can_cast(f, sp):
			continue
		if sp.kind == "blink_back":
			if dist > float(sp.get("trigger_dist", 65.0)):
				continue
			_begin_cast(f, foe, sp, ev)
			return
		if float(f.hp) / float(f.max_hp) >= float(sp.get("trigger_hp", 0.75)):
			continue
		if sp.kind == "shield" and float(f.shield) > 0.0:
			continue
		_begin_cast(f, foe, sp, ev)
		return
	var prefer_melee := bool(f.get("prefer_melee", false))
	if _has_attack_mana(f):
		var best: Dictionary = {}
		for sp in f.spells:
			if _is_support(sp) or not _can_cast(f, sp):
				continue
			if prefer_melee and sp.id == "basic":
				continue
			# 有特殊招式就先放，避免高境界時一律只放基礎彈。
			if best.is_empty() or (best.id == "basic" and sp.id != "basic") or (sp.id != "basic" and float(sp.damage) > float(best.damage)):
				best = sp
		if not best.is_empty():
			_begin_cast(f, foe, best, ev)
			return
		if not prefer_melee:
			# 法力仍夠就等冷卻，不因短暫不能出招浪費符。
			return
	# 近戰（兵器流優先貼身砍；一般法師沒藍沒符時貼身）
	if (prefer_melee or int(f.talismans) <= 0) and dist <= float(f.get("melee_reach", cfg.melee_range)) + 1.5 and float(f.melee_cd) <= 0.0:
		f.melee_cd = float(f.get("melee_interval", cfg.melee.cooldown))
		f.act_cd = 0.28
		f.melee_hits = int(f.get("melee_hits", 0)) + 1
		var mdmg := float(f.melee_dmg)
		var he := int(f.get("heavy_every", 0))
		if he > 0 and int(f.melee_hits) % he == 0:
			mdmg *= float(f.get("heavy_mult", 1.5))
		ev.append({"t": "slash", "who": f.side, "weapon_id": f.get("weapon_id", ""), "weapon_kind": f.get("weapon_kind", "fist"),
			"weapon_name_key": f.get("weapon_name_key", "WEAPON_FISTS")})
		if _damage(f, foe, mdmg, "", "melee", ev) > 0.0:
			f.mp = minf(float(f.max_mp), float(f.mp) + float(cfg.mp.melee_restore) + float(f.get("melee_mp_bonus", 0.0)))
			var kb := float(f.get("knockback", 0.0))
			if kb > 0.0 and not over:
				var push: Vector2 = (foe.pos - f.pos).normalized() * kb
				foe.pos = center() + (foe.pos + push - center()).limit_length(ring_radius())
		return
	# 丟符
	var tal: Dictionary = cfg.talisman
	if int(f.talismans) > 0:
		f.talismans = int(f.talismans) - 1
		f.act_cd = float(tal.cooldown)
		ev.append({"t": "talisman", "who": f.side})
		projectiles.append({"owner": f.side, "pos": f.pos, "target": foe.side,
			"damage": float(tal.damage) * float(f.get("talisman_dmg_mult", 1.0)),
			"element": "", "speed": float(tal.speed), "radius": float(tal.radius), "kind": "talisman",
			"drain": 0.0, "dodged": false, "life": 4.0})
		return


func _can_cast(f: Dictionary, s: Dictionary) -> bool:
	return float(s.cd) <= 0.0 and float(f.mp) >= float(s.cost)


func _begin_cast(f: Dictionary, foe: Dictionary, s: Dictionary, ev: Array) -> void:
	f.mp = maxf(0.0, float(f.mp) - float(s.cost))
	s.cd = float(s.cooldown)
	var windup := float(s.get("windup", 0.0))
	ev.append({"t": "cast", "who": f.side, "target": foe.side, "spell": s.name_key,
		"kind": s.kind, "element": s.element, "cost": s.cost, "windup": windup})
	if windup > 0.0:
		f.cast = {"spell": s, "left": windup}
	else:
		_release(f, foe, s, ev)


func _release(f: Dictionary, foe: Dictionary, s: Dictionary, ev: Array) -> void:
	f.act_cd = 0.55
	match String(s.kind):
		"shield":
			f.shield = float(s.shield)
			f.thorns = float(s.get("thorns", 0.0))
			ev.append({"t": "shield", "who": f.side, "amount": s.shield, "thorns": f.thorns})
		"heal":
			var amount := minf(float(s.heal), float(f.max_hp) - float(f.hp))
			f.hp = float(f.hp) + amount
			ev.append({"t": "heal", "who": f.side, "amount": amount})
		"blink_back":
			var old_pos: Vector2 = f.pos
			var away: Vector2 = (f.pos - foe.pos)
			var dir: Vector2 = away.normalized() if away.length() > 0.01 else Vector2(0, 1)
			f.pos = center() + (f.pos + dir * 75.0 - center()).limit_length(ring_radius())
			f.haste = float(s.get("haste_time", 2.0))
			ev.append({"t": "blink", "who": f.side, "pos": old_pos})
		"dash_slash":
			var to_foe: Vector2 = foe.pos - f.pos
			var dir: Vector2 = to_foe.normalized() if to_foe.length() > 0.01 else Vector2(0, -1)
			var stop_r := maxf(18.0, float(f.get("melee_reach", cfg.melee_range)) - 4.0)
			f.pos = center() + (foe.pos - dir * stop_r - center()).limit_length(ring_radius())
			if bool(s.get("break_shield", false)):
				foe.shield = 0.0
				foe.thorns = 0.0
			ev.append({"t": "slash", "who": f.side, "weapon_id": f.get("weapon_id", ""), "weapon_kind": f.get("weapon_kind", "fist"),
				"weapon_name_key": f.get("weapon_name_key", "WEAPON_FISTS")})
			_damage(f, foe, float(s.damage), String(s.element), "dash_slash", ev)
		"lightning":
			ev.append({"t": "lightning", "who": foe.side, "pos": foe.pos})
			_damage(f, foe, float(s.damage), String(s.element), "lightning", ev)
		"ice_nova":
			ev.append({"t": "ice_nova", "who": foe.side, "pos": foe.pos})
			var dealt_ice := _damage(f, foe, float(s.damage), String(s.element), "ice_nova", ev)
			if dealt_ice > 0.0 and not over:
				var dur := float(s.get("slow", 3.0)) * (1.0 - float(foe.get("slow_resist", 0.0)))
				foe.slow = maxf(float(foe.slow), dur)
				ev.append({"t": "slow", "who": foe.side})
		"sword_barrage":
			var cnt := maxi(1, int(s.get("count", 5)))
			var base_dir: Vector2 = (foe.pos - f.pos).normalized() if (foe.pos - f.pos).length() > 0.01 else Vector2(0, -1)
			var perp := Vector2(-base_dir.y, base_dir.x)
			for i in cnt:
				var spread := (float(i) - float(cnt - 1) * 0.5) * 9.0
				projectiles.append({"owner": f.side, "pos": f.pos + perp * spread, "target": foe.side,
					"damage": float(s.damage), "element": s.element, "speed": float(s.speed),
					"radius": float(s.radius), "kind": "sword_wave", "drain": 0.0, "mp_drain": 0.0,
					"slow": 0.0, "dodged": false, "life": 4.0})
		_:
			projectiles.append({"owner": f.side, "pos": f.pos, "target": foe.side, "damage": float(s.damage),
				"element": s.element, "speed": float(s.speed), "radius": float(s.radius), "kind": s.kind,
				"drain": float(s.get("drain", 0.0)), "mp_drain": float(s.get("mp_drain", 0.0)),
				"slow": float(s.get("slow", 0.0)), "dodged": false, "life": 4.0})


func _move_projectiles(dt: float, ev: Array) -> void:
	var keep: Array = []
	for p in projectiles:
		if over or paused_for != "":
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
		var travel := vel * dt
		# At close range, a fast projectile must not skip through its target in one tick.
		if not bool(p.dodged):
			travel = travel.limit_length((foe.pos - p.pos).length())
		p.pos = p.pos + travel
		if not bool(p.dodged) and (foe.pos - p.pos).length() <= float(p.radius) + BODY_R:
			var owner: Dictionary = fighters[int(p.owner)]
			if p.kind != "talisman" and rng.randf() < float(foe.dodge):
				p.dodged = true
				ev.append({"t": "dodge", "who": foe.side})
				# 閃身：往旁邊跳一步
				var side := Vector2(-p.vel.y, p.vel.x).normalized() * 14.0 * (1.0 if rng.randf() < 0.5 else -1.0)
				var offset: Vector2 = foe.pos + side - center()
				foe.pos = center() + offset.limit_length(ring_radius())
				keep.append(p)
				continue
			if p.kind == "talisman":
				ev.append({"t": "blast", "pos": p.pos})
			var dealt := _damage(owner, foe, float(p.damage), String(p.element), String(p.kind), ev)
			if p.kind == "ice_shard" and dealt > 0.0 and not over:
				var dur := float(p.slow) * (1.0 - float(foe.get("slow_resist", 0.0)))
				foe.slow = maxf(float(foe.slow), dur)
				ev.append({"t": "slow", "who": foe.side})
			if p.kind == "drain" and dealt > 0.0:
				var healed := minf(float(owner.max_hp) - float(owner.hp), dealt * float(p.drain))
				owner.hp = float(owner.hp) + healed
				var stolen := minf(float(foe.mp), dealt * float(p.mp_drain))
				foe.mp = float(foe.mp) - stolen
				owner.mp = minf(float(owner.max_mp), float(owner.mp) + stolen)
				ev.append({"t": "drain", "who": owner.side, "target": foe.side, "amount": healed})
			continue
		var off: Vector2 = p.pos - center()
		if float(p.life) > 0.0 and off.length() < float(cfg.arena) * 0.6:
			keep.append(p)
	projectiles = keep if not over and paused_for == "" else []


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
	if float(dst.get("feign_t", 0.0)) > 0.0:
		return 0.0
	var dmg := base * float(mcfg.damage_mult) * element_mult(element, String(dst.element)) * rng.randf_range(0.85, 1.15)
	if bool(src.desperate):
		dmg *= float(mcfg.get("desperate_mult", 1.0))
	var dr := float(dst.get("block_dr", 0.0)) + (float(dst.get("melee_dr", 0.0)) if kind == "melee" else 0.0)
	dmg *= maxf(0.35, 1.0 - dr)
	var absorbed := 0.0
	var thorns_ratio := float(dst.get("thorns", 0.0))
	if float(dst.shield) > 0.0:
		absorbed = minf(float(dst.shield), dmg)
		dst.shield = float(dst.shield) - absorbed
		dmg -= absorbed
		if float(dst.shield) <= 0.0:
			dst.thorns = 0.0
	dmg = minf(float(dst.hp), dmg)
	dst.hp = float(dst.hp) - dmg
	ev.append({"t": "hit", "who": dst.side, "dmg": dmg, "absorbed": absorbed, "element": element, "src": kind, "pos": dst.pos, "from": src.pos})
	_check_state(dst, src, ev)
	if absorbed > 0.0 and thorns_ratio > 0.0 and kind != "thorns" and not over:
		var refl := absorbed * thorns_ratio
		if refl >= 1.0:
			_damage(dst, src, refl, "earth", "thorns", ev)
	return dmg


func _check_state(f: Dictionary, foe: Dictionary, ev: Array) -> void:
	var ratio := float(f.hp) / float(f.max_hp)
	if bool(f.get("feign_death", false)) and not bool(f.get("feign_used", false)):
		var trig := 0.56 if mode == "spar" else 0.30
		if ratio <= trig:
			f.feign_used = true
			f.feign_t = 1.4
			var heal_amt := float(f.get("feign_heal", 26.0))
			f.hp = minf(float(f.max_hp), maxf(float(f.hp), 1.0) + heal_amt)
			ev.append({"t": "feign", "who": f.side, "amount": heal_amt})
			return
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
	if mode != "private" and bool(f.timid) and not _begged[f.side] and ratio <= float(mcfg.beg_at):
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
	if over or mode == "private":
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
