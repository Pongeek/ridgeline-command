class_name BodyHealth
extends RefCounted
## OWNER: soldier agent. Tarkov-like body: 7 parts (HitInfo.Part), light/heavy bleeds, fractures,
## tourniquets, pain, armor vest + helmet with class/durability/penetration, downed state and bleed-out.
##
## apply(h) returns a result string: "blocked" (armor stopped it), "hit", "bleed", "heavy", "fracture",
## "downed", "dead". Death causes are kept in `cause`.

const NAMES := ["Head", "Thorax", "Stomach", "Left arm", "Right arm", "Left leg", "Right leg"]
const MAXHP := [35.0, 85.0, 70.0, 60.0, 60.0, 65.0, 65.0]
const BLEED_OUT := 55.0          # seconds a downed soldier lasts without help
const LIGHT_RATE := 0.7          # hp/s per light bleed
const HEAVY_RATE := 2.4          # hp/s per heavy bleed

const HEAD := 0
const THORAX := 1
const STOMACH := 2
const LARM := 3
const RARM := 4
const LLEG := 5
const RLEG := 6

var hp: Array[float] = []
var mx: Array[float] = []
var light: Array[bool] = []
var heavy: Array[bool] = []
var fracture: Array[bool] = []
var tourniquet: Array[bool] = []
var severed: Array[bool] = []

var pain := 0.0                  # 0..1+
var painkiller := 0.0            # seconds left
var downed := false
var dead := false
var downed_t := 0.0              # seconds left before bleeding out
var cause := ""
var revives := 0

# armor (vest covers thorax + most of the stomach, helmet ~80% of the head)
var armor_class := 0
var armor_dur := 0.0
var armor_max := 0.0
var helmet_class := 0
var helmet_dur := 0.0
var helmet_max := 0.0

var last_part := -1
var last_blocked := false
var last_damage := 0.0

func _init() -> void:
	reset()

func reset() -> void:
	hp.clear(); mx.clear(); light.clear(); heavy.clear(); fracture.clear(); tourniquet.clear(); severed.clear()
	for i in 7:
		hp.append(MAXHP[i]); mx.append(MAXHP[i])
		light.append(false); heavy.append(false); fracture.append(false)
		tourniquet.append(false); severed.append(false)
	pain = 0.0; painkiller = 0.0; downed = false; dead = false; downed_t = 0.0; cause = ""

## Spread healing over the worst parts (field medicine, repair power). Never regrows a lost limb.
func heal_all(amount: float) -> void:
	if dead or downed: return
	while amount > 0.5:
		var w := -1
		for i in 7:
			if severed[i] or hp[i] >= mx[i]: continue
			if w < 0 or hp[i] / mx[i] < hp[w] / mx[w]: w = i
		if w < 0: return
		var d := minf(minf(amount, 10.0), mx[w] - hp[w])
		hp[w] += d
		amount -= maxf(d, 0.5)

static func armor_max_for(cls: int) -> float: return 0.0 if cls <= 0 else 10.0 + cls * 15.0
static func helmet_max_for(cls: int) -> float: return 0.0 if cls <= 0 else 16.0 + cls * 8.0

func set_armor(cls: int, dur := -1.0) -> void:
	armor_class = cls
	armor_max = armor_max_for(cls)
	armor_dur = armor_max if dur < 0.0 else minf(dur, armor_max)

func set_helmet(cls: int, dur := -1.0) -> void:
	helmet_class = cls
	helmet_max = helmet_max_for(cls)
	helmet_dur = helmet_max if dur < 0.0 else minf(dur, helmet_max)

# ---------- queries ----------
func total() -> float:
	var t := 0.0
	for v in hp: t += maxf(v, 0.0)
	return t

func max_total() -> float:
	var t := 0.0
	for v in mx: t += v
	return t

func frac(p: int) -> float: return clampf(hp[p] / mx[p], 0.0, 1.0)

