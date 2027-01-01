class_name GSNpcAiMachine
extends RefCounted

## A state machine over [GSNpcAiState]s. The simpler half of this addon.
## Transitions are taken at most [member max_transitions_per_tick] times a tick: two states that each send the NPC to the other would hang the server, and the cap turns that into a warning and a visible stuck NPC.

const CHANNEL := "npc.ai"

## One for every machine: it keeps nothing.
static var _runner: RefCounted = null

## The state changed. [param from] is empty on the first entry.
signal changed(from: StringName, to: StringName)

## How many transitions may be taken in one tick before the machine gives up.
## Four, not one: a legitimate chain happens ("idle" to "alerted" to "chasing" on the tick a player appears) and one would take three ticks.
var max_transitions_per_tick: int = 4

## Id -> GSNpcAiState.
var _states: Dictionary = {}

var _current: StringName = &""

## Simulated seconds when the current state was entered.
var _entered_at: float = 0.0

var transition_count: int = 0

## How many times the per-tick cap has been hit. Nonzero means two states are fighting.
var thrash_count: int = 0


func add(state: GSNpcAiState) -> GSNpcAiMachine:
	if state != null and state.id != &"":
		_states[state.id] = state

	return self


func has(id: StringName) -> bool:
	return _states.has(id)


func state_count() -> int:
	return _states.size()


func current() -> StringName:
	return _current


# hot-script: hook a game may override it: state lookup for the game's own states. Per-tick work here: WRITE IT IN RUST.
func current_state() -> GSNpcAiState:
	var found: Variant = _states.get(_current)
	return found if found is GSNpcAiState else null


## Simulated seconds spent in the current state.
func elapsed(now: float) -> float:
	return now - _entered_at


## Puts the machine into [param id] without asking any transition.
## For starting the machine and forcing a state from outside: an NPC that was just shot goes to "hurt" because it was shot, not because a condition noticed.
# hot-script: rules runs on an event: a state change. Per-tick work here: WRITE IT IN RUST.
func go_to(ctx: GSNpcAiContext, id: StringName) -> GSResult:
	if not _states.has(id):
		return GSResult.fail(GSError.CODE_INVALID, "No such state.", String(id))

	var from := _current
	var leaving := current_state()

	if leaving != null and leaving.on_exit.is_valid():
		leaving.on_exit.call(ctx)

	_current = id
	_entered_at = ctx.now
	transition_count += 1

	var entering: GSNpcAiState = _states[id]

	if entering.on_enter.is_valid():
		entering.on_enter.call(ctx)

	changed.emit(from, id)

	return GSResult.success(entering)


## One tick: take any transitions that apply, then run the state that is current.
## Transitions first: the other order runs a state one tick after its exit condition held, so "flee when hurt" walks one more tick toward the threat.
func tick(ctx: GSNpcAiContext) -> void:
	if _runner == null:
		_runner = GSNativeHooks.make(&"GSSimNpcAiMachine", "no state machine runs")
	if _runner != null:
		_runner.tick(self, ctx)  # perf-lint: allow dynamic_call the whole tick in one call


# hot-script: hook the native machine calls this on an authoring error, only to log it
func _warn_unknown(_to: StringName) -> void:
	GSLog.warn(CHANNEL, "a transition names a state that does not exist")


## Two states sending the NPC to each other. Reported once per tick rather than swallowed, because the alternative is an NPC that vibrates between two behaviours and a server whose tick is mysteriously long.
# hot-script: hook the native machine calls this when the cap is hit, only to log it
func _warn_cap() -> void:
	GSLog.warn(CHANNEL, "a state machine hit its transition cap")


func describe() -> Dictionary:
	return {
		"state": String(_current) if _current != &"" else "-",
		"states": _states.size(),
		"transitions": transition_count,
		"thrash": thrash_count,
	}


func describe_lines(now: float = 0.0) -> PackedStringArray:
	var out := PackedStringArray()

	out.append("state        %s (%.1fs)" % [
		String(_current) if _current != &"" else "-", elapsed(now)
	])
	out.append("transitions  %d, thrash %d" % [transition_count, thrash_count])

	for id in _states:
		var state: GSNpcAiState = _states[id]
		out.append("  %s%-14s %d exits" % [
			"* " if id == _current else "  ", String(id), state.transitions.size()
		])

	return out
