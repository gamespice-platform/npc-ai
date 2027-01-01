class_name GSNpcAiSquad
extends RefCounted

## NPCs that fight together: what one sees the rest know, and only so many attack at once. A few named slots per squad (two attack, one grenades, one flanks) stop twelve NPCs queueing in a line; one that misses the attack slot surrounds, flanks or waits, and the next steps in when an attacker dies.
## A member that sees an enemy tells the squad: second-hand in the others' [GSNpcAiMemory], with the sighter's velocity. Members are held weakly by instance id, since squad and brains pointing at each other is a cycle GDScript never frees.
## GameSpice Core only: a member is any object with the methods it is called with, so [GSNpcAiBrain] joins without this file naming it.

# Slots and sharing are asked every think and do not log; the token pool logs its grants and releases.

var squad_name: StringName = &""

## Members, slots, reports, tokens and the shared answers: gs-sim's GSSimNpcAiSquad.
var _native: RefCounted

## Cover searched for by a brain with no squad: nobody to share it with, nothing to claim.
static var _alone: RefCounted

## How many reports were passed on. For a console command and a suite.
var shared_count: int:
	get:
		return _native.shared()  # perf-lint: allow dynamic_call one native call

## Members read the squad's reports when they think ([method pull]) instead of each report
## calling every member. Same memory at each member's think, without a call per member per report.
var pull_reports: bool = false

## Attack tokens: a pool with a per-target cap on top of the plain slots. Off until `tokens.enabled`.
var tokens: GSNpcAiTokenConfig = GSNpcAiTokenConfig.new()

## Counts of grants, refusals and each release reason, for describe() and suites.
var token_stats: Dictionary:
	get:
		return _native.token_stats()  # perf-lint: allow dynamic_call one native call

const NATIVE := &"GSSimNpcAiSquad"

const CHANNEL := "npc.ai.squad"

## Reports the native log keeps once trimmed. A member that slept past them reads from the oldest kept.
const LOG_KEEP := 256


func _init(p_name: StringName = &"") -> void:
	squad_name = p_name
	_native = _make()
	_native.log_with(_log_token)  # perf-lint: allow dynamic_call one native call


# hot-script: hook factory for the native object, once per squad
static func _make() -> RefCounted:
	return GSNativeHooks.make(NATIVE, "NPC squads share nothing")


## Called by the native side as a token is granted or released. Must not call back into the squad.
# hot-script: hook the native side calls this on a token event, only to log it
func _log_token(granted: bool, about: StringName, held: int) -> void:
	if granted:
		GSLog.debug(CHANNEL, "attack token granted")
	else:
		GSLog.debug(CHANNEL, "attack token released")


func join(member: Object) -> void:
	_native.join(member)  # perf-lint: allow dynamic_call one native call


## Leaves, letting go of every slot held. Called on death and on unbind.
func leave(member: Object) -> void:
	_native.leave(member)  # perf-lint: allow dynamic_call one native call


func has_member(member: Object) -> bool:
	return _native.has_member(member)  # perf-lint: allow dynamic_call one native call


## The members still alive, in a fixed order (by instance id) so an index is stable.
func members() -> Array[Object]:
	return _native.members()  # perf-lint: allow dynamic_call one native call


func size() -> int:
	return _native.size()  # perf-lint: allow dynamic_call one native call


func is_empty() -> bool:
	return size() == 0


## The member with the lowest instance id. Leadership that needs no election and survives
## the leader dying: the next lowest simply is it.
func leader() -> Object:
	return _native.leader()  # perf-lint: allow dynamic_call one native call


func is_leader(member: Object) -> bool:
	return member != null and leader() == member


## Where [param member] stands in [method members], or -1.
func index_of(member: Object) -> int:
	return _native.index_of(member)  # perf-lint: allow dynamic_call one native call


## [param from] saw [param enemy] at [param position] moving at [param velocity].
## Every other member gets `_squad_report(enemy, position, velocity, seen_at)` if it has it. Returns how many accepted it as news; 0 under [member pull_reports], where it is logged.
func report(
	from: Object, enemy: StringName, position: Vector3, velocity: Vector3, seen_at: float
) -> int:
	return _native.report(pull_reports, from, enemy, position, velocity, seen_at)  # perf-lint: allow dynamic_call one native call


## The sequence number the next report will get. A member starts reading here.
# hot-script: rules runs when a squad is joined. Per-tick work here: WRITE IT IN RUST.
func report_seq() -> int:
	return _native.report_seq()  # perf-lint: allow dynamic_call one native call


## Delivers to [param member] every newest-per-enemy report from [param since] on that it did
## not make, through `_squad_report`. Returns the sequence number to pass next time.
func pull(member: Object, since: int) -> int:
	return _native.pull(member, since)  # perf-lint: allow dynamic_call one native call


## Takes one of [param capacity] places in [param slot], or keeps the one already held.
##
## First come, first kept: a holder is never displaced, or attacks would change hands every tick.
func claim(slot: StringName, member: Object, capacity: int) -> bool:
	return _native.claim(slot, member, capacity)  # perf-lint: allow dynamic_call one native call


func release(slot: StringName, member: Object) -> void:
	_native.release(slot, member)  # perf-lint: allow dynamic_call one native call


## Releases every slot whose name begins with [param prefix] for [param member]. How a
## brain lets go of the attack on its old target when it changes target.
func release_prefixed(prefix: String, member: Object) -> void:
	_native.release_prefixed(prefix, member)  # perf-lint: allow dynamic_call one native call


