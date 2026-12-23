# t.sh <name> <seconds> [godot args]: check that the test's driver parses, then run it. Log in logs/<name><TAG>.log
G=~/Tools/Godot-4.5.1/Godot_v4.5.1-stable_win64_console.exe; R="D:/GAME/Ridgeline Command/RidgelineGodot"
n=$1; s=$2; shift 2
D=tests/${n%_test}_driver.gd; [ -f $D ] || D=tests/${n}_driver.gd
E=$(APPDATA="$R/logs/ud_chk_$n$TAG" timeout 25 $G --headless --path . --check-only -s res://$D 2>&1 | grep -A1 'Parse Error')
if [ -n "$E" ]; then echo "$n: does not parse"; echo "$E" | head -6; exit 1; fi
APPDATA="$R/logs/ud_$n$TAG" timeout $s $G --path . "$@" -s res://tests/$n.gd > "../logs/$n$TAG.log" 2>&1; e=$?
[ $e = 124 ] && echo "$n$TAG: timed out after $s s"; exit 0
