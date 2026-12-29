class_name GSNpcAiNode
extends RefCounted

## One node of a behaviour tree. The base every composite, decorator and leaf extends.
## A tree is SUCCESS, FAILURE, RUNNING and one rule: a node that returned RUNNING is resumed next tick, not restarted. Hand-written trees get this wrong silently (an NPC re-opens the door sixty times a second), so [method tick] is not overridden: it records what happened, and a subclass writes [method _tick].
## A RUNNING node that is then abandoned must be told ([method abort], propagated by composites) so an action holding a door, a reservation or an animation lets go.

enum Status {
	## Finished, and it worked.
	SUCCESS,
	## Finished, and it did not.
	FAILURE,
	## Not finished. Resume me next tick.
	RUNNING,
}

## What a stock node is, in the order of gs-sim's [code]GSSimNpcAiTree[/code], which has the rule of each.
enum Kind {
	SELECTOR,
	SEQUENCE,
	CONDITION,
	ACTION,
	## Not stock: runs in its own script.
	OPAQUE,
	INVERTER,
	SUCCEEDER,
	FAILER,
	UNTIL_FAIL,
	COOLDOWN,
	REPEAT,
	WAIT,
	TIME_LIMIT,
	LIMIT,
	RANDOM_CHANCE,
	INTERRUPT,
	PARALLEL,
	RANDOM_SELECTOR,
	UTILITY_GATE,
	## A [GSNpcAiNativeLeaf].
	NATIVE,
}

## The stock rules for a node ticked on its own: under a parent of a game's own, or by a test. Holds no state.
static var _rules: RefCounted = null

## For a debugger, a log line and a console command. Never used for behaviour.
var node_name: StringName = &""

## What this returned last time it was ticked.
var last_status: Status = Status.FAILURE

## Whether this node is mid-way through something.
##
## Set by [method tick] rather than by subclasses, so a subclass cannot forget.
var is_running: bool = false

## Instance id of the native walk that has this node planned, 0 for none. See [GSNpcAiTreeWalker]; an id, not a reference, since the walk holds the node.
var _walk_id: int = 0


func _init(p_name: StringName = &"") -> void:
	node_name = p_name


## Runs this node for one tick. Not overridden — override [method _tick].
func tick(ctx: GSNpcAiContext) -> Status:
	if _walk_id != 0:
		_tell_walk(&"hand_over")

	if not is_running:
		_enter(ctx)

	var status := _tick(ctx)

	is_running = status == Status.RUNNING
	last_status = status

	if not is_running:
		_exit(ctx, status)

	return status


## Abandons this node mid-action. Safe to call on a node that is not running.
## Composites must call this on their running child before returning something else, or whatever it reserved is never released; a game writing its own composite must too.
func abort(ctx: GSNpcAiContext) -> void:
	if _walk_id != 0:
		_tell_walk(&"hand_over")

	if not is_running:
		return

	is_running = false
	last_status = Status.FAILURE

	_abort(ctx)
	_exit(ctx, Status.FAILURE)


## A reproducible number in [0, 1) from two integers, shared by every node that decides by chance. Not [method randf]: a server rewind, a replay and a second headless run must agree, and a global RNG depends on how many others asked first.
## Kept positive at every step: `>>` on a negative GDScript int shifts ones in, which is reproducible but not uniform (gs-combat's shotgun patterns were a half-moon).
static func deterministic_unit(a: int, b: int) -> float:
	const MASK := 0x7FFFFFFFFFFFFFFF

	var x := ((a * 0x9E3779B1) ^ (b * 0x85EBCA6B)) & MASK
	x = (x ^ (x >> 33)) & MASK
	x = (x * 0xC2B2AE3D) & MASK
	x = (x ^ (x >> 29)) & MASK
	x = (x * 0x27D4EB2F) & MASK
	x = (x ^ (x >> 31)) & MASK

	return float((x >> 10) & 0x1FFFFFFFFFFFFF) / float(0x20000000000000)


## Every child of this node. Empty for a leaf.
func children() -> Array[GSNpcAiNode]:
	return []


## Called on the tick this node starts, before [method _tick].
func _enter(_ctx: GSNpcAiContext) -> void:
	pass


## The behaviour. Must return one of [enum Status].
func _tick(_ctx: GSNpcAiContext) -> Status:
	return Status.FAILURE


## Called on the tick this node stops, whatever it stopped with.
func _exit(_ctx: GSNpcAiContext, _status: Status) -> void:
	pass


## Called when this node is abandoned mid-action. Release things here.
func _abort(_ctx: GSNpcAiContext) -> void:
	pass


## The stock [method _tick] of [param kind], which is what a subclass calling [code]super[/code] gets.
# native-twin: GSSimNpcAiTree.step
func _step(kind: Kind, ctx: GSNpcAiContext) -> Status:
	var rules := _stock_rules()
	if rules == null:
		return Status.FAILURE
	return rules.step(self, kind, ctx) as Status  # perf-lint: allow dynamic_call one call per node ticked outside a walk


## The stock [method _enter] of [param kind].
# native-twin: GSSimNpcAiTree.enter
func _begin(kind: Kind, ctx: GSNpcAiContext) -> void:
	var rules := _stock_rules()
	if rules != null:
		rules.enter(self, kind, ctx)  # perf-lint: allow dynamic_call one call per node entered outside a walk


# hot-script: hook lazy factory for the native tree rules
static func _stock_rules() -> RefCounted:
	if _rules == null:
		_rules = GSNativeHooks.make(&"GSSimNpcAiTree", "no behaviour tree runs")
	return _rules


## Tells the native walk that script is about to run this node ([code]hand_over[/code]) or has changed what was planned ([code]touch[/code]).
func _tell_walk(what: StringName) -> void:
	var walk := instance_from_id(_walk_id)
	if walk == null:
		_walk_id = 0
	elif what == &"touch":
		walk.touch()
	else:
		walk.hand_over()


func status_name() -> String:
	return Status.keys()[last_status]


func describe() -> Dictionary:
	return {
		"node": String(node_name) if node_name != &"" else _type_name(),
		"status": status_name(),
		"running": is_running,
	}


## The tree below this node, one line per node, indented. For a console command.
## The only way to debug a behaviour tree, which has no stack trace: a person needs the shape and what each node did last tick.
func describe_lines(depth: int = 0) -> PackedStringArray:
	var out := PackedStringArray()

	out.append("%s%s  %s" % [
		"  ".repeat(depth),
		String(node_name) if node_name != &"" else _type_name(),
		status_name(),
	])

	for child in children():
		out.append_array(child.describe_lines(depth + 1))

	return out


func _type_name() -> String:
	var script := get_script() as GDScript

	if script == null:
		return "node"

	return script.resource_path.get_file().get_basename().replace("gs_npc_ai_", "")


func _to_string() -> String:
	return "%s(%s)" % [_type_name(), String(node_name)]
