class_name GSNpcAiTreeWalker
extends RefCounted

## Ticks one NPC's behaviour tree in gs-sim's [code]GSSimNpcAiTree[/code], which plans it and walks every stock node: a class a game wrote, or one overriding a hook, runs whole in its own script.
## A child, callable or [code]reactive[/code] changed inside a leaf counts from the next tick; a child swapped in place in [method GSNpcAiNode.children] is not noticed, so assign a new tree or call [method release].

const NATIVE_CLASS := &"GSSimNpcAiTree"

const NO_STATS: PackedInt64Array = [0, 0]

## The stock class of every [enum GSNpcAiNode.Kind], null for [code]OPAQUE[/code]. Built with the first walker.
static var _stock: Array[Script] = []

var _walk: Object = null


func _init() -> void:
	if not ClassDB.class_exists(NATIVE_CLASS):
		return
	if _stock.is_empty():
		_stock = _stock_classes()
	_walk = ClassDB.instantiate(NATIVE_CLASS)
	_walk.stock(_stock)


## Whether the last tree ticked is walked natively.
func is_native() -> bool:
	return _walk != null and _walk.is_walking()


# hot-script: hook a game's walker may override it; a brain with the stock one goes straight to GSSimNpcAiTree.run
## [method GSNpcAiNode.tick] of [param tree].
func tick(tree: GSNpcAiNode, ctx: GSNpcAiContext) -> GSNpcAiNode.Status:
	return _walk.run(tree, ctx) if _walk != null else GSNpcAiNode.Status.FAILURE


## Gives the tree back to script with its state, and forgets it.
func release() -> void:
	if _walk != null:
		_walk.release()


## Native ticks and calls into script since the last ask, for a benchmark or a test.
func take_stats() -> PackedInt64Array:
	return _walk.take_stats() if _walk != null else NO_STATS


# hot-script: rules runs when a tree or director is set up. Per-tick work here: WRITE IT IN RUST.
static func _stock_classes() -> Array[Script]:
	var classes: Array[Script]
	classes.resize(GSNpcAiNode.Kind.size())
	classes[GSNpcAiNode.Kind.SELECTOR] = GSNpcAiSelector
	classes[GSNpcAiNode.Kind.SEQUENCE] = GSNpcAiSequence
	classes[GSNpcAiNode.Kind.CONDITION] = GSNpcAiLeaf.Condition
	classes[GSNpcAiNode.Kind.ACTION] = GSNpcAiLeaf.Action
	classes[GSNpcAiNode.Kind.NATIVE] = GSNpcAiNativeLeaf
	classes[GSNpcAiNode.Kind.INVERTER] = GSNpcAiDecorator.Inverter
	classes[GSNpcAiNode.Kind.SUCCEEDER] = GSNpcAiDecorator.Succeeder
	classes[GSNpcAiNode.Kind.FAILER] = GSNpcAiDecorator.Failer
	classes[GSNpcAiNode.Kind.UNTIL_FAIL] = GSNpcAiDecorator.UntilFail
	classes[GSNpcAiNode.Kind.COOLDOWN] = GSNpcAiDecorator.Cooldown
	classes[GSNpcAiNode.Kind.REPEAT] = GSNpcAiDecorator.Repeat
	classes[GSNpcAiNode.Kind.WAIT] = GSNpcAiDecorator.Wait
	classes[GSNpcAiNode.Kind.TIME_LIMIT] = GSNpcAiDecorator.TimeLimit
	classes[GSNpcAiNode.Kind.LIMIT] = GSNpcAiDecorator.Limit
	classes[GSNpcAiNode.Kind.RANDOM_CHANCE] = GSNpcAiDecorator.RandomChance
	classes[GSNpcAiNode.Kind.INTERRUPT] = GSNpcAiDecorator.Interrupt
	classes[GSNpcAiNode.Kind.PARALLEL] = GSNpcAiParallel
	classes[GSNpcAiNode.Kind.RANDOM_SELECTOR] = GSNpcAiRandomSelector
	classes[GSNpcAiNode.Kind.UTILITY_GATE] = GSNpcAiUtilityGate
	return classes
