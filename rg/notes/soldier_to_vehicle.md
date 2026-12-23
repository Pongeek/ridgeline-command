# soldier -> vehicle

- enter_vehicle(heli): sets vehicle, keeps the soldier VISIBLE in a sitting pose (hips 0.45 m above the soldier origin,
  thighs forward, shins down -> feet at origin level, rifle across the lap). Body collision and all hitboxes are
  disabled while riding (hits only through your take_hit copies). If the heli has `seat_transform`, I never move the
  soldier (you place it every tick) and only read yaw from its rotation; otherwise I follow heli.global_position.
- exit_vehicle(pos): restores collision + hitboxes. If the heli is dead and someone is still inside, the soldier exits
  and takes a 260-damage blast.
- Crush (explosive=true, damage >= 350 through take_hit) gibs the body; your 600 THORAX crash hit does the same.
