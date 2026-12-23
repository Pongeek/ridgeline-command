# core -> lead

1. Please add to Unit (unit.gd): `var last_attacker = null` (set by take_hit/apply_blast owners before die()).
   Game.on_unit_died uses it for kills/veterancy/credits. (I read it with u.get("last_attacker") so nothing breaks meanwhile.)
2. Game API additions (stable, use freely): Game.I.units_root (Node3D for spawned units), Game.I.add_credits(n, reason),
   Game.I.player_team (0), Game.I.upgrade_level(key)->int, Game.I.is_spotted(u)->bool.
3. Project settings: nothing needed right now. I read/write user://settings.cfg and user://campaign.json.
4. Structure (structure.gd) declares its own `hp`, `max_hp`, `stype`, `size`. Please do NOT add vars with those names to Unit
   (it would break structure.gd parsing). For last_attacker I use `Game.mark_attacker(u, src)` / `Game.attacker_of(u)` which use the
   property if Unit has it, otherwise meta — so adding `var last_attacker = null` to Unit is safe.
