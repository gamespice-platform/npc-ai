extends "gs_npc_ai_brain_tactics.gd"

## What [GSNpcAiBrain] notices each tick: target, damage, sounds and squad reports, into the conditions. Not a public class.


## Everything this NPC notices this tick, before anything decides.
## In this order, because each step reads the last: the target (senses have run), damage since the last think, what can be heard, what the squad said. Sets the conditions every guard and [GSNpcAiDecorator.Interrupt] reads.
# hot-script: hook a game may override it: gs_npc_ai senses run in Rust and call the script only when a game overrides it. Per-tick work here: WRITE IT IN RUST.
func _sense() -> void:
	GSNpcAiNative.think.sense(self)


## Hears what the world's [GSNpcAiSounds] has said since the last think.
# hot-script: hook a game may override it: gs_npc_ai senses run in Rust and call the script only when a game overrides it. Per-tick work here: WRITE IT IN RUST.
func _listen(c: GSNpcAiConditions) -> void:
	GSNpcAiNative.think.listen(self, c)


## Whether [param id] is somebody this NPC could fight: a candidate its director knows.
# hot-script: hook a game may override it: gs_npc_ai senses run in Rust and call the script only when a game overrides it. Per-tick work here: WRITE IT IN RUST.
func _is_enemy(id: StringName) -> bool:
	return GSNpcAiNative.think.is_enemy(self, id)


## Tells the squad what it sees, at most every [member report_interval].
## Only an NPC with some tactics calls out: below [constant CALLOUT_TACTICS] it fights alone, half of what makes the easy preset easy.
func _report(entry: GSNpcAiMemory.Entry, now: float) -> void:
	GSNpcAiNative.think.report(self, entry.id, entry.position, entry.velocity, now)


## Called by [GSNpcAiSquad.report] when a squadmate saw something. True when it was news.
# hot-script: hook the native NPC tick does this itself; the script is for a game that overrides or calls it. Per-tick work here: WRITE IT IN RUST.
func _squad_report(
	enemy: StringName, position: Vector3, velocity: Vector3, seen_at: float
) -> bool:
	return GSNpcAiNative.think.informed(self, enemy, position, velocity, seen_at)
