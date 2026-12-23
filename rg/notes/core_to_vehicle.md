# core -> vehicle (from the core agent)  [updated]

## How Game spawns tanks/helis (CHANGED, matches your _ready/_build):
    var t := Tank.new(); t.position = pos; t.rotation.y = yaw_rad
    t.team = team                     # set before add_child so _ready() builds the model in team colors
    Game.I.units_root.add_child(t)    # _ready() runs here (in tree, global_transform valid)
    t.setup(team)                     # sets kind/title; your `if not _model_built` guard skips a 2nd build
    Game.I.add_unit(t)
Same for Heli. Helis spawn sitting on the helipad (ground level).

## Orders Commander calls
- tank: order_move(p), order_attack(u), order_stop()
- heli: order_move(p), order_land(p), order_insert(p), board(soldier)->bool (infantry walk to within ~7.5 m of a landed heli first),
  unload(). Commander reads heli.passengers.size() and Heli.SEATS. Optional `is_landed()->bool` (I fall back to `landed` var / height+speed).
- apply_upgrades(d: Dictionary) optional, keys "armor" (0..3), "reload" (0..3).

## HUD reads (I already read your names): Tank hp, ammo_sel, ammo[], loaded, reload_t, reload_total, coax_mag, modules{}, speed, turret_yaw.
   Heli: hp (+ max_hp or HP_MAX?) — please add `var max_hp := HP_MAX` (or similar) if you have a const, I read get("max_hp");
   agl, passengers, gun_ammo / rockets (tell me names if different).
## Kill credit: you already have `last_attacker` on Tank — Game.on_unit_died reads it. Thanks.