func in_pain() -> bool:
	if painkiller > 0.0: return false
	return pain > 0.25 or downed or has_fracture()

func has_fracture() -> bool:
	for f in fracture:
		if f: return true
	return false

func bleeding() -> bool:
	for i in 7:
		if light[i] or (heavy[i] and not tourniquet[i]): return true
	return false

func light_count() -> int:
	var n := 0
	for b in light: n += int(b)
	return n

func heavy_count() -> int:
	var n := 0
	for i in 7: n += int(heavy[i] and not tourniquet[i])
	return n

## 0 none, 1 light, 2 heavy
func bleed_level() -> int:
	if heavy_count() > 0: return 2
	return 1 if light_count() > 0 else 0

func heavy_limb() -> int:
	for i in [LARM, RARM, LLEG, RLEG]:
		if heavy[i] and not tourniquet[i]: return i
	return -1

func heavy_torso() -> bool:
	return heavy[HEAD] or heavy[THORAX] or heavy[STOMACH]

func leg_broken() -> bool: return fracture[LLEG] or fracture[RLEG] or hp[LLEG] <= 0.0 or hp[RLEG] <= 0.0
func arm_broken() -> bool: return fracture[LARM] or fracture[RARM] or hp[LARM] <= 0.0 or hp[RARM] <= 0.0
func legs_gone() -> bool: return severed[LLEG] or severed[RLEG]
func arms_gone() -> bool: return severed[LARM] or severed[RARM]

func can_sprint() -> bool: return not leg_broken() and not downed

## Movement speed multiplier.
func move_mult() -> float:
	if downed: return 1.0
	var m := 1.0
	for p in [LLEG, RLEG]:
		if fracture[p]: m -= 0.22
		elif hp[p] <= 0.0: m -= 0.28
	if in_pain(): m -= 0.08
	if hp[STOMACH] <= 0.0: m -= 0.1
	return clampf(m, 0.3, 1.0)

## Aim sway / spread multiplier.
func sway_mult() -> float:
	var m := 1.0
	for p in [LARM, RARM]:
		if fracture[p]: m += 0.5
		elif hp[p] <= 0.0: m += 0.7
	if in_pain(): m += 0.35
	return m

func reload_mult() -> float:
	return 1.35 if arm_broken() else 1.0

# ---------- damage ----------
## Penetration roll vs an armor piece. True = the round gets through.
static func pen_roll(pen: float, cls: int, dur: float, dmax: float) -> bool:
	if cls <= 0 or dur <= 0.0: return true
	var eff := cls * 10.0 * (0.45 + 0.55 * clampf(dur / maxf(dmax, 1.0), 0.0, 1.0))
	var chance := clampf(0.5 + (pen - eff) / 18.0, 0.02, 0.98)
	return randf() < chance

func apply(h: HitInfo) -> String:
	if dead: return "dead"
	var p: int = h.part
	if p < 0 or p > 6: p = THORAX
	last_part = p
	last_blocked = false
	var dmg := h.damage
	var res := "hit"
	var through := true
	# ---- armor ----
	if p == HEAD and helmet_class > 0 and helmet_dur > 0.0 and randf() < 0.8:
		through = pen_roll(h.pen, helmet_class, helmet_dur, helmet_max)
		helmet_dur = maxf(0.0, helmet_dur - dmg * (0.18 if through else 0.3) * (0.6 if h.explosive else 1.0))
		if not through: dmg *= 0.1
		else: dmg *= 0.75
	elif (p == THORAX or (p == STOMACH and randf() < 0.7)) and armor_class > 0 and armor_dur > 0.0:
		through = pen_roll(h.pen, armor_class, armor_dur, armor_max)
		armor_dur = maxf(0.0, armor_dur - dmg * (0.15 if through else 0.25) * (0.6 if h.explosive else 1.0))
		if not through: dmg *= 0.18
		else: dmg *= 0.85
	if not through:
		res = "blocked"
		last_blocked = true
	last_damage = dmg
	pain = minf(pain + dmg / 40.0, 2.0)
	var overkill := _damage(p, dmg)
	# ---- wounds ----
	if through and dmg > 4.0:
		var big := clampf(dmg / 60.0, 0.3, 1.6)
		if randf() < 0.18 * big * (1.6 if h.explosive else 1.0) and not severed[p]:
			heavy[p] = true
			res = "heavy"
		elif randf() < 0.45 * big:
			light[p] = true
			res = "bleed"
		if p >= LARM and randf() < (0.35 if h.explosive else 0.16) * big:
			fracture[p] = true
			res = "fracture"
	elif h.explosive and p >= LARM and randf() < 0.12:
		fracture[p] = true
	_check_state(p, overkill, h.explosive and h.damage > 120.0)
	if dead: return "dead"
	if downed and res != "blocked": return "downed"
	return res

