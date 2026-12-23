extends "res://examples/selftest/world_tests.gd"

## The native tree walk against the script one: twin random trees, one on a [GSNpcAiTreeWalker] and one ticked in script, compared after every tick.
## Without gs-sim both twins run in script and the checks still hold; the RESULT line says which it was.

const TREES := 60
const TREE_TICKS := 120


## A game's own node: its hooks must run, in its own script.
class Custom:
	extends GSNpcAiNode

	var twin: Twin = null
	var id := 0

	func _enter(_ctx: GSNpcAiContext) -> void:
		twin.trace.append("enter %d" % id)

	func _tick(_ctx: GSNpcAiContext) -> Status:
		return twin.said(id) as Status

	func _exit(_ctx: GSNpcAiContext, status: Status) -> void:
		twin.trace.append("exit %d %d" % [id, status])

	func _abort(_ctx: GSNpcAiContext) -> void:
		twin.trace.append("abort %d" % id)


## A stock composite with a hook of its own, which keeps it in script.
class Hooked:
	extends GSNpcAiSequence

	var twin: Twin = null

	func _enter(_ctx: GSNpcAiContext) -> void:
		twin.trace.append("hooked")


## A subclass that overrides nothing, which does not.
class Plain:
	extends GSNpcAiSelector


## One of the two trees. Built from a seed, and what a leaf answers depends only on its id and how often it was asked.
class Twin:
	extends RefCounted

	var ctx := GSNpcAiContext.make(null, null)
	var root: GSNpcAiNode = null
	var nodes: Array[GSNpcAiNode] = []
	var trace := PackedStringArray()

	var _asked: Dictionary[int, int] = {}
	var _rng := RandomNumberGenerator.new()

	func _init(p_seed: int) -> void:
		_rng.seed = p_seed
		root = composite(0)

	func composite(depth: int) -> GSNpcAiNode:
		var kids: Array[GSNpcAiNode] = []
		for i in _rng.randi_range(1, 4):
			kids.append(_any(depth + 1))
		var made: GSNpcAiComposite = null
		var roll := _rng.randi_range(0, 9)
		if roll < 4:
			made = GSNpcAiSelector.new(&"sel", kids)
		elif roll < 8:
			made = GSNpcAiSequence.new(&"seq", kids)
		elif roll == 8 or depth == 0:
			made = Plain.new(&"plain", kids)
		else:
			var hooked := Hooked.new(&"hooked", kids)
			hooked.twin = self
			made = hooked
		made.set("reactive", _rng.randf() < 0.5)
		nodes.append(made)
		return made

	func _any(depth: int) -> GSNpcAiNode:
		var roll := _rng.randf()
		if depth < 4 and roll < 0.4:
			return composite(depth)
		if depth < 4 and roll < 0.48:
			var not_it := GSNpcAiDecorator.Inverter.new(&"not", composite(depth + 1))
			nodes.append(not_it)
			return not_it
		return leaf()

	func leaf() -> GSNpcAiNode:
		var id := nodes.size()
		var made: GSNpcAiNode = null
		var roll := _rng.randf()
		if roll < 0.35:
			made = GSNpcAiLeaf.Condition.new(&"if", test_of(id))
		elif roll < 0.85:
			var action := GSNpcAiLeaf.Action.new(&"do", act_of(id))
			action.on_abort = _on_abort.bind(id)
			made = action
		elif roll < 0.9:
			made = GSNpcAiLeaf.Action.new(&"empty")
		else:
			var custom := Custom.new(&"custom")
			custom.twin = self
			custom.id = id
			made = custom
		nodes.append(made)
		return made

	func test_of(id: int) -> Callable:
		return _test.bind(id)

	func act_of(id: int) -> Callable:
		return _act.bind(id)

	## The next answer of leaf [param id]: 0 to 2.
	func said(id: int) -> int:
		var nth: int = _asked.get(id, 0)
		_asked[id] = nth + 1
		trace.append("%d" % id)
		return int(GSNpcAiNode.deterministic_unit(id * 7919 + 13, nth) * 3.0)

	func _test(_ctx: GSNpcAiContext, id: int) -> bool:
		return said(id) != 1

	func _act(p_ctx: GSNpcAiContext, id: int) -> Variant:
		var answer := said(id)
		var roll := GSNpcAiNode.deterministic_unit(id + 104729, _asked[id])
		if roll < 0.04:
			# A leaf that gives up on some other part of its own tree.
			nodes[int(roll * 1e6) % nodes.size()].abort(p_ctx)
		elif roll < 0.1:
			return null
		elif roll < 0.15:
			return 7
		elif roll < 0.4:
			return answer == 0
		return answer

	func _on_abort(_ctx: GSNpcAiContext, id: int) -> void:
		trace.append("abort %d" % id)

	## Undoes the cycles between a twin and its own nodes.
	func drop() -> void:
		for node in nodes:
			if node is Custom or node is Hooked:
				node.set("twin", null)
		nodes.clear()
		root = null

	## What a debugger would see of every node.
	func state(with_child: bool) -> PackedInt32Array:
		var out := PackedInt32Array()
		for node in nodes:
			out.append(int(node.is_running) * 4 + node.last_status)
			if with_child and node is GSNpcAiComposite:
				out.append((node as GSNpcAiComposite)._running_child)
		return out


