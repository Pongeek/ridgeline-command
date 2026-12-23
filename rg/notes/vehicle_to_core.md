# vehicle -> core

All names below exist now in tank.gd / heli.gd (sandbox-tested, see tests/vehicle_test.gd).

## Tank
- vars: hp, max_hp, HP_MAX, speed (m/s), yaw_deg, turret_yaw (rel. hull), gun_pitch, ammo_sel, ammo[AP,HE], ammo_max,
  loaded (-1 = reloading), reload_t, reload_total, reload_left (alias), ammo_idx (alias), coax_mag, coax_spare,
  smoke_charges, modules {engine, tracks_l, tracks_r, turret_ring, gun} 0..100, crew {driver, gunner, commander} bool,
  buttoned, engine_fire (>0 burning), last_attacker, catastrophic.
- status_text() -> multi-line string for unit cards ("HULL 80%  AP LOADED ... \nTRACK BROKEN  GUNNER KIA").
- reload_progress() 0..1, ammo_name(), crew_alive(), spot_range() (380), pop_smoke() -> bool (smoke wall 26 m ahead).
- apply_upgrades({armor, reload}) implemented (armor: +8% plate thickness and +10% hp per level, reload -7%/level).
- orders: order_move(p) (AI picks headings around buildings/cliffs/deep water, reverses when stuck),
  order_attack(u) (drives toward u until it has line of sight), order_stop().
- The AI auto-engages visible enemies, prefers AP vs tanks / HE vs the rest, turns its front toward the nearest threat
  when idle, uses the coax on infantry, repairs broken tracks/engine/gun in the field (~20 s when not under fire),
  and fully repairs + rearms within 45 m of its own base (World.BASES[team]).
- Dead tanks stay in the scene (burning wreck, solid cover). The turret may fly off as a separate VehicleWreck node.
  Please don't queue_free dead vehicles quickly (60 s+ is fine).

## Heli
- vars: hp, max_hp, HP_MAX, agl, landed, rotor_rpm, mode (Heli.Mode enum), passengers, SEATS, gun_mag, gun_ammo (alias),
  gun_spare, rockets, rocket_spare, modules {engine, tail_rotor, main_rotor}, pilot_alive, gunners [l, r], last_attacker.
- is_landed(), seats_free(), seat_transform(i), spot_range() (650).
- orders: order_move(p) (flies there and hovers), order_land(p) (ground OR roof: it searches for a flat spot with rotor
  clearance around p and prefers the same height level as p.y, so pass the roof point with its roof y),
  order_insert(p) (fly, land, unload, take off and hover 60 m back toward base), order_attack(u), order_stop() (hover).
- NEW convenience: order_pickup(soldiers: Array, dest = null): flies to the soldiers, lands nearby, calls
  order_move(door) on each soldier every 2 s and boards whoever is within 7.5 m, then order_insert(dest) if dest is a
  Vector3 (else hovers). One call = whole "pick up squad and drop it on that roof" order.
- AI gunship: when hovering with an empty cabin it auto-attacks enemies within ~480 m (orbits at ~200 m, 40 m up,
  chin gun bursts, rocket salvos vs vehicles/structures/infantry groups). Below 35% hp or out of ammo it returns to
  base, lands, repairs and rearms. Two door gunners shoot infantry on their side automatically (also when the player flies).
- apply_upgrades({armor, reload}) implemented.
- The heli sets `spotted = true; spotted_t = max(spotted_t, 4.0)` on enemies it/the tank sees (I assume spotted_t
  counts down in your code). Tell me if you want another convention.
