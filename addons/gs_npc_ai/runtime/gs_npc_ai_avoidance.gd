class_name GSNpcAiAvoidance
extends Node

## Opt-in local avoidance for NPC crowds, via [method steer]: the navigation server's RVO where [method rvo_supported], else an own pass
## (walls are physics' job). Register with [method register_service]; NPCs in a calm scheduler tier skip it.
## The agent table and both passes are gs-sim's [code]GSSimNpcAiAvoid[/code]; without the library [method steer] returns what was asked for.

const CHANNEL := "npc.ai.avoid"

## The name the node registers under, and brains look up.
const SERVICE := &"npc_ai_avoidance"

## gs-sim's class for the agent table and both passes.
const NATIVE_CLASS := &"GSSimNpcAiAvoid"

## Drive [method advance] from this node's physics frame. Turn off to call it yourself.
@export var auto_advance: bool = true

## Every number, from [GSNpcAiAvoidanceConfig].
var config: GSNpcAiAvoidanceConfig = GSNpcAiAvoidanceConfig.new()

## Replaces the capability probe in tests; returns whether the RVO backend may be used.
var rvo_probe: Callable = Callable()

## Ticks advanced so far.
var tick: int = 0

## Counters since the start, for [method describe].
var n_steered: int:
	get:
		return _count(0)
var n_skipped: int:
	get:
		return _count(1)
var n_reused: int:
	get:
		return _count(2)
var n_scanned: int:
	get:
		return _count(3)
var n_avoided: int:
	get:
		return _count(4)
var n_pushed: int:
	get:
		return _count(5)

## Microseconds spent in the last [method advance] plus every [method steer] since it, and the worst such frame.
var used_us: int = 0
var peak_us: int = 0

var _backend: StringName = &""
var _by_key: Dictionary[Variant, Agent] = {}
var _by_handle: Dictionary[int, Agent] = {}
var _native: Object = null
var _native_tried: bool = false
var _map: RID = RID()
var _own_map: bool = false
static var _rvo_cache: int = -1


class Agent extends RefCounted:
	var key: Variant = null
	var source: Object = null
	var handle: int = 0


func _init() -> void:
	process_physics_priority = -90


func _ready() -> void:
	GSLog.info(CHANNEL, "npc ai avoidance placed", {"enabled": config.enabled, "backend": String(backend())})


func _physics_process(delta: float) -> void:
	if auto_advance:
		advance(delta)


func _exit_tree() -> void:
	_release_all()


## The avoidance node registered under [constant SERVICE], or null.
static func find() -> Object:
	return GSRegistry.get_service(SERVICE)


## Whether the navigation server can run RVO agents here (asked of the server, never of the platform name).
static func rvo_supported() -> bool:
	if _rvo_cache < 0:
		_rvo_cache = 0
		if ClassDB.class_exists(&"NavigationServer3D"):
			var m := NavigationServer3D.map_create()
			var a := NavigationServer3D.agent_create()
			if m.is_valid() and a.is_valid():
				_rvo_cache = 1
			if a.is_valid():
				NavigationServer3D.free_rid(a)
			if m.is_valid():
				NavigationServer3D.free_rid(m)
	return _rvo_cache == 1


## Registers this node so brains can find it.
func register_service() -> void:
	GSRegistry.register(SERVICE, self)


## Sets the config and picks the backend again.
func apply_config(p_config: GSNpcAiAvoidanceConfig) -> void:
	_release_all()
	config = p_config
	_backend = &""


## The backend in use, [code]&"rvo"[/code] or [code]&"separation"[/code].
func backend() -> StringName:
	if _backend == &"":
		_setup_backend()
	return _backend


## Whether the own pass can run: the separation backend and gs-sim loaded.
func is_native() -> bool:
	return backend() == &"separation" and ClassDB.class_exists(NATIVE_CLASS)


## How many agents are known.
func agent_count() -> int:
	return _by_key.size()


