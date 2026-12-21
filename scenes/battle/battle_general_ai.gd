class_name BattleGeneralAI
extends RefCounted
## Utility-AI General. Every ~1 s it scores regiment-level options
## (hold, advance, take high ground, flank left/right, charge, volley, pull
## back, reinforce, commit reserve, pursue) from situation features x the
## doctrine's weights, and gives each regiment the best one. Deployment is
## doctrine-driven too, so the same code plays a patient ridge holder or a
## wide-swinging flanker purely from data/doctrines.json.

var side: int = 0
var bf: BattleField
var doctrine_id: String = ""
var doctrine: Dictionary = {}
var general_name: String = ""
var skill: float = 0.5
var w_agg: float = 0.5
var w_flank: float = 0.5
var w_rp: float = 0.5
var w_hhg: float = 0.5
var w_disc: float = 0.5
var w_rout: float = 0.5

var hs: float = 1.0                 # home sign: player +1 (+z side), enemy -1
var holds_ridge: bool = false
var reserve_committed: bool = false
var announced: Dictionary = {}
var home: Dictionary = {}           # regiment id -> Vector3
var _timer: float = 0.0
var _flank_started: int = 0
var _guard_timer: float = 0.0
var _retreat_until: float = -1.0    # bf.time until which the general keeps withdrawing
var withdrawing: bool = false

func _init(p_side: int, p_bf: BattleField, p_doctrine_id: String, p_doctrine: Dictionary, p_skill: float, p_name: String) -> void:
	side = p_side
	bf = p_bf
	doctrine_id = p_doctrine_id
	doctrine = p_doctrine
	skill = p_skill
	general_name = p_name
	w_agg = float(doctrine.get("aggression", 0.5))
	w_flank = float(doctrine.get("flank_bias", 0.5))
	w_rp = float(doctrine.get("ranged_patience", 0.5))
	w_hhg = float(doctrine.get("hold_high_ground", 0.5))
	w_disc = float(doctrine.get("discipline", 0.5))
	w_rout = float(doctrine.get("rout_threshold_mod", 0.0))
	hs = 1.0 if side == 0 else -1.0
	_timer = 0.5 * side

func fwd() -> Vector3:
	return Vector3(0.0, 0.0, -hs)

func right_v() -> Vector3:
	return Vector3(hs, 0.0, 0.0)

func face_yaw() -> float:
	return BattleSoldier.yaw_of(fwd())

func attacking() -> bool:
	return bf.attacking_side == side

## Preferred formation per role for this doctrine (must be allowed by troop).
func preferred_formation(reg: BattleRegiment) -> String:
	var pref: Array[String] = []
	match reg.role:
		"ranged":
			if w_hhg < 0.6:
				pref.append_array(["skirmish", "line"])
			else:
				pref.append_array(["line", "skirmish"])
		"shock":
			pref.append_array(["wedge", "line"])
		_:
			var pf: String = String(doctrine.get("preferred_formation", ""))
			if pf == "shield_wall" or pf == "line":
				pref.append(pf)
			if w_hhg >= 0.55 or w_disc >= 0.85:
				pref.append_array(["shield_wall", "line"])
			elif w_agg >= 0.8:
				pref.append_array(["wedge", "line"])
			else:
				pref.append_array(["line", "shield_wall"])
	for p: String in pref:
		if reg.allowed_formations.is_empty() or reg.allowed_formations.has(p):
			return p
	return reg.allowed_formations[0] if not reg.allowed_formations.is_empty() else "line"

# ------------------------------------------------------------------ deploy