func _test_tree_native() -> void:
	_section("the native tree walk is the script one")

	var compared := 0
	var wrong := 0
	var ran := PackedInt64Array([0, 0])
	var first := ""

	for t in TREES:
		var a := Twin.new(t + 1)
		var b := Twin.new(t + 1)
		var walker := GSNpcAiTreeWalker.new()
		var rng := RandomNumberGenerator.new()
		rng.seed = 5000 + t

		for i in TREE_TICKS:
			ran = _with_stats(ran, walker)
			_disturb(rng, a, b)
			# The switch thrown while nodes are running, and thrown back.
			GSNpcAiTreeWalker.native = i % 40 < 34
			var got := walker.tick(a.root, a.ctx)
			var want := b.root.tick(b.ctx)

			var deep := i % 7 == 6
			if deep:
				_hand_over(a)
			compared += 1
			if got != want or a.trace != b.trace or a.state(deep) != b.state(deep):
				wrong += 1
				if first == "":
					first = "tree %d tick %d: %d for %d, %s for %s" % [t, i, got, want, a.trace, b.trace]
				break
			a.trace.clear()
			b.trace.clear()
		ran = _with_stats(ran, walker)
		walker.release()
		a.drop()
		b.drop()
	GSNpcAiTreeWalker.native = true

	var here := ClassDB.class_exists(GSNpcAiTreeWalker.NATIVE_CLASS)
	print("RESULT tree_native %s" % JSON.stringify({
		"native": here, "compared": compared, "wrong": wrong, "native_ticks": ran[0], "script_calls": ran[1]}))
	_check(wrong == 0 and compared == TREES * TREE_TICKS,
		"every tick runs the same leaves in the same order and leaves every node the same", first)
	_check((ran[0] > 0) == here, "natively when gs-sim is there", "%d native ticks" % ran[0])
	_test_tree_native_edges(here)
	_done()


func _test_tree_native_edges(here: bool) -> void:
	var ctx := _context()
	var walker := GSNpcAiTreeWalker.new()

	var hooked := Hooked.new(&"own")
	hooked.twin = Twin.new(1)
	walker.tick(hooked, ctx)
	_check(not walker.is_native() and hooked.twin.trace.size() == 1, "a root overriding a hook stays in script and its hook runs")
	hooked.twin.drop()

	# A leaf that ends the walk it is in, as an NPC dying of its own action does.
	var log: Array = []
	var quits := GSNpcAiLeaf.Action.new(&"quits", func(_c: GSNpcAiContext) -> int:
		log.append("quits")
		walker.release()
		return GSNpcAiNode.Status.RUNNING)
	var tree := GSNpcAiSequence.new(&"root", [_counting(0, log, "first"), quits] as Array[GSNpcAiNode])
	var status := walker.tick(tree, ctx)
	_check(status == GSNpcAiNode.Status.RUNNING and tree._running_child == 1 and tree._walk_id == 0,
		"a leaf may release the walk it is in, and script resumes where it was", "child %d" % tree._running_child)
	tree.tick(ctx)
	_check(log.count("first") == 1 and log.count("quits") == 2, "without running a finished child again", str(log))

	var both: Array[GSNpcAiNode] = [quits, quits]
	walker.tick(GSNpcAiSelector.new(&"twice", both), ctx)
	_check(not walker.is_native() and quits._walk_id == 0, "a node in two places keeps its tree in script")

	walker.release()

	var spawner := _spawner()
	var brain := spawner.spawn(&"soldier", Vector3.ZERO).brain as GSNpcAiBrain
	var its_tree := brain.tree
	brain._tree_walker.take_stats()
	for i in 30:
		spawner.tick(1.0 / 60.0)
	var stats := brain._tree_walker.take_stats()
	print("RESULT tree_native_brain %s" % JSON.stringify({
		"native": brain._tree_walker.is_native(), "native_ticks": stats[0], "script_calls": stats[1]}))
	_check(brain._tree_walker.is_native() == here and (stats[0] > 0) == here, "a real NPC's brain thinks through it")
	brain.unbind()
	_check(its_tree._walk_id == 0, "and lets go of its tree when it is unbound")
	_world.remove_child(spawner)
	spawner.free()


func _with_stats(ran: PackedInt64Array, walker: GSNpcAiTreeWalker) -> PackedInt64Array:
	var more := walker.take_stats()
	return PackedInt64Array([ran[0] + more[0], ran[1] + more[1]])


## Has the walk write [code]_running_child[/code] back, which it otherwise keeps to itself.
func _hand_over(twin: Twin) -> void:
	if twin.root._walk_id != 0:
		twin.root._tell_walk(&"hand_over")


## The same change to both trees from outside a tick, on one tick in five.
func _disturb(rng: RandomNumberGenerator, a: Twin, b: Twin) -> void:
	var what := rng.randi_range(0, 24)
	var at := rng.randi_range(0, a.nodes.size() - 1)
	for twin: Twin in [a, b]:
		var node := twin.nodes[at]
		match what:
			0:
				twin.root.abort(twin.ctx)
			1:
				node.abort(twin.ctx)
			2:
				node.tick(twin.ctx)
			3:
				if node is GSNpcAiSelector or node is GSNpcAiSequence:
					node.set("reactive", not node.get("reactive"))
			4:
				# Another callable on the same leaf, or none.
				if node is GSNpcAiLeaf.Condition:
					(node as GSNpcAiLeaf.Condition).test = twin.test_of(at + 1000)
				elif node is GSNpcAiLeaf.Action:
					(node as GSNpcAiLeaf.Action).act = Callable()
			5:
				if node is GSNpcAiComposite and twin.nodes.size() < 80:
					(node as GSNpcAiComposite).add(twin.leaf())
