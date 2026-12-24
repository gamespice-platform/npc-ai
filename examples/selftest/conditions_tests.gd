extends "res://examples/selftest/character_tests.gd"

## Conditions, memory, sounds, squad and tactics sections.


class Endless:
	extends GSNpcAiNode

	var aborted := 0

	func _tick(_ctx: GSNpcAiContext) -> Status:
		return Status.RUNNING

	func _abort(_ctx: GSNpcAiContext) -> void:
		aborted += 1


## Something a squad can hold, with the report method a brain has.
class FakeMember:
	extends RefCounted

	var reports: Array = []

	func _squad_report(enemy: StringName, position: Vector3, _velocity: Vector3, _at: float) -> bool:
		reports.append([enemy, position])
		return true


func _test_conditions() -> void:
	_section("conditions, and the interrupt that reads them")

	var c := GSNpcAiConditions.new()
	c.set_flag(GSNpcAiConditions.SEE_ENEMY | GSNpcAiConditions.LIGHT_DAMAGE)
	_check(c.has(GSNpcAiConditions.SEE_ENEMY), "a condition set is a condition had")
	_check(
		c.has(GSNpcAiConditions.HEAR_DANGER | GSNpcAiConditions.LIGHT_DAMAGE)
			and not c.has_all(GSNpcAiConditions.HEAR_DANGER | GSNpcAiConditions.LIGHT_DAMAGE),
		"has is any of them, has_all is all of them"
	)
	_check(c.became(GSNpcAiConditions.SEE_ENEMY), "and it became true this tick")

	c.begin_tick()
	_check(not c.has(GSNpcAiConditions.SEE_ENEMY), "a new tick starts with nothing")
	c.set_flag(GSNpcAiConditions.SEE_ENEMY)
	_check(
		c.has(GSNpcAiConditions.SEE_ENEMY) and not c.became(GSNpcAiConditions.SEE_ENEMY),
		"and one still true is had, but did not become"
	)

	var ctx := _context()
	var endless := Endless.new(&"walk")
	var guard := GSNpcAiDecorator.Interrupt.new(&"until danger", endless, GSNpcAiConditions.HEAR_DANGER)

	_check(guard.tick(ctx) == GSNpcAiNode.Status.RUNNING, "an interrupt runs its child")
	_check(endless.is_running, "which is running")

	ctx.conditions.begin_tick()
	ctx.conditions.set_flag(GSNpcAiConditions.HEAR_DANGER)
	_check(guard.tick(ctx) == GSNpcAiNode.Status.FAILURE, "until the condition appears, when it fails")
	_check(endless.aborted == 1 and not endless.is_running, "and the child is told it was stopped")

	var flinch := Endless.new(&"flinch")
	var on_new := GSNpcAiDecorator.Interrupt.new(
		&"flinch", flinch, GSNpcAiConditions.LIGHT_DAMAGE, true
	)
	ctx.conditions.begin_tick()
	ctx.conditions.set_flag(GSNpcAiConditions.LIGHT_DAMAGE)
	ctx.conditions.begin_tick()
	ctx.conditions.set_flag(GSNpcAiConditions.LIGHT_DAMAGE)
	_check(
		on_new.tick(ctx) == GSNpcAiNode.Status.RUNNING,
		"only_new ignores a condition that was already true",
		"a flinch must not be interrupted by the damage it is reacting to"
	)
	_done()


