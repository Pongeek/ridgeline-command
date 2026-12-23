class_name Inventory
extends RefCounted
## OWNER: soldier agent. Weapons (with loaded rounds + spare mags), grenades, meds, armor/helmet (kept in
## the owner's BodyHealth so damage wears them), intel and credits. Dead soldiers and WeaponPickups keep
## an Inventory you can loot: items() -> [{id, name, kind, count, data}], take(id, to), take_all(to).

## Weapon slot. `w` is the Defs.Weapon, `loaded` rounds in the gun, `mags` full spare magazines.
class WSlot:
	var w: Defs.Weapon
	var loaded := 0
	var mags := 0
	func _init(weapon: Defs.Weapon, l := -1, m := -1) -> void:
		w = weapon
		loaded = weapon.mag if l < 0 else l
		mags = weapon.spare if m < 0 else m
	func total() -> int: return loaded + mags * w.mag
	func full_total() -> int: return w.mag * (w.spare + 1)
	func label() -> String: return "%s  %d / %d" % [w.name, loaded, mags * w.mag]

const SLOT_PRIMARY := 0
const SLOT_SECONDARY := 1
const SLOT_LAUNCHER := 2

const ID_PRIMARY := 0
const ID_SECONDARY := 1
const ID_LAUNCHER := 2
const ID_AMMO_PRIMARY := 3
const ID_AMMO_SECONDARY := 4
const ID_AMMO_LAUNCHER := 5
const ID_FRAG := 6
const ID_SMOKE := 7
const ID_BANDAGE := 8
const ID_TOURNIQUET := 9
const ID_SPLINT := 10
const ID_MEDKIT := 11
const ID_PAINKILLERS := 12
const ID_ARMOR := 13
const ID_HELMET := 14
const ID_INTEL := 15
const ID_CREDITS := 16

const MEDS := ["bandage", "tourniquet", "splint", "medkit", "painkillers"]
const MED_NAMES := {"bandage": "Bandage", "tourniquet": "Tourniquet", "splint": "Splint", "medkit": "Medkit", "painkillers": "Painkillers"}
const MED_CAP := {"bandage": 6, "tourniquet": 4, "splint": 3, "medkit": 3, "painkillers": 3}
const FRAG_CAP := 4
const SMOKE_CAP := 3
const MAG_CAP := [10, 6, 4]

var owner = null                 # Soldier, WeaponPickup or null
var body: BodyHealth = null      # armor/helmet live here (null for pickups)
var slots: Array = [null, null, null]
var frags := 0
var smokes := 0
var meds := {"bandage": 0, "tourniquet": 0, "splint": 0, "medkit": 0, "painkillers": 0}
var intel := 0
var credits := 0

func _init(o = null, b: BodyHealth = null) -> void:
	owner = o
	body = b

## Default kit for a role (Defs.Role).
func setup_for_role(role: int) -> void:
	slots = [WSlot.new(Nations.primary(int(owner.team) if owner is Soldier else -1, role)), WSlot.new(Defs.PISTOL), null]
	if role == Defs.Role.ANTITANK:
		slots[SLOT_LAUNCHER] = WSlot.new(Defs.LAUNCHER)
	elif role == Defs.Role.GRENADIER: slots[SLOT_LAUNCHER] = WSlot.new(Defs.GRENADE_LAUNCHER)
	elif role == Defs.Role.MORTAR: slots[SLOT_LAUNCHER] = WSlot.new(Defs.MORTAR_TUBE)
	frags = 2 if role != Defs.Role.MEDIC else 1
	if role == Defs.Role.BREACHER: frags = 4
	smokes = 1 if role != Defs.Role.LEADER else 2
	meds = {"bandage": 2, "tourniquet": 1, "splint": 1, "medkit": 0, "painkillers": 1}
	if role == Defs.Role.MEDIC:
		meds = {"bandage": 5, "tourniquet": 3, "splint": 3, "medkit": 3, "painkillers": 3}
	elif role == Defs.Role.LEADER:
		meds["medkit"] = 1
		intel = 1
	credits = randi_range(5, 40)
	if randf() < 0.15: intel += 1
	if body != null:
		match role:
			Defs.Role.LEADER: body.set_armor(4); body.set_helmet(3)
			Defs.Role.GUNNER: body.set_armor(4); body.set_helmet(2)
			Defs.Role.MEDIC: body.set_armor(2); body.set_helmet(2)
			Defs.Role.MARKSMAN: body.set_armor(2); body.set_helmet(1)
			Defs.Role.SNIPER, Defs.Role.SPOTTER: body.set_armor(1); body.set_helmet(0)
			Defs.Role.BREACHER: body.set_armor(5); body.set_helmet(4)
			Defs.Role.FLAMER: body.set_armor(4); body.set_helmet(3)
			_: body.set_armor(3); body.set_helmet(2)

