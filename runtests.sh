#!/bin/bash
# usage: runtests.sh  (from the rg folder) - all headless tests, all at once, separate save folders
G=~/Tools/Godot-4.5.1/Godot_v4.5.1-stable_win64_console.exe; L=../logs; R=$(cd ..; pwd -W)
run(){ n=$1; shift; mkdir -p $L/ud_$n; s=$(date +%s); APPDATA="$R/logs/ud_$n" timeout 100 $G --headless --path . "$@" > $L/$n.log 2>&1; c=$?; echo "$n exit=$c $(( $(date +%s)-s ))s errors=$(grep -cE 'ERROR|Parse Error' $L/$n.log)"; }
APPDATA="$R/logs/ud_battle" timeout 60 $G --headless --path . --import > $L/import.log 2>&1; grep -E 'ERROR|Parse' $L/import.log | head
if grep -qE 'SCRIPT ERROR|Parse Error' $L/import.log; then echo 'STOP: code does not compile, tests not run'; exit 1; fi
run battle res://tests/combat_battle.tscn & run combat res://tests/combat_test.tscn & run vehicle --fixed-fps 60 res://tests/vehicle_test.tscn & run world res://tests/world_test.tscn &
run roles -s res://tests/roles_test.gd & run soldier -s res://tests/soldier_test.gd & run light --fixed-fps 60 -s res://tests/light_test.gd & run service --fixed-fps 60 -s res://tests/service_test.gd & run core -s res://tests/core_test.gd & run nav -s res://tests/soldier_nav.gd & run scen -s res://tests/soldier_scenarios.gd &
wait
for n in battle combat vehicle world soldier core nav scen roles light service; do grep -hE 'ERROR|Parse Error|FAIL| = false' $L/$n.log | sort | uniq -c | sort -rn | head -5 | cut -c1-240 | sed "s/^/[$n] /"; done