## Releases every slot whose name ends with [param suffix] for [param member]. How a brain
## lets go of every role it held on one target — "attack:p", "flank:p" — when it changes.
func release_suffixed(suffix: String, member: Object) -> void:
	_native.release_suffixed(suffix, member)  # perf-lint: allow dynamic_call one native call


func release_all(key: int) -> void:
	_native.release_all(key)  # perf-lint: allow dynamic_call one native call


func holds(slot: StringName, member: Object) -> bool:
	return _native.holds(slot, member)  # perf-lint: allow dynamic_call one native call


## What was [method remember]ed under [param key] at clock reading [param now], or null; anything from an earlier reading is forgotten on the first question at a new one.
## For questions every member asks about one target in a tick: eighty zombies on twelve survivors asking each was six thousand slot lookups, asked once and shared it is eighty.
## [param now] must be a clock every member reads the same (the director's).
func memo(key: Variant, now: float) -> Variant:
	return _native.memo(key, now)  # perf-lint: allow dynamic_call one native call


func remember(key: Variant, now: float, value: Variant) -> void:
	_native.remember(key, now, value)  # perf-lint: allow dynamic_call one native call


## The instance ids holding [param slot] now. One list for a caller about to ask [method holds]
## of every member, which otherwise copies the holder list once a member.
func holder_ids(slot: StringName) -> Array:
	return _native.holder_ids(slot)  # perf-lint: allow dynamic_call one native call


## How many hold [param slot] now.
func holder_count(slot: StringName) -> int:
	return _native.holder_count(slot)  # perf-lint: allow dynamic_call one native call


## Asks for an attack token against [param target] at clock reading [param now]; true when [param member] holds one.
## At most `pool_size` in all, `per_target_cap` on one target; a refused member queues and the longest waiter goes first so none starves.
## One that lost its token to a timeout or lost sight sits out `retake_cooldown_s`, which rotates attackers.
func take_token(member: Object, target: StringName, now: float) -> bool:
	return _native.take_token(tokens, member, target, now)  # perf-lint: allow dynamic_call one native call


## Whether [param member] holds a token now.
func has_token(member: Object) -> bool:
	return _native.has_token(member)  # perf-lint: allow dynamic_call one native call


## Tokens held now, in all or against one [param target] (empty for all).
func token_count(target: StringName = &"") -> int:
	return _native.token_count(target)  # perf-lint: allow dynamic_call one native call


## Gives a token back; [param reason] is one of kill, timeout, los, left, manual, claim. Every reason but kill, left and claim starts the re-take cooldown.
func release_token(member: Object, reason: StringName, now: float) -> void:
	_native.release_token(tokens, member, reason, now)  # perf-lint: allow dynamic_call one native call


## Takes back every token held against [param target]: it died or went.
func release_target_tokens(target: StringName, _now: float) -> void:
	_native.release_target_tokens(target)  # perf-lint: allow dynamic_call one native call


## Reports whether [param member] sees its target now; a token unseen for `los_loss_s` is taken back.
func token_sight(member: Object, seen: bool, now: float) -> void:
	_native.token_sight(member, seen, now)  # perf-lint: allow dynamic_call one native call


## Takes back tokens that timed out or lost sight for too long. Cheap to call often: once per clock reading.
func sweep(now: float) -> void:
	_native.sweep(tokens, now)  # perf-lint: allow dynamic_call one native call


## How many members sit out before they may take a token again.
# native-twin: GSSimNpcAiSquad.cooldowns
func cooldown_count() -> int:
	return _native.cooldowns()  # perf-lint: allow dynamic_call one native call


## The best of the cover spots from [param threat] within [param max_distance] of [param here], claimed for [param member]: its index, or -1.
# hot-script: hook the native NPC tick does this itself; the script is for a game that overrides or calls it. Per-tick work here: WRITE IT IN RUST.
func cover_index(
	positions: PackedVector3Array, normals: PackedVector3Array, flags: PackedInt32Array,
	here: Vector3, threat: Vector3, max_distance: float, member: Object
) -> int:
	return _native.find_cover(positions, normals, flags, here, threat, max_distance, member)  # perf-lint: allow dynamic_call one native call


## [method cover_index] for a brain with no squad: every spot is free and none is claimed.
# hot-script: hook the native NPC tick does this itself; the script is for a game that overrides or calls it. Per-tick work here: WRITE IT IN RUST.
static func cover_index_alone(
	positions: PackedVector3Array, normals: PackedVector3Array, flags: PackedInt32Array,
	here: Vector3, threat: Vector3, max_distance: float
) -> int:
	if _alone == null:
		_alone = _make()

	return _alone.find_cover(positions, normals, flags, here, threat, max_distance, null)  # perf-lint: allow dynamic_call one native call


func describe() -> Dictionary:
	return {
		"squad": String(squad_name),
		"members": size(),
		"slots": _native.slot_counts(),  # perf-lint: allow dynamic_call one native call
		"shared": shared_count,
		"tokens": token_count() if tokens.enabled else -1,
		"token_stats": token_stats.duplicate() if tokens.enabled else {},
	}


func describe_lines() -> PackedStringArray:
	var d := describe()
	var out := PackedStringArray([
		"squad %s: %d member(s), %d report(s) shared, slots %s" % [
			d["squad"], d["members"], d["shared"], str(d["slots"])
		]
	])

	if tokens.enabled:
		out.append("tokens %d/%d held (cap %d per target), %s" % [
			token_count(), tokens.pool_size, tokens.per_target_cap, str(token_stats)
		])

	return out