## Removes hp from a part; spills damage from destroyed limbs onto the rest. Returns overkill on lethal parts.
func _damage(p: int, dmg: float) -> float:
	if dmg <= 0.0: return 0.0
	if p >= STOMACH and hp[p] <= 0.0:
		_spread(dmg * (0.7 if p >= LARM else 1.0), p)
		return 0.0
	hp[p] -= dmg
	if hp[p] < 0.0:
		var over := -hp[p]
		hp[p] = 0.0
		if p == HEAD or p == THORAX: return over
		_spread(over * 0.7, p)
	return 0.0

func _spread(dmg: float, from: int) -> void:
	var alive_parts: Array = []
	var wsum := 0.0
	for i in 7:
		if i == from or hp[i] <= 0.0: continue
		alive_parts.append(i)
		wsum += 0.4 if i == HEAD else 1.0
	if alive_parts.is_empty():
		hp[THORAX] = 0.0
		return
	for i in alive_parts:
		var share := dmg * (0.4 if i == HEAD else 1.0) / wsum
		hp[i] -= share
		if hp[i] < 0.0: hp[i] = 0.0

func _check_state(p: int, overkill: float, massive: bool) -> void:
	if dead: return
	if hp[HEAD] <= 0.0:
		_set_dead("head")
		return
	if hp[THORAX] <= 0.0:
		if downed or overkill > 30.0 or massive or randf() < 0.35:
			_set_dead("thorax")
			return
		hp[THORAX] = 1.0
		_set_downed()
		return
	if total() <= 0.15 * max_total():
		if downed and total() <= 0.04 * max_total():
			_set_dead("trauma")
			return
		_set_downed()
	if legs_gone() or arms_gone():
		_set_downed()
	if downed and p == THORAX and overkill > 0.0:
		_set_dead("thorax")

func _set_downed() -> void:
	if downed or dead: return
	downed = true
	downed_t = BLEED_OUT
	pain = 2.0

func _set_dead(why: String) -> void:
	if dead: return
	dead = true
	downed = false
	cause = why

func kill(why := "killed") -> void:
	_set_dead(why)

## Severed limb or decapitation (called by gore).
func sever(p: int) -> void:
	if p < 0 or p > 6: return
	severed[p] = true
	hp[p] = 0.0
	light[p] = false
	heavy[p] = true
	tourniquet[p] = false
	pain = 2.0
	if p == HEAD or p == THORAX or p == STOMACH:
		_set_dead("dismembered")
	else:
		_set_downed()
		downed_t = minf(downed_t, 30.0)

