class_name GSNpcAiSelector
extends GSNpcAiComposite

## Runs its children in order until one succeeds. "Try this, or that, or the other." SUCCESS on the first success, RUNNING while one runs, FAILURE only when all fail; order is priority.
## [b][member reactive] is the difference between an NPC that notices and one that does not:[/b] a plain selector never re-checks the children above the running one, so a wanderer ignores the player walking in front of it. Reactive re-runs from the first child each tick and aborts the running one when a higher branch becomes viable.
## It is the default despite costing more, being what almost every game wants at the root.

## Whether higher-priority children are re-checked while a lower one is running.
var reactive: bool = true:
	set(value):
		reactive = value
		if _walk_id != 0:
			_tell_walk(&"touch")


func _init(p_name: StringName = &"", p_children: Array[GSNpcAiNode] = []) -> void:
	super(p_name, p_children)


func _tick(ctx: GSNpcAiContext) -> Status:
	return _step(Kind.SELECTOR, ctx)
