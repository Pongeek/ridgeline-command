# quick parse check of every script; non-zero when something is broken
G=~/Tools/Godot-4.5.1/Godot_v4.5.1-stable_win64_console.exe
E=$(timeout 60 $G --headless --path . --import 2>&1 | grep -E 'SCRIPT ERROR|Parse|at: GDScript' | head -12)
[ -z "$E" ] && echo "parse ok" && exit 0; echo "$E"; exit 1
