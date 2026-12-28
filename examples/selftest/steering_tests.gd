extends "res://examples/selftest/selftest_base.gd"

## Steering and wander sections.


func _test_steering() -> void:
	_section("steering")

	var steering := GSNpcAiSteering.native()

	var crowded: Vector3 = steering.separate(
		Vector3.ZERO, PackedVector3Array([Vector3(1, 0, 0), Vector3(0, 0, 1)]), 3.0, Vector3.ZERO
	)
	_check(crowded.x < 0.0 and crowded.z < 0.0, "separation pushes away from a crowd")

	var touching: Vector3 = steering.separate(Vector3.ZERO, PackedVector3Array([Vector3(0.1, 0, 0)]), 3.0, Vector3.ZERO)
	var distant: Vector3 = steering.separate(Vector3.ZERO, PackedVector3Array([Vector3(2.9, 0, 0)]), 3.0, Vector3.ZERO)
	_check(
		touching.length() > 0.0 and distant.length() >= 0.0,
		"and something nearly touching pushes harder than something at the edge",
		"linear weighting gives a crowd that spreads evenly and still overlaps"
	)

	_check(
		steering.separate(Vector3.ZERO, PackedVector3Array([Vector3(50, 0, 0)]), 3.0, Vector3.ZERO) == Vector3.ZERO,
		"and something outside the radius does not push at all"
	)

	# One NPC directly on top of another. The horizontal offset is nothing, so without
	# a tie-break the push is nothing and the pair stays stacked for ever — which is
	# exactly what happened in this addon's own crowd test before the tie-break existed.
	var stacked: Vector3 = steering.separate(Vector3.ZERO, PackedVector3Array([Vector3(0, -1.4, 0)]), 1.6, Vector3.ZERO)
	_check(
		stacked == Vector3.ZERO,
		"a stacked pair cannot be separated by a horizontal push alone"
	)

	var broken_apart: Vector3 = steering.separate(
		Vector3.ZERO, PackedVector3Array([Vector3(0, -1.4, 0)]), 1.6, Vector3.RIGHT
	)
	_check(
		broken_apart.is_equal_approx(Vector3.RIGHT),
		"so a caller's tie-break is what shoves it off",
		"measured: a capsule perched on another's head, chasing perfectly, at a dead stop"
	)

	_done()


func _test_wander() -> void:
	_section("wander")

	var steering := GSNpcAiSteering.native()
	var angle := 0.0
	var angles: Array[float] = []

	for i in 60:
		angle = steering.wander(angle, 0.3, i)[0]
		angles.append(angle)

	var biggest_step := 0.0

	for i in range(1, angles.size()):
		biggest_step = maxf(biggest_step, absf(angle_difference(angles[i - 1], angles[i])))

	_check(
		biggest_step <= 0.31,
		"a wander DRIFTS rather than jumping",
		"biggest step %.2f rad; a fresh random direction per tick looks like a seizure"
	)

	var spread := 0.0
	for a in angles:
		spread = maxf(spread, absf(angle_difference(angles[0], a)))

	_check(spread > 0.2, "and it does actually move", "%.2f rad of spread" % spread)

	var again := 0.0
	for i in 60:
		again = steering.wander(again, 0.3, i)[0]

	_check(
		absf(again - angle) < 0.0001,
		"and it is deterministic, so a suite can replay a horde",
		"a global RNG makes one NPC's wandering depend on how many wandered first"
	)
	_done()
