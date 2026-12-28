class_name GSNpcAiRandomSelector
extends GSNpcAiComposite

## Picks one child by weight and runs it: variety without a second decision model. Without chance every NPC of a kind does the same thing (three zombies searching one spot arrive together and stand in a row); weights say "usually chase, sometimes flank" where an even selector cannot.
## The choice is made on entry and kept: re-rolling a RUNNING child abandons it each tick, the addon's RUNNING-is-resumed rule from the tempting direction.
## `GSNpcAiRandomSelector.new(&"search", [go_left, go_right, wait])`, then `set_weights([2.0, 2.0, 1.0])` and `salt = npc.seed`.

## One weight per child. Missing or short, every child weighs 1.
var weights: PackedFloat32Array = PackedFloat32Array()

## Mixed into the roll so two of these in one tree, or on two NPCs, disagree.
## At zero every NPC in the world agrees, which this node exists to prevent. Set it to the NPC's seed ([member GSNpcInstance.seed]), never its instance id, which moves between runs.
var salt: int = 0

## Whether a chosen child that fails ends this node, or the next one is tried.
## Off: a choice, not a fallback chain. On is for "pick one, and if it will not run pick another" (a spawn point, a barked line).
var retry_on_failure: bool = false

var _chosen: int = -1
var _tried: Array[int] = []


func _init(p_name: StringName = &"", p_children: Array[GSNpcAiNode] = []) -> void:
	super(p_name, p_children)


func set_weights(values: Array) -> GSNpcAiRandomSelector:
	weights = PackedFloat32Array()

	for value in values:
				# A negative weight is not "never picked": it breaks the total the roll is scaled against and
				# shifts every later child's share. Clamped, not refused, because weights are written by hand.
		weights.append(maxf(float(value), 0.0))

	return self


func weight_of(index: int) -> float:
	if index < 0 or index >= _children.size():
		return 0.0
	if index >= weights.size():
		return 1.0
	return weights[index]


## Which child was chosen last time this node was entered. -1 before the first.
func chosen() -> int:
	return _chosen


func _enter(ctx: GSNpcAiContext) -> void:
	_begin(Kind.RANDOM_SELECTOR, ctx)


func _tick(ctx: GSNpcAiContext) -> Status:
	return _step(Kind.RANDOM_SELECTOR, ctx)


func describe() -> Dictionary:
	return {
		"name": String(node_name),
		"children": _children.size(),
		"chosen": _chosen,
		"salt": salt,
	}
