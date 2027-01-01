@tool
class_name GSNpcAiCharacter
extends Resource

## Who this NPC is, as numbers: reaction time, aim, aggression and the rest of a per-bot characteristics table, which is what makes two NPCs on one tree different people. Left out: chat, weapon-specific aim, item weights and grapple moves (owned by other addons or specific to one engine).
## Three do work rather than describe intent: [method has_reacted] gates acting on what was just seen, [method aim_point] turns a target into somewhere to shoot, [method turn_view] stops a head snapping round in one tick. The rest are weights a tree consults.
## `if not character.has_reacted(npc.target_seen_at, ctx.now): return Status.RUNNING`

# No log channel: a Resource of numbers and the pure functions over them, asked every
# think by every NPC. validate()/from_dictionary() return a GSResult for the loader.

## The widest an inaccurate shot may miss by, in degrees, at [member aim_accuracy] 0.
## Twelve degrees is a body width at fifteen metres; wider and the worst bot hits nothing, which reads as broken, not bad.
const MAX_AIM_ERROR_DEG := 12.0

## Keeps the mixer in the positive half of a signed 64-bit int. See [method unit].
const MASK := 0x7FFFFFFFFFFFFFFF

@export_group("Identity")

@export var id: StringName = &""

@export var display_name: String = ""

## Fixed part of this character's deterministic randomness.
## Aim error must be reproducible (a rewinding server, a replay), which [method randf] cannot be: everything random here is a hash of this and a caller-supplied number.
@export var seed_value: int = 1

@export_group("Perception")

## Seconds between something becoming visible and this NPC acting on it.
## The most important number here: reacting on the tick it sees you is inhuman, not hard. A person is about 0.25 s.
@export_range(0.0, 5.0, 0.01) var reaction_time: float = 0.35

## How unevenly the reaction varies between sightings; 0 is the plain [member reaction_time].
@export_range(0.0, 2.0, 0.01) var reaction_jitter: float = 0.3

## Multiplies the definition's sight range. 1.0 is "as far as the definition says".
## A scale, not a replacement: how far a kind can see belongs to the kind, how attentive this one is belongs to the character.
@export_range(0.1, 2.0, 0.01) var alertness: float = 1.0

## Seconds a target stays "remembered" after it is lost from sight.
## Not gs-npc's commitment grace (keep chasing?): this decides whether the NPC still believes it knows where the target is, which prediction shots and searches are made of.
@export_range(0.0, 60.0, 0.1) var memory_time: float = 5.0

@export_group("Aim")

## 0 misses by up to [constant MAX_AIM_ERROR_DEG]; 1 is exact.
@export_range(0.0, 1.0, 0.01) var aim_accuracy: float = 0.7

## How much of a moving target's motion is led.
## 0 aims where the target is and never hits a crosser; 1 aims where it will be. The interesting range is between.
@export_range(0.0, 1.0, 0.01) var aim_skill: float = 0.5

## Fastest the view may turn, in degrees per second.
## With no limit a bot snaps its aim in one tick and is unplayable against; per second, because the tick rate is not fixed.
@export_range(30.0, 3600.0, 10.0) var view_turn_deg: float = 360.0

## Fraction of the remaining aim error corrected per second, before the turn limit.
## Below 1 the aim eases in, so a bot looks like it is following rather than locked on.
@export_range(0.05, 1.0, 0.01) var view_factor: float = 0.6

## How far a big turn onto a target swings past it before coming back; 0 is none.
@export_range(0.0, 1.0, 0.01) var overshoot: float = 0.4

## Seconds before the aim notices a target changed velocity (it leads with the old one meanwhile).
@export_range(0.0, 0.5, 0.01) var track_lag: float = 0.05

## How irregular strafing is: uneven lengths, pauses, easing at a reversal; 0 is the plain metronome.
@export_range(0.0, 1.0, 0.01) var strafe_jitter: float = 0.5

## How often an idle NPC holding a place turns its head aside and holds the look; 0 never.
@export_range(0.0, 1.0, 0.01) var glance: float = 0.5

## Seconds it may stand still on first sighting somebody; never longer than the reaction itself.
@export_range(0.0, 2.0, 0.01) var hesitate: float = 0.2

## Seconds before an idle NPC that was hit turns toward the shooter; 0 is instant.
@export_range(0.0, 1.0, 0.01) var hurt_delay: float = 0.15

@export_group("Fighting")

