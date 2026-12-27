class_name GSNpcAiAvoidance
extends Node

## Opt-in local avoidance for NPC crowds, via [method steer]: the navigation server's RVO where [method rvo_supported], else an own pass
## (walls are physics' job). Register with [method register_service]; NPCs in a calm scheduler tier skip it.
## The own pass is gs-sim's [code]GSSimNpcAiAvoid[/code]; without the library [method steer] returns what was asked for.

const CHANNEL := "npc.ai.avoid"

## The name the node registers under, and brains look up.
const SERVICE := &"npc_ai_avoidance"

## gs-sim's class for the own pass.
const NATIVE_CLASS := &"GSSimNpcAiAvoid"

## Drive [method advance] from this node's physics frame. Turn off to call it yourself.
@export var auto_advance: bool = true

## Read by nothing here; gs-game's [code]npc_native_avoid[/code] cvar row still binds it, drop both together.
static var native_avoid: bool = true

## Every number, from [GSNpcAiAvoidanceConfig].
var config: GSNpcAiAvoidanceConfig = GSNpcAiAvoidanceConfig.new()

## Replaces the capability probe in tests; returns whether the RVO backend may be used.
var rvo_probe: Callable = Callable()

## Ticks advanced so far.
var tick: int = 0

## Counters since the start, for [method describe].
var n_steered: int = 0
var n_skipped: int = 0
var n_reused: int = 0
var n_scanned: int = 0
var n_avoided: int = 0
var n_pushed: int = 0

## Microseconds spent in the last [method advance] plus every [method steer] since it, and the worst such frame.
var used_us: int = 0
var peak_us: int = 0

var _backend: StringName = &""
var _agents: Array[Agent] = []
var _by_key: Dictionary[Variant, Agent] = {}
var _px := PackedFloat32Array()
var _pz := PackedFloat32Array()
var _vx := PackedFloat32Array()
var _vz := PackedFloat32Array()
var _rr := PackedFloat32Array()
var _native: Object = null
var _native_tried: bool = false
var _native_on: bool = false
var _map: RID = RID()
var _own_map: bool = false
static var _rvo_cache: int = -1


class Agent extends RefCounted:
	var key: Variant = null
	var source: Object = null
	var pos := Vector3.ZERO
	var prev := Vector3.ZERO
	var vel := Vector3.ZERO
	var radius: float = 0.45
	var seen: int = 0
	var out_tick: int = -1000
	var out := Vector3.ZERO
	var rid: RID = RID()
	var safe := Vector3.ZERO
	var has_safe: bool = false
	var speed: float = -1.0
	var index: int = 0

	func on_safe(v: Vector3) -> void:
		safe = v
		has_safe = true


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
	return _agents.size()


## Per-tick upkeep: refreshes positions and velocities, forgets agents not steered lately, loads the grid.
func advance(delta: float) -> void:
	if not config.enabled:
		return
	var t0 := Time.get_ticks_usec()
	tick += 1
	var rvo := backend() == &"rvo"
	if rvo and not _map.is_valid():
		_make_map()
	var i := 0
	var inv := 1.0 / maxf(delta, 0.0001)
	while i < _agents.size():
		var a := _agents[i]
		if tick - a.seen > config.forget_ticks or not is_instance_valid(a.source):
			_remove_at(i)
			continue
		var p: Vector3 = a.source.call(&"position")  # perf-lint: allow dynamic_call duck-typed source, any object with position()
		a.prev = a.pos
		a.pos = p
		a.vel = (p - a.prev) * inv
		_px[i] = p.x
		_pz[i] = p.z
		_vx[i] = a.vel.x
		_vz[i] = a.vel.z
		if rvo:
			NavigationServer3D.agent_set_position(a.rid, p)
		i += 1
	if not rvo:
		_native_on = _setup_native()
		if _native_on:
			_fold_native_stats()
			_native.settings(config.horizon, config.max_neighbours, config.neighbour_range, config.max_scan,
					config.min_forward, config.cell_size)
			_native.load(_px, _pz, _vx, _vz, _rr, _agents.size())
	used_us = Time.get_ticks_usec() - t0


## The velocity [param key]'s NPC should use instead of [param want]; [param source] has [code]position()[/code], [param tier] is its scheduler tier.
func steer(key: Variant, source: Object, want: Vector3, tier: int = 0, radius: float = -1.0) -> Vector3:
	if not config.enabled:
		return want
	var t0 := Time.get_ticks_usec()
	var a: Agent = _by_key.get(key)
	if a == null:
		a = _register_agent(key, source, radius if radius > 0.0 else config.radius)
	a.seen = tick
	var result := want
	if tier > config.max_tier:
		n_skipped += 1
	elif tier > 0 and tick - a.out_tick < config.calm_interval and a.out.dot(want) > 0.0:
		n_reused += 1
		result = a.out
	else:
		n_steered += 1
		if backend() == &"rvo":
			result = _steer_rvo(a, want)
		elif _native_on:
			result = _native.steer(a.index, a.pos, a.radius, want)
		a.out = result
		a.out_tick = tick
	used_us += Time.get_ticks_usec() - t0
	peak_us = maxi(peak_us, used_us)
	return result


