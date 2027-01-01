class_name GSNpcAiNativeLeaf
extends GSNpcAiNode

## A leaf of a game's own tree that gs-sim runs, with no script per think.
## Each [enum Op] stands for the brain method of its name, and a brain that overrides that method is still the one called. For a leaf written as a method of the brain, pass [method hook_of] as [param p_hook]: where a subclass defines it, it is called instead, with the context, and answers as a callable leaf does.

## In the order of gs-sim's [code]game_leaf.rs[/code] and [code]soldier_leaf.rs[/code].
enum Op {
	## Has a target and has reacted to it.
	SEES,
	## [code]claim_attack_slot[/code].
	ATTACK_SLOT,
	## [code]remembers_target[/code].
	REMEMBERS,
	## Straight at the target (a brain's [code]_target_position[/code] where it has one), spread by [member spacing].
	ADVANCE,
	## [code]surround[/code] at [member radius] and [member spacing].
	SURROUND,
	## [code]search[/code] with [member spacing].
	SEARCH,
	## [code]patrol_hot[/code] within [member radius].
	PATROL,
	## A drifting walk, aiming [member radius] ahead.
	WANDER,
	## [code]flee_danger[/code]. From here on the armed NPC's leaves (gs-sim's [code]soldier_leaf.rs[/code]): the brain
	## says [code]body[/code], [code]armed[/code], [code]melee[/code], [code]wants_fire[/code] and [code]aim_at[/code].
	FLEE,
	## The NPC has a target.
	HAS_TARGET,
	## A melee weapon in hand and an attack slot.
	MELEE_SLOT,
	## Up to [code]reach[/code] and swing.
	CLOSE_IN,
	## A careful NPC hit hard, for a few seconds.
	BADLY_HURT,
	## [code]take_cover[/code], still shooting.
	TO_COVER,
	## Not melee, and the squad's flank role.
	FLANK_ROLE,
	## Round the target's unwatched side, shooting.
	FLANK,
	## [code]hold_range[/code] between [code]near[/code] and [code]far[/code], shooting.
	SUPPRESS,
	## Keep near the owner, for an NPC whose [code]follow[/code] is set.
	FOLLOW,
	## Walk the waypoints of the body's [code]game[/code].
	ROUTE,
	## Halt.
	HOLD,
	## Straight at the target once it has reacted; SUCCESS within the definition's [code]reach[/code]. [member radius] is
	## how much a wound slows a careful NPC, 0..1.
	CLOSE_ON,
	## One [code]_deal_damage(target_id, damage)[/code] of the brain per [code]attack_interval[/code], from up to
	## [member radius] times the [code]reach[/code]. The brain needs a [code]_last_attack[/code].
	STRIKE,
	## Drift toward a point [member radius] metres ahead. The brain needs a [code]_wander_angle[/code].
	DRIFT,
	## Walk the hunters' course. The brain needs a [code]_patrol_flow[/code], 0..1.
	COURSE,
}

var op: Op = Op.SEES:
	set(value):
		op = value
		_touch()

## Times the brain's [code]_speed()[/code], else its [code]speed[/code], else the definition's [code]speed[/code].
var speed_scale: float = 1.0:
	set(value):
		speed_scale = value
		_touch()

var radius: float = 0.0:
	set(value):
		radius = value
		_touch()

var spacing: float = 0.0:
	set(value):
		spacing = value
		_touch()

## [code]func(ctx: GSNpcAiContext) -> Status | bool[/code], called instead of [member op] when valid.
var hook: Callable = Callable():
	set(value):
		hook = value
		_touch()


func _init(p_name: StringName = &"", p_op: Op = Op.SEES, p_speed_scale: float = 1.0, p_radius: float = 0.0, p_spacing: float = 0.0, p_hook: Callable = Callable()) -> void:
	super(p_name)
	op = p_op
	speed_scale = p_speed_scale
	radius = p_radius
	spacing = p_spacing
	hook = p_hook


## [param brain]'s own [param method] where it has one, else an invalid callable.
static func hook_of(brain: Object, method: StringName) -> Callable:
	return Callable(brain, method) if brain.has_method(method) else Callable()


func _touch() -> void:
	if _walk_id != 0:
		_tell_walk(&"touch")


# hot-script: hook the virtual _tick a subclass may override or call with super
func _tick(ctx: GSNpcAiContext) -> Status:
	# An older gs-sim would read this kind as a node of the game's own and call back here for ever.
	if not ClassDB.class_has_integer_constant(&"GSSimNpcAiTree", &"NATIVE"):
		push_error("GSNpcAiNativeLeaf: this gs-sim has no native game leaves")
		return Status.FAILURE
	return _step(Kind.NATIVE, ctx)
