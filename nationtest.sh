G=~/Tools/Godot-4.5.1/Godot_v4.5.1-stable_win64_console.exe; R="D:/GAME/Ridgeline Command/RidgelineGodot"
for p in 0 1 2 3 4; do PART=$p APPDATA="$R/logs/ud_nat$p" timeout 170 $G --headless --path . --fixed-fps 60 -s res://tests/nation_test.gd > ../logs/nation$p.log 2>&1 & done; wait
cat ../logs/nation?.log | grep -E 'ERROR|  ok|FAIL|nation_test|at: ' | cut -c1-230