func deploy(regs: Array[BattleRegiment]) -> void:
	var t: BattleTerrain = bf.terrain
	holds_ridge = t.ridge_side == hs and w_hhg >= 0.55
	var inf: Array[BattleRegiment] = []
	var shock: Array[BattleRegiment] = []
	var ranged: Array[BattleRegiment] = []
	var gen: BattleRegiment = null
	for r: BattleRegiment in regs:
		r.set_formation_by_name(preferred_formation(r))
		match r.role:
			"ranged": ranged.append(r)
			"shock": shock.append(r)
			"general": gen = r
			_: inf.append(r)
	# Best troops in the middle of the line.
	inf.sort_custom(func(a: BattleRegiment, b: BattleRegiment) -> bool:
		return float(a.troop.get("defense", 0.0)) > float(b.troop.get("defense", 0.0)))
	var ordered: Array[BattleRegiment] = []
	for k: int in inf.size():
		if k % 2 == 0:
			ordered.push_back(inf[k])
		else:
			ordered.push_front(inf[k])
	var gap: float = 3.5
	var total: float = 0.0
	for r: BattleRegiment in ordered:
		total += r.width() + gap
	total -= gap
	var x: float = -total * 0.5
	var line_z: float = hs * (58.0 if t.ridge_side == hs else 64.0)
	for k: int in ordered.size():
		var r: BattleRegiment = ordered[k]
		var cx: float = x + r.width() * 0.5
		x += r.width() + gap
		var wx: float = cx * hs      # local right -> world x
		var z: float = line_z
		if holds_ridge:
			z = t.ridge_crest_z(wx) + hs * 1.0
		r.wing = "center"
		# Wide wings only when the centre can spare them (keeps 2+ regiments in it).
		if ordered.size() >= 4 and (k == 0 or k == ordered.size() - 1) and w_flank > 0.85:
			r.wing = "left" if k == 0 else "right"
		_place(r, Vector3(wx, 0.0, z))
	var half_w: float = total * 0.5
	var center_z: float = line_z if not holds_ridge else t.ridge_crest_z(0.0) + hs
	# Archers.
	for k: int in ranged.size():
		var r: BattleRegiment = ranged[k]
		r.wing = "ranged"
		var lx: float = (float(k) - float(ranged.size() - 1) * 0.5) * (r.width() + 6.0)
		var p: Vector3
		if holds_ridge:
			p = Vector3(lx * hs, 0.0, t.ridge_crest_z(lx * hs) + hs * 13.0)
		elif w_agg >= 0.8:
			var sgn: float = 1.0 if k % 2 == 0 else -1.0
			p = Vector3((half_w + 10.0 + r.width() * 0.5) * sgn * hs, 0.0, center_z)
		else:
			p = Vector3(lx * hs, 0.0, center_z - hs * 12.0)
		_place(r, p)
	# Shock troops.
	var woods_side: float = 1.0
	if not t.woods.is_empty():
		var wc: Vector2 = (t.woods[0] as Dictionary)["c"]
		woods_side = signf(wc.x * hs) if absf(wc.x) > 1.0 else 1.0
	for k: int in shock.size():
		var r: BattleRegiment = shock[k]
		var p: Vector3
		if w_flank > 0.6 and k >= 2:
			# A flanker holds his third horse back as a reserve behind the centre.
			r.wing = "reserve"
			p = Vector3(0.0, 0.0, center_z + hs * 20.0)
		elif w_flank > 0.6:
			var sgn: float = woods_side if k % 2 == 0 else -woods_side
			r.wing = "right" if sgn > 0.0 else "left"
			p = Vector3((half_w + 12.0 + r.width() * 0.5) * sgn * hs, 0.0, center_z + hs * 3.0)
		elif w_agg >= 0.8:
			r.wing = "center"
			var lx2: float = (float(k) - float(shock.size() - 1) * 0.5) * (r.width() + 4.0)
			p = Vector3(lx2 * hs, 0.0, center_z - hs * 7.0)
		else:
			r.wing = "reserve"
			var lx3: float = (float(k) - float(shock.size() - 1) * 0.5) * (r.width() + 8.0)
			p = Vector3(lx3 * hs, 0.0, center_z + hs * 22.0)
		_place(r, p)
	if gen != null:
		gen.wing = "general"
		_place(gen, Vector3(0.0, 0.0, center_z + hs * 9.0))
	if w_agg >= 0.8:
		reserve_committed = true

func _place(r: BattleRegiment, p: Vector3) -> void:
	p.x = clampf(p.x, -BattleTerrain.HALF + 10.0, BattleTerrain.HALF - 10.0)
	p.z = clampf(p.z, -BattleTerrain.HALF + 8.0, BattleTerrain.HALF - 8.0)
	p.y = bf.terrain.height_at(p.x, p.z)
	r.anchor = p
	r.facing = face_yaw()
	r.goal = p
	r.goal_facing = r.facing
	home[r.id] = p
	r.command(BattleRegiment.Order.HOLD, p, r.facing)

const INTRO: Dictionary = {
	"ridge_holder": "will hold the high ground and let them climb to him.",
	"flanker": "will pin the centre and send his wings wide around the flanks.",
	"tactician": "will soften the enemy with arrows and strike only when they are worn.",
	"brawler": "will charge straight in and trust in steel.",
}

func intro_line() -> String:
	if holds_ridge and doctrine_id == "ridge_holder":
		return "%s will hold the ridge and let them come." % general_name
	if INTRO.has(doctrine_id):
		return "%s %s" % [general_name, String(INTRO[doctrine_id])]
	return "%s: %s" % [general_name, String(doctrine.get("style_text", "He will fight as the day allows."))]

