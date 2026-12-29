class_name GSNpcAiUtility
extends RefCounted

## Scores candidate actions from response curves and picks one, holding it against flapping. Costs only when asked.

const CHANNEL := "npc.ai.utility"

## One for every NPC: it keeps nothing.
static var _scorer: RefCounted = null

## One input scored through a curve. [member weight] 1 counts fully, 0 ignores it.
class Consideration:
	extends RefCounted
	var key: StringName
	var curve: GSNpcAiCurve
	var weight: float = 1.0


## A candidate action: its considerations multiply (with the usual compensation for how many there are).
class Action:
	extends RefCounted
	var id: StringName
	var weight: float = 1.0
	var considerations: Array[Consideration] = []

	## Adds an input scored through [param curve]; returns self to chain.
	func consider(key: StringName, curve: GSNpcAiCurve, p_weight: float = 1.0) -> Action:
		var c := Consideration.new()
		c.key = key
		c.curve = curve
		c.weight = clampf(p_weight, 0.0, 1.0)
		considerations.append(c)
		return self


var config: GSNpcAiUtilityConfig = GSNpcAiUtilityConfig.new()
var personality: GSNpcAiPersonality = null
## Seeds the personality's wobble; the NPC's seed.
var npc_seed: int = 0
## `func(key: StringName) -> float`: the raw reading of a consideration. Called once per key per evaluation, and only for keys an action uses.
var inputs: Callable = Callable()

var actions: Array[Action] = []
## The action held now, or an empty name.
var current: StringName = &""
## Scores of the last evaluation, action id to score.
var last_scores: Dictionary = {}
## Full evaluations, cached answers, and considerations scored: the cost, for a tier test or a perf gate.
var evaluations: int = 0
var cache_hits: int = 0
var considerations_scored: int = 0

var _since: float = -INF
var _evaluated_at: float = -INF


## Adds a candidate action and returns it to hang considerations on. Order is the final tie-break.
func add_action(id: StringName, weight: float = 1.0) -> Action:
	var a := Action.new()
	a.id = id
	a.weight = weight
	actions.append(a)
	return a


## The action to run now. Re-scores only when [param now] is past the cache window; otherwise answers the held one.
func choose(now: float, p_inputs: Callable = Callable()) -> StringName:
	var scorer := native()
	if scorer == null:
		return current
	var was := current
	scorer.choose(self, now, p_inputs)  # perf-lint: allow dynamic_call every action scored in one call
	if current != was:
		GSLog.debug(CHANNEL, "action changed", {"from": String(was), "to": String(current)})
	return current


## gs-sim's scorer, or null without the library.
# hot-script: hook lazy factory for the native scorer
static func native() -> RefCounted:
	if _scorer == null:
		_scorer = GSNativeHooks.make(&"GSSimNpcAiUtility", "no utility action is chosen")
	return _scorer


## Forgets the held action and the cache, so the next choose starts clean.
func reset() -> void:
	current = &""
	_since = -INF
	_evaluated_at = -INF
	last_scores.clear()


func describe() -> Dictionary:
	return {
		"current": String(current),
		"personality": String(personality.id) if personality != null else "-",
		"actions": actions.size(),
		"evaluations": evaluations,
		"cache_hits": cache_hits,
		"considerations_scored": considerations_scored,
	}


func describe_lines() -> PackedStringArray:
	var out := PackedStringArray()
	out.append("utility: %s (personality %s)" % [current, personality.id if personality != null else "-"])
	for k in last_scores:
		out.append("  %s %.3f" % [k, last_scores[k]])
	return out
