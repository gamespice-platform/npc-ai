class_name GSNpcAiParallel
extends GSNpcAiComposite

## Runs every child every tick. "Walk there while shooting and shouting."
## Not concurrency: children are ticked in order within one call, and "parallel" means all of them get a tick.
## [member success_threshold] and [member failure_threshold] are how many children must end that way; the defaults succeed when every child does and fail as soon as one does.

## How many children must succeed. 0 means all of them.
var success_threshold: int = 0

## How many must fail before this fails. 0 means one is enough.
var failure_threshold: int = 1


func _init(p_name: StringName = &"", p_children: Array[GSNpcAiNode] = []) -> void:
	super(p_name, p_children)


func _tick(ctx: GSNpcAiContext) -> Status:
	return _step(Kind.PARALLEL, ctx)


## Abandons every child still running. A parallel has no single running child, so
## [method GSNpcAiComposite._abort_running] is not enough here.
func _abort_children(ctx: GSNpcAiContext) -> void:
	for child in _children:
		if child.is_running:
			child.abort(ctx)


func _abort(ctx: GSNpcAiContext) -> void:
	_abort_children(ctx)