# ------------------------------------------------------------------ thinking

func think(dt: float) -> void:
	_guard_timer -= dt
	if _guard_timer <= 0.0:
		_guard_timer = 0.25
		_guard_general()
	_timer -= dt
	if _timer > 0.0:
		return
	_timer = 1.0
	var own: Array[BattleRegiment] = bf.fighting_regs(side)
	var enemies: Array[BattleRegiment] = bf.fighting_regs(1 - side)
	if own.is_empty():
		return
	if enemies.is_empty():
		for r: BattleRegiment in own:
			r.command(BattleRegiment.Order.HOLD, r.anchor, r.facing)
		return
	var ctx: Dictionary = _context(own, enemies)
	if not reserve_committed:
		if float(ctx["enemy_worn"]) > 0.3 or bool(ctx["friend_wavering"]) or float(ctx["time_press"]) > 0.55 or w_agg >= 0.8:
			reserve_committed = true
			for r: BattleRegiment in own:
				if r.wing == "reserve":
					_announce("reserve", "%s commits the reserve." % bf.short_name(side))
					break
	for r: BattleRegiment in own:
		if r.wing == "general":
			_think_general(r, own, ctx)
		elif r.role == "ranged" and r.ammo > 0:
			_think_ranged(r, enemies, ctx)
		else:
			_think_melee(r, own, enemies, ctx)

func _context(own: Array[BattleRegiment], enemies: Array[BattleRegiment]) -> Dictionary:
	var em: float = 0.0
	var es: float = 0.0
	var en: float = 0.0
	for e: BattleRegiment in bf.side_regs(1 - side):
		if e.wing == "general":
			continue
		en += 1.0
		if e.is_fighting_force():
			em += minf(1.0, e.morale_frac())
			es += e.strength_frac()
	var enemy_worn: float = clampf(1.0 - (em * 0.55 + es * 0.45) / maxf(1.0, en), 0.0, 1.0)
	var friend_wav: bool = false
	for r: BattleRegiment in own:
		if r.status == BattleRegiment.Status.WAVERING:
			friend_wav = true
	var our_r: int = 0
	var their_r: int = 0
	for r: BattleRegiment in own:
		if r.role == "ranged" and r.ammo > 0:
			our_r += r.alive_count()
	for e: BattleRegiment in enemies:
		if e.role == "ranged" and e.ammo > 0:
			their_r += e.alive_count()
	var center := Vector3.ZERO
	for e: BattleRegiment in enemies:
		center += e.anchor
	center /= float(enemies.size())
	var e_half: float = 0.0
	for e: BattleRegiment in enemies:
		e_half = maxf(e_half, absf((e.anchor - center).dot(right_v())) + e.width() * 0.5)
	var wings_out: bool = false
	for r: BattleRegiment in own:
		if r.order == BattleRegiment.Order.FLANK:
			wings_out = true
	# The centre in danger: an enemy body charging or fighting our centre,
	# archers or general.
	var centre_threat: BattleRegiment = null
	var ct_score: float = 0.0
	for e: BattleRegiment in enemies:
		if e.role == "ranged" and e.ammo > 0:
			continue
		for r: BattleRegiment in own:
			if r.wing == "left" or r.wing == "right":
				continue
			var hit: bool = (e.engaged and e.engaged_with == r) or \
				(e.order == BattleRegiment.Order.CHARGE and e.order_target == r)
			if not hit and _flat(e.centroid() - r.centroid()).length() > 26.0:
				continue
			var sc: float = float(e.alive_count()) * (1.5 if e.role == "shock" else 1.0) * (1.0 if hit else 0.5)
			if sc > ct_score:
				ct_score = sc
				centre_threat = e
	return {
		"enemy_worn": enemy_worn,
		"friend_wavering": friend_wav,
		"ranged_adv": float(our_r - their_r) / float(maxi(1, our_r + their_r)),
		"time_press": clampf((bf.time - 150.0) / 160.0, 0.0, 1.0),
		"enemy_center": center,
		"enemy_half": e_half,
		"wings_out": wings_out,
		"centre_threat": centre_threat,
	}

func _nearest(r: BattleRegiment, regs: Array[BattleRegiment], skip_general: bool = true) -> BattleRegiment:
	var best: BattleRegiment = null
	var bd: float = INF
	for e: BattleRegiment in regs:
		if skip_general and e.wing == "general":
			continue
		var d: float = _flat(e.anchor - r.anchor).length()
		if d < bd:
			bd = d
			best = e
	if best == null and skip_general:
		return _nearest(r, regs, false)
	return best

static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)

