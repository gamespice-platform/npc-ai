extends "gs_npc_ai_brain_state.gd"

## Steering, pathing and the scheduler hookup of [GSNpcAiBrain]: how the NPC moves. Not a public class: extend [GSNpcAiBrain] (by path), never this.


## The scheduler on the registry, or null.
# hot-script: hook a game may override it: gs_npc_ai/motion.rs does this in Rust and calls the script only when a game overrides it. Per-tick work here: WRITE IT IN RUST.
func _find_scheduler() -> GSNpcAiScheduler:
	var found: Object = GSNpcAiScheduler.find()
	return found as GSNpcAiScheduler if found != null and is_instance_valid(found) else null


## Where the brain looks for the world's shared nodes; asked only while it has none.
# hot-script: hook the native motion code asks a brain for this; a game may override it
func _find_avoider() -> GSNpcAiAvoidance:
	return GSNpcAiAvoidance.find() as GSNpcAiAvoidance


# hot-script: hook the native motion code asks a brain for this; a game may override it
func _find_sounds() -> GSNpcAiSounds:
	return GSNpcAiSounds.of(director)


# hot-script: hook the native motion code asks a brain for this; a game may override it
func _find_heatmap() -> GSNpcAiHeatmap:
	return GSNpcAiHeatmap.of(director)


# hot-script: rules checked once per match or owner: what the script overrides. Per-tick work here: WRITE IT IN RUST.
func _join_scheduler() -> void:
	scheduler.register(self)
	if director != null and director.has_signal(&"target_changed"):
		var receiver := Callable(scheduler._walk, &"notice_target") if scheduler._walk != null else scheduler.notice_target  # perf-lint: allow dynamic_call wired once per brain, when it joins the scheduler
		if not director.is_connected(&"target_changed", receiver):
			director.connect(&"target_changed", receiver)


## The live scheduler or null: a freed one is dropped, and one registered after this brain was bound is found within a second.
# hot-script: hook a game may override it: gs_npc_ai/motion.rs does this in Rust and calls the script only when a game overrides it. Per-tick work here: WRITE IT IN RUST.
func _sched() -> GSNpcAiScheduler:
	return GSNpcAiNative.think.scheduler(self)


## Records where this think steered, so a throttled tick can keep walking there.
# hot-script: hook a game may override it: gs_npc_ai/motion.rs does this in Rust and calls the script only when a game overrides it. Per-tick work here: WRITE IT IN RUST.
func steer_toward(to: Vector3, speed: float, delta: float) -> void:
	GSNpcAiNative.motion.steer_toward(self, to, speed, delta)


## [method GSNpcBrain.steer_along_path] that remembers the destination and asks the scheduler for the path.
func steer_along_path(to: Vector3, speed: float, delta: float) -> void:
	GSNpcAiNative.motion.steer_along_path(self, to, speed, delta)


## One throttled tick: keep walking the last target. A reached waypoint asks for the next one through the path cache.
# hot-script: hook a game may override it: gs_npc_ai/motion.rs does this in Rust and calls the script only when a game overrides it. Per-tick work here: WRITE IT IN RUST.
func _cruise(delta: float) -> void:
	GSNpcAiNative.motion.cruise(self, delta)


## The next point on the way to [param to] from the director's path, or INF. Sets [member _path_denied] when the scheduler refused to compute one.
## Calmer tiers reuse a path while the destination drifts less than `path_reuse_m`; allocation-free.
# hot-script: hook a game may override it: gs_npc_ai/motion.rs does this in Rust and calls the script only when a game overrides it. Per-tick work here: WRITE IT IN RUST.
func _path_goal(to: Vector3) -> Vector3:
	return GSNpcAiNative.motion.path_goal(self, to)


## [code]path_toward[/code] through the opt-in reuse of [member path_reuse_thoughts]; with it 0 exactly the call.
# hot-script: hook a game may override it: gs_npc_ai/motion.rs does this in Rust and calls the script only when a game overrides it. Per-tick work here: WRITE IT IN RUST.
func _asked_goal(to: Vector3) -> Vector3:
	return GSNpcAiNative.motion.asked_goal(self, to)


func _as_goal(found: Variant) -> Vector3:
	if found is Vector3:
		_waypoint = found
		return found
	return Vector3.INF


## Where to steer for [param to]: the path's next point, the target itself when there is no path, the last waypoint
## when the scheduler refused a path this frame (a straight line would cut through walls), or INF to wait.
# hot-script: hook asked only for a brain that overrides it. Per-tick work here: WRITE IT IN RUST.
func _steer_goal(to: Vector3) -> Vector3:
	return GSNpcAiNative.motion.steer_goal(self, to)


## Whether the line to [param to] is clear, reusing the answer for a few ticks under a scheduler.
## [param compute] is `func() -> bool`; a tier too calm for sight tests is told no.
# hot-script: hook asked only for a brain that overrides it. Per-tick work here: WRITE IT IN RUST.
func line_clear(to: Vector3, compute: Callable) -> bool:
	return GSNpcAiNative.motion.line_clear(self, to, compute)


