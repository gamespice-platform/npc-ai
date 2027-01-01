extends "gs_npc_ai_brain_motion.gd"

## Memory, search, squad roles, cover and danger of [GSNpcAiBrain]: what it does about what it knows. Not a public class.


## How long this NPC keeps believing it knows where somebody is. From its character.
# hot-script: hook a game may override it: gs_npc_ai/tactics.rs does this in Rust. Per-tick work here: WRITE IT IN RUST.
func memory_time() -> float:
	return character.memory_time if character != null else 5.0


## How much this NPC thinks ahead and works with others. From its character; 0.5 without.
# hot-script: hook a game may override it: gs_npc_ai/tactics.rs does this in Rust. Per-tick work here: WRITE IT IN RUST.
func tactics() -> float:
	return character.tactics if character != null else 0.5


## Where its current target (or, with none, the most recent thing it knows about) was last known to be; [constant Vector3.INF] when there is nothing.
## Infinity, not zero, because zero is the middle of the map and an NPC searching the origin reads as a pathfinding bug.
func last_known_position() -> Vector3:
	return GSNpcAiNative.tactics.last_known_position(self)


## Whether there is somewhere worth looking. The guard for a search branch.
func remembers_target() -> bool:
	return last_known_position() != Vector3.INF


## Forgets what a search would go after, and the search itself.
func forget_target_position() -> void:
	GSNpcAiNative.tactics.forget_target(self)


func _end_search() -> void:
	GSNpcAiNative.tactics.end_search(self)


## Goes to where a lost enemy probably is, then looks round. A ready-made leaf: RUNNING while walking or looking, SUCCESS once it found nothing (that enemy is then forgotten), FAILURE with nothing to look for. Between the fight and the idle branch of a reactive selector, a target perceived mid-search takes over the same tick.
## "Probably" by [method tactics]: [GSNpcAiMemory] keeps the velocity the enemy left with; tactics 0 walks to the spot they were lost, tactics 1 to where they were heading (turning two corners beats the first).
## The look-round sweeps either side of the arrival heading, longer the better its memory.
func search(ctx: GSNpcAiContext, speed: float, spacing: float = 1.6) -> GSNpcAiNode.Status:
	return GSNpcAiNative.tactics.search(self, ctx, speed, spacing)


## How long a search looks round once it arrives, from the character's memory.
func look_round_time() -> float:
	return clampf(memory_time() * 0.4, 1.0, 6.0)


## Asks the squad for one of the places attacking the current target; true when it has one. The question every attack branch asks first.
## With no squad always yes. [param capacity] defaults to [member attack_capacity] (a catalogue's `"attackers"`). Kept until the target changes, is lost, or this NPC dies.


func claim_attack_slot(capacity: int = -1) -> bool:
	return claim_role(ROLE_ATTACK, capacity if capacity >= 0 else attack_capacity)


# hot-script: hook a game may override it: gs_npc_ai/tactics.rs does this in Rust. Per-tick work here: WRITE IT IN RUST.
func holds_attack_slot() -> bool:
	return GSNpcAiNative.tactics.holds_attack(self)


func release_attack_slot() -> void:
	GSNpcAiNative.tactics.release_attack(self)


## Asks the squad for one of [param capacity] places in [param role] against the current target. With no squad, always yes. Kept until the target changes or this NPC dies.
## Roles are attack slots with names: a tree asking in order (flank if nobody is, suppress if nobody is, else attack or wait) splits a squad's work without anybody giving an order.
func claim_role(role: StringName, capacity: int) -> bool:
	return GSNpcAiNative.tactics.claim_role(self, String(role), capacity)


# hot-script: hook a game may override it: gs_npc_ai/tactics.rs does this in Rust. Per-tick work here: WRITE IT IN RUST.
func holds_role(role: StringName) -> bool:
	return GSNpcAiNative.tactics.holds_role(self, String(role))


func release_role(role: StringName) -> void:
	GSNpcAiNative.tactics.release_role(self, String(role))


# hot-script: hook a game may override it: gs_npc_ai/tactics.rs does this in Rust. Per-tick work here: WRITE IT IN RUST.
func _release_roles_on(target: StringName) -> void:
	GSNpcAiNative.tactics.release_roles_on(self, target)


## The best cover from [param threat] within [param max_distance], or [constant Vector3.INF].
## From the navigation data GameSpice NPC's generator marked (a cover spot records which way its wall is, so no raycast), scored by cover against distance. Claimed in the squad, one NPC per spot: otherwise two pick the same and the second stands in the open.
func find_cover(threat: Vector3, max_distance: float = 15.0) -> Vector3:
	return GSNpcAiNative.tactics.find_cover(self, threat, max_distance)


## Goes to cover from [param threat] — the target, or the freshest thing remembered, when
## omitted. SUCCESS once there, RUNNING on the way, FAILURE with no cover to go to.
# hot-script: hook the native NPC tick does this itself; the script is for a game that overrides or calls it. Per-tick work here: WRITE IT IN RUST.
func take_cover(
	ctx: GSNpcAiContext, speed: float, threat: Vector3 = Vector3.INF
) -> GSNpcAiNode.Status:
	return GSNpcAiNative.tactics.take_cover(self, ctx, speed, threat)


func _nav_data() -> GSNpcNavData:
	if director == null:
		return null

	var graph: Variant = director.get(&"nav")

	if graph is GSNpcNavGraph:
		return (graph as GSNpcNavGraph).data

	return null


## Whether a danger it heard is still live.
# hot-script: hook a game may override it: gs_npc_ai/tactics.rs does this in Rust. Per-tick work here: WRITE IT IN RUST.
func in_danger() -> bool:
	return _danger_until >= _world_now()


## Where the live danger is, or [constant Vector3.INF].
func danger_position() -> Vector3:
	return _danger_at if in_danger() else Vector3.INF