func _on_high(r: BattleRegiment) -> float:
	var t: BattleTerrain = bf.terrain
	if t.ridge_side == hs and absf(r.anchor.z - t.ridge_crest_z(r.anchor.x)) < 11.0:
		return 1.0
	return 0.0

func _exposure(target: BattleRegiment, from: Vector3) -> float:
	var to: Vector3 = _flat(from - target.anchor).normalized()
	var ang: float = rad_to_deg(acos(clampf(to.dot(target.forward()), -1.0, 1.0)))
	return clampf((ang - 50.0) / 70.0, 0.0, 1.0)

func _think_melee(r: BattleRegiment, own: Array[BattleRegiment], enemies: Array[BattleRegiment], ctx: Dictionary) -> void:
	var n: BattleRegiment = _nearest(r, enemies)
	if n == null:
		return
	# Brace: disciplined foot charged head-on halt, turn to meet it and lock
	# shields (or level spears) instead of taking it in the flank on the march.
	if r.role == "infantry" and not r.engaged and w_disc >= 0.5 and r.status == BattleRegiment.Status.STEADY:
		for e: BattleRegiment in enemies:
			if e.order == BattleRegiment.Order.CHARGE and e.order_target == r \
					and _flat(e.centroid() - r.centroid()).length() < 38.0:
				r.command(BattleRegiment.Order.HOLD, r.anchor, _yaw_to(r.anchor, e.centroid()))
				r.set_formation_by_name("shield_wall")
				_announce("brace_%d" % r.id, "%s %s brace for the charge." % [bf.side_word(side, true), r.display_name.to_lower()])
				return
	# Recall: wings out on a flank march wheel back onto whatever is mauling
	# the centre, and strike it in the side.
	var ct: BattleRegiment = ctx.get("centre_threat") as BattleRegiment
	if ct != null and w_flank > 0.6 and not r.engaged and (r.wing == "left" or r.wing == "right" or r.wing == "reserve") \
			and ct.is_fighting_force() and _flat(ct.centroid() - r.centroid()).length() < 110.0:
		if r.order != BattleRegiment.Order.CHARGE or r.order_target != ct:
			_announce("recall_%d_%d" % [r.id, ct.id], "%s %s wheel back to strike %s %s." % [bf.side_word(side, true),
				r.display_name.to_lower(), bf.side_word(1 - side, false), ct.display_name.to_lower()])
		if r.role == "shock":
			r.set_formation_by_name("wedge")
		r.command(BattleRegiment.Order.CHARGE, ct.centroid(), _yaw_to(r.anchor, ct.anchor), ct, [], true)
		return
	var d: float = _flat(n.anchor - r.anchor).length()
	var on_high: float = _on_high(r)
	var dh: float = r.anchor.y - n.anchor.y
	var under_fire: float = 1.0 if r.shot_t > 0.0 else 0.0
	var own_m: float = minf(1.0, r.morale_frac())
	var exposed: float = _exposure(n, r.anchor)
	var n_weak: float = 1.0 if n.status == BattleRegiment.Status.WAVERING else (1.0 - minf(1.0, n.morale_frac())) * 0.6
	var worn: float = float(ctx["enemy_worn"])
	var tp: float = float(ctx["time_press"])
	var att: float = 1.0 if attacking() else 0.0
	var eff_agg: float = clampf(w_agg + att * 0.2 + tp * 0.5, 0.0, 1.3)
	var shock: float = 1.0 if r.role == "shock" else 0.0
	var reserve_wait: float = 1.0 if (r.wing == "reserve" and not reserve_committed) else 0.0
	# An enemy at close range overrides the plan: reserves and horse meet it.
	var threat: bool = d < 40.0 and not r.engaged
	if threat:
		reserve_wait = 0.0
	var is_wing: bool = r.wing == "left" or r.wing == "right"
	var hold_ground: float = w_hhg * on_high * (1.0 - minf(1.0, worn * 2.2))
	var scores: Dictionary = {}
	scores["hold"] = 0.3 + 0.65 * hold_ground + 0.3 * (1.0 - eff_agg) + 0.4 * reserve_wait \
		- 0.25 * under_fire * (1.0 - w_hhg * on_high) - 0.4 * tp * (1.0 if attacking() else 0.4)
	var pin: bool = w_flank > 0.6 and bool(ctx["wings_out"]) and not is_wing and n.status == BattleRegiment.Status.STEADY
	scores["advance"] = 0.2 + 0.55 * eff_agg + 0.3 * worn + 0.3 * under_fire * (1.0 - on_high * w_hhg) \
		- 0.6 * hold_ground - 0.3 * (1.0 - own_m) - 0.45 * reserve_wait
	var charge_range: float = 60.0 if r.role == "shock" else 32.0
	if d < charge_range or r.engaged:
		scores["charge"] = (0.35 + 0.4 * w_disc if threat and (r.role == "shock" or r.wing == "reserve") else 0.0) \
			+ 0.1 + 0.45 * eff_agg + 0.8 * worn + 0.5 * exposed + 0.4 * n_weak + 0.2 * shock \
			+ (0.15 if dh > 2.0 else 0.0) - 0.7 * hold_ground - 0.4 * (1.0 - own_m) \
			- 0.35 * reserve_wait + (0.35 if r.engaged else 0.0) - (0.45 if pin and not r.engaged else 0.0)
	if is_wing and not r.engaged and (d > 22.0 or r.order == BattleRegiment.Order.FLANK):
		scores["flank"] = 0.15 + 1.0 * w_flank + 0.15 * shock - 0.35 * w_hhg * on_high
		if r.order == BattleRegiment.Order.FLANK:
			scores["flank"] = float(scores["flank"]) + 0.45
			if r.waypoints.is_empty():
				scores["flank"] = -1.0
	if r.engaged and (r.status == BattleRegiment.Status.WAVERING or own_m < 0.55):
		scores["pull_back"] = 0.2 + 0.9 * w_disc * (1.0 - own_m) + (0.35 * w_disc if r.status == BattleRegiment.Status.WAVERING else 0.0)
	var friend: BattleRegiment = null
	if not r.engaged:
		var fd: float = 70.0
		for f: BattleRegiment in own:
			if f == r or f.wing == "general" or not f.engaged:
				continue
			var dd: float = _flat(f.anchor - r.anchor).length()
			if dd < fd:
				fd = dd
				friend = f
		if friend != null:
			scores["reinforce"] = 0.2 + 0.45 * w_disc + 0.3 * (1.0 if friend.status == BattleRegiment.Status.WAVERING else 0.0) \
				+ 0.25 * eff_agg - 0.25 * (w_flank if is_wing else 0.0) - 0.3 * reserve_wait - 0.3 * hold_ground
	var router: BattleRegiment = null
	for e: BattleRegiment in bf.side_regs(1 - side):
		if e.status == BattleRegiment.Status.ROUTING and e.present_count() > 0 and _flat(e.centroid() - r.anchor).length() < 60.0:
			router = e
			break
	if router != null and not r.engaged:
		scores["pursue"] = 0.05 + 0.8 * w_agg * (1.0 - w_disc * 0.6)
	# Hysteresis: keep doing what we were doing unless something is clearly better.
	var cur: String = _order_key(r.order)
	if scores.has(cur):
		scores[cur] = float(scores[cur]) + 0.12
	var best: String = "hold"
	var bs: float = -INF
	for k: String in scores.keys():
		if float(scores[k]) > bs:
			bs = float(scores[k])
			best = k
	match best:
		"hold":
			var hp: Vector3 = home.get(r.id, r.anchor)
			var target_p: Vector3 = hp if _flat(hp - r.anchor).length() < 45.0 else r.anchor
			r.command(BattleRegiment.Order.HOLD, target_p, _yaw_to(r.anchor, n.anchor) if d < 90.0 else r.goal_facing)
			if r.status == BattleRegiment.Status.STEADY and r.role == "infantry":
				r.set_formation_by_name(preferred_formation(r))
				if under_fire > 0.0 and w_disc >= 0.75:
					r.set_formation_by_name("shield_wall")
			if on_high > 0.0 and r.wing == "center":
				_announce("hold_ridge", "%s holds the ridge." % bf.general_short(side))
		"advance":
			var stop: float = 18.0 if pin else 0.0
			var gp: Vector3 = n.anchor + _flat(r.anchor - n.anchor).normalized() * (stop + 1.0)
			r.command(BattleRegiment.Order.ADVANCE, gp, _yaw_to(r.anchor, n.anchor), n, [], false, 0.0)
			if r.role == "infantry" and r.formation == BattleRegiment.Formation.SHIELD_WALL and w_hhg < 0.55:
				r.set_formation_by_name("line")
			if pin:
				_announce("pin", "%s pins the centre while the wings ride out." % bf.general_short(side))
		"charge":
			var tgt: BattleRegiment = n
			if r.engaged and r.engaged_with != null and r.engaged_with.is_fighting_force():
				tgt = r.engaged_with
			if r.role == "shock":
				r.set_formation_by_name("wedge")
			r.command(BattleRegiment.Order.CHARGE, tgt.centroid(), _yaw_to(r.anchor, tgt.anchor), tgt, [], true)
			if not r.engaged:
				if hold_ground <= 0.0 and w_hhg >= 0.55 and _on_high(r) > 0.0:
					_announce("counter_%d" % r.id, "%s orders the counter-charge!" % bf.general_short(side))
				elif r.role == "shock":
					_announce("charge_%d" % r.id, "%s %s charge!" % [bf.side_word(side, true), r.display_name.to_lower()])
		"flank":
			if r.order != BattleRegiment.Order.FLANK:
				var sgn: float = 1.0 if r.wing == "right" else -1.0
				var wps: Array[Vector3] = _flank_route(r, sgn, ctx)
				r.command(BattleRegiment.Order.FLANK, wps[wps.size() - 1], face_yaw(), n, wps, false)
				_flank_started += 1
				_announce("flank_%s" % r.wing, "%s %s swing wide around %s." % [bf.side_word(side, true),
					r.display_name.to_lower(), bf.wing_phrase(1 - side, "right" if sgn < 0.0 else "left", side)])
		"pull_back":
			var back: Vector3 = r.anchor - fwd() * 22.0
			r.command(BattleRegiment.Order.PULL_BACK, back, face_yaw())
			_announce("pull_%d" % r.id, "%s pulls the %s back to reform." % [bf.general_short(side), r.display_name.to_lower()])
		"reinforce":
			if friend != null:
				var tgt2: BattleRegiment = friend.engaged_with if friend.engaged_with != null else n
				r.command(BattleRegiment.Order.REINFORCE, tgt2.centroid(), _yaw_to(r.anchor, tgt2.anchor), tgt2, [], false)
		"pursue":
			if router != null:
				r.command(BattleRegiment.Order.PURSUE, router.centroid(), _yaw_to(r.anchor, router.centroid()), router, [], true)
				_announce("pursue_%d" % r.id, "%s %s chase the fleeing enemy." % [bf.side_word(side, true), r.display_name.to_lower()])
	# Flank arrival -> hit the rear.
	if r.order == BattleRegiment.Order.FLANK and r.waypoints.size() <= 1 and _flat(r.goal - r.anchor).length() < 14.0:
		var tgt3: BattleRegiment = _nearest(r, enemies)
		if tgt3 != null:
			r.set_formation_by_name("wedge")
			r.command(BattleRegiment.Order.CHARGE, tgt3.centroid(), _yaw_to(r.anchor, tgt3.anchor), tgt3, [], true)
			_announce("rear_%d" % r.id, "%s %s fall on %s rear!" % [bf.side_word(side, true), r.display_name.to_lower(), bf.side_word(1 - side, false)])

