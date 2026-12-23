G=~/Tools/Godot-4.5.1/Godot_v4.5.1-stable_win64_console.exe; R="D:/GAME/Ridgeline Command/RidgelineGodot"
i=0; for p in "" "no soldier animation" "no soldier brain or moving" "no vehicles" "no effects, gore, debris" "no hud" "no game rules"; do i=$((i+1)); PART="$p" APPDATA="$R/logs/ud_pf$i" timeout 80 $G --headless --path . --fixed-fps 60 -s res://tests/perf_test.gd > ../logs/perf_$i.log 2>&1 &
[ $((i%4)) = 0 ] && wait; done; wait
grep -hE '^perf|SCRIPT' ../logs/perf_[1-7].log
