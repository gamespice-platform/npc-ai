class_name GSNpcAiCrowd
extends RefCounted

## Every live NPC of one director this tick in one spatial hash, so [method GSNpcAiBrain.separation] reads a few cells, not all N per NPC.
## Filled at the first ask after the director's [code]now()[/code] moves, from [code]all_npcs()[/code], by gs-sim; on the director as metadata like [GSNpcAiSounds].
## The grid is gs-sim's [code]GSSimCrowdGrid[/code]; without GameSpice Sim nobody pushes anybody.

const META := &"gs_npc_ai_crowd"

## The [code]GSSimCrowdGrid[/code] of this tick; null without GameSpice Sim.
var grid: Variant = null

var _director: Node = null
var _stamp: float = NAN
var _frame: int = -1
var _timed: bool = false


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
# native-twin: GSSimNpcAiMotion.crowd_separation
# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
func separation(id: int, here: Vector3, spacing: float, right: Vector3) -> Vector3:
	return GSNpcAiNative.motion.crowd_separation(self, id, here, spacing, right)


## [method GSNpcAiBrain._spaced_direction] in one native call: seek from [param here] to [param goal] plus
## 0.6 of [method separation], flat and unit. [constant Vector3.INF] without a grid or when [param id]
## is not in this tick's crowd, so the caller blends it itself.
# native-twin: GSSimNpcAiMotion.crowd_spaced
func spaced_direction(id: int, here: Vector3, goal: Vector3, spacing: float, forward: Vector3) -> Vector3:
	return GSNpcAiNative.motion.crowd_spaced(self, id, here, goal, spacing, forward)