func _flank_route(r: BattleRegiment, sgn: float, ctx: Dictionary) -> Array[Vector3]:
	var c: Vector3 = ctx["enemy_center"]
	var half: float = float(ctx["enemy_half"])
	var lat: Vector3 = right_v() * sgn
	var wide: float = 40.0 if r.role == "shock" else 24.0
	var wps: Array[Vector3] = []
	wps.append(r.anchor + lat * wide * 0.6 + fwd() * 10.0)
	wps.append(c + lat * (half + wide) - fwd() * _flat(c - r.anchor).dot(fwd()) * 0.35)
	wps.append(c + lat * (half + wide * 0.8) + fwd() * 8.0)
	wps.append(c + lat * (half * 0.4 + 8.0) + fwd() * (26.0 if r.role == "shock" else 16.0))
	for k: int in wps.size():
		var p: Vector3 = wps[k]
		p.x = clampf(p.x, -BattleTerrain.HALF + 8.0, BattleTerrain.HALF - 8.0)
		p.z = clampf(p.z, -BattleTerrain.HALF + 8.0, BattleTerrain.HALF - 8.0)
		wps[k] = p
	return wps

func _think_ranged(r: BattleRegiment, enemies: Array[BattleRegiment], ctx: Dictionary) -> void:
	var rng_m: float = float(r.troop.get("range", 45.0))
	var tp: float = float(ctx["time_press"])
	# Danger: enemy melee closing in.
	var threat: BattleRegiment = null
	var td: float = 20.0
	for e: BattleRegiment in enemies:
		if e.role == "ranged" or e.wing == "general":
			continue
		var dd: float = _flat(e.centroid() - r.centroid()).length()
		if dd < td:
			td = dd
			threat = e
	if threat != null and not r.engaged:
		var cover: BattleRegiment = null
		var cd: float = INF
		for f: BattleRegiment in bf.fighting_regs(side):
			if f.role == "ranged" or f.wing == "general":
				continue
			var fd: float = _flat(f.anchor - r.anchor).length()
			if fd < cd:
				cd = fd
				cover = f
		var back: Vector3 = (cover.anchor if cover != null else r.anchor) - fwd() * 14.0
		if 0.45 + 0.5 * w_disc > 0.6:
			r.command(BattleRegiment.Order.PULL_BACK, back, face_yaw(), null, [], true)
			return
	# Pick the best target we can see and reach.
	var best: BattleRegiment = null
	var best_s: float = -INF
	var best_pos: Vector3 = r.anchor
	var max_adv: float = 14.0 if w_rp >= 0.7 else 40.0
	if attacking() or tp > 0.3:
		max_adv = 40.0
	for e: BattleRegiment in enemies:
		if e.wing == "general":
			continue
		var fire_pos: Vector3 = _fire_position(r, e, rng_m, max_adv)
		if fire_pos.x == INF:
			continue
		var travel: float = _flat(fire_pos - r.anchor).length()
		var s: float = 1.0 - travel / 60.0
		if e.engaged:
			s += 0.2
		if e.role == "ranged":
			s += 0.15
		if s > best_s:
			best_s = s
			best = e
			best_pos = fire_pos
	if best != null:
		var travel2: float = _flat(best_pos - r.anchor).length()
		if travel2 < 3.0 or (w_rp < 0.7 or tp > 0.2 or travel2 < max_adv):
			r.command(BattleRegiment.Order.VOLLEY, best_pos if travel2 >= 3.0 else r.anchor, _yaw_to(r.anchor, best.anchor), best)
			return
	# Nothing to shoot: hold (or creep forward if impatient).
	var n: BattleRegiment = _nearest(r, enemies)
	var hp: Vector3 = home.get(r.id, r.anchor)
	if w_rp < 0.6 or tp > 0.5 or attacking():
		var gp: Vector3 = r.anchor + _flat(n.anchor - r.anchor).normalized() * 10.0
		r.command(BattleRegiment.Order.ADVANCE, gp, _yaw_to(r.anchor, n.anchor), n)
	else:
		r.command(BattleRegiment.Order.HOLD, hp, _yaw_to(r.anchor, n.anchor))

