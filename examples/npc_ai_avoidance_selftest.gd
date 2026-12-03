extends Node

## GSNpcAiAvoidance: head-on pass, corridor squeeze, crowd spread, tier skip, cost, the fallback, the RVO backend
## and the native own pass against the script one.

const CHECKS := 40
const SECTIONS := 10
const DT := 1.0 / 60.0
## Stated budget for advance plus 250 steers a frame; CI_SLACK covers shared runners (a real regression is far above 2x).
const BUDGET_MS := 2.0
const CI_SLACK := 2.0
const COST_REPEATS := 6
## [method _reference_ms]'s best time on a box that meets the budget (staging reads 2.27 at 4.1 ms of cost). A slower or loaded box scales the budget by its reading over
## this (never below 1), so the check prices the code, not the box: a regression still fails at any box speed.
const REF_NOMINAL_MS := 1.5
const REF_STEPS := 20000

var _passed := 0
var _failed := 0
var _failures := PackedStringArray()
var _entered := 0
var _completed := 0
var _min_gap := 99.0


class Walker extends RefCounted:
	var pos := Vector3.ZERO
	var goal := Vector3.ZERO
	var speed := 3.0
	var tier := 0
	var arrived := false
	var radius := 0.45

	func position() -> Vector3:
		return pos


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _run() -> void:
	print("gs-npc-ai avoidance self-test")
	_test_off_by_default()
	_test_fallback()
	_test_head_on()
	await _test_corridor()
	_test_crowd()
	_test_tiers()
	_test_cost()
	await _test_rvo()
	_test_describe()
	_test_native_parity()

	print("")
	print("%d passed, %d failed" % [_passed, _failed])
	for line in _failures:
		print("  FAIL  %s" % line)
	print("%d of %d sections ran to their last line" % [_completed, _entered])
	if _entered != SECTIONS or _completed != _entered:
		print("ERROR: %d sections entered and %d completed, %d expected." % [_entered, _completed, SECTIONS])
		get_tree().quit(1)
		return
	if _passed + _failed != CHECKS:
		print("ERROR: %d checks ran, %d expected." % [_passed + _failed, CHECKS])
		get_tree().quit(1)
		return
	get_tree().quit(1 if _failed > 0 else 0)


func _section(title: String) -> void:
	_entered += 1
	print(title)


func _done() -> void:
	_completed += 1