## How readily this closes with an enemy rather than holding position.
@export_range(0.0, 1.0, 0.01) var aggression: float = 0.5

## How readily it breaks off, takes cover and retreats when hurt.
@export_range(0.0, 1.0, 0.01) var self_preservation: float = 0.5

## How likely it is to go after whoever last hurt it, rather than the nearest thing.
@export_range(0.0, 1.0, 0.01) var vengefulness: float = 0.5

## Tendency to hold a position and wait rather than to go looking.
@export_range(0.0, 1.0, 0.01) var camper: float = 0.2

## How much of the time it is willing to shoot at all.
## 1 fires whenever it can; lower leaves gaps so a line of NPCs is not one continuous noise. A weight, not a rate, because the tree decides when a shot is possible.
@export_range(0.0, 1.0, 0.01) var fire_throttle: float = 0.8

## How much it works with others and thinks ahead, rather than walking straight at you.
## It decides whether this NPC calls out sightings to its squad, how far it leads a lost target, and how hard it works round to your back while waiting for an attack slot.
## Ability, not personality, so the server's skill moves it.
@export_range(0.0, 1.0, 0.01) var tactics: float = 0.5

@export_group("Movement")

@export_range(0.0, 1.0, 0.01) var croucher: float = 0.1
@export_range(0.0, 1.0, 0.01) var jumper: float = 0.2

## Tendency to walk rather than run when nothing is happening.
@export_range(0.0, 1.0, 0.01) var walker: float = 0.3

@export var meta: Dictionary = {}

var _vel_est: Vector3 = Vector3.ZERO
var _vel_at: float = -1.0
var _peak_turn: float = 0.0
var _over_amt: float = 0.0
var _over_axis: Vector3 = Vector3.UP
var _turns: int = 0



## The four a game actually ships. Named after what a player would call them.
# hot-script: rules runs once at load or setup: preset factory. Per-tick work here: WRITE IT IN RUST.
static func easy() -> GSNpcAiCharacter:
	var out := GSNpcAiCharacter.new()
	out.id = &"easy"
	out.display_name = "Easy"
	out.reaction_time = 1.1
	out.alertness = 0.7
	out.aim_accuracy = 0.35
	out.aim_skill = 0.15
	out.view_turn_deg = 180.0
	out.view_factor = 0.35
	out.aggression = 0.3
	out.self_preservation = 0.7
	out.fire_throttle = 0.55
	# Forgets you quickly. An easy NPC that searched for twenty seconds would be one you
	# could not shake, which is the opposite of easy.
	out.memory_time = 2.5
	out.tactics = 0.1
	return out


# hot-script: rules set up once per brain. Per-tick work here: WRITE IT IN RUST.
static func normal() -> GSNpcAiCharacter:
	var out := GSNpcAiCharacter.new()
	out.id = &"normal"
	out.display_name = "Normal"
	return out


# hot-script: rules set up once per brain. Per-tick work here: WRITE IT IN RUST.
static func hard() -> GSNpcAiCharacter:
	var out := GSNpcAiCharacter.new()
	out.id = &"hard"
	out.display_name = "Hard"
	out.reaction_time = 0.18
	out.alertness = 1.2
	out.aim_accuracy = 0.85
	out.aim_skill = 0.75
	out.view_turn_deg = 720.0
	out.view_factor = 0.8
	out.aggression = 0.7
	out.self_preservation = 0.4
	out.fire_throttle = 0.9
	out.memory_time = 8.0
	out.tactics = 0.75
	return out


## As good as this gets, and deliberately not perfect.
## Reaction time stays above zero and accuracy below one: an instant, never-missing bot is a different game, not a harder one.
# hot-script: rules runs once at load or setup: preset factory. Per-tick work here: WRITE IT IN RUST.
static func nightmare() -> GSNpcAiCharacter:
	var out := GSNpcAiCharacter.new()
	out.id = &"nightmare"
	out.display_name = "Nightmare"
	out.reaction_time = 0.08
	out.alertness = 1.5
	out.aim_accuracy = 0.95
	out.aim_skill = 0.95
	out.view_turn_deg = 1080.0
	out.view_factor = 0.95
	out.aggression = 0.9
	out.self_preservation = 0.25
	out.vengefulness = 0.8
	out.fire_throttle = 1.0
	out.memory_time = 15.0
	out.tactics = 0.95
	return out