## Nearest point (stepping from our anchor toward e) that is in range and
## has line of sight. Returns Vector3(INF, ...) if none within max_adv.
func _fire_position(r: BattleRegiment, e: BattleRegiment, rng_m: float, max_adv: float) -> Vector3:
	var dir: Vector3 = _flat(e.centroid() - r.anchor)
	var dist: float = dir.length()
	if dist < 1.0:
		return r.anchor
	dir /= dist
	var step: float = 0.0
	while step <= max_adv:
		var p: Vector3 = r.anchor + dir * step
		p.y = bf.terrain.height_at(p.x, p.z)
		if dist - step <= rng_m * 0.95 and bf.reg_visibility_from(p, e) >= 0.3:
			return p
		step += 4.0
	return Vector3(INF, 0.0, 0.0)

## Four times a second: keep the general alive. He rides clear of any formed
## enemy closing on him, and leaves the field once most of his army has broken.
## Only a brawler leading from the front lets the enemy come close.
func _guard_general() -> void:
	var g: BattleRegiment = null
	for r: BattleRegiment in bf.side_regs(side):
		if r.wing == "general":
			g = r
			break
	if g == null or g.alive_count() == 0 or g.status == BattleRegiment.Status.ROUTING:
		return
	var gpos: Vector3 = g.centroid()
	# Own army broken? Withdraw to the rear edge.
	var tot: int = 0
	var broken: int = 0
	for r: BattleRegiment in bf.side_regs(side):
		if r.wing == "general" or r.present_count() == 0:
			continue
		tot += 1
		if not r.is_fighting_force():
			broken += 1
	if tot > 0 and float(broken) >= 0.6 * float(tot):
		var rear: Vector3 = gpos - fwd() * 30.0
		rear.z = clampf(rear.z, -BattleTerrain.HALF + 4.0, BattleTerrain.HALF - 4.0)
		g.command(BattleRegiment.Order.GUARD, rear, face_yaw(), null, [], true)
		_retreat_until = bf.time + 2.0
		withdrawing = true
		return
	# Threat: the nearest formed enemy soldier (not routing, not a shooter at range).
	# A brawler leading from the front stays in the press while his lead
	# regiment fights: he can fall there.
	if w_agg >= 0.8:
		for r: BattleRegiment in bf.side_regs(side):
			if r.wing == "center" and r.engaged and r.is_fighting_force() and _flat(r.centroid() - gpos).length() < 14.0:
				withdrawing = false
				return
	var near_r: float = 9.0 if w_agg >= 0.8 else 13.0
	var best_d: float = near_r
	var threat := Vector3.INF
	for e: BattleRegiment in bf.side_regs(1 - side):
		if not e.is_fighting_force() or (e.role == "ranged" and e.ammo > 0):
			continue
		if _flat(e.centroid() - gpos).length() > near_r + e.w_step + e.d_step + 4.0:
			continue
		for s: BattleSoldier in e.soldiers:
			if not s.alive() or s.state == BattleSoldier.State.ROUTING:
				continue
			var d: float = _flat(s.pos - gpos).length()
			# Horse closes faster than a general notices: cavalry is only
			# seen at half the distance, so a charge can catch him.
			if e.role == "shock":
				d *= 1.8
			if d < best_d:
				best_d = d
				threat = s.pos
	if threat == Vector3.INF:
		withdrawing = bf.time < _retreat_until
		return
	var away: Vector3 = _flat(gpos - threat).normalized()
	var dir: Vector3 = (away - fwd() * 0.7).normalized()
	var goal: Vector3 = gpos + dir * 22.0
	goal.x = clampf(goal.x, -BattleTerrain.HALF + 6.0, BattleTerrain.HALF - 6.0)
	goal.z = clampf(goal.z, -BattleTerrain.HALF + 6.0, BattleTerrain.HALF - 6.0)
	g.command(BattleRegiment.Order.GUARD, goal, face_yaw(), null, [], true)
	_retreat_until = bf.time + 3.0
	withdrawing = true
	if best_d < near_r * 0.8:
		_announce("gen_ride_%d" % int(bf.time / 30.0), "%s rides clear of the fighting." % bf.general_short(side))