# ---------- queries ----------
func weapon_list() -> Array:
	var a: Array = []
	for s in slots:
		if s != null: a.append(s)
	return a

func slot_of(s) -> int: return slots.find(s)

func ammo_ratio() -> float:
	var s = slots[SLOT_PRIMARY]
	if s == null: return 0.0
	return float(s.total()) / float(maxi(s.full_total(), 1))

func has_med(kind: String) -> bool: return int(meds.get(kind, 0)) > 0

func consume_med(kind: String) -> bool:
	if not has_med(kind): return false
	meds[kind] = int(meds[kind]) - 1
	return true

func is_empty() -> bool: return items().is_empty()

## Every lootable item: {id, name, kind, count, data}.
func items() -> Array:
	var out: Array = []
	var slot_names := ["Primary", "Sidearm", "Launcher"]
	for i in 3:
		var s = slots[i]
		if s == null: continue
		out.append({id = i, name = s.w.name, kind = "weapon", count = 1,
			data = {slot = slot_names[i], loaded = s.loaded, mags = s.mags, weapon = s.w}})
		if s.mags > 0:
			out.append({id = ID_AMMO_PRIMARY + i, name = "%s mags" % s.w.name, kind = "ammo", count = s.mags,
				data = {weapon = s.w, rounds = s.mags * s.w.mag}})
	if frags > 0: out.append({id = ID_FRAG, name = "Frag grenade", kind = "grenade", count = frags, data = {}})
	if smokes > 0: out.append({id = ID_SMOKE, name = "Smoke grenade", kind = "grenade", count = smokes, data = {}})
	for k in MEDS:
		var n := int(meds[k])
		if n > 0: out.append({id = ID_BANDAGE + MEDS.find(k), name = MED_NAMES[k], kind = "med", count = n, data = {med = k}})
	if body != null:
		if body.armor_class > 0:
			out.append({id = ID_ARMOR, name = "Body armor (class %d)" % body.armor_class, kind = "armor", count = 1,
				data = {cls = body.armor_class, dur = body.armor_dur, max = body.armor_max}})
		if body.helmet_class > 0:
			out.append({id = ID_HELMET, name = "Helmet (class %d)" % body.helmet_class, kind = "helmet", count = 1,
				data = {cls = body.helmet_class, dur = body.helmet_dur, max = body.helmet_max}})
	if intel > 0: out.append({id = ID_INTEL, name = "Intel documents", kind = "intel", count = intel, data = {}})
	if credits > 0: out.append({id = ID_CREDITS, name = "Credits", kind = "credits", count = credits, data = {}})
	return out

# ---------- transfer ----------
## Move one item stack (by id) into `to`. Weapons swap into the slot (the taker's old weapon drops on the
## ground as a WeaponPickup), armor/helmet swap, ammo goes to matching weapons. Returns true if anything moved.
func take(id: int, to: Inventory) -> bool:
	if to == null or to == self: return false
	var ok := false
	if id >= ID_PRIMARY and id <= ID_LAUNCHER:
		ok = _take_weapon(id, to)
	elif id >= ID_AMMO_PRIMARY and id <= ID_AMMO_LAUNCHER:
		ok = _take_ammo(id - ID_AMMO_PRIMARY, to) > 0
	elif id == ID_FRAG:
		var n := mini(frags, FRAG_CAP - to.frags)
		if n > 0: frags -= n; to.frags += n; ok = true
	elif id == ID_SMOKE:
		var n := mini(smokes, SMOKE_CAP - to.smokes)
		if n > 0: smokes -= n; to.smokes += n; ok = true
	elif id >= ID_BANDAGE and id <= ID_PAINKILLERS:
		var k: String = MEDS[id - ID_BANDAGE]
		var n := mini(int(meds[k]), int(MED_CAP[k]) - int(to.meds[k]))
		if n > 0:
			meds[k] = int(meds[k]) - n
			to.meds[k] = int(to.meds[k]) + n
			ok = true
	elif id == ID_ARMOR:
		ok = _swap_armor(to, false)
	elif id == ID_HELMET:
		ok = _swap_armor(to, true)
	elif id == ID_INTEL:
		if intel > 0:
			_award(to, intel * 60, "Intel")
			to.intel += intel; intel = 0; ok = true
	elif id == ID_CREDITS:
		if credits > 0:
			_award(to, credits, "Loot")
			to.credits += credits; credits = 0; ok = true
	if ok:
		_changed()
		to._changed()
	return ok