## The preset a name means, or [method normal] for one it does not know.
## For a catalogue's `"skill": "hard"` in a definition's `meta`. Unknown names are normal, not an error: a typo should give an ordinary NPC, not a spawner that refuses to spawn one.
# hot-script: rules set up once per brain. Per-tick work here: WRITE IT IN RUST.
static func preset(preset_name: String) -> GSNpcAiCharacter:
	match preset_name.strip_edges().to_lower():
		"easy":
			return easy()
		"hard":
			return hard()
		"nightmare":
			return nightmare()
		_:
			return normal()



## Which percentile of the people (sorted fast to slow, so a high one is the slow end) each tier takes.
const STATS_TIERS := {"easy": "p80", "normal": "p50", "hard": "p20"}

## A character whose reaction and aim come from recorded people, on top of the [param tier] preset (easy, normal or hard).
## [param stats] is `{metric: {"p20": x, "p50": x, "p80": x}}` or any object with a `percentiles()` returning one (GameSpice Bot's `GSBotAimStats`), duck typed so neither addon names the other.
## Metrics: `reaction` (seconds, to [member reaction_time]), `aim_error` (degrees, to [member aim_accuracy]), `tracking` (degrees on a mover, to [member aim_skill]). A missing or NaN value keeps the preset's number; nothing goes past nightmare.
static func from_percentiles(stats: Variant, tier: String = "normal") -> GSResult:
	var table: Variant = stats
	if stats is Object and (stats as Object).has_method(&"percentiles"):
		table = (stats as Object).call(&"percentiles")
	if not table is Dictionary:
		return GSResult.fail(GSError.CODE_INVALID, "Percentiles must be a Dictionary or have percentiles().", tier)
	var key: String = STATS_TIERS.get(tier.strip_edges().to_lower(), "p50")
	var out := preset(tier)
	var best := nightmare()
	var used := 0
	var reaction := _stat(table, "reaction", key)
	if not is_nan(reaction):
		out.reaction_time = clampf(reaction, best.reaction_time, 5.0)
		used += 1
	var err := _stat(table, "aim_error", key)
	if not is_nan(err):
		out.aim_accuracy = clampf(1.0 - err / MAX_AIM_ERROR_DEG, 0.0, best.aim_accuracy)
		used += 1
	var track := _stat(table, "tracking", key)
	if not is_nan(track):
		out.aim_skill = clampf(1.0 - track / MAX_AIM_ERROR_DEG, 0.0, best.aim_skill)
		used += 1
	if used == 0:
		return GSResult.fail(GSError.CODE_INVALID, "No usable reaction, aim_error or tracking percentile.", tier)
	out.id = StringName("people_" + String(out.id))
	out.display_name = "People (%s)" % out.display_name
	return GSResult.success(out)


static func _stat(table: Dictionary, metric: String, key: String) -> float:
	var row: Variant = table.get(metric)
	if not row is Dictionary or not (row as Dictionary).has(key):
		return NAN
	var v: Variant = (row as Dictionary)[key]
	return float(v) if v is float or v is int else NAN


## Whether enough time has passed since [param seen_at] for this NPC to act.
## [param seen_at] is when the NPC committed to the target (`GSNpcInstance.target_since`), NOT `engaged_at`, which refreshes on every sighting and never lets a reaction elapse.
## A [member reaction_time] of zero or less answers true at once, for scripted NPCs.
func has_reacted(seen_at: float, now: float) -> bool:
	if reaction_time <= 0.0:
		return true
	return now - seen_at >= effective_reaction(seen_at)


## How long is left before it may act. 0 once it has.
func reaction_remaining(seen_at: float, now: float) -> float:
	return maxf(0.0, effective_reaction(seen_at) - (now - seen_at))


## The reaction to a sighting at [param seen_at]: [member reaction_time], stretched by a
## skewed amount that is the same every time it is asked (most sightings quick, now and then
## a slow one). Never shorter than the plain reaction; 0 [member reaction_jitter] is exactly it.
func effective_reaction(seen_at: float) -> float:
	return GSNpcAiNative.character.effective_reaction(self, seen_at)


## Whether a target last seen at [param seen_at] is still believed to be findable.
func remembers(seen_at: float, now: float) -> bool:
	return now - seen_at <= memory_time


## The sight range this character actually has, from the definition's.
func sight_range(base: float) -> float:
	return base * alertness


