class_name BT
## A small behaviour tree and a finite state machine.
## Tree: nodes get (agent, blackboard) and answer FAIL, OK or RUN. Trees hold no per-agent state, so one tree serves every soldier.
## The name of the leaf that answered last is left in bb.leaf, for the HUD and for tests.

enum { FAIL, OK, RUN }

class Leaf:
	var name := ""
	var fn: Callable
	func _init(n: String, f: Callable) -> void: name = n; fn = f
	func tick(a, bb: Dictionary) -> int:
		var r = fn.call(a, bb)
		var v: int = r if typeof(r) == TYPE_INT else (OK if r else FAIL)
		if v != FAIL: bb.leaf = name
		return v

## A test: never becomes the "current behaviour".
class Check:
	var fn: Callable
	func _init(f: Callable) -> void: fn = f
	func tick(a, bb: Dictionary) -> int: return OK if fn.call(a, bb) else FAIL

## First child that does not fail wins.
class Selector:
	var kids: Array
	func _init(k: Array) -> void: kids = k
	func tick(a, bb: Dictionary) -> int:
		for k in kids:
			var r: int = k.tick(a, bb)
			if r != FAIL: return r
		return FAIL

## All children in order, stops at the first that fails or is still running.
class Sequence:
	var kids: Array
	func _init(k: Array) -> void: kids = k
	func tick(a, bb: Dictionary) -> int:
		for k in kids:
			var r: int = k.tick(a, bb)
			if r != OK: return r
		return OK

## Lets the child run at most once every `sec` battle seconds.
class Cooldown:
	var key: String
	var sec: float
	var kid
	func _init(k: String, s: float, c) -> void: key = k; sec = s; kid = c
	func tick(a, bb: Dictionary) -> int:
		var now := Game.I.time if Game.I != null else 0.0
		if now < float(bb.get(key, -1.0)): return FAIL
		var r: int = kid.tick(a, bb)
		if r != FAIL: bb[key] = now + sec
		return r

## Finite state machine: states are {enter, tick, exit} callables on (agent). tick returns the next state name or "".
class FSM:
	var states := {}
	var state := ""
	var since := 0.0
	var log: Array = []
	func add(n: String, tick_fn: Callable, enter := Callable(), leave := Callable()) -> void: states[n] = [tick_fn, enter, leave]
	func go(a, n: String) -> void:
		if n == state or not states.has(n): return
		if state != "" and (states[state][2] as Callable).is_valid(): states[state][2].call(a)
		state = n
		since = 0.0
		log.append(n)
		if log.size() > 12: log.pop_front()
		if (states[n][1] as Callable).is_valid(): states[n][1].call(a)
	func tick(a, dt: float) -> void:
		since += dt
		var nx: String = states[state][0].call(a)
		if nx != "": go(a, nx)
