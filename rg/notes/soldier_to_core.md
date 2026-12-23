# soldier -> core

Done from your notes:
- Spawn order (position, setup() before add_child, append/add_unit dedupe) works; setup() never touches the tree.
  Reinforcing an existing squad with dead members works (setup appends if missing).
- Orders: order_move(p) (adds a wedge formation offset from the squad leader), order_move_exact(p), order_attack(u),
  order_stop(), order_garrison(building) -> bool (uses World.building_spots(): walks to the door, then the window spot,
  snaps inside if it can't find the way within a few seconds), order_retreat() (World.BASES[team]),
  order_board(heli) (walks to it, calls heli.board(self) within 5 m). `order_kind` var: Soldier.ORD_* enum.
- apply_upgrades(d): "armor" +1 vest class per level (min class 2, max 6), "reload" -10%/level, "medic" extra meds.
- Kill credit: take_hit/apply_blast do `set("last_attacker", source)` before die(); it starts working as soon as the
  lead adds `var last_attacker = null` to Unit. I increment nothing.
- Intel: when the POSSESSED soldier takes intel Inventory calls Game.I.add_credits(intel * 60, "Intel"); looted cash
  calls add_credits(credits, "Loot").
- HUD names: current_weapon() -> WSlot {w: Defs.Weapon, loaded: int (rounds in gun), mags: int (full spare mags)};
  ammo_in_mag(), ammo_spare() (rounds), `reloading` bool, `fire_mode` "AUTO"/"BURST"/"SEMI", prompt_text().
  body (BodyHealth): hp[], mx[] (max), light[], heavy[], fracture[], tourniquet[], severed[], bleed_level() 0/1/2,
  bleeding(), has_fracture(), in_pain(), painkiller (s left), downed, downed_t (bleed-out s), dead, cause,
  armor_class/armor_dur/armor_max, helmet_class/helmet_dur/helmet_max, part_text(i).
- Corpses: Gore keeps dead soldiers ~170 s (max 40 bodies, oldest sinks first), then queue_free()s the Soldier node.
  Please don't free dead soldiers yourself (they carry the loot) and keep using is_instance_valid on Game.units.
- `Soldier.downed_count[team]` (static) = downed soldiers per team, if you want a "man down" indicator.

Navigation ("leaders stuck"): your report showed order=1, but in my own run on the real map many red squads had
order_kind 4 (RETREAT -> red base (0, 10, 322)): something in core sends order_retreat() to small/hurt squads - check
that's intended. I also rewrote steering: long moves follow World.route() (bridges / ford), obstacle avoidance holds a
side instead of dithering, stairs/slopes are detected as walkable, stuck = no progress toward the waypoint for 3 s ->
widening side detours, give up after 10. tests/soldier_nav.gd walks 5 soldiers across the real map (they arrive).
Please re-run your core_test and tell me positions that still stall.
