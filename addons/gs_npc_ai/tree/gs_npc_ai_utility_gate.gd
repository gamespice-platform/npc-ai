class_name GSNpcAiUtilityGate
extends GSNpcAiNode

## SUCCESS while the brain's utility choice is [member action]: a guard to put in front of a branch.

var action: StringName = &""


func _init(p_action: StringName = &"") -> void:
	super(p_action)
	action = p_action


func _tick(ctx: GSNpcAiContext) -> Status:
	return _step(Kind.UTILITY_GATE, ctx)