## Per-frame update: bleeding, pain, painkillers, bleed-out. Returns bleed level (0 none, 1 light, 2 heavy).
func tick(dt: float) -> int:
	if dead: return 0
	painkiller = maxf(0.0, painkiller - dt)
	pain = maxf(0.0, pain - dt * 0.04)
	for i in 7:
		if light[i]: _bleed(i, LIGHT_RATE * dt)
		if heavy[i]:
			if tourniquet[i]: _bleed(i, 0.12 * dt)
			else: _bleed(i, HEAVY_RATE * dt * (1.6 if severed[i] else 1.0))
	if dead: return 0
	if downed:
		downed_t -= dt * (1.0 + heavy_count() * 0.5 + light_count() * 0.1)
		if downed_t <= 0.0:
			_set_dead("bled out")
			return 0
	elif hp[THORAX] <= 0.0 or hp[HEAD] <= 0.0:
		_check_state(THORAX, 0.0, false)
	return bleed_level()

func _bleed(i: int, amount: float) -> void:
	if downed:
		# a downed body does not lose part hp any more: blood loss eats the bleed-out timer instead
		downed_t -= amount * 0.5
		return
	if hp[i] > 0.0:
		hp[i] -= amount
		if hp[i] <= 0.0:
			hp[i] = 0.0
			if i == THORAX or i == HEAD:
				if downed: _set_dead("bled out")
				else:
					hp[i] = 1.0
					_set_downed()
	else:
		_spread(amount * 0.8, i)
		if hp[THORAX] <= 0.0:
			if downed: _set_dead("bled out")
			else:
				hp[THORAX] = 1.0
				_set_downed()
	if not downed and not dead and total() <= 0.15 * max_total():
		_set_downed()

# ---------- treatment (return true if it did something) ----------
func needs(kind: String) -> bool:
	match kind:
		"bandage": return light_count() > 0
		"tourniquet": return heavy_limb() >= 0
		"splint": return has_fracture()
		"medkit": return downed or bleeding() or total() < max_total() * 0.75
		"painkillers": return in_pain() and painkiller <= 0.0
	return false

func bandage() -> bool:
	var best := -1
	var worst := 1e9
	for i in 7:
		if light[i] and hp[i] < worst:
			worst = hp[i]; best = i
	if best < 0: return false
	light[best] = false
	return true

func apply_tourniquet() -> bool:
	var i := heavy_limb()
	if i < 0: return false
	tourniquet[i] = true
	return true

func splint() -> bool:
	for i in [LLEG, RLEG, LARM, RARM]:
		if fracture[i]:
			fracture[i] = false
			return true
	return false

func medkit(heal := 70.0) -> bool:
	var did := false
	for i in 7:
		if light[i]: light[i] = false; did = true
		if heavy[i] and not severed[i] and not tourniquet[i]: heavy[i] = false; did = true
	var need: Array = []
	for i in 7:
		if not severed[i] and hp[i] < mx[i]: need.append(i)
	# torso first
	need.sort_custom(func(a, b): return a < b)
	var left := heal
	for i in need:
		var add := minf(mx[i] - hp[i], left * (0.5 if i <= STOMACH else 0.35))
		if hp[i] <= 0.0 and i >= LARM: add = minf(add, mx[i] * 0.3)
		hp[i] += add
		left -= add
		if add > 0.5: did = true
	if downed:
		revive()
		did = true
	return did

func painkillers() -> bool:
	painkiller = 120.0
	pain = 0.0
	return true

func revive() -> void:
	if dead: return
	downed = false
	downed_t = 0.0
	revives += 1
	hp[THORAX] = maxf(hp[THORAX], 25.0)
	hp[HEAD] = maxf(hp[HEAD], 12.0)
	hp[STOMACH] = maxf(hp[STOMACH], 15.0)
	pain = 1.0

## Short text for HUDs: "Thorax 42/85 BLEED".
func part_text(i: int) -> String:
	var s := "%s %d/%d" % [NAMES[i], int(ceil(hp[i])), int(mx[i])]
	if severed[i]: s += " SEVERED"
	elif heavy[i] and not tourniquet[i]: s += " HEAVY BLEED"
	elif light[i]: s += " BLEED"
	if tourniquet[i] and not severed[i]: s += " TQ"
	if fracture[i]: s += " FRACTURE"
	return s
