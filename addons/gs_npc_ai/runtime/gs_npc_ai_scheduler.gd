class_name GSNpcAiScheduler
extends Node

## Opt-in level-of-detail time-slicer for NPC brains: a brain asks [method admit] before each think.
## Tier comes from distance to the nearest player, visibility and target; phases come from the NPC seed.
## [method advance] must run before the brains it gates; slots, grants, budget and tiers are gs-sim's; without the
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
var _slots: Array[Slot] = []
var _by_id: Dictionary = {}
var _by_npc: Dictionary = {}
var _paths_used: int = 0
var _serial: int = 0
var _los_cache: Dictionary = {}
var _path_cache: Dictionary = {}
var _players: Array = []
var _player_buf: Array = []
var _group_players: Callable = _positions_from_group
var _players_tick: int = -1
var _active_from: float = 0.0
var _was_enabled: bool = false

## gs-sim's gate, its slots parallel to [member _slots]; null without the library.
var _walk: Object = null
var _points := PackedVector3Array()

## The brains being retiered and what [member _walk] tiers them by, parallel.
var _due: Array[Slot] = []
var _due_index := PackedInt32Array()
var _due_at := PackedVector3Array()
var _due_flags := PackedByteArray()


class Slot extends RefCounted:
	var brain: Object = null
	var npc: Object = null
	var tier: int = -1
	## Granted a think it has not asked for yet.
	var go: bool = false
	var has_alive: bool = false
	var alert_until: int = -1
	var index: int = 0
	var thinks: int = 0


func _init() -> void:
	process_physics_priority = -100
	if ClassDB.class_exists(NATIVE_CLASS):
		_walk = ClassDB.instantiate(NATIVE_CLASS)
		_walk.set_est_cost(100.0)


func _ready() -> void:
	GSLog.info(CHANNEL, "npc ai scheduler placed", {
		"enabled": config.enabled, "budget_ms": config.budget_ms,
	})


func _physics_process(delta: float) -> void:
	if auto_advance:
		advance(delta)


## The scheduler registered under [constant SERVICE], or null.
static func find() -> Object:
	return GSRegistry.get_service(SERVICE)


## Registers this scheduler so brains can find it.
func register_service() -> void:
	GSRegistry.register(SERVICE, self)


## Sets the config, taking the cost estimate from it.
func apply_config(p_config: GSNpcAiSchedulerConfig) -> void:
	config = p_config
	if _walk != null:
		_walk.set_est_cost(config.initial_cost_us)


## Starts gating [param brain]; its [code]npc[/code] gives position, seed and target.
func register(brain: Object) -> void:
	var id := brain.get_instance_id()
	if _by_id.has(id):
		return

	var slot := Slot.new()
	slot.brain = brain
	slot.npc = brain.get(&"npc")
	slot.has_alive = slot.npc != null and slot.npc.has_method(&"is_alive")
	_serial += 1
	var seed_value := 0
	if slot.npc != null:
		seed_value = int(slot.npc.get(&"seed"))
	if seed_value <= 0:
		seed_value = _serial
	var h := seed_value * 0x1E3779B97F4A7C15
	h = (h ^ (h >> 32)) * 0x3F58476D1CE4E5B9
	if _players_tick != tick:
		_refresh_players()
	slot.index = _slots.size()
	_slots.append(slot)
	if _walk != null:
		_walk.add((h ^ (h >> 29)) & 0x7FFFFFFFFFFF, _time)
	_by_id[id] = slot
	if slot.npc != null:
		_by_npc[slot.npc.get_instance_id()] = slot
	_retier_now(slot)


## Stops gating [param brain].
func unregister(brain: Object) -> void:
	var id := brain.get_instance_id()
	var slot: Slot = _by_id.get(id)
	if slot == null:
		return
	_by_id.erase(id)
	if slot.npc != null:
		_by_npc.erase(slot.npc.get_instance_id())
	if _walk != null:
		_walk.remove(slot.index)
	var last := _slots.pop_back() as Slot
	if last != slot:
		_slots[slot.index] = last
		last.index = slot.index