## State for logs and the console.
func describe() -> Dictionary[String, Variant]:
	_fold_native_stats()
	var stats: Dictionary[String, int] = {
		"steered": n_steered, "skipped": n_skipped, "reused": n_reused,
		"scanned": n_scanned, "avoided": n_avoided, "pushed": n_pushed,
	}
	return {
		"enabled": config.enabled, "backend": String(backend()), "native": is_native(), "agents": _agents.size(),
		"tick": tick, "used_us": used_us, "peak_us": peak_us, "stats": stats,
	}


## [method describe] as lines.
func describe_lines() -> PackedStringArray:
	_fold_native_stats()
	return PackedStringArray([
		"npc ai avoidance: %s, backend %s (%s), %d agents, tick %d" % [
			"on" if config.enabled else "off", backend(), "native" if is_native() else "no gs-sim", _agents.size(), tick],
		"frame %d us, peak %d" % [used_us, peak_us],
		"steered %d, reused %d, skipped %d (calm tier), avoided %d, pushed apart %d, scanned %d" % [
			n_steered, n_reused, n_skipped, n_avoided, n_pushed, n_scanned],
	])


func _setup_backend() -> void:
	var rvo_ok: bool = bool(rvo_probe.call()) if rvo_probe.is_valid() else rvo_supported()
	var wants_rvo := config.backend == "auto" or config.backend == "rvo"
	_backend = &"rvo" if wants_rvo and rvo_ok else &"separation"
	GSLog.debug(CHANNEL, "backend chosen", {"asked": config.backend, "using": String(_backend)})


## Finds gs-sim's own pass once; whether it is there.
func _setup_native() -> bool:
	if not _native_tried:
		_native_tried = true
		if ClassDB.class_exists(NATIVE_CLASS):
			_native = ClassDB.instantiate(NATIVE_CLASS)
		else:
			GSLog.warn(CHANNEL, "gs-sim not loaded: npcs are not steered apart", {})
	return _native != null


## Adds the native pass's counters since the last fold to the script's.
func _fold_native_stats() -> void:
	if _native == null:
		return
	var st: Vector3i = _native.take_stats()
	n_scanned += st.x
	n_avoided += st.y
	n_pushed += st.z


func _register_agent(key: Variant, source: Object, radius: float) -> Agent:
	var a := Agent.new()
	a.key = key
	a.source = source
	a.radius = radius
	a.pos = source.call(&"position")
	a.prev = a.pos
	a.seen = tick
	a.index = _agents.size()
	_agents.append(a)
	_by_key[key] = a
	if _px.size() < _agents.size():
		var cap := _agents.size() * 2
		_px.resize(cap)
		_pz.resize(cap)
		_vx.resize(cap)
		_vz.resize(cap)
		_rr.resize(cap)
	_px[a.index] = a.pos.x
	_pz[a.index] = a.pos.z
	_vx[a.index] = 0.0
	_vz[a.index] = 0.0
	_rr[a.index] = radius
	if backend() == &"rvo":
		_make_agent(a)
	return a


func _remove_at(i: int) -> void:
	var a := _agents[i]
	_by_key.erase(a.key)
	if a.rid.is_valid():
		NavigationServer3D.free_rid(a.rid)
	var last := _agents.size() - 1
	_agents[i] = _agents[last]
	_agents[i].index = i
	_px[i] = _px[last]
	_pz[i] = _pz[last]
	_vx[i] = _vx[last]
	_vz[i] = _vz[last]
	_rr[i] = _rr[last]
	_agents.resize(last)


func _release_all() -> void:
	for a in _agents:
		if a.rid.is_valid():
			NavigationServer3D.free_rid(a.rid)
	_agents.clear()
	_by_key.clear()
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


func _make_agent(a: Agent) -> void:
	if not _map.is_valid():
		_make_map()
	a.rid = NavigationServer3D.agent_create()
	NavigationServer3D.agent_set_map(a.rid, _map)
	NavigationServer3D.agent_set_radius(a.rid, a.radius)
	NavigationServer3D.agent_set_neighbor_distance(a.rid, config.neighbour_range)
	NavigationServer3D.agent_set_max_neighbors(a.rid, config.max_neighbours)
	NavigationServer3D.agent_set_time_horizon_agents(a.rid, config.horizon)
	NavigationServer3D.agent_set_use_3d_avoidance(a.rid, false)
	NavigationServer3D.agent_set_avoidance_enabled(a.rid, true)
	NavigationServer3D.agent_set_position(a.rid, a.pos)
	NavigationServer3D.agent_set_avoidance_callback(a.rid, a.on_safe)


func _steer_rvo(a: Agent, want: Vector3) -> Vector3:
	if not a.rid.is_valid():
		_make_agent(a)
	var s := Vector2(want.x, want.z).length()
	if absf(s - a.speed) > 0.05:
		a.speed = s
		NavigationServer3D.agent_set_max_speed(a.rid, maxf(s, 0.01))
	NavigationServer3D.agent_set_velocity(a.rid, want)
	if not a.has_safe:
		return want
	n_avoided += 1
	return Vector3(a.safe.x, want.y, a.safe.z)
