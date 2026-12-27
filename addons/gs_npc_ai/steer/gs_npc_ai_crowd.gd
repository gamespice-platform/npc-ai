class_name GSNpcAiCrowd
extends RefCounted

## Every live NPC of one director this tick in one spatial hash, so [method GSNpcAiBrain.separation] reads a few cells, not all N per NPC.
## Filled at the first ask after the director's [code]now()[/code] moves, from [code]all_npcs()[/code]; on the director as metadata like [GSNpcAiSounds].
## The grid is gs-sim's [code]GSSimCrowdGrid[/code]; without GameSpice Sim nobody pushes anybody.

const META := &"gs_npc_ai_crowd"
const NATIVE_CLASS := &"GSSimCrowdGrid"

## Cell size, metres. Two spacings of the widest crowd that asks, so a query reads at most nine cells.
const CELL := 4.0

## The [code]GSSimCrowdGrid[/code] of this tick; null without GameSpice Sim.
var grid: Variant = null

var _director: Node = null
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


## The push away from the others within [param spacing] of [param here] for the NPC [param id],
## as GameSpice Sim's [code]GSSimNpcSteer.separate[/code] over everybody within two spacings. Refills first when the
## director has ticked since.
func separation(id: int, here: Vector3, spacing: float, right: Vector3) -> Vector3:
	_refresh()
	if grid == null:
		return Vector3.ZERO
	return grid.separation_of(id, here, spacing, spacing * 2.0, right)


## [method GSNpcAiBrain._spaced_direction] in one native call: seek from [param here] to [param goal] plus
## 0.6 of [method separation], flat and unit. [constant Vector3.INF] without a grid or when [param id]
## is not in this tick's crowd, so the caller blends it itself.
func spaced_direction(id: int, here: Vector3, goal: Vector3, spacing: float, forward: Vector3) -> Vector3:
	_refresh()
	if grid == null:
		return Vector3.INF
	return grid.spaced_direction(id, here, goal, spacing, forward)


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

	if grid == null:
		if not ClassDB.class_exists(NATIVE_CLASS):
			return
		grid = ClassDB.instantiate(NATIVE_CLASS)
		grid.setup(CELL)

	_ids.clear()
	_at.clear()
	var npcs: Array = _director.call(&"all_npcs")
	for entry in npcs:
		var npc := entry as GSNpcInstance
		if npc != null and npc.is_alive():
			var _n := _ids.append(npc.instance_id)
			var _p := _at.append(npc.position())

	grid.clear()
	grid.fill(_ids, _at)