## Call once per frame before any brain thinks: moves the clock, retiers some brains, picks who thinks now.
func advance(delta: float) -> void:
	tick += 1
	_time += delta
	peak_used_us = maxi(peak_used_us, used_us)
	used_us = 0
	admitted = 0
	_paths_used = 0

	if tick % 120 == 0:
		_prune_caches()

	if _walk != null:
		_walk.begin()

	if not config.enabled:
		_was_enabled = false
		if _walk != null:
			_walk.forget_owed()
		for slot in _slots:
			slot.go = false
		return

	if not _was_enabled:
		# Time that passed while off is not owed to anyone.
		_was_enabled = true
		_active_from = _time - delta

	_refresh_players()
	if _walk == null:
		return

	for at: int in _walk.due_retier(tick, config.retier_interval):
		_retier(_slots[at])
	_retier_gathered()

	# First how many were skipped, then the slots that may think if their NPC is alive.
	var due: PackedInt32Array = _walk.candidates(tick)
	stats["skipped"] += due[0]
	var alive := PackedByteArray()
	alive.resize(due.size() - 1)
	for k in range(1, due.size()):
		alive[k - 1] = 1 if _thinks(_slots[due[k]]) else 0
	var granted: PackedInt32Array = _walk.grant(alive, config.budget_ms * 1000.0)
	stats["deferred"] += granted[0]
	for k in range(1, granted.size()):
		_slots[granted[k]].go = true


## The delta [param brain] should think with this tick, or -1.0 to skip it. Pass its own delta; call [method finish] after.
func admit(brain: Object, delta: float) -> float:
	if not config.enabled:
		return delta

	var slot: Slot = _by_id.get(brain.get_instance_id())
	if slot == null:
		return delta
	if not slot.go:
		return -1.0

	slot.go = false
	var dt: float = _walk.admit(
		slot.index, _time, _active_from, config.max_catchup_s, config.budget_ms * 1000.0, _now_us())
	if dt < 0.0:
		if dt < -1.5:
			stats["deferred"] += 1
		return -1.0
	admitted += 1
	return dt if dt > 0.0 else delta


## Ends a think that [method admit] allowed, charging its time to the frame.
func finish(brain: Object) -> void:
	if not config.enabled or _walk == null:
		return

	var slot: Slot = _by_id.get(brain.get_instance_id())
	if slot == null:
		return

	var total: int = _walk.finish(slot.index, _now_us())
	if total < 0:
		return
	used_us = total
	stats["thinks"] += 1
	slot.thinks += 1
	if float(used_us) > config.budget_ms * 1000.0:
		stats["overruns"] += 1


## Retiers [param brain] now and lets it think this tick: it was hurt or found a target and must not wait for a sweep.
func wake(brain: Object) -> void:
	if not config.enabled:
		return
	var slot: Slot = _by_id.get(brain.get_instance_id())
	if slot == null:
		return
	if _players_tick != tick:
		_refresh_players()
	slot.alert_until = tick + config.alert_ticks
	_retier_now(slot)
	if _walk != null and _walk.wake(slot.index):
		slot.go = true


## Wakes the brain of [param npc] when [param target] is not empty. Connect a spawner's `target_changed` to this.
func notice_target(npc: Object, target: StringName) -> void:
	var slot: Slot = _by_npc.get(npc.get_instance_id()) if npc != null else null
	if slot != null and target != &"":
		wake(slot.brain)


## The tier [param brain] is in, 0 to [constant TIERS] - 1; 0 when it is not registered.
func tier_of(brain: Object) -> int:
	var slot: Slot = _by_id.get(brain.get_instance_id())
	return slot.tier if slot != null else 0


## How many times [param brain] has been allowed to think since it registered.
func thinks_of(brain: Object) -> int:
	var slot: Slot = _by_id.get(brain.get_instance_id())
	return slot.thinks if slot != null else 0


## How many registered brains are in each tier.
func tier_counts() -> PackedInt32Array:
	var out := PackedInt32Array([0, 0, 0, 0])
	for slot in _slots:
		out[slot.tier] += 1
	return out


## Whether [param brain] may test line of sight at all this tick.
func los_allowed(brain: Object) -> bool:
	if not config.enabled:
		return true
	return tier_of(brain) <= config.los_max_tier


