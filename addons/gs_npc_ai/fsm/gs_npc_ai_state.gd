class_name GSNpcAiState
extends RefCounted

## One state of a [GSNpcAiMachine]: what to do, and what would make it stop.
## Here beside the behaviour tree because a tree is overkill for most NPCs (a zombie has four states): one branch and guard per state is a state machine with extra steps and worse debugging.
## Transitions live on the state, not in a table, so reading one state tells you when it stops as well as what it does.

## Stable id. What a transition names and what a debugger prints.
var id: StringName = &""

## `func(ctx: GSNpcAiContext) -> void`, on the tick this state begins.
var on_enter: Callable = Callable()

## `func(ctx: GSNpcAiContext) -> void`, every tick this state is current.
var on_tick: Callable = Callable()

## `func(ctx: GSNpcAiContext) -> void`, on the tick this state ends.
var on_exit: Callable = Callable()

## Transitions out, in priority order: the first whose test passes wins.
## Order is the priority, as in a selector: "flee when hurt" goes above "chase" or an NPC on one health point keeps chasing.
var transitions: Array = []

## Seconds after which [member timeout_to] is taken. 0 for never.
## A state with no way out (an attack whose target died, an unreachable search) is the commonest broken NPC; checked before ordinary transitions so an always-false one cannot starve it.
var timeout: float = 0.0

var timeout_to: StringName = &""

static var _runner: RefCounted = null


static func make(p_id: StringName, p_tick: Callable = Callable()) -> GSNpcAiState:
	var state := GSNpcAiState.new()
	state.id = p_id
	state.on_tick = p_tick
	return state


## Adds a transition. [param test] is `func(ctx) -> bool`.
func when(test: Callable, to: StringName) -> GSNpcAiState:
	# Returns self so a state and its exits are one expression.
	transitions.append({"test": test, "to": to})
	return self


## Adds a timeout. Returns self, for the same reason.
func after(seconds: float, to: StringName) -> GSNpcAiState:
	timeout = seconds
	timeout_to = to
	return self


## Which state to go to now, or empty to stay. [param elapsed] is seconds in this state.
## A subclass may override it; the machine asks only a class that does.
func next_state(ctx: GSNpcAiContext, elapsed: float) -> StringName:
	if _runner == null:
		_runner = GSNativeHooks.make(&"GSSimNpcAiMachine", "no state machine runs")
	if _runner == null:
		return &""
	return _runner.next_state(self, ctx, elapsed)  # perf-lint: allow dynamic_call a subclass's super; the machine does not come here


func describe() -> Dictionary:
	return {
		"state": String(id),
		"exits": transitions.size(),
		"timeout": "%.1fs -> %s" % [timeout, String(timeout_to)] if timeout > 0.0 else "-",
	}
