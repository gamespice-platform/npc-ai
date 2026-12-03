class_name GSNpcAiCrowd
extends RefCounted

## Every live NPC of one director this tick in one spatial hash, so [method GSNpcAiBrain.separation] reads a few cells, not all N per NPC.
## Filled at the first ask after the director's [code]now()[/code] moves, from [code]all_npcs()[/code]; on the director as metadata like [GSNpcAiSounds].
## gs-sim's [code]GSSimCrowdGrid[/code] when loaded and [member native], else [GSNpcAiCrowdGrid]; both answer bit for bit alike.

const META := &"gs_npc_ai_crowd"
const NATIVE_CLASS := &"GSSimCrowdGrid"

## Cell size, metres. Two spacings of the widest crowd that asks, so a query reads at most nine cells.
const CELL := 4.0

## The process-wide switch: false keeps every crowd on the script grid. Read at each fill.
static var native: bool = true

## The grid of this tick: a [GSNpcAiCrowdGrid] or a [code]GSSimCrowdGrid[/code].
var grid: Variant = null

var _director: Node = null
var _is_native: bool = false
var _stamp: float = NAN
var _frame: int = -1
var _timed: bool = false
var _ids := PackedInt64Array()
var _at := PackedVector3Array()


## The crowd on [param director], made and attached on first ask; null when the director cannot list its NPCs.
static func of(director: Node) -> GSNpcAiCrowd:
	if director == null:
		return null
	if director.has_meta(META):
		return director.get_meta(META) as GSNpcAiCrowd
	if not director.has_method(&"all_npcs"):
		return null
	var crowd := GSNpcAiCrowd.new()
	crowd._director = director
	crowd._timed = director.has_method(&"now")
	director.set_meta(META, crowd)
	return crowd


## Whether the grid is gs-sim's.
func is_native() -> bool:
	return _is_native


## The push away from the others within [param spacing] of [param here] for the NPC [param id],
## as [method GSNpcAiSteering.separate] over everybody within two spacings. Refills first when the
## director has ticked since.
func separation(id: int, here: Vector3, spacing: float, right: Vector3) -> Vector3:
	_refresh()
	if _is_native:
		return grid.separation_of(id, here, spacing, spacing * 2.0, right)
	var script_grid := grid as GSNpcAiCrowdGrid
	return script_grid.separation(script_grid.index_of(id), here, spacing, spacing * 2.0, right)


## [method GSNpcAiBrain._spaced_direction] in one native call: seek from [param here] to [param goal] plus
## 0.6 of [method separation], flat and unit. [constant Vector3.INF] on the script grid or when [param id]
## is not in this tick's crowd, so the caller blends it in script and the script grid stays the fallback.
func spaced_direction(id: int, here: Vector3, goal: Vector3, spacing: float, forward: Vector3) -> Vector3:
	_refresh()
	if _is_native:
		return grid.spaced_direction(id, here, goal, spacing, forward)
	return Vector3.INF


func _refresh() -> void:
	if _timed:
		var now: float = _director.call(&"now")
		if now == _stamp and grid != null:
			return
		_stamp = now
	else:
		var frame := Engine.get_physics_frames()
		if frame == _frame and grid != null:
			return
		_frame = frame

	var want := native and ClassDB.class_exists(NATIVE_CLASS)
	if grid == null or want != _is_native:
		_is_native = want
		if want:
			grid = ClassDB.instantiate(NATIVE_CLASS)
			grid.setup(CELL)
		else:
			grid = GSNpcAiCrowdGrid.new(CELL)

	_ids.clear()
	_at.clear()
	var npcs: Array = _director.call(&"all_npcs")
	for entry in npcs:
		var npc := entry as GSNpcInstance
		if npc != null and npc.is_alive():
			var _n := _ids.append(npc.instance_id)
			var _p := _at.append(npc.position())

	grid.clear()
	if _is_native:
		grid.fill(_ids, _at)
		return
	var script_grid := grid as GSNpcAiCrowdGrid
	for i in _ids.size():
		var _i := script_grid.add(_ids[i], _at[i])
