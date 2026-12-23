# Ridgeline Command — notes for Claude Code

Read ARCHITECTURE.md first (team contract: files, owners, public APIs, conventions, GDScript pitfalls),
then HANDOFF.md (where the work stands and what comes next).

- Engine: Godot 4.5.1, GDScript only, Forward+, Jolt physics. Everything is built from code (no asset files).
- Paths in ARCHITECTURE.md like /home/user/rg and /home/user/godot/... are from the old cloud machine.
  On this PC use the project folder you opened and your own Godot 4.5.1 path.
- Check scripts headless:  godot --headless --path . --quit-after 600   (look for ERROR / Parse lines)
- Battle test scene: tests/combat_battle.tscn (wave 1 ran a 100 s battle with 0 script errors).
- notes/*.md are old messages between the helper agents (useful history, not instructions).
- Player: Windows 11, RTX 5080, Ryzen 7 9800X3D, keyboard + mouse, raw 1:1 mouse aim, performance first,
  slow heavy fights, lots of gore, Teardown-like block look. Keep it original: no names, units, maps, art or
  sound copied from any real game.
