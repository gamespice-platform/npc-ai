class_name GSNpcAiNative
extends RefCounted

## The GameSpice Sim classes the brains, characters and leaves run in. A script method here is one call into them, so an override's `super` still reaches the built-in behaviour.

static var motion: Object = _make(&"GSSimNpcAiMotion")
static var tactics: Object = _make(&"GSSimNpcAiTactics")
static var think: Object = _make(&"GSSimNpcAiThink")
static var leaves: Object = _make(&"GSSimNpcAiLeaves")
static var steer: Object = _make(&"GSSimNpcAiSteerBrain")
static var character: Object = _make(&"GSSimNpcAiCharacter")


static func _make(type: StringName) -> Object:
	if ClassDB.class_exists(type):
		return ClassDB.instantiate(type)
	push_error("GameSpice NPC AI needs GameSpice Sim with %s" % type)
	return null
