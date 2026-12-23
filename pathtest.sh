G=~/Tools/Godot-4.5.1/Godot_v4.5.1-stable_win64_console.exe; R="D:/GAME/Ridgeline Command/RidgelineGodot"
for p in on off; do PART=$p APPDATA="$R/logs/ud_pa$p" timeout 100 $G --headless --path . --fixed-fps 60 -s res://tests/path_test.gd > ../logs/path_$p.log 2>&1 & done; wait
grep -hE '^path|ERROR' -A1 ../logs/path_o*.log | grep -v '^--' | cut -c1-260 | head -50