func _check(ok: bool, what: String, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  ok    %s" % what)
	else:
		_failed += 1
		_failures.append(what if detail == "" else "%s (%s)" % [what, detail])
		print("  FAIL  %s %s" % [what, detail])


func _node(backend: String = "separation", enabled: bool = true, probe: Variant = null) -> GSNpcAiAvoidance:
	var av := GSNpcAiAvoidance.new()
	var c := GSNpcAiAvoidanceConfig.new()
	c.enabled = enabled
	c.backend = backend
	av.apply_config(c)
	av.auto_advance = false
	if probe != null:
		av.rvo_probe = probe
	add_child(av)
	return av


func _walker(from: Vector3, to: Vector3, speed: float = 3.0) -> Walker:
	var w := Walker.new()
	w.pos = from
	w.goal = to
	w.speed = speed
	return w


## One step of a crowd: advance, ask each walker's safe velocity, move it. [param half_width] > 0 clamps z like walls.
## Returns how many pairs are closer than 0.6 m (bodies are 0.9 m).
func _step(av: GSNpcAiAvoidance, walkers: Array, half_width: float = 0.0, avoid: bool = true) -> int:
	av.advance(DT)
	for i in walkers.size():
		var w: Walker = walkers[i]
		var flat := Vector3(w.goal.x - w.pos.x, 0.0, w.goal.z - w.pos.z)
		if flat.length() < 0.3:
			w.arrived = true
			if avoid:
				av.steer(i, w, Vector3.ZERO, w.tier)
			continue
		var want := flat.normalized() * w.speed
		var v := av.steer(i, w, want, w.tier) if avoid else want
		w.pos += v * DT
		if half_width > 0.0:
			w.pos.z = clampf(w.pos.z, -half_width, half_width)
	var overlaps := 0
	for i in walkers.size():
		if (walkers[i] as Walker).arrived:
			continue
		for j in range(i + 1, walkers.size()):
			if (walkers[j] as Walker).arrived:
				continue
			var d := (walkers[i] as Walker).pos.distance_to((walkers[j] as Walker).pos)
			_min_gap = minf(_min_gap, d)
			if d < 0.6:
				overlaps += 1
	return overlaps


func _test_off_by_default() -> void:
	_section("off by default")
	var av := _node("separation", false)
	var w := _walker(Vector3.ZERO, Vector3(10, 0, 0))
	var want := Vector3(3, 0, 0)
	_check(av.steer(1, w, want) == want, "disabled: the wanted velocity comes back untouched")
	_check(av.agent_count() == 0, "disabled: no agent is even created")
	_check(not GSNpcAiAvoidanceConfig.new().enabled, "the config ships disabled")
	av.queue_free()
	_done()


func _test_fallback() -> void:
	_section("fallback")
	var no_rvo := _node("rvo", true, func() -> bool: return false)
	_check(no_rvo.backend() == &"separation", "rvo asked, unsupported: falls back to the own pass")
	var forced := _node("separation", true, func() -> bool: return true)
	_check(forced.backend() == &"separation", "separation asked: stays on the own pass even where rvo exists")
	var auto := _node("auto", true, func() -> bool: return true)
	_check(auto.backend() == &"rvo", "auto with rvo available: uses rvo")
	var a := _walker(Vector3(-5, 0, 0), Vector3(5, 0, 0))
	var b := _walker(Vector3(5, 0, 0), Vector3(-5, 0, 0))
	for i in 600:
		_step(no_rvo, [a, b])
	_check(a.arrived and b.arrived, "the fallback pass still gets a head-on pair across")
	for n in [no_rvo, forced, auto]:
		n.queue_free()
	_done()


func _test_head_on() -> void:
	_section("head-on pass")
	var av := _node()
	var a := _walker(Vector3(-8, 0, 0), Vector3(8, 0, 0))
	var b := _walker(Vector3(8, 0, 0), Vector3(-8, 0, 0))
	var closest := 99.0
	var steps := 0
	while steps < 900 and not (a.arrived and b.arrived):
		_step(av, [a, b])
		closest = minf(closest, a.pos.distance_to(b.pos))
		steps += 1
	_check(a.arrived and b.arrived, "both arrive", "steps %d" % steps)
	_check(closest > 0.8, "they never touch (closest %.2f m, bodies %.2f)" % [closest, 0.9], "%.2f" % closest)
	_check(steps < 480, "without losing much time (%d steps, straight line is 320)" % steps)
	var c := _walker(Vector3(-8, 0, 0), Vector3(8, 0, 0))
	var d := _walker(Vector3(8, 0, 0), Vector3(-8, 0, 0))
	var plain := 0
	for i in 400:
		_step(av, [c, d], 0.0, false)
		plain = maxi(plain, 1 if c.pos.distance_to(d.pos) < 0.5 else 0)
	_check(plain == 1, "control: without avoidance the same pair passes through each other")
	av.queue_free()
	_done()


func _test_corridor() -> void:
	_section("corridor squeeze")
	var av := _node()
	var walkers: Array = []
	for i in 4:
		walkers.append(_walker(Vector3(-10 - i * 1.5, 0, -0.5 + (i % 2)), Vector3(10 + i * 1.2, 0, -0.5 + (i % 2))))
		walkers.append(_walker(Vector3(10 + i * 1.5, 0, 0.5 - (i % 2)), Vector3(-10 - i * 1.2, 0, 0.5 - (i % 2))))
	var steps := 0
	_min_gap = 99.0
	while steps < 1800:
		_step(av, walkers, 1.1)
		steps += 1
		var all := true
		for w: Walker in walkers:
			all = all and w.arrived
		if all:
			break
	var arrived := 0
	for w: Walker in walkers:
		arrived += 1 if w.arrived else 0
	_check(arrived == walkers.size(), "all eight cross a 2.2 m corridor, four each way (%d of 8)" % arrived)
	_check(steps < 1500, "in finite time, no deadlock (%d steps = %.1f s)" % [steps, steps * DT])
	_check(_min_gap > 0.4, "without ever stacking (closest pair %.2f m of 0.90)" % _min_gap, "%.2f" % _min_gap)
	av.queue_free()
	await get_tree().process_frame
	_done()


func _test_crowd() -> void:
	_section("crowd spreads")
	var runs := {}
	for mode in [true, false]:
		var av := _node()
		var walkers: Array = []
		for i in 30:
			var ang := float(i) * 2.399963
			var rad := 0.55 * sqrt(float(i + 1))
			var from := Vector3(cos(ang), 0, sin(ang)) * rad
			walkers.append(_walker(from, Vector3(14.0 + (i % 5) * 0.2, 0, (i % 7) * 0.2 - 0.6), 2.5))
		var deep := 0
		var steps := 0
		while steps < 240:
			deep += _step(av, walkers, 0.0, mode)
			steps += 1
		var nearest := 0.0
		for i in walkers.size():
			var best := 99.0
			for j in walkers.size():
				if i != j:
					best = minf(best, (walkers[i] as Walker).pos.distance_to((walkers[j] as Walker).pos))
			nearest += best
		runs[mode] = [deep, nearest / walkers.size()]
		av.queue_free()
	print("        clump of 30: nearest neighbour %.2f m with avoidance, %.2f without; deep overlaps %d against %d" % [runs[true][1], runs[false][1], runs[true][0], runs[false][0]])
	_check(runs[true][0] * 3 < runs[false][0] * 2, "a clump of thirty has a third fewer deep overlaps (%d deep pair-ticks against %d)" % [runs[true][0], runs[false][0]])
	_check(runs[true][1] > runs[false][1] + 0.15, "and ends more spread out (%.2f m nearest neighbour against %.2f)" % [runs[true][1], runs[false][1]])
	var av2 := _node()
	var streams: Array = []
	for i in 20:
		var z := (float(i % 10) - 4.5) * 1.3
		var x := 12.0 + float(i / 10) * 1.6
		streams.append(_walker(Vector3(-x, 0, z), Vector3(x, 0, z), 2.5))
		streams.append(_walker(Vector3(x, 0, z + 0.65), Vector3(-x, 0, z + 0.65), 2.5))
	var steps2 := 0
	while steps2 < 1200:
		_step(av2, streams)
		steps2 += 1
		var all := true
		for w: Walker in streams:
			all = all and w.arrived
		if all:
			break
	_check(steps2 < 1200, "two dense opposing streams of twenty all arrive, no gridlock (%d steps)" % steps2)
	av2.queue_free()
	_done()


func _test_tiers() -> void:
	_section("low tier skips")
	var av := _node()
	var a := _walker(Vector3(-2, 0, 0), Vector3(8, 0, 0))
	var b := _walker(Vector3(2, 0, 0), Vector3(-8, 0, 0))
	a.tier = 2
	b.tier = 2
	var want := Vector3(3, 0, 0)
	av.advance(DT)
	var seen := av.steer(0, a, want, 2)
	av.advance(DT)
	_check(seen == want, "tier 2: the wanted velocity comes back")
	_check(av.n_skipped == 1 and av.n_steered == 0, "and it is counted as skipped, not steered")
	var hot := av.steer(1, b, Vector3(-3, 0, 0), 0)
	_check(hot != Vector3(-3, 0, 0) or av.n_steered == 1, "tier 0 is steered")
	var c := _walker(Vector3(-9, 0, 0), Vector3(8, 0, 0))
	var t1 := av.steer(2, c, want, 1)
	var again := av.steer(2, c, want, 1)
	_check(again == t1 and av.n_reused >= 1, "tier 1 reuses its answer inside calm_interval")
	av.queue_free()
	_done()


func _test_cost() -> void:
	_section("cost")
	var av := _node()
	var walkers: Array = []
	for i in 250:
		var x := float(i % 25) * 1.6 - 20.0
		var z := float(i / 25) * 1.6 - 8.0
		walkers.append(_walker(Vector3(x, 0, z), Vector3(-x * 0.9, 0, -z * 0.9 + 3.0), 2.0))
	for i in 20:
		_step(av, walkers)
	var objects_before := Performance.get_monitor(Performance.OBJECT_COUNT)
	var mem_before := Performance.get_monitor(Performance.MEMORY_STATIC)
	var frames := 180
	var per_frame_ms := INF
	var ref_ms := INF
	for r in COST_REPEATS:
		var t0 := Time.get_ticks_usec()
		for i in frames / COST_REPEATS:
			_step_cost_only(av, walkers)
		per_frame_ms = minf(per_frame_ms, (Time.get_ticks_usec() - t0) / 1000.0 / (frames / COST_REPEATS))
		# Interleaved with the cost runs, so a load spike on a shared box lands on both.
		ref_ms = minf(ref_ms, _reference_ms())
	var box_scale := maxf(1.0, ref_ms / REF_NOMINAL_MS)
	var objects_after := Performance.get_monitor(Performance.OBJECT_COUNT)
	var mem_after := Performance.get_monitor(Performance.MEMORY_STATIC)
	print("        250 agents: %.3f ms a frame, best of repeats (advance + 250 steers), peak %d us in the node's own count" % [per_frame_ms, av.peak_us])
	_check(av.agent_count() == 250, "250 agents tracked")
	print("        box reference %.3f ms (nominal %.3f): budget scale x%.2f" % [ref_ms, REF_NOMINAL_MS, box_scale])
	_check(per_frame_ms < BUDGET_MS * CI_SLACK * box_scale, "best of %d runs under the %.1f ms budget x%.1f x%.2f box (%.3f ms)" % [COST_REPEATS, BUDGET_MS, CI_SLACK, box_scale, per_frame_ms], "%.3f" % per_frame_ms)
	_check(objects_after == objects_before, "no objects allocated per tick (%d before, %d after)" % [objects_before, objects_after])
	_check(mem_after - mem_before < 200000, "static memory flat over %d frames (+%d bytes)" % [frames, mem_after - mem_before])
	av.queue_free()
	_done()


## A fixed script workload of the steer loop's kind (Vector3 build, normalise, scale, add): the box's speed right now.
func _reference_ms() -> float:
	var t0 := Time.get_ticks_usec()
	var acc := Vector3.ZERO
	for i in REF_STEPS:
		var v := Vector3(float(i % 25) * 1.6 + 0.1, 0.0, float(i % 17) * 0.3 - 2.0)
		acc += v.normalized() * 0.5
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	return ms if acc.y == 0.0 else ms + 0.0


## The same loop as _step, without the overlap count (which is O(n squared) and not what is being priced).
func _step_cost_only(av: GSNpcAiAvoidance, walkers: Array) -> void:
	av.advance(DT)
	for i in walkers.size():
		var w: Walker = walkers[i]
		var flat := Vector3(w.goal.x - w.pos.x, 0.0, w.goal.z - w.pos.z)
		if flat.length() < 0.3:
			w.pos = Vector3(-w.goal.x, 0, -w.goal.z)
			continue
		w.pos += av.steer(i, w, flat.normalized() * w.speed, 0) * DT


func _test_rvo() -> void:
	_section("rvo backend")
	if not GSNpcAiAvoidance.rvo_supported():
		print("  (navigation server cannot run agents here; the fallback section covered this path)")
		_check(true, "rvo unsupported: skipped")
		_check(true, "rvo unsupported: skipped")
		_check(true, "rvo unsupported: skipped")
		_done()
		return
	var av := _node("rvo")
	_check(av.backend() == &"rvo", "rvo is chosen when the server supports it")
	var a := _walker(Vector3(-6, 0, 0), Vector3(6, 0, 0))
	var b := _walker(Vector3(6, 0, 0), Vector3(-6, 0, 0))
	var closest := 99.0
	var frames := 0
	while frames < 900 and not (a.arrived and b.arrived):
		await get_tree().physics_frame
		_step(av, [a, b])
		closest = minf(closest, a.pos.distance_to(b.pos))
		frames += 1
	_check(a.arrived and b.arrived, "a head-on pair arrives through the navigation server's avoidance", "frames %d" % frames)
	_check(closest > 0.6, "and does not pass through itself (closest %.2f m)" % closest, "%.2f" % closest)
	av.queue_free()
	await get_tree().process_frame
	_done()


func _test_describe() -> void:
	_section("describe and config")
	var av := _node()
	var w := _walker(Vector3.ZERO, Vector3(5, 0, 0))
	av.advance(DT)
	av.steer(1, w, Vector3(2, 0, 0))
	var d := av.describe()
	_check(d["agents"] == 1 and d["backend"] == "separation", "describe names the backend and the agent count")
	_check(av.describe_lines().size() == 3, "describe_lines is three lines")
	var c := GSNpcAiAvoidanceConfig.new()
	var applied := c.apply_dictionary({"enabled": true, "max_neighbours": 4, "max_tier": 2})
	_check(c.enabled and c.max_neighbours == 4 and c.max_tier == 2, "the config takes a dictionary like any GSConfig", str(applied))
	_check(c.validate().ok, "and validates")
	GSNpcAiAvoidance.new().queue_free()
	av.register_service()
	_check(GSNpcAiAvoidance.find() == av, "it registers as a service")
	GSRegistry.unregister(GSNpcAiAvoidance.SERVICE)
	av.queue_free()
	_done()


## Crowds the native pass ([code]GSSimNpcAiAvoid[/code]) and the script pass steer side by side: every answer and
## every counter must be the same, bit for bit. Each case is [name, origin, settings].
const PARITY_CASES := [
	["defaults", Vector3.ZERO, {}],
	["one neighbour, short scan", Vector3(3.3, 0, -2.1), {"max_neighbours": 1, "max_scan": 4}],
	["small cells, short range", Vector3(-1.7, 0, 0.9), {"cell_size": 1.5, "neighbour_range": 2.5, "max_neighbours": 3}],
	["all 32 kept, wide scan", Vector3.ZERO, {"max_neighbours": 32, "max_scan": 64, "neighbour_range": 6.0, "horizon": 3.0}],
	["far from the origin, no forward floor", Vector3(-731.3, 0, 512.7), {"min_forward": 0.0, "max_scan": 24}],
]


func _test_native_parity() -> void:
	_section("native pass matches the script pass")
	if not ClassDB.class_exists(GSNpcAiAvoidance.NATIVE_CLASS):
		print("  (gs-sim is not loaded here; the script pass is the one every other section ran)")
		for i in PARITY_CASES.size() + 2:
			_check(true, "native pass unavailable: skipped")
		_done()
		return
	var probe := _node()
	probe.advance(DT)
	var script_probe := _node()
	script_probe.native_enabled = false
	_check(probe.is_native() and not script_probe.is_native(), "native_enabled picks the native pass, off keeps the script")
	GSNpcAiAvoidance.native_avoid = false
	var all_off := not probe.is_native()
	GSNpcAiAvoidance.native_avoid = true
	_check(all_off and probe.is_native(), "native_avoid off keeps every node on the script pass (cvar npc_native_avoid)")
	probe.queue_free()
	script_probe.queue_free()
	var rng_seed := 7
	for c: Array in PARITY_CASES:
		rng_seed += 1
		_parity_case(String(c[0]), c[1], c[2], rng_seed)
	_done()


func _parity_node(native: bool, settings: Dictionary) -> GSNpcAiAvoidance:
	var av := _node()
	av.native_enabled = native
	av.config.forget_ticks = 6
	av.config.apply_dictionary(settings)
	return av


func _parity_case(title: String, origin: Vector3, settings: Dictionary, rng_seed: int) -> void:
	var native := _parity_node(true, settings)
	var scripted := _parity_node(false, settings)
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	var walkers: Array[Walker] = []
	var steps := 240
	var mismatches := 0
	var first := ""
	var answers := 0
	for step in steps:
		# Late joiners steer before the next advance puts them in the grid; some walkers go quiet and are forgotten.
		if step % 20 == 0 and walkers.size() < 70:
			for i in 12:
				var from := origin + Vector3(rng.randf_range(-6, 6), 0, rng.randf_range(-6, 6))
				var to := origin + Vector3(rng.randf_range(-6, 6), 0, rng.randf_range(-6, 6))
				var w := _walker(from, to, rng.randf_range(0.5, 3.5))
				w.radius = rng.randf_range(0.3, 0.6)
				walkers.append(w)
		if step % 3 == 0:
			native.advance(DT)
			scripted.advance(DT)
		for i in walkers.size():
			var w := walkers[i]
			if (i + step / 40) % 9 == 4:
				continue
			var flat := Vector3(w.goal.x - w.pos.x, 0.0, w.goal.z - w.pos.z)
			if flat.length() < 0.3:
				w.goal = origin + Vector3(rng.randf_range(-6, 6), 0, rng.randf_range(-6, 6))
			var want := flat.normalized() * w.speed + Vector3(0, rng.randf_range(-0.2, 0.2), 0)
			var a := native.steer(i, w, want, 0, w.radius)
			var b := scripted.steer(i, w, want, 0, w.radius)
			answers += 1
			if a != b:
				mismatches += 1
				if first == "":
					first = "step %d walker %d: native %s, scripted %s" % [step, i, a, b]
			w.pos += b * DT
	var ns: Dictionary = native.describe()["stats"]
	var ss: Dictionary = scripted.describe()["stats"]
	var same_counts := ns == ss
	if first == "" and not same_counts:
		first = "counters native %s, scripted %s" % [ns, ss]
	_check(mismatches == 0 and same_counts and int(ss["avoided"]) + int(ss["pushed"]) > 0,
			"%s: %d answers and every counter identical (%d avoided, %d pushed apart)" % [title, answers, ss["avoided"], ss["pushed"]], first)
	native.queue_free()
	scripted.queue_free()
