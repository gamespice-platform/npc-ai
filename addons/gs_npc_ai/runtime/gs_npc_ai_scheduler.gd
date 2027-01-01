class_name GSNpcAiScheduler
extends Node

## Opt-in level-of-detail time-slicer for NPC brains: a brain asks [method admit] before each think.
## Tier comes from distance to the nearest player, visibility and target; phases come from the NPC seed.
## [method advance] must run before the brains it gates; the slots, the grants,
## the budget, the tiers and the caches are gs-sim's, which reads each NPC itself; without the
## library no brain is granted a think while enabled.

const CHANNEL := "npc.ai.sched"

## The name the scheduler registers under, and brains look up.
const SERVICE := &"npc_ai_scheduler"

## The number of tiers, 0 (full rate) to this minus one (asleep).
const TIERS := 4

const NATIVE_CLASS := &"GSSimNpcAiSched"

## Drive [method advance] from this node's physics frame. Turn off to call it yourself.
@export var auto_advance: bool = true

## Every number, from [GSNpcAiSchedulerConfig].
var config: GSNpcAiSchedulerConfig = GSNpcAiSchedulerConfig.new()

## Returns the players' positions as an Array of Vector3. Empty means the [member GSNpcAiSchedulerConfig.player_group].
var players_source: Callable = Callable()

## Called with a position, returns whether any player can see it. Unset means everything counts as seen.
var visibility_source: Callable = Callable()

## Returns microseconds. Replaced in tests with a fake clock.
var clock: Callable = Callable()

## Ticks advanced so far.
var tick: int = 0

## Frame totals since the start, for [method describe].
var stats := {
	"thinks": 0, "skipped": 0, "deferred": 0, "overruns": 0,
	"paths_granted": 0, "paths_denied": 0, "los_hits": 0, "los_blocked": 0, "cache_hits": 0,
}

## True when the last [method cached_path] call was refused for want of allowance and had nothing cached.
var path_denied: bool = false

## The most microseconds any one frame's admitted brains spent.
var peak_used_us: int = 0

## Microseconds spent by the brains admitted this frame, and how many they were.
var used_us: int = 0
var admitted: int = 0

var _time: float = 0.0

## gs-sim's gate: it reads the config, the sources and the clock off this node and writes the counters back.
var _walk: Object = null


func _init() -> void:
	process_physics_priority = -100
	if ClassDB.class_exists(NATIVE_CLASS):
		_walk = ClassDB.instantiate(NATIVE_CLASS)
		_walk.bind_owner(self)
		_walk.set_est_cost(100.0)


func _ready() -> void:
	add_child(GSSimNpcAiClock.scheduler(self))
	GSLog.info(CHANNEL, "npc ai scheduler placed", {
		"enabled": config.enabled, "budget_ms": config.budget_ms,
	})


## The scheduler registered under [constant SERVICE], or null.
# hot-script: hook a game may override it: one native call. Per-tick work here: WRITE IT IN RUST.
static func find() -> Object:
	return GSRegistry.get_service(SERVICE)


## Registers this scheduler so brains can find it.
func register_service() -> void:
	GSRegistry.register(SERVICE, self)


## Sets the config, taking the cost estimate from it.
# native-twin: GSSimNpcAiScheduler.set_est_cost
func apply_config(p_config: GSNpcAiSchedulerConfig) -> void:
	config = p_config
	if _walk != null:
		_walk.set_est_cost(config.initial_cost_us)


## Starts gating [param brain]; its [code]npc[/code] gives position, seed and target.
func register(brain: Object) -> void:
	if _walk != null:
		_walk.register(brain)


## Stops gating [param brain].
func unregister(brain: Object) -> void:
	if _walk != null:
		_walk.unregister(brain)


## Call once per frame before any brain thinks: moves the clock, retiers some brains, picks who thinks now.
func advance(delta: float) -> void:
	if _walk != null:
		_walk.advance(delta)  # perf-lint: allow dynamic_call one native call


