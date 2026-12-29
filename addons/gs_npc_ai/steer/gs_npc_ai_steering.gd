class_name GSNpcAiSteering
extends RefCounted

## The steering an NPC needs once ninety of them path to the same door: separation is a behaviour, not a fact about the world.
## The maths is gs-sim's [code]GSSimNpcSteer[/code]: [code]wander[/code], [code]separate[/code], [code]spaced[/code] and [code]chase[/code].
## Every one answers a desired direction on the floor and moves nothing.

static var _native: Object = null


## The shared [code]GSSimNpcSteer[/code]; null without GameSpice Sim. First call from the main thread.
# hot-script: hook lazy factory for the native steering object
static func native() -> Object:
	if _native == null and ClassDB.class_exists(&"GSSimNpcSteer"):
		_native = ClassDB.instantiate(&"GSSimNpcSteer")

	return _native
