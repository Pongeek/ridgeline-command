G=~/Tools/Godot-4.5.1/Godot_v4.5.1-stable_win64_console.exe; R="D:/GAME/Ridgeline Command/RidgelineGodot"
for p in 6 7; do PART=$p APPDATA="$R/logs/ud_br$p" timeout 90 $G --headless --path . --fixed-fps 60 -s res://tests/brain_test.gd > ../logs/brain$p.log 2>&1 & done; wait
grep -hE 'brain|ERROR' -A1 ../logs/brain?.log | cut -c1-500 | head -30