## Takes everything useful: ammo, grenades, meds, intel, credits, weapons into EMPTY slots, armor/helmet only
## if better than what `to` wears. Returns number of stacks moved.
func take_all(to: Inventory) -> int:
	if to == null or to == self: return 0
	var n := 0
	for i in 3:
		if slots[i] != null and to.slots[i] == null:
			if take(i, to): n += 1
	for id in [ID_AMMO_PRIMARY, ID_AMMO_SECONDARY, ID_AMMO_LAUNCHER, ID_FRAG, ID_SMOKE, ID_BANDAGE, ID_TOURNIQUET,
			ID_SPLINT, ID_MEDKIT, ID_PAINKILLERS, ID_INTEL, ID_CREDITS]:
		if take(id, to): n += 1
	if body != null and to.body != null:
		if _armor_score(body.armor_class, body.armor_dur, body.armor_max) > _armor_score(to.body.armor_class, to.body.armor_dur, to.body.armor_max) + 0.5:
			if take(ID_ARMOR, to): n += 1
		if _armor_score(body.helmet_class, body.helmet_dur, body.helmet_max) > _armor_score(to.body.helmet_class, to.body.helmet_dur, to.body.helmet_max) + 0.5:
			if take(ID_HELMET, to): n += 1
	return n

## Ammo, grenades and meds only (what AI grabs while fighting). Returns stacks moved.
func take_supplies(to: Inventory) -> int:
	var n := 0
	for id in [ID_AMMO_PRIMARY, ID_AMMO_SECONDARY, ID_AMMO_LAUNCHER, ID_FRAG, ID_SMOKE, ID_BANDAGE, ID_TOURNIQUET, ID_SPLINT, ID_MEDKIT, ID_PAINKILLERS]:
		if take(id, to): n += 1
	return n

## Can `to` use ammo from slot i of this inventory?
func ammo_fits(i: int, to: Inventory) -> bool:
	var s = slots[i]
	if s == null or s.mags <= 0: return false
	for t in to.slots:
		if t != null and _compatible(s.w, t.w): return true
	return false

static func _compatible(a: Defs.Weapon, b: Defs.Weapon) -> bool:
	if a == b or a.name == b.name: return true
	# same family shares rounds (rifle <-> MG <-> marksman, smg <-> pistol)
	var fam_a := _family(a.cls)
	return fam_a >= 0 and fam_a == _family(b.cls)

static func _family(c: int) -> int:
	match c:
		Defs.WClass.RIFLE, Defs.WClass.MG, Defs.WClass.MARKSMAN: return 0
		Defs.WClass.SMG, Defs.WClass.PISTOL: return 1
		Defs.WClass.LAUNCHER: return 2
	return -1

func _take_weapon(i: int, to: Inventory) -> bool:
	var s = slots[i]
	if s == null: return false
	var old = to.slots[i]
	if old != null and to.owner != null and to.owner.has_method("drop_weapon_pickup"):
		to.owner.drop_weapon_pickup(old)
	to.slots[i] = s
	slots[i] = null
	return true

func _take_ammo(i: int, to: Inventory) -> int:
	var s = slots[i]
	if s == null or s.mags <= 0: return 0
	var moved := 0
	for j in 3:
		var t = to.slots[j]
		if t == null or not _compatible(s.w, t.w): continue
		var rounds: int = s.mags * s.w.mag
		var cap_mags: int = MAG_CAP[j] - t.mags
		if cap_mags <= 0: continue
		var give_mags := mini(cap_mags, int(rounds / maxi(t.w.mag, 1)))
		if give_mags <= 0 and rounds > 0: give_mags = 1
		var used_rounds: int = give_mags * t.w.mag
		var used_src_mags := mini(s.mags, int(ceil(float(used_rounds) / float(s.w.mag))))
		t.mags += give_mags
		s.mags -= used_src_mags
		moved += give_mags
		if s.mags <= 0: break
	return moved

func _swap_armor(to: Inventory, helmet: bool) -> bool:
	if body == null or to.body == null: return false
	if helmet:
		if body.helmet_class <= 0: return false
		var c: int = to.body.helmet_class; var d: float = to.body.helmet_dur
		to.body.set_helmet(body.helmet_class, body.helmet_dur)
		body.set_helmet(c, d)
	else:
		if body.armor_class <= 0: return false
		var c2: int = to.body.armor_class; var d2: float = to.body.armor_dur
		to.body.set_armor(body.armor_class, body.armor_dur)
		body.set_armor(c2, d2)
	return true

static func _armor_score(cls: int, dur: float, mx: float) -> float:
	if cls <= 0 or mx <= 0.0: return 0.0
	return cls * (0.4 + 0.6 * dur / mx)

## Campaign credits when the PLAYER loots intel / cash.
static func _award(to: Inventory, amount: int, why: String) -> void:
	if amount <= 0 or to == null or to.owner == null or not is_instance_valid(to.owner): return
	if not to.owner.get("possessed"): return
	if Game.I != null and Game.I.has_method("add_credits"): Game.I.add_credits(amount, why)

func _changed() -> void:
	if owner != null and is_instance_valid(owner) and owner.has_method("on_inventory_changed"):
		owner.on_inventory_changed()
