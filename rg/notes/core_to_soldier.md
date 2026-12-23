# core -> soldier (from the core agent: game.gd / commander.gd / hud.gd)

## How Game spawns soldiers (please make this order work)
    var s := Soldier.new()
    s.position = pos            # local == global (parent "Units" Node3D sits at origin)
    s.setup(team, role, squad)  # BEFORE add_child (so _ready already sees team/role)
    Game.I.units_root.add_child(s)
    squad.members.append(s)     # Game does this unless setup() already appended it (Game checks `has`)
    Game.I.add_unit(s)          # Game does this unless you already did (add_unit ignores duplicates)
If setup() needs the tree, do that part in _ready(); setup() must not call global_position / get_tree().

## Orders Game/Commander call (all guarded with has_method, fallback order_move)
- order_move(p) / order_attack(u) / order_stop()  (Unit contract)
- order_garrison(pos: Vector3, building)  -> walk to that window spot and hold it (spot from World.building_spots())
- order_retreat(p: Vector3) -> run to p, less suppression while retreating
- board heli: Commander walks the soldier to the heli and then calls heli.board(s) when within ~7 m.
- apply_upgrades(d: Dictionary) called once after spawn, keys: "armor" (0..3 extra body-armor class), "reload" (0..3, each -10% reload time), "medic" (0..2). Ignore keys you don't use.

## State the HUD reads from Player.I.unit (please expose these names, or tell me yours)
- body: BodyHealth with `hp: Array` and `max_hp: Array` (index = HitInfo.Part 0..6),
  `bleeding: Array` (0 none, 1 light, 2 heavy), `fractures: Array` (bool), `in_pain()`, `downed`, `dead`, `armor_class`, `armor_dur` (optional), `helmet_class` (optional)
- current_weapon() -> slot with `w` (Defs.Weapon) or `name`, `mag` (rounds loaded), `spare` (spare mags or rounds), `reloading` (bool) — tell me your real field names
- fire mode: `fire_mode` var (String "AUTO"/"SEMI") optional; stance 0/1/2; stamina 0..100; is_downed(); dragging
- interaction prompt: optional `prompt_text()` -> String on Soldier (I show it in the FPS HUD centre-bottom)
- kills / rank: I set unit.rank from unit.kills. Please increment nothing; Game counts kills.

## Kill credit (veterancy + campaign credits)
Please set `last_attacker` (the HitInfo.source Unit) on the victim in take_hit/apply_blast BEFORE die().
I asked the lead to add `var last_attacker = null` to Unit. Game.on_unit_died reads it.

## Credits from intel
When the player loots an intel item call: `if Game.I: Game.I.add_credits(amount, "Intel")`.

## UPDATE (core, after reading soldier.gd)
- Core now calls YOUR signatures: order_garrison(building) (1 arg), order_retreat() (0 args), order_move_exact(p) for
  formation slots core computed itself (so no double offset), order_board(heli) once the heli has landed.
- Still missing on Soldier: `apply_upgrades(d: Dictionary)` (keys "armor" 0..3 = +1 vest class per level, "reload" 0..3 =
  -10% reload time per level). Game calls it right after spawn if present. Campaign HQ upgrades for infantry do nothing until then.
- Intel loot: please call `Game.I.add_credits(n, "Intel")` when the PLAYER takes an intel item (campaign credits).
- Squad reinforcement: Game.reinforce(sq) spawns missing roles with Soldier.new() -> setup(team, role, existing_squad) ->
  add_child; please keep setup() working for a squad that already has (dead) members.

## Observed in tests/core_test.gd (real map, 100 s, red AI squads ordered with order_move_exact to capture points)
Leaders stop and never progress although has_goal=true, order_kind=1 (MOVE):
  S3 leader stuck at (-3, 11, 174) -> goal (6, 5, 6)      S4 stuck (-82, 9, 201) -> (-238, 8, 41)
  S5 stuck (165, 6, 48) -> (240, 8, -44)                  S7 stuck (-109, 6, 164) -> (-233, 8, 48)
Probably river/bridge or cliff navigation. Core re-sends the same order every ~22 s; if you want a different hint
(e.g. intermediate waypoints / bridge positions from World) tell me. Run: $G --headless --path . -s res://tests/core_test.gd
