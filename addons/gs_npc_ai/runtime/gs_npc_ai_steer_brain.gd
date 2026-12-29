class_name GSNpcAiSteerBrain
extends "gs_npc_ai_brain.gd"

## A [GSNpcAiBrain] for a crowd that needs steering and no tree: seeks its target (wanders without one) and keeps its spacing.
## Runs in GameSpice Sim. Extended by path, like every brain. Set `speed`, `spacing` and `wander_jitter` in the definition's meta.

var _ticks: int = 0
var _wander_angle: float = 0.0


# native-twin: GSSimNpcAiSteerBrain.run
func _npc_think(delta: float) -> void:
	GSNpcAiNative.steer.run(self, delta)