func _think_general(g: BattleRegiment, own: Array[BattleRegiment], _ctx: Dictionary) -> void:
	if bf.time < _retreat_until:
		return
	withdrawing = false
	var center := Vector3.ZERO
	var cn: int = 0
	var lead: BattleRegiment = null
	for r: BattleRegiment in own:
		if r.wing == "general":
			continue
		if r.wing == "center":
			center += r.anchor
			cn += 1
		if lead == null and (r.role == "shock" or r.wing == "center"):
			lead = r
	if cn == 0:
		for r: BattleRegiment in own:
			if r.wing != "general":
				center += r.anchor
				cn += 1
	if cn == 0:
		return
	center /= float(cn)
	# Brawler generals lead from the front (and fall more often).
	if w_agg >= 0.8 and lead != null:
		# Behind the leading regiment's rear rank on the march; once it is
		# locked in combat he pushes up into its rear ranks to lead the fight.
		var back_d: float = (lead.depth() * 0.5) if lead.engaged else (lead.depth() + 3.0)
		var p: Vector3 = lead.anchor - lead.forward() * back_d
		g.command(BattleRegiment.Order.GUARD, p, lead.facing, null, [], lead.running)
		return
	var wav: BattleRegiment = null
	for r: BattleRegiment in own:
		if r.wing != "general" and r.status == BattleRegiment.Status.WAVERING and _flat(r.anchor - g.anchor).length() < 70.0:
			wav = r
			break
	if wav != null and w_disc >= 0.5:
		var p2: Vector3 = wav.anchor - wav.forward() * (wav.depth() + 6.0)
		g.command(BattleRegiment.Order.GUARD, p2, wav.facing, null, [], true)
		_announce("rally_%d" % wav.id, "%s rides to steady the %s." % [bf.general_short(side), wav.display_name.to_lower()])
		return
	var back: float = 9.0 if holds_ridge else 15.0
	g.command(BattleRegiment.Order.GUARD, center - fwd() * back, face_yaw())

func _yaw_to(from: Vector3, to: Vector3) -> float:
	var d: Vector3 = _flat(to - from)
	if d.length_squared() < 0.01:
		return face_yaw()
	return BattleSoldier.yaw_of(d)

func _order_key(o: int) -> String:
	match o:
		BattleRegiment.Order.HOLD: return "hold"
		BattleRegiment.Order.ADVANCE: return "advance"
		BattleRegiment.Order.CHARGE: return "charge"
		BattleRegiment.Order.FLANK: return "flank"
		BattleRegiment.Order.PULL_BACK: return "pull_back"
		BattleRegiment.Order.REINFORCE: return "reinforce"
		BattleRegiment.Order.PURSUE: return "pursue"
	return ""

func _announce(key: String, text: String) -> void:
	if announced.has(key):
		return
	announced[key] = true
	bf.dispatch(text, side)