## How long it stands still after committing to a target at [param seen_at]. Capped by the
## effective reaction, so it only fills time the NPC was not going to act in anyway.
func hesitation(seen_at: float) -> float:
	return GSNpcAiNative.character.hesitation(self, seen_at)


func is_hesitating(seen_at: float, now: float) -> bool:
	return GSNpcAiNative.character.is_hesitating(self, seen_at, now)


## Delay before turning toward a shooter, the same for the same hit tick.
func hurt_turn_delay(hit_salt: int) -> float:
	return GSNpcAiNative.character.hurt_turn_delay(self, hit_salt)


## Strafe direction in [-1, 1] at [param now] for a nominal half-[param period]. Exactly the
## plain alternating square wave at 0 [member strafe_jitter]; above it the lengths vary, there
## are pauses, and a reversal eases through zero instead of flipping.
func strafe_drift(now: float, period: float) -> float:
	return GSNpcAiNative.character.strafe_drift(self, now, period)


## Yaw offset in radians an idle NPC holding a place looks aside by at [param now]; 0 most of the
## time. Windows of 3 to 6 seconds, each with a look (chance [member glance]) held 0.8 to 1.6s.
func glance_offset(now: float) -> float:
	return GSNpcAiNative.character.glance_offset(self, now)


## Feeds the velocity the aim leads with; call each think while there is a target.
func track_velocity(velocity: Vector3, now: float) -> void:
	GSNpcAiNative.character.track_velocity(self, velocity, now)



## The widest this character misses by, in radians.
func aim_error() -> float:
	return deg_to_rad(MAX_AIM_ERROR_DEG * (1.0 - aim_accuracy))


## Where to shoot at a target, leading and error included.
## [param travel_speed] is the projectile's speed; 0 for hitscan, which leads by nothing.
## [param shot_seed] makes the error reproducible (same shot, same miss): pass a shot counter or tick; a constant makes every shot miss identically.
func aim_point(
	from: Vector3,
	target_position: Vector3,
	target_velocity: Vector3,
	travel_speed: float,
	shot_seed: int
) -> Vector3:
	return GSNpcAiNative.character.aim_point(
			self, from, target_position, target_velocity, travel_speed, shot_seed
		)


## Turns [param current] toward [param wanted], no faster than this character can.
## Both are directions. Returns the new direction, [param wanted] once within one tick's turn.
func turn_view(current: Vector3, wanted: Vector3, delta: float) -> Vector3:
	return GSNpcAiNative.character.turn_view(self, current, wanted, delta)


## Whether this character takes a shot it is otherwise able to take.
func should_fire(shot_seed: int) -> bool:
	return GSNpcAiNative.character.should_fire(self, shot_seed)



## A reproducible number in [0, 1) from this character's seed and [param salt].
## Covers the whole range, and the suite checks a quadrant: a mixer that masked to 23 bits of 24 never passed 0.5, which a maximum-magnitude check cannot see.
func unit(salt: int) -> float:
	# Kept positive at every step. GDScript ints are signed and `>>` on a negative one
	# sign-extends, so a mixer that is allowed to go negative shifts ones in from the
	# top and stops being uniform in a way no magnitude check can see.
	var x := ((seed_value * 0x9E3779B1) ^ (salt * 0x85EBCA6B)) & MASK
	x = (x ^ (x >> 33)) & MASK
	x = (x * 0xC2B2AE3D) & MASK
	x = (x ^ (x >> 29)) & MASK
	x = (x * 0x27D4EB2F) & MASK
	x = (x ^ (x >> 31)) & MASK

	# 53 bits, the mantissa of a double, taken from the top where the mixing is best.
	# Masking the bottom bits of a multiplicative mixer is how you get a value that is
	# reproducible and not uniform.
	var bits := (x >> 10) & 0x1FFFFFFFFFFFFF

	return float(bits) / float(0x20000000000000)


## A symmetric reproducible number in [-1, 1).
func signed_unit(salt: int) -> float:
	return unit(salt) * 2.0 - 1.0



func validate() -> GSResult:
	if reaction_time < 0.0:
		return GSResult.fail(
			GSError.CODE_INVALID, "Reaction time cannot be negative.", String(id)
		)

	if alertness <= 0.0:
		return GSResult.fail(
			GSError.CODE_INVALID,
			"Alertness of zero means an NPC that can never see anything.",
			String(id)
		)

	if view_turn_deg <= 0.0:
		return GSResult.fail(
			GSError.CODE_INVALID,
			"A view that cannot turn is an NPC that can never face anything.",
			String(id)
		)

	return GSResult.success(self)


