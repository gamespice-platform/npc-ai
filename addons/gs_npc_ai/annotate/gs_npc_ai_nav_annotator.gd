class_name GSNpcAiNavAnnotator
extends "gs_npc_ai_nav_annotator_islands.gd"

## Works out a map's [GSNpcAiNavAnnotations] from a baked [NavigationMesh] and its colliders: links (drop, jump up, jump across), cover and hiding spots, chokepoints.
## [b]Why rays and not the engine's off-mesh links:[/b] the engine bakes none, and where one belongs is geometric, so rays against the colliders work on any map with no editor step. It is a [GSJob] stepped in slices (physics queries only on the main thread), deterministic for a given mesh, settings and [member random_seed].
## Subclass or assign: [member los_fn], [method _keep_link], [method _hide_score], [method declare] (ladders, teleports). Usage: docs/navigation-annotations.md.

func _init(mesh: NavigationMesh = null, world: World3D = null) -> void:
	_mesh = mesh
	_world = world
	name = "nav annotations"


## Physics queries are main-thread only.
func is_thread_safe() -> bool:
	return false


## Adds a link the geometry cannot show (a ladder, a teleport, a ride edge), kept in the
## result whatever the measurement finds. Call before the job runs or after it finished.
func declare(from: Vector3, to: Vector3, kind: int, cost: float = 1.0) -> void:
	var link := {"from": from, "to": to, "kind": kind, "cost": cost}
	_declared.append(link)
	if _phase == Phase.DONE:
		annotations.links.append(link)


func _setup() -> void:
	_started_us = Time.get_ticks_usec()
	_phase_started_us = _started_us
	_rng = GSRandomStream.new(random_seed, &"nav_annotate")
	annotations = GSNpcAiNavAnnotations.new()
	_rays = 0
	_query = null
	_link_cells = {}
	_link_cells_done = 0


func _progress() -> float:
	return float(_phase) / float(Phase.DONE)


func _step() -> bool:
	if _mesh == null or _mesh.get_polygon_count() == 0:
		_finish(GSResult.fail(GSError.CODE_INVALID, "nothing to annotate: the mesh is empty"))
		return false
	if _world == null or _world.direct_space_state == null:
		_finish(GSResult.fail(GSError.CODE_STATE, "nothing to measure against: no physics space"))
		return false

	var began := Time.get_ticks_usec()
	_step_began_us = began
	var ran := _phase
	match _phase:
		Phase.POLYGONS:
			_step_polygons()
		Phase.EDGES:
			_step_edges()
		Phase.BORDER:
			_step_border()
		Phase.ISLANDS:
			_step_islands()
		Phase.WATCHERS:
			_step_watchers()
		Phase.SPOTS:
			_step_spots()
		Phase.PICK:
			_step_pick()
		Phase.ROUTES:
			_step_routes()
		Phase.CHOKEPOINTS:
			_step_chokepoints()
		Phase.FINISH:
			_step_finish()
	var took := (Time.get_ticks_usec() - began) / 1000.0
	if took > _slowest_ms:
		_slowest_ms = took
		_slowest_phase = Phase.keys()[ran].to_lower()
	if _phase == Phase.DONE:
		_complete()
		return false
	return true


## The last phase, in pieces: hashing the mesh for the key (the dearest, it is every polygon),
## then counting the links that join islands. [method _complete] only assembles.
func _step_finish() -> void:
	GSSimNpcAiAnnotator.finish_slice(self)


func _complete() -> void:
	GSSimNpcAiAnnotator.complete(self)


func _step_polygons() -> void:
	GSSimNpcAiAnnotator.polygons(self)


func _step_edges() -> void:
	GSSimNpcAiAnnotator.edges(self)


func _step_border() -> void:
	GSSimNpcAiAnnotator.border(self)


## A game may override this to keep every link or to reject one kind.
func _keep_link(from: Vector3, to: Vector3, _kind: int) -> bool:
	return GSSimNpcAiAnnotator.keep_link(self, from, to)


func _step_watchers() -> void:
	GSSimNpcAiAnnotator.watchers(self)


func _step_spots() -> void:
	GSSimNpcAiAnnotator.spots(self)


func _hide_score(spot: Dictionary) -> float:
	return (1.0 - float(spot["exposure"])) * 2.0 + float(spot["enclosure"]) * 1.5


func _step_pick() -> void:
	GSSimNpcAiAnnotator.pick(self)


func _step_routes() -> void:
	GSSimNpcAiAnnotator.routes(self)


func _step_chokepoints() -> void:
	GSSimNpcAiAnnotator.chokes(self)


func describe() -> Dictionary:
	return {
		"phase": Phase.keys()[_phase].to_lower(),
		"polygons": _mesh.get_polygon_count() if _mesh != null else 0,
		"samples": _samples.size(),
		"links": annotations.links.size(),
		"spots": annotations.spots.size(),
		"key": cache_key().left(12) if _mesh != null else "",
	}


func describe_lines() -> PackedStringArray:
	var d := describe()
	return PackedStringArray(["nav annotator %s: %d polygons, %d outline samples, %d links, %d spots" % [
		d["phase"], d["polygons"], d["samples"], d["links"], d["spots"]]])
