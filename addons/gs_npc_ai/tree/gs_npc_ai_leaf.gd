class_name GSNpcAiLeaf
extends GSNpcAiNode

## The two leaves a game actually writes: a condition and an action.
## Callables, not subclasses, for the ordinary case: a tree is mostly one-line questions and a class per question is a file per question. A leaf worth naming subclasses [GSNpcAiNode] directly.

## SUCCESS when the callable returns true. Never RUNNING: a question has an answer.
class Condition:
	extends GSNpcAiNode

	## `func(ctx: GSNpcAiContext) -> bool`.
	var test: Callable = Callable():
		set(value):
			test = value
			if _walk_id != 0:
				_tell_walk(&"touch")

	func _init(p_name: StringName = &"", p_test: Callable = Callable()) -> void:
		super(p_name)
		test = p_test

	func _tick(ctx: GSNpcAiContext) -> Status:
		return _step(Kind.CONDITION, ctx)


## Runs a callable and returns whatever it returns.
## It may return a [enum GSNpcAiNode.Status] for several ticks' work or a [bool] for none; bool is the common case and writing `Status.SUCCESS` for "I moved a bit" is friction that stops people using the tree.
class Action:
	extends GSNpcAiNode

	## `func(ctx: GSNpcAiContext) -> Status | bool`.
	var act: Callable = Callable():
		set(value):
			act = value
			if _walk_id != 0:
				_tell_walk(&"touch")

	## `func(ctx: GSNpcAiContext) -> void`, called when this is abandoned mid-action.
	var on_abort: Callable = Callable():
		set(value):
			on_abort = value
			if _walk_id != 0:
				_tell_walk(&"touch")

	func _init(p_name: StringName = &"", p_act: Callable = Callable()) -> void:
		super(p_name)
		act = p_act

	func _tick(ctx: GSNpcAiContext) -> Status:
		return _step(Kind.ACTION, ctx)

	func _abort(ctx: GSNpcAiContext) -> void:
		if on_abort.is_valid():
			on_abort.call(ctx)
