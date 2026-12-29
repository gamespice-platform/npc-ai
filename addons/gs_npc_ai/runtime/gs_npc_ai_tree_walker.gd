class_name GSNpcAiTreeWalker
extends RefCounted

## Ticks one NPC's behaviour tree in gs-sim's [code]GSSimNpcAiTree[/code]: every stock node is walked there, and a class a game wrote, or one overriding a hook, runs whole in its own script.
## A child, callable or [code]reactive[/code] changed inside a leaf counts from the next tick; a child swapped in place in [method GSNpcAiNode.children] is not noticed, so assign a new tree or call [method release].

const NATIVE_CLASS := &"GSSimNpcAiTree"

## What a subclass of a stock node may define and still be walked natively is anything but these.
const HOOKS: PackedStringArray = [
	"tick", "_tick", "_enter", "_exit", "abort", "_abort", "children", "add", "_resume_from", "_abort_running",
	"_abort_children", "is_ready", "weight_of",
]

const NO_STATS: PackedInt64Array = [0, 0]

var _tree: GSNpcAiNode = null
var _walk: Object = null

var _nodes: Array[GSNpcAiNode] = []
var _kinds := PackedInt32Array()
var _parents := PackedInt32Array()


## Whether the last tree ticked is walked natively.
func is_native() -> bool:
	return _walk != null


## [method GSNpcAiNode.tick] of [param tree].
func tick(tree: GSNpcAiNode, ctx: GSNpcAiContext) -> GSNpcAiNode.Status:
	if tree != _tree:
		_adopt(tree)

	# A local: a leaf may release this walker while the walk is on the stack.
	var walk: Object = _walk
	if walk == null:
		return tree.tick(ctx)

	var status: int = walk.tick(ctx)
	if status < 0:
		# Something planned was changed, and nothing has run yet.
		if _plan():
			status = walk.tick(ctx)
		if status < 0:
			_let_go()
			_walk = null
			return tree.tick(ctx)
	return status as GSNpcAiNode.Status


## Gives the tree back to script with its state, and forgets it.
func release() -> void:
	_let_go()
	_walk = null
	_tree = null


## Native ticks and calls into script since the last ask, for a benchmark or a test.
func take_stats() -> PackedInt64Array:
	return _walk.take_stats() if _walk != null else NO_STATS


func _adopt(tree: GSNpcAiNode) -> void:
	release()
	_tree = tree
	if not ClassDB.class_exists(NATIVE_CLASS):
		return
	_walk = ClassDB.instantiate(NATIVE_CLASS)
	if not _plan():
		_let_go()
		_walk = null


## Plans [member _tree] again. False for one that has to stay in script: a root of a game's own, a node in two places, or one another walk has.
func _plan() -> bool:
	_let_go()
	if _kind_of(_tree) == GSNpcAiNode.Kind.OPAQUE or not _gather(_tree, -1):
		return false
	return _walk.load(_nodes, _kinds, _parents)


func _gather(node: GSNpcAiNode, parent: int) -> bool:
	if node == null:
		return false

	var at := _nodes.size()
	var kind := _kind_of(node)
	if kind != GSNpcAiNode.Kind.OPAQUE:
		if node._walk_id != 0 and is_instance_id_valid(node._walk_id):
			return false
		node._walk_id = _walk.get_instance_id()

	_nodes.append(node)
	_kinds.append(kind)
	_parents.append(parent)

	# A leaf has none; the children of a class of a game's own are its own to tick.
	if kind != GSNpcAiNode.Kind.OPAQUE:
		for child in node.children():
			if not _gather(child, at):
				return false
	return true


func _let_go() -> void:
	if _walk == null:
		return
	_walk.clear()
	var id := _walk.get_instance_id()
	for node in _nodes:
		if node._walk_id == id:
			node._walk_id = 0
	_nodes.clear()
	_kinds.clear()
	_parents.clear()


# hot-script: hook classifies a node once as the tree is compiled, finding override hooks
static func _kind_of(node: GSNpcAiNode) -> GSNpcAiNode.Kind:
	var kind := GSNpcAiNode.Kind.OPAQUE
	var stock: Script = null
	if node is GSNpcAiSelector:
		kind = GSNpcAiNode.Kind.SELECTOR
		stock = GSNpcAiSelector
	elif node is GSNpcAiSequence:
		kind = GSNpcAiNode.Kind.SEQUENCE
		stock = GSNpcAiSequence
	elif node is GSNpcAiLeaf.Condition:
		kind = GSNpcAiNode.Kind.CONDITION
		stock = GSNpcAiLeaf.Condition
	elif node is GSNpcAiLeaf.Action:
		kind = GSNpcAiNode.Kind.ACTION
		stock = GSNpcAiLeaf.Action
	elif node is GSNpcAiNativeLeaf:
		kind = GSNpcAiNode.Kind.NATIVE
		stock = GSNpcAiNativeLeaf
	elif node is GSNpcAiDecorator.Inverter:
		kind = GSNpcAiNode.Kind.INVERTER
		stock = GSNpcAiDecorator.Inverter
	elif node is GSNpcAiDecorator.Succeeder:
		kind = GSNpcAiNode.Kind.SUCCEEDER
		stock = GSNpcAiDecorator.Succeeder
	elif node is GSNpcAiDecorator.Failer:
		kind = GSNpcAiNode.Kind.FAILER
		stock = GSNpcAiDecorator.Failer
	elif node is GSNpcAiDecorator.UntilFail:
		kind = GSNpcAiNode.Kind.UNTIL_FAIL
		stock = GSNpcAiDecorator.UntilFail
	elif node is GSNpcAiDecorator.Cooldown:
		kind = GSNpcAiNode.Kind.COOLDOWN
		stock = GSNpcAiDecorator.Cooldown
	elif node is GSNpcAiDecorator.Repeat:
		kind = GSNpcAiNode.Kind.REPEAT
		stock = GSNpcAiDecorator.Repeat
	elif node is GSNpcAiDecorator.Wait:
		kind = GSNpcAiNode.Kind.WAIT
		stock = GSNpcAiDecorator.Wait
	elif node is GSNpcAiDecorator.TimeLimit:
		kind = GSNpcAiNode.Kind.TIME_LIMIT
		stock = GSNpcAiDecorator.TimeLimit
	elif node is GSNpcAiDecorator.Limit:
		kind = GSNpcAiNode.Kind.LIMIT
		stock = GSNpcAiDecorator.Limit
	elif node is GSNpcAiDecorator.RandomChance:
		kind = GSNpcAiNode.Kind.RANDOM_CHANCE
		stock = GSNpcAiDecorator.RandomChance
	elif node is GSNpcAiDecorator.Interrupt:
		kind = GSNpcAiNode.Kind.INTERRUPT
		stock = GSNpcAiDecorator.Interrupt
	elif node is GSNpcAiParallel:
		kind = GSNpcAiNode.Kind.PARALLEL
		stock = GSNpcAiParallel
	elif node is GSNpcAiRandomSelector:
		kind = GSNpcAiNode.Kind.RANDOM_SELECTOR
		stock = GSNpcAiRandomSelector
	elif node is GSNpcAiUtilityGate:
		kind = GSNpcAiNode.Kind.UTILITY_GATE
		stock = GSNpcAiUtilityGate
	else:
		return kind
	return GSNpcAiNode.Kind.OPAQUE if GSNativeHooks.overridden(node, stock, HOOKS, "behaviour tree") else kind