## Per-tick upkeep: gathers the sources' positions; gs-sim takes the velocities, forgets the agents not steered lately and loads the grid.
func advance(delta: float) -> void:
	if not config.enabled:
		return
	var t0 := Time.get_ticks_usec()
	tick += 1
	backend()
	if _setup_native():
		_native.settings(config.horizon, config.max_neighbours, config.neighbour_range, config.max_scan,
				config.min_forward, config.cell_size, config.max_tier, config.calm_interval)
		var handles := PackedInt64Array()
		var positions := PackedVector3Array()
		for a: Agent in _by_key.values():
			if is_instance_valid(a.source):
				handles.append(a.handle)
				positions.append(a.source.call(&"position"))  # perf-lint: allow dynamic_call duck-typed source, any object with position()
		var dropped: PackedInt64Array = _native.advance(tick, delta, config.forget_ticks, handles, positions)
		for handle in dropped:
			_by_key.erase(_by_handle[handle].key)
			_by_handle.erase(handle)
	used_us = Time.get_ticks_usec() - t0


## The velocity [param key]'s NPC should use instead of [param want]; [param source] has [code]position()[/code], [param tier] is its scheduler tier.
func steer(key: Variant, source: Object, want: Vector3, tier: int = 0, radius: float = -1.0) -> Vector3:
	if not config.enabled or not _setup_native():
		return want
	var t0 := Time.get_ticks_usec()
	var a: Agent = _by_key.get(key)
	if a == null:
		a = _register_agent(key, source, radius if radius > 0.0 else config.radius)
	var result: Vector3 = _native.steer(a.handle, want, tier, tick)
	used_us += Time.get_ticks_usec() - t0
	peak_us = maxi(peak_us, used_us)
	return result


## State for logs and the console.
func describe() -> Dictionary[String, Variant]:
	var stats: Dictionary[String, int] = {
		"steered": n_steered, "skipped": n_skipped, "reused": n_reused,
		"scanned": n_scanned, "avoided": n_avoided, "pushed": n_pushed,
	}
	return {
		"enabled": config.enabled, "backend": String(backend()), "native": is_native(), "agents": _by_key.size(),
		"tick": tick, "used_us": used_us, "peak_us": peak_us, "stats": stats,
	}


## [method describe] as lines.
func describe_lines() -> PackedStringArray:
	return PackedStringArray([
		"npc ai avoidance: %s, backend %s (%s), %d agents, tick %d" % [
			"on" if config.enabled else "off", backend(), "native" if is_native() else "no gs-sim", _by_key.size(), tick],
		"frame %d us, peak %d" % [used_us, peak_us],
		"steered %d, reused %d, skipped %d (calm tier), avoided %d, pushed apart %d, scanned %d" % [
			n_steered, n_reused, n_skipped, n_avoided, n_pushed, n_scanned],
	])


func _setup_backend() -> void:
	var rvo_ok: bool = bool(rvo_probe.call()) if rvo_probe.is_valid() else rvo_supported()
	var wants_rvo := config.backend == "auto" or config.backend == "rvo"
	_backend = &"rvo" if wants_rvo and rvo_ok else &"separation"
	GSLog.debug(CHANNEL, "backend chosen", {"asked": config.backend, "using": String(_backend)})


## Finds gs-sim's class once and tells it the backend; whether it is there.
func _setup_native() -> bool:
	if not _native_tried:
		_native_tried = true
		if ClassDB.class_exists(NATIVE_CLASS):
			_native = ClassDB.instantiate(NATIVE_CLASS)
			_native.settings(config.horizon, config.max_neighbours, config.neighbour_range, config.max_scan,
					config.min_forward, config.cell_size, config.max_tier, config.calm_interval)
			if backend() == &"rvo":
				_make_map()
				_native.use_rvo(_map)
		else:
			GSLog.warn(CHANNEL, "gs-sim not loaded: npcs are not steered apart", {})
	return _native != null


func _count(i: int) -> int:
	return _native.counts()[i] if _native != null else 0


func _register_agent(key: Variant, source: Object, radius: float) -> Agent:
	var a := Agent.new()
	a.key = key
	a.source = source
	a.handle = _native.add(source.call(&"position"), radius)
	_by_key[key] = a
	_by_handle[a.handle] = a
	return a


func _release_all() -> void:
	if _native != null:
		_native.clear()
	_native = null
	_native_tried = false
	_by_key.clear()
	_by_handle.clear()
	if _own_map and _map.is_valid():
		NavigationServer3D.free_rid(_map)
	_map = RID()
	_own_map = false


func _make_map() -> void:
	if is_inside_tree() and get_viewport() != null and get_viewport().world_3d != null:
		_map = get_viewport().world_3d.navigation_map
		return
	_map = NavigationServer3D.map_create()
	NavigationServer3D.map_set_active(_map, true)
	_own_map = true
