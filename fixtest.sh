G=~/Tools/Godot-4.5.1/Godot_v4.5.1-stable_win64_console.exe; R="D:/GAME/Ridgeline Command/RidgelineGodot"
APPDATA="$R/logs/ud_fix" timeout 60 $G --headless --path . --import 2>&1 | grep -E 'ERROR|Parse|at:' | head -20
APPDATA="$R/logs/ud_fix" timeout 110 $G --headless --path . --fixed-fps 60 -s res://tests/fix_test.gd > ../logs/fix.log 2>&1; grep -E 'ERROR|  ok|FAIL|enter|fix_test|at:|nav_on' ../logs/fix.log | cut -c1-600 | head -70