## A line-of-sight answer for [param key], reused for a few ticks; [param compute] takes no arguments, returns bool.
func cached_los(brain: Object, key: Variant, compute: Callable) -> bool:
	if not config.enabled:
		return compute.call()

	if not los_allowed(brain):
		stats["los_blocked"] += 1
		return false

	var hit: Array = _los_cache.get(key, [])
	if not hit.is_empty() and hit[0] > tick:
		stats["cache_hits"] += 1
		return hit[1]

	var value: bool = compute.call()
	_los_cache[key] = [tick + config.los_cache_ticks, value]
	stats["los_hits"] += 1
	return value


## A path for [param key], reused for a few ticks; null when this frame's path requests are used up and none is cached.
func cached_path(key: Variant, compute: Callable) -> Variant:
	if not config.enabled:
		return compute.call()

	var hit: Array = _path_cache.get(key, [])
	path_denied = false
	if not hit.is_empty() and hit[0] > tick:
		stats["cache_hits"] += 1
		return hit[1]
	if _paths_used >= config.max_paths_per_frame:
		stats["paths_denied"] += 1
		path_denied = hit.is_empty()
		return hit[1] if not hit.is_empty() else null

	_paths_used += 1
	stats["paths_granted"] += 1
	var value: Variant = compute.call()
	_path_cache[key] = [tick + config.path_cache_ticks, value]
	return value


## Spends one of this frame's path computations; false when they are used up. For a caller that keeps its own cache.
func take_path_slot() -> bool:
	if not config.enabled:
		return true
	if _paths_used >= config.max_paths_per_frame:
		stats["paths_denied"] += 1
		return false
	_paths_used += 1
	stats["paths_granted"] += 1
	return true


## State for logs and the console.
func describe() -> Dictionary:
	return {
		"enabled": config.enabled, "brains": _slots.size(), "tick": tick,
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


func _thinks(slot: Slot) -> bool:
	if not is_instance_valid(slot.brain):
		return false
	if slot.has_alive and (not is_instance_valid(slot.npc) or not slot.npc.call(&"is_alive")):
		return false
	return true


func _now_us() -> int:
	if clock.is_valid():
		return int(clock.call())
	return Time.get_ticks_usec()


func _refresh_players() -> void:
	_players = _read_players()
	_players_tick = tick
	if _walk != null:
		_points = PackedVector3Array(_players)


func _read_players() -> Array:
	if players_source.is_valid():
		return players_source.call()
	return _group_players.call()


## Player positions from the group; a Callable so the once-per-tick scan is not a per-frame call.
func _positions_from_group() -> Array:
	_player_buf.clear()
	if is_inside_tree():
		for node in get_tree().get_nodes_in_group(config.player_group):
			if node is Node3D:
				_player_buf.append((node as Node3D).global_position)
	return _player_buf


## Retiers one brain at once: a registration or a wake.
func _retier_now(slot: Slot) -> void:
	_retier(slot)
	_retier_gathered()


## Adds the slot to the batch: its NPC's position and target, and whether any player sees it.
func _retier(slot: Slot) -> void:
	var at := Vector3.ZERO
	if slot.npc != null:
		at = slot.npc.call(&"position")

	var flags := 0
	if tick < slot.alert_until or (slot.npc != null and slot.npc.call(&"has_target")):
		flags |= 1
	if not _players.is_empty() and config.unseen_penalty > 0 and visibility_source.is_valid() \
			and not visibility_source.call(at):
		flags |= 2

	_due.append(slot)
	_due_index.append(slot.index)
	_due_at.append(at)
	_due_flags.append(flags)


## Tiers the batch in one call, writing each tier and interval back.
func _retier_gathered() -> void:
	if _due.is_empty():
		return
	var tiers := PackedInt32Array()
	if _walk != null:
		_walk.set_bands(config.full_range, config.mid_range, config.far_range, config.hysteresis,
			config.unseen_penalty, config.engaged_max_tier, config.idle_tier,
			config.tier1_interval, config.tier2_interval, config.tier3_interval)
		tiers = _walk.retier(_points, _due_index, _due_at, _due_flags)
	for i in _due.size():
		_due[i].tier = tiers[i] if not tiers.is_empty() else config.idle_tier
	_due.clear()
	_due_index.clear()
	_due_at.clear()
	_due_flags.clear()


func _prune_caches() -> void:
	for cache in [_los_cache, _path_cache]:
		for key in cache.keys():
			if cache[key][0] + 120 < tick:
				cache.erase(key)
