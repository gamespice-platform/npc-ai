class_name GSNpcAiSequence
extends GSNpcAiComposite

## Runs its children in order until one fails. "Do this, then that." FAILURE on the first failure, RUNNING while one runs, SUCCESS only when all succeed.
## By default it resumes at the running child and does NOT re-run earlier ones ("open the door, walk through, close it" must not re-open the door sixty times a second). [b][member reactive][/b] is for GUARD-then-BEHAVIOUR: a plain sequence resumes at the action and never asks the guard again, so the NPC chases a target it no longer has.
## Reactive is not the default because the door bug is louder than a guard never re-checked.

## Whether every child is re-run from the first each tick, rather than resumed.
##
## When a child before the running one fails, the running one is told it was abandoned.
var reactive: bool = false:
	set(value):
		reactive = value
		if _walk_id != 0:
			_tell_walk(&"touch")


func _init(p_name: StringName = &"", p_children: Array[GSNpcAiNode] = []) -> void:
	super(p_name, p_children)


func _tick(ctx: GSNpcAiContext) -> Status:
	return _step(Kind.SEQUENCE, ctx)


## A guard-then-behaviour sequence, which is what a tree is mostly made of.
# hot-script: rules runs when a tree or director is set up. Per-tick work here: WRITE IT IN RUST.
static func reactive_with(
	p_name: StringName, p_children: Array[GSNpcAiNode]
) -> GSNpcAiSequence:
	# Not this class's own name. A script that names itself in an expression, loaded after
	# its base, cuts Godot 4.7.2's exit teardown short and leaks every script loaded before
	# it. See docs/gdscript-hazards.md, "A script that names itself".
	var sequence := new(p_name, p_children)
	sequence.reactive = true
	return sequence