## Stops the body and the between-thinks walk with it.
func halt() -> void:
	GSNpcAiNative.motion.halt(self)


## The director's clock, which is the one gs-npc's senses stamp targets with.
# hot-script: hook a game may override it: gs_npc_ai/motion.rs does this in Rust and calls the script only when a game overrides it. Per-tick work here: WRITE IT IN RUST.
func _world_now() -> float:
	return GSNpcAiNative.motion.world_now(self)


## Turns toward [param direction] no faster than this character can.
## Every turn the brain makes goes through here, steering included (GameSpice NPC's `steer_toward` faces the way it moves), so the sight cone swings at [member GSNpcAiCharacter.view_turn_deg]; otherwise NPCs snap round in one tick and a player cannot get behind one.
## Limited from where the NPC faced at the START of the think, so a steer and then a look do not turn it twice as far.
func face(direction: Vector3) -> void:
	GSNpcAiNative.motion.face(self, direction)


## The nearby positions a separation pass needs, asked of the director.
## Duck-typed so this file names one GameSpice NPC class and no more: a host that publishes `npcs_near` gets crowd avoidance, one that does not gets an empty array (the same as nobody nearby).
# hot-script: hook a game may override it: gs_npc_ai/motion.rs does this in Rust and calls the script only when a game overrides it. Per-tick work here: WRITE IT IN RUST.
func neighbours(radius: float) -> Array:
	return GSNpcAiNative.motion.neighbours(self, radius)


## The push away from the neighbours within [param spacing] of [param here], blended in by [method steer_with_spacing] and [method surround].
## Asks the director's [GSNpcAiCrowd] (one hash a tick, native with gs-sim) when it lists its NPCs, else [method neighbours].
## A host with its own crowd index overrides it (see [GSNpcAiCrowd]). Without GameSpice Sim nobody pushes.
func separation(here: Vector3, spacing: float, right: Vector3) -> Vector3:  # hot-script: hook a game may override it: gs_npc_ai/motion.rs does this in Rust and calls the script only when a game overrides it. Per-tick work here: WRITE IT IN RUST.
	return GSNpcAiNative.motion.separation(self, here, spacing, right)


## The director's [GSNpcAiCrowd] while this brain's NPC lives, looked up again only when the director changes; else null.
func _live_crowd() -> GSNpcAiCrowd:
	if director != _crowd_for:
		_crowd_for = director
		_crowd = GSNpcAiCrowd.of(director)
	if _crowd != null and npc != null and npc.is_alive():
		return _crowd
	return null


var _crowd: GSNpcAiCrowd = null
var _crowd_for: Node = null


## [method GSNpcAiBrain.hold_range]'s strafe period in seconds, 2.5 to 4.5 from the NPC's seed: hashed
## once per seed, not every tick.
func strafe_period() -> float:
	return GSNpcAiNative.motion.strafe_period(self)


var _strafe_period: float = 0.0
var _strafe_period_seed: int = 0
var _strafe_period_set: bool = false


## Steers toward [param to] while keeping [param spacing] metres from the neighbours.
## The combination almost every NPC wants: a path direction and a separation push, blended, then handed to the mover.
# hot-script: hook asked only for a brain that overrides it. Per-tick work here: WRITE IT IN RUST.
func steer_with_spacing(
	to: Vector3, speed: float, delta: float, spacing: float = 1.6
) -> void:
	GSNpcAiNative.motion.steer_with_spacing(self, to, speed, delta, spacing)


## [method steer_with_spacing]'s heading before avoidance: the seek from [param here] to [param goal] and
## [method separation]'s push off the crowd within [param spacing], blended, flat and unit (zero when they cancel).
## With a native [GSNpcAiCrowd] it is one gs-sim call ([method GSNpcAiCrowd.spaced_direction]); hosts may still override it.
func _spaced_direction(here: Vector3, goal: Vector3, spacing: float) -> Vector3:  # hot-script: hook asked only for a brain that overrides it. Per-tick work here: WRITE IT IN RUST.
	return GSNpcAiNative.motion.spaced_direction(self, here, goal, spacing)


## The enabled avoidance node on the registry, or null; looked for about once a second.
func _avoider() -> GSNpcAiAvoidance:
	return GSNpcAiNative.motion.avoider(self)


## Notices an NPC that is steering and not getting anywhere, and gives it the graph's own corners for a few seconds.
## A smoothed path on a coarse graph cuts a door jamb's corner thinner than its spacing and the NPC presses into the jamb for as long as the path lasts, so hordes stood at tunnel doors for minutes.
## Duck-typed, so an older GameSpice NPC without it is left alone.
func _watch_progress(here: Vector3, goal: Vector3) -> void:  # hot-script: hook asked only for a brain that overrides it. Per-tick work here: WRITE IT IN RUST.
	GSNpcAiNative.motion.watch_progress(self, here, goal)
