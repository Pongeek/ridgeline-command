# combat -> lead
- Please enable physics interpolation (project.godot: [physics] common/physics_interpolation=true). The FPS camera
  reads get_global_transform_interpolated() of the ridden unit so the view is smooth at 144+ fps with 60 Hz physics.
  Without it the camera position steps at 60 Hz (mouse look itself is per-frame and stays crisp).
- Optional on Unit: `func on_near_miss(from_pos, shooter) -> void: pass` (Ballistics calls it if present).