func _test_memory() -> void:
	_section("memory of enemies")

	var m := GSNpcAiMemory.new()
	m.forget_after = 5.0

	m.sighted(&"a", Vector3(0, 0, 0), 0.0)
	m.sighted(&"a", Vector3(1, 0, 0), 0.25)
	m.sighted(&"a", Vector3(2, 0, 0), 0.5)

	var entry := m.get_entry(&"a", 0.5)
	_check(entry != null and entry.velocity.x > 2.0, "successive sightings give a velocity",
		"%.2f m/s" % (entry.velocity.x if entry != null else 0.0))

	var ahead := m.predicted(&"a", 1.5, 1.0)
	_check(ahead.x > 2.0 + 2.0, "a lost enemy is predicted along it",
		"x %.2f" % ahead.x)
	_check(
		is_equal_approx(m.predicted(&"a", 1.5, 0.0).x, 2.0),
		"and a lead of nothing is where it was last seen"
	)

	var far := m.predicted(&"a", 4.5, 1.0)
	_check(
		far.x - 2.0 <= m.max_lead * entry.velocity.length() + 0.001,
		"the prediction stops growing after max_lead",
		"%.2f m ahead" % (far.x - 2.0)
	)

	m.heard(&"a", Vector3(50, 0, 0), 0.5)
	_check(m.get_entry(&"a", 0.5).position.x == 2.0, "a sound never overrides a sighting from the same moment")

	_check(
		not m.informed(&"a", Vector3(9, 0, 0), Vector3.ZERO, 0.2, 0.6),
		"an older squad report is not news"
	)
	_check(
		m.informed(&"b", Vector3(9, 0, 0), Vector3(0, 0, 3), 0.6, 0.6)
			and m.get_entry(&"b", 0.6).is_rumour(),
		"a new one is, and is marked second-hand"
	)
	_check(m.freshest(0.6).id == &"b", "the freshest is what was learned last")

	m.hurt_by(&"c", Vector3(-4, 0, 0), 12.0, 0.7)
	_check(
		m.get_entry(&"c", 0.7).hurt_me == 12.0
			and m.get_entry(&"c", 0.7).source == GSNpcAiMemory.Source.DAMAGE,
		"being hurt is remembered, with how much"
	)

	_check(m.get_entry(&"a", 6.0) == null, "and everything is forgotten after forget_after")
	_check(m.size() == 2, "on read, not in a sweep", "%d left" % m.size())

	var never := GSNpcAiMemory.new()
	never.forget_after = 0.0
	never.sighted(&"x", Vector3.ZERO, 1.0)
	_check(never.get_entry(&"x", 1.0) == null, "a memory of zero remembers nothing, not everything")
	_done()


