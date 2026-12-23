extends Node

## Whether a native tree walker pays: `hv <dir> scene res://examples/tree_native_bench.tscn [-- --thinks=20000 --rounds=5]`.
## `tree` is the script walk of a soldier-shaped think (12 nodes, 6 leaves with empty bodies), `walker` the same tree through [GSNpcAiTreeWalker], `leaves` those 6 Callables with no walk (the floor).
## `steer` is [method GSNpcAiBrain.steer_toward] on a CharacterBody3D; `slide` is its move_and_slide and look_at alone.

const BRAIN := "res://fixtures/zombie_brain.gd"
const BODY := "user://tree_native_bench_body.tscn"

var _thinks := 20000
var _rounds := 5
var _calls := 0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--thinks="):
			_thinks = arg.trim_prefix("--thinks=").to_int()
		elif arg.begins_with("--rounds="):
			_rounds = arg.trim_prefix("--rounds=").to_int()

	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _no(_c: GSNpcAiContext) -> bool:
	_calls += 1
	return false


func _yes(_c: GSNpcAiContext) -> bool:
	_calls += 1
	return true


func _busy(_c: GSNpcAiContext) -> int:
	_calls += 1
	return GSNpcAiNode.Status.RUNNING


func _guarded(p_name: StringName) -> GSNpcAiNode:
	return GSNpcAiSequence.reactive_with(p_name, [
		GSNpcAiLeaf.Condition.new(&"guard", _no),
		GSNpcAiLeaf.Action.new(&"act", _busy),
	] as Array[GSNpcAiNode])


func _tree() -> GSNpcAiNode:
	return GSNpcAiSelector.new(&"root", [
		GSNpcAiLeaf.Action.new(&"flee", _no),
		GSNpcAiSequence.reactive_with(&"fight", [
			GSNpcAiLeaf.Condition.new(&"has a target", _yes),
			GSNpcAiSelector.new(&"engage", [
				_guarded(&"melee"), _guarded(&"break off"), _guarded(&"flank"),
				GSNpcAiLeaf.Action.new(&"suppress", _busy),
			] as Array[GSNpcAiNode]),
		] as Array[GSNpcAiNode]),
	] as Array[GSNpcAiNode])


func _run() -> void:
	var best := {"tree": INF, "walker": INF, "leaves": INF, "steer": INF, "slide": INF}
	var ctx := GSNpcAiContext.new()
	var tree := _tree()
	var walked := _tree()
	var walker := GSNpcAiTreeWalker.new()
	var walker_calls := 0
	var six: Array = [ctx, ctx, ctx, ctx, ctx, ctx]
	var brain := _brain()
	var body := brain.npc.node as CharacterBody3D
	var tree_calls := 0
	var leaf_calls := 0

	for r in _rounds:
		_calls = 0
		var at := Time.get_ticks_usec()
		for i in _thinks:
			tree.tick(ctx)
		best["tree"] = minf(best["tree"], Time.get_ticks_usec() - at)
		tree_calls = _calls

		_calls = 0
		at = Time.get_ticks_usec()
		for i in _thinks:
			walker.tick(walked, ctx)
		best["walker"] = minf(best["walker"], Time.get_ticks_usec() - at)
		walker_calls = _calls

		_calls = 0
		at = Time.get_ticks_usec()
		for i in _thinks:
			six.map(_busy)
		best["leaves"] = minf(best["leaves"], Time.get_ticks_usec() - at)
		leaf_calls = _calls

		body.global_position = Vector3.ZERO
		at = Time.get_ticks_usec()
		for i in _thinks:
			brain.steer_toward(Vector3(100000, 0, 0), 4.0, 1.0 / 60.0)
		best["steer"] = minf(best["steer"], Time.get_ticks_usec() - at)

		body.global_position = Vector3.ZERO
		body.velocity = Vector3(4, 0, 0)
		at = Time.get_ticks_usec()
		for i in _thinks:
			body.move_and_slide()
			body.look_at(body.global_position + Vector3.RIGHT)
		best["slide"] = minf(best["slide"], Time.get_ticks_usec() - at)

	var us := {}
	for k: String in best:
		us[k + "_us"] = snappedf(best[k] / _thinks, 0.01)
	us["thinks"] = _thinks
	us["tree_leaf_calls"] = tree_calls
	us["walker_leaf_calls"] = walker_calls
	us["walker_native"] = walker.is_native()
	us["walker_native_ticks"] = walker.take_stats()[0]
	us["floor_leaf_calls"] = leaf_calls
	us["debug_build"] = OS.is_debug_build()
	us["moved_m"] = snappedf(body.global_position.length(), 0.1)
	walker.release()
	print("RESULT %s" % JSON.stringify(us))
	get_tree().quit()


func _brain() -> GSNpcAiBrain:
	var made := CharacterBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = CapsuleShape3D.new()
	made.add_child(shape)
	shape.owner = made
	var scene := PackedScene.new()
	scene.pack(made)
	ResourceSaver.save(scene, BODY)
	made.free()

	var def := GSNpcDef.make(&"walker", BODY)
	def.brain_script_path = BRAIN
	var cat := GSNpcCatalogue.new()
	cat.add(def)
	var sp := GSNpcSpawner.new()
	sp.catalogue = cat
	var limits := GSNpcLimits.new()
	limits.spawn_interval = 0.0
	limits.require_navigable_spawn = false
	sp.limits = limits
	sp.authoritative = true
	add_child(sp)
	return sp.spawn(&"walker", Vector3.ZERO).brain as GSNpcAiBrain
