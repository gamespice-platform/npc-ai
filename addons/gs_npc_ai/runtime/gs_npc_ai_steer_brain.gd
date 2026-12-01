class_name GSNpcAiSteerBrain
extends "gs_npc_ai_brain.gd"

## A [GSNpcAiBrain] for a crowd that needs steering and no tree: seeks its target (wanders without one) and keeps its spacing.
## Thinks as gather, decide, apply: only the decide step is pure, so it is the one brain here that may run on [member GSNpcSpawner.think_workers].
## Extended by path, like every brain. Set `speed`, `spacing` and `wander_jitter` in the definition's meta.

var _ticks: int = 0
var _wander_angle: float = 0.0


func splits_think() -> bool:
	return true


func is_thread_safe() -> bool:
	return true


func _npc_gather(delta: float) -> Variant:
	if npc == null or not npc.is_alive():
		return null
	var spacing := tune(&"spacing", 1.6)
	var forward := npc.facing()
	var here := npc.position()
	return {
		"here": here,
		"goal": target_position() if npc.has_target() else Vector3.INF,
		# The crowd's push is read here on the main thread (one hash a tick, native with gs-sim); decide stays pure.
		"apart": separation(here, spacing, Vector3(-forward.z, 0.0, forward.x)),
		"speed": tune(&"speed", 4.0),
		"jitter": tune(&"wander_jitter", 0.3),
		"angle": _wander_angle,
		"seed": hash([npc.seed, _ticks]),
		"delta": delta,
	}


func _npc_decide(data: Variant) -> Variant:
	if data == null:
		return null
	var here: Vector3 = data["here"]
	var goal: Vector3 = data["goal"]
	var angle: float = data["angle"]
	var wanted := Vector3.ZERO
	if goal != Vector3.INF:
		wanted = GSNpcAiSteering.seek(here, goal)
	else:
		angle = GSNpcAiSteering.wander(angle, data["jitter"], data["seed"])
		wanted = GSNpcAiSteering.angle_to_direction(angle)
	var apart: Vector3 = data["apart"]
	var dir := wanted + apart * 0.6
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.001 else Vector3.ZERO
	return {"dir": dir, "angle": angle, "speed": data["speed"], "delta": data["delta"]}


func _npc_apply(intent: Variant) -> void:
	_ticks += 1
	if intent == null:
		return
	_wander_angle = intent["angle"]
	var dir: Vector3 = intent["dir"]
	if dir.length() < 0.001:
		return
	steer_toward(npc.position() + dir * 4.0, intent["speed"], intent["delta"])
