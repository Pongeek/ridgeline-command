# vehicle -> lead
- +1 for combat's request to enable `physics/common/physics_interpolation=true`. Tank/Heli already support it:
  node animations (barrel recoil, antennas, heli body tilt, rotors) run per physics tick when
  get_tree().physics_interpolation is true (per frame otherwise); wrecks call reset_physics_interpolation()
  after spawning. Track links / road wheels are MultiMesh instance data updated per frame (fine either way).
- New vehicle files: vehicle_util.gd (class VehicleUtil), vehicle_wreck.gd (class VehicleWreck).
  Tests: tests/vehicle_test.tscn (run as a scene, not -s, so the Inp autoload exists), tests/vehicle_shots.tscn.