## GameSpice Sim's memory and damage window against the script's, over seeded random operations, to the bit.
func _test_memory_native() -> void:
	_section("memory, native against script")

	if not ClassDB.class_exists(&"GSSimNpcAiSenses"):
		# Count the two comparisons as skipped so CHECKS holds with or without the library.
		_check(true, "GameSpice Sim is not installed: memory comparison skipped")
		_check(true, "GameSpice Sim is not installed: damage window comparison skipped")
		_done()
		return

	var ids: Array[StringName] = [&"a", &"b", &"c", &"d"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5eed
	var plain := GSNpcAiMemory.new(false)
	var native := GSNpcAiMemory.new(true)
	var now := 0.0
	var differ := ""

	for step in 3000:
		now += [0.0, 0.05, 0.2, 0.9][rng.randi_range(0, 3)]

		if step % 500 == 0:
			var forget_after: float = [5.0, 0.8, 0.0, 2.0][step / 500 % 4]
			plain.forget_after = forget_after
			native.forget_after = forget_after

		var id := ids[rng.randi_range(0, ids.size() - 1)]
		var at := Vector3(rng.randf_range(-50, 50), rng.randf_range(-2, 2), rng.randf_range(-50, 50))
		var op := rng.randi_range(0, 9)
		var a: Variant = null
		var b: Variant = null

		if op <= 3:
			a = plain.sighted(id, at, now)
			b = native.sighted(id, at, now)
		elif op <= 5:
			a = plain.heard(id, at, now)
			b = native.heard(id, at, now)
		elif op == 6:
			var seen_at := now - rng.randf_range(0.0, 1.0)
			var v := Vector3(rng.randf_range(-6, 6), 0, rng.randf_range(-6, 6))
			a = plain.informed(id, at, v, seen_at, now)
			b = native.informed(id, at, v, seen_at, now)
		elif op == 7:
			var amount := rng.randf_range(-5.0, 20.0)
			a = plain.hurt_by(id, at, amount, now)
			b = native.hurt_by(id, at, amount, now)
		elif op == 8:
			a = plain.freshest(now)
			b = native.freshest(now)
		elif rng.randi_range(0, 3) == 0:
			plain.forget(id)
			native.forget(id)

		differ = _memory_differs(a, b, "step %d op %d" % [step, op])

		for each in ids:
			if differ == "":
				differ = _memory_differs(plain.get_entry(each, now), native.get_entry(each, now), "step %d %s" % [step, each])
			if differ == "":
				differ = _native_differs(plain.get_entry(each, now), native.native.get_entry(each, now), "step %d %s held" % [step, each])

		if differ != "":
			break

	_check(differ == "", "3000 random writes and reads give the same memory, to the bit", differ)
	_check_damage_native()
	_done()


func _check_damage_native() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xda3a
	var script_log: Array = []
	var script_memory := GSNpcAiMemory.new(false)
	var native := GSNpcAiMemory.new(true)
	var now := 0.0
	var differ := ""

	for step in 2000:
		now += [0.0, 0.1, 0.3, 1.2][rng.randi_range(0, 3)]
		var pending: float = [0.0, 0.0, rng.randf_range(0.0, 30.0), -rng.randf_range(0.0, 5.0)][rng.randi_range(0, 3)]
		var max_health: float = 0.0 if step % 700 < 50 else 100.0
		var at := Vector3.INF if rng.randi_range(0, 2) == 0 else Vector3(rng.randf_range(-9, 9), 0, rng.randf_range(-9, 9))
		var want := GSNpcAiBrain.damage_window(script_log, now, pending, 1.5, max_health, 0.25)
		var out: PackedFloat64Array = native.native.think(&"t", at, now, pending, max_health, 1.5, 0.25)

		if int(out[0]) != want or native.native.hits() != script_log.size():
			differ = "step %d: bits %d against %d, hits %d against %d" % [step, int(out[0]), want, native.native.hits(), script_log.size()]
		elif (at == Vector3.INF) != (out.size() == 1):
			differ = "step %d: sighted %d values" % [step, out.size()]
		elif at != Vector3.INF:
			differ = _memory_differs(script_memory.sighted(&"t", at, now), native.mirror(&"t", out, now, 1), "step %d sighted" % step)

		if differ != "":
			break

	_check(differ == "", "and so does the damage window, with a sighting in the same call", differ)


## Empty when [param a] and [param b] (entries, or the same plain value) match to the bit; else what differs, after [param where].
func _memory_differs(a: Variant, b: Variant, where: String) -> String:
	if a is GSNpcAiMemory.Entry and b is GSNpcAiMemory.Entry:
		var x: GSNpcAiMemory.Entry = a
		var y: GSNpcAiMemory.Entry = b
		if x.id == y.id and x.position == y.position and x.velocity == y.velocity and x.first_seen == y.first_seen \
				and x.last_known == y.last_known and x.last_sighted == y.last_sighted and x.source == y.source \
				and x.hurt_me == y.hurt_me:
			return ""
		return "%s: %s against %s" % [where, x.describe(x.last_known), y.describe(y.last_known)]

	if typeof(a) == typeof(b) and a == b:
		return ""

	return "%s: %s against %s" % [where, a, b]


## As [method _memory_differs], against what GameSpice Sim holds ([code]GSSimNpcAiSenses.get_entry[/code]).
func _native_differs(a: GSNpcAiMemory.Entry, raw: PackedFloat64Array, where: String) -> String:
	if a == null:
		return "" if raw.is_empty() else "%s: forgotten against %s" % [where, raw]

	var mine := PackedFloat64Array([
		a.position.x, a.position.y, a.position.z, a.velocity.x, a.velocity.y, a.velocity.z,
		a.first_seen, a.last_known, a.last_sighted, float(a.source), a.hurt_me,
	])
	return "" if mine == raw else "%s: %s against %s" % [where, mine, raw]


func _test_sounds() -> void:
	_section("sounds")

	var board := GSNpcAiSounds.new()
	var shot := board.emit(GSNpcAiSounds.Kind.COMBAT, Vector3(10, 0, 0), 20.0, 1.0, 0.5, &"p1")

	_check(board.audible(Vector3.ZERO, 1.0).size() == 1, "a shot is heard inside its radius")
	_check(board.audible(Vector3(40, 0, 0), 1.0).size() == 0, "and not outside it")
	_check(
		board.audible(Vector3(-15, 0, 0), 1.0, 1.0).size() == 0
			and board.audible(Vector3(-15, 0, 0), 1.0, 1.5).size() == 1,
		"an alert listener hears further than a dull one"
	)
	_check(board.audible(Vector3.ZERO, 1.0, 1.0, shot).is_empty(), "a sound already heard is not heard again")
	_check(board.audible(Vector3.ZERO, 2.0).is_empty(), "and one that has passed is not heard at all")

	var grenade := board.emit(GSNpcAiSounds.Kind.DANGER, Vector3.ZERO, 15.0, 2.0, 3.0, &"", 4.0)
	var found := board.audible(Vector3(10, 0, 0), 2.0, 1.0, shot)
	_check(
		found.size() == 1 and found[0].id == grenade and found[0].extent == 4.0,
		"a danger carries how far it reaches as well as how far it is heard"
	)

	for i in GSNpcAiSounds.CAPACITY + 20:
		board.emit(GSNpcAiSounds.Kind.WORLD, Vector3.ZERO, 1.0, 2.0, 60.0)
	_check(board.size() <= GSNpcAiSounds.CAPACITY, "the list is bounded",
		"%d kept" % board.size())
	_done()


func _test_squad() -> void:
	_section("squads and slots")

	var squad := GSNpcAiSquad.new(&"alpha")
	var a := FakeMember.new()
	var b := FakeMember.new()
	var c := FakeMember.new()
	squad.join(a)
	squad.join(b)
	squad.join(c)

	_check(squad.size() == 3, "three join")
	_check(squad.claim(&"attack:p", a, 2) and squad.claim(&"attack:p", b, 2), "two take the two attack slots")
	_check(not squad.claim(&"attack:p", c, 2), "and the third is refused")
	_check(squad.claim(&"attack:p", a, 2), "a holder asking again keeps it")

	squad.leave(a)
	_check(squad.claim(&"attack:p", c, 2), "when one leaves its slot is the next one's")

	var reported := squad.report(b, &"p", Vector3(1, 2, 3), Vector3.ZERO, 0.0)
	_check(reported == 1 and c.reports.size() == 1 and b.reports.is_empty(),
		"a report reaches every other member and not the one who made it")

	# Pull: reports are logged, and a member reads the newest per enemy when it thinks.
	var pulled := GSNpcAiSquad.new(&"pull")
	pulled.pull_reports = true
	var p1 := FakeMember.new()
	var p2 := FakeMember.new()
	pulled.join(p1)
	pulled.join(p2)
	var seq := pulled.report_seq()
	pulled.report(p1, &"p", Vector3(1, 0, 0), Vector3.ZERO, 1.0)
	pulled.report(p1, &"p", Vector3(2, 0, 0), Vector3.ZERO, 2.0)
	pulled.report(p2, &"q", Vector3(3, 0, 0), Vector3.ZERO, 2.0)
	_check(p2.reports.is_empty(), "a pulled report calls nobody when it is made")
	var next := pulled.pull(p2, seq)
	_check(p2.reports.size() == 1 and p2.reports[0][1] == Vector3(2, 0, 0),
		"a pull delivers only the newest report per enemy, never the member's own", str(p2.reports))
	_check(pulled.pull(p2, next) == next and p2.reports.size() == 1, "and nothing twice")
	for i in GSNpcAiSquad.LOG_KEEP * 3:
		pulled.report(p1, StringName("e%d" % (i % 5)), Vector3(i, 0, 0), Vector3.ZERO, 3.0 + i)
	p2.reports.clear()
	pulled.pull(p2, 0)
	_check(p2.reports.size() == 5, "a trimmed log still holds the newest of each enemy", str(p2.reports.size()))

	# Both pull paths (a short stretch of log walked by row, a long one by enemy) give what a
	# brute-force reading of the same reports gives, in the same order, at 100 enemies.
	_squad_reports()
	_done()


func _squad_reports() -> void:
	var crowd := GSNpcAiSquad.new(&"crowd")
	crowd.pull_reports = true
	var maker := FakeMember.new()
	var reader := FakeMember.new()
	crowd.join(maker)
	crowd.join(reader)
	var cursor := crowd.report_seq()
	var newest := {}
	var order: Array = []
	var agree := true
	var rounds := 0
	var spent := 0

	for burst in [3, 40, 100, 250, 7, 100]:
		for i in burst:
			var enemy := StringName("s%d" % ((rounds * 31 + i * 7) % 100))
			var at := float(rounds * 1000 + i)
			crowd.report(maker, enemy, Vector3(at, 0, 0), Vector3.ZERO, at)
			newest[enemy] = at

		order = []
		for enemy in newest:
			order.append([newest[enemy], enemy])
		order.sort()
		reader.reports.clear()
		var t0 := Time.get_ticks_usec()
		cursor = crowd.pull(reader, cursor)
		spent += Time.get_ticks_usec() - t0
		var got: Array = []
		for r in reader.reports:
			got.append([r[1].x, r[0]])
		agree = agree and got == order
		newest = {}
		rounds += 1

	_check(agree, "a pull gives the newest report per enemy in log order, short stretch or long")
	_check(crowd.pull(reader, cursor) == cursor, "and a second pull at the end is empty")
	print("squad pull, 6 pulls over 100 enemies: %d us" % spent)

	# A member freed without leaving — which is how a world ends — must not keep its slot.
	var squad2 := GSNpcAiSquad.new(&"beta")
	var keep := FakeMember.new()
	squad2.join(keep)
	var gone := FakeMember.new()
	squad2.join(gone)
	squad2.claim(&"attack:p", gone, 1)
	gone = null
	_check(squad2.claim(&"attack:p", keep, 1), "a freed member's slot is free",
		"a squad whose slots belonged to the dead never attacks again")
	_check(squad2.size() == 1, "and it is no longer a member")

	# The per-tick memo the surround shares: kept for one clock reading, gone at the next.
	squad2.remember(&"k", 5.0, 42)
	_check(squad2.memo(&"k", 5.0) == 42 and squad2.memo(&"k", 5.5) == null and squad2.memo(&"k", 5.0) == null,
		"a squad's memo answers for one clock reading and forgets at the next")
	_check(squad2.holder_ids(&"attack:p").size() == 1, "holder_ids lists who holds a slot")

	var registry := GSNpcAiSquads.new()
	_check(registry.squad(&"x") == registry.squad(&"x"), "one name is one squad")
	_check(registry.prune() == 1, "and an empty one is pruned")


## [method GSNpcAiTactics.ring_place] in script, then gs-sim's against it to the bit where that is loaded.
func _test_ring_place() -> void:
	var pair := PackedVector3Array([Vector3(3, 0, 0), Vector3(3, 0, 0)])
	var first := GSNpcAiTactics.ring_place(Vector3.ZERO, pair, 0, pair[0], Vector3.ZERO, 0.0, 4.0, 0.5, PI)
	var second := GSNpcAiTactics.ring_place(Vector3.ZERO, pair, 1, pair[1], Vector3.ZERO, 0.0, 4.0, 0.5, PI)
	_check(is_equal_approx(first.distance_to(second), 8.0 * sin(0.25)), "two waiters on one spot get a place each")

	if not ClassDB.class_exists(GSNpcAiTactics.NATIVE_CLASS):
		_check(true, "GameSpice Sim is not installed: ring place comparison skipped")
		return

	var rng := RandomNumberGenerator.new()
	rng.seed = 1224
	var differ := 0
	for i in 600:
		var center := Vector3(rng.randf_range(-40.0, 40.0), rng.randf(), rng.randf_range(-40.0, 40.0))
		var ring := PackedVector3Array()
		for _j in rng.randi_range(1, 20):
			var _p := ring.append(center + Vector3(rng.randf_range(-8.0, 8.0), rng.randf(), rng.randf_range(-8.0, 8.0)))
		var mine := rng.randi_range(-1, ring.size() - 1)
		var facing := Vector3.ZERO if i % 5 == 0 else Vector3.RIGHT.rotated(Vector3.UP, rng.randf_range(-PI, PI))
		var lean := rng.randf()
		var step := rng.randf_range(0.2, PI)
		var answers: Array[Vector3] = []
		for native: bool in [true, false]:
			GSNpcAiTactics.native = native
			answers.append(GSNpcAiTactics.ring_place(center, ring, mine, ring[maxi(mine, 0)], facing, lean, 4.0, step, 0.8))
		GSNpcAiTactics.native = true
		if var_to_bytes(answers[0]) != var_to_bytes(answers[1]):
			differ += 1
	_check(differ == 0, "600 native ring places equal the script's to the bit", str(differ))


func _test_tactics() -> void:
	_section("tactics")

	var center := Vector3.ZERO
	var point := GSNpcAiTactics.ring_point(center, Vector3(10, 0, 0), 4.0)
	_check(point.distance_to(Vector3(4, 0, 0)) < 0.01, "a ring point holds the NPC's own bearing")

	# The enemy faces +X, so behind it is -X. An NPC beside it works round, a step at a time.
	var at := Vector3(0, 0, 4)
	var start := GSNpcAiTactics.angle_from_behind(center, Vector3(1, 0, 0), at)

	for i in 30:
		at = GSNpcAiTactics.ring_point(center, at, 4.0, Vector3(1, 0, 0), 0.1)

	var finish := GSNpcAiTactics.angle_from_behind(center, Vector3(1, 0, 0), at)
	_check(finish < start and finish < 0.05, "flanking works round to the back",
		"%.2f rad from behind, from %.2f" % [finish, start])
	_check(absf(at.length() - 4.0) < 0.01, "and stays on the ring")

	# Shared out in the order they stand: whoever is furthest round one way gets the place
	# furthest round that way, so no two cross to reach theirs.
	var standing := [Vector3(0, 0, 5), Vector3(5, 0, 0), Vector3(0, 0, -5)]
	var shared := GSNpcAiTactics.spread_bearings(Vector3.ZERO, 0.0, standing, 0.5)
	_check(
		shared[2] < shared[1] and shared[1] < shared[0]
			and is_equal_approx(shared[0] - shared[1], 0.5),
		"places round a ring are shared out in the order they stand, a step apart",
		str(shared)
	)

	_test_ring_place()

	var spots := PackedVector3Array([Vector3(1, 0, 0), Vector3(5, 0, 0), Vector3(3, 0, 0)])
	_check(
		GSNpcAiTactics.best_of(spots, func(p: Vector3, _i: int) -> float: return p.x) == 1,
		"the best of a set is the highest score"
	)
	_check(
		GSNpcAiTactics.best_of(spots, func(_p: Vector3, _i: int) -> float: return -INF) == -1,
		"and a set where everything is ruled out has none"
	)
	_done()