func to_dictionary() -> Dictionary:
	return {
		"id": String(id),
		"name": display_name,
		"seed": seed_value,
		"reaction_time": reaction_time,
		"alertness": alertness,
		"memory_time": memory_time,
		"aim_accuracy": aim_accuracy,
		"aim_skill": aim_skill,
		"view_turn_deg": view_turn_deg,
		"view_factor": view_factor,
		"overshoot": overshoot,
		"track_lag": track_lag,
		"strafe_jitter": strafe_jitter,
		"glance": glance,
		"hesitate": hesitate,
		"hurt_delay": hurt_delay,
		"aggression": aggression,
		"self_preservation": self_preservation,
		"vengefulness": vengefulness,
		"camper": camper,
		"fire_throttle": fire_throttle,
		"tactics": tactics,
		"croucher": croucher,
		"jumper": jumper,
		"walker": walker,
		"meta": meta.duplicate(true),
	}


static func from_dictionary(data: Dictionary) -> GSResult:
	var out := GSNpcAiCharacter.new()

	out.id = StringName(str(data.get("id", "")))
	out.display_name = str(data.get("name", ""))
	out.seed_value = int(data.get("seed", 1))
	out.reaction_time = maxf(float(data.get("reaction_time", 0.35)), 0.0)
	out.alertness = maxf(float(data.get("alertness", 1.0)), 0.01)
	out.memory_time = maxf(float(data.get("memory_time", 5.0)), 0.0)
	out.aim_accuracy = clampf(float(data.get("aim_accuracy", 0.7)), 0.0, 1.0)
	out.aim_skill = clampf(float(data.get("aim_skill", 0.5)), 0.0, 1.0)
	out.view_turn_deg = maxf(float(data.get("view_turn_deg", 360.0)), 1.0)
	out.view_factor = clampf(float(data.get("view_factor", 0.6)), 0.05, 1.0)
	out.overshoot = clampf(float(data.get("overshoot", 0.4)), 0.0, 1.0)
	out.track_lag = clampf(float(data.get("track_lag", 0.05)), 0.0, 0.5)
	out.strafe_jitter = clampf(float(data.get("strafe_jitter", 0.5)), 0.0, 1.0)
	out.glance = clampf(float(data.get("glance", 0.5)), 0.0, 1.0)
	out.hesitate = clampf(float(data.get("hesitate", 0.2)), 0.0, 2.0)
	out.hurt_delay = clampf(float(data.get("hurt_delay", 0.15)), 0.0, 1.0)
	out.aggression = clampf(float(data.get("aggression", 0.5)), 0.0, 1.0)
	out.self_preservation = clampf(float(data.get("self_preservation", 0.5)), 0.0, 1.0)
	out.vengefulness = clampf(float(data.get("vengefulness", 0.5)), 0.0, 1.0)
	out.camper = clampf(float(data.get("camper", 0.2)), 0.0, 1.0)
	out.fire_throttle = clampf(float(data.get("fire_throttle", 0.8)), 0.0, 1.0)
	out.tactics = clampf(float(data.get("tactics", 0.5)), 0.0, 1.0)
	out.croucher = clampf(float(data.get("croucher", 0.1)), 0.0, 1.0)
	out.jumper = clampf(float(data.get("jumper", 0.2)), 0.0, 1.0)
	out.walker = clampf(float(data.get("walker", 0.3)), 0.0, 1.0)

	var meta_value: Variant = data.get("meta", {})
	out.meta = (
		(meta_value as Dictionary).duplicate(true) if meta_value is Dictionary else {}
	)

	return out.validate()


## A copy with its own seed, so twenty NPCs of one preset do not miss identically.
## Easy to forget: one preset resource shared by twenty NPCs shares one seed, and they all take the same shot with the same error at once.
func with_seed(new_seed: int) -> GSNpcAiCharacter:
	var out: GSNpcAiCharacter = duplicate(true)
	out.seed_value = new_seed
	return out


func describe() -> Dictionary:
	return {
		"id": String(id),
		"reaction": "%.2fs" % reaction_time,
		"accuracy": "%.2f" % aim_accuracy,
		"skill": "%.2f" % aim_skill,
		"aggression": "%.2f" % aggression,
		"tactics": "%.2f" % tactics,
	}


func _to_string() -> String:
	return "GSNpcAiCharacter(%s)" % String(id)
