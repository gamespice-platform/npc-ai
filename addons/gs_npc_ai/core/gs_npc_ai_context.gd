class_name GSNpcAiContext
extends RefCounted

## Everything one tick of a decision needs, in one object: every node takes it, and a sixth argument would otherwise change fifteen places.
## [b]It names nothing from GameSpice NPC:[/b] [member agent] is whatever the host drives and [member brain] whatever drives it, so the tree can be lifted into anything; only [GSNpcAiBrain] mentions GameSpice NPC.

## What is being decided for. A [code]GSNpcInstance[/code] in the ordinary case.
var agent: Object = null

## What is running the decision. A [GSNpcAiBrain] in the ordinary case.
var brain: Object = null

## This agent's memory.
var blackboard: GSNpcAiBlackboard = null

## Who this agent is: reaction time, aim, aggression. Null for a character-less NPC.
## On the context, not reached through the brain, because a node two levels down a tree must not need to know which brain runs it.
var character: GSNpcAiCharacter = null

## What the NPC noticed this tick. Filled by the brain before anything runs, and read by
## guards and by [GSNpcAiDecorator.Interrupt]. Never null, so a node can ask without
## checking — a context built outside a brain simply never has anything set.
var conditions: GSNpcAiConditions = GSNpcAiConditions.new()

## Seconds in this tick.
var delta: float = 0.0

## Simulated seconds since the world began. Never a wall clock.
var now: float = 0.0

## How many ticks this context has been used for. For a node that acts every N.
var tick_index: int = 0

## Anything the game wants every node to be able to reach.
var meta: Dictionary = {}


# hot-script: rules set up once per brain. Per-tick work here: WRITE IT IN RUST.
static func make(
	p_agent: Object, p_brain: Object, p_blackboard: GSNpcAiBlackboard = null
) -> GSNpcAiContext:
	var ctx := GSNpcAiContext.new()
	ctx.agent = p_agent
	ctx.brain = p_brain
	ctx.blackboard = p_blackboard if p_blackboard != null else GSNpcAiBlackboard.new()
	return ctx


## Advances the clock. Called once per tick, before the tree runs.
# native-twin: GSSimNpcAiThink.advance
func advance(p_delta: float) -> void:
	GSNpcAiNative.think.advance(self, p_delta)


func put(key: StringName, value: Variant, lifetime: float = 0.0) -> void:
	blackboard.put(key, value, now, lifetime)


func get_value(key: StringName, fallback: Variant = null) -> Variant:
	return blackboard.get_value(key, now, fallback)


## Whether any of [param mask] is among this tick's conditions.
func has_condition(mask: int) -> bool:
	return conditions.has(mask)


## Whether this agent has had time to act on something first seen at [param seen_at]; true with no character (nobody gave it a reaction time).
func has_reacted(seen_at: float) -> bool:
	return character == null or character.has_reacted(seen_at, now)


func describe() -> Dictionary:
	return {
		"now": "%.2f" % now,
		"tick": tick_index,
		"character": String(character.id) if character != null else "",
		"blackboard": blackboard.size() if blackboard != null else 0,
	}
