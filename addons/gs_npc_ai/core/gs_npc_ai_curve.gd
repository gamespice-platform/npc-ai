class_name GSNpcAiCurve
extends RefCounted

## A response curve: maps a raw input to a 0..1 score for utility scoring. Pure and allocation-free.

enum Kind { LINEAR, QUADRATIC, LOGISTIC, INVERSE, STEP }

static var _scorer: RefCounted = null

var kind: Kind = Kind.LINEAR
## The input range mapped to 0..1 before the curve; outside it clamps.
var lo: float = 0.0
var hi: float = 1.0
## Linear and inverse gradient; logistic steepness.
var slope: float = 1.0
## Quadratic power.
var exponent: float = 2.0
## Moves the curve along the input (fraction of the range); a logistic's midpoint is 0.5 + shift, a step's threshold too.
var shift: float = 0.0


static func make(p_kind: Kind, p_lo: float = 0.0, p_hi: float = 1.0, p_slope: float = 1.0, p_shift: float = 0.0) -> GSNpcAiCurve:
	var c := GSNpcAiCurve.new()
	c.kind = p_kind
	c.lo = p_lo
	c.hi = p_hi
	c.slope = p_slope
	c.shift = p_shift
	if p_kind == Kind.LOGISTIC and p_slope == 1.0:
		c.slope = 10.0
	return c


## The score of [param x], 0..1. [param extra_shift] is a personality's nudge of the curve's position.
## A subclass may override it; scoring asks only a class that does.
func eval(x: float, extra_shift: float = 0.0) -> float:
	if _scorer == null:
		_scorer = GSNativeHooks.make(&"GSSimNpcAiUtility", "every curve reads 0")
	if _scorer == null:
		return 0.0
	return _scorer.eval(self, x, extra_shift)  # perf-lint: allow dynamic_call one reading for a caller outside scoring


func to_dictionary() -> Dictionary:
	return {"kind": String(Kind.keys()[kind]).to_lower(), "lo": lo, "hi": hi, "slope": slope, "exponent": exponent, "shift": shift}


## A curve from a dictionary (from JSON or YAML); an unknown kind is an error, never a silent linear.
static func from_dictionary(d: Dictionary) -> GSResult:
	var name := String(d.get("kind", "linear")).to_upper()
	if not Kind.has(name):
		return GSResult.fail(GSError.CODE_INVALID, "unknown curve kind '%s'" % name.to_lower())
	var c := make(Kind[name], float(d.get("lo", 0.0)), float(d.get("hi", 1.0)), float(d.get("slope", 1.0)), float(d.get("shift", 0.0)))
	c.exponent = float(d.get("exponent", 2.0))
	return GSResult.success(c)


func describe() -> String:
	return "%s[%g..%g] slope %g shift %g" % [String(Kind.keys()[kind]).to_lower(), lo, hi, slope, shift]