## The delta [param brain] should think with this tick, or -1.0 to skip it. Pass its own delta; call [method finish] after.
func admit(brain: Object, delta: float) -> float:
	if not config.enabled:
		return delta
	return _walk.admit(brain, delta) if _walk != null else -1.0  # perf-lint: allow dynamic_call one native call


## Ends a think that [method admit] allowed, charging its time to the frame.
func finish(brain: Object) -> void:
	if config.enabled and _walk != null:
		_walk.finish(brain)  # perf-lint: allow dynamic_call one native call


## Retiers [param brain] now and lets it think this tick: it was hurt or found a target and must not wait for a sweep.
func wake(brain: Object) -> void:
	if config.enabled and _walk != null:
		_walk.wake(brain)


## Wakes the brain of [param npc] when [param target] is not empty. Connect a spawner's `target_changed` to this.
func notice_target(npc: Object, target: StringName) -> void:
	if config.enabled and _walk != null and npc != null and target != &"":
		_walk.wake_npc(npc)


## The tier [param brain] is in, 0 to [constant TIERS] - 1; 0 when it is not registered.
func tier_of(brain: Object) -> int:
	return _walk.tier_of(brain) if _walk != null else 0  # perf-lint: allow dynamic_call one native call


## How many times [param brain] has been allowed to think since it registered.
func thinks_of(brain: Object) -> int:
	return _walk.thinks_of(brain) if _walk != null else 0


## How many registered brains are in each tier.
func tier_counts() -> PackedInt32Array:
	return _walk.tier_counts() if _walk != null else PackedInt32Array([0, 0, 0, 0])


## Whether [param brain] may test line of sight at all this tick.
func los_allowed(brain: Object) -> bool:
	return not config.enabled or tier_of(brain) <= config.los_max_tier


## A line-of-sight answer for [param key], reused for a few ticks; [param compute] takes no arguments, returns bool.
func cached_los(brain: Object, key: Variant, compute: Callable) -> bool:
	if not config.enabled or _walk == null:
		return compute.call()
	return _walk.cached_los(brain, key, compute)  # perf-lint: allow dynamic_call one native call


## A path for [param key], reused for a few ticks; null when this frame's path requests are used up and none is cached.
func cached_path(key: Variant, compute: Callable) -> Variant:
	if not config.enabled or _walk == null:
		return compute.call()
	return _walk.cached_path(key, compute)  # perf-lint: allow dynamic_call one native call


## Spends one of this frame's path computations; false when they are used up. For a caller that keeps its own cache.
func take_path_slot() -> bool:
	return not config.enabled or _walk == null or _walk.take_path_slot()  # perf-lint: allow dynamic_call one native call


## State for logs and the console.
func describe() -> Dictionary:
	return {
		"enabled": config.enabled, "brains": int(_walk.brain_count()) if _walk != null else 0, "tick": tick,
		"tiers": Array(tier_counts()), "budget_ms": config.budget_ms,
		"used_us": used_us, "peak_used_us": peak_used_us,
		"est_cost_us": snappedf(float(_walk.est_cost()), 0.1) if _walk != null else 0.0,
		"owed": int(_walk.owed()) if _walk != null else 0, "stats": stats.duplicate(),
	}


## [method describe] as lines.
func describe_lines() -> PackedStringArray:
	var out := PackedStringArray()
	var d := describe()
	out.append("npc ai scheduler: %s, %d brains, tick %d" % [
		"on" if d["enabled"] else "off", d["brains"], d["tick"]])
	out.append("tiers %s, owed %d" % [str(d["tiers"]), d["owed"]])
	out.append("frame %d us of %d, peak %d, one think about %s us" % [
		d["used_us"], int(config.budget_ms * 1000.0), d["peak_used_us"], d["est_cost_us"]])
	out.append("thinks %d, skipped %d, deferred %d, overruns %d" % [
		stats["thinks"], stats["skipped"], stats["deferred"], stats["overruns"]])
	out.append("paths %d granted / %d denied, los %d tested / %d blocked, cache hits %d" % [
		stats["paths_granted"], stats["paths_denied"], stats["los_hits"], stats["los_blocked"], stats["cache_hits"]])
	return out
