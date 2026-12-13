class_name FluidPort
extends RefCounted
## Uniform view of anything that holds liquid (loose container/part, or a mounted vehicle component).
## Transfers go through FluidPort.transfer() so every rule lives in one place.

const ANY_LIQUID := ["gasoline", "diesel", "oil", "water", "coolant"]
static var last_error := ""

var label := ""
var cap := 0.0
var accepts: Array = ANY_LIQUID
var _get: Callable   # () -> Dictionary {type, amount}
var _set: Callable   # (type, amount) -> void

func type() -> String:
	return _get.call().type

func amount() -> float:
	return _get.call().amount

func room() -> float:
	return maxf(cap - amount(), 0.0)

static func of_part(p: Part) -> FluidPort:
	var d := p.def()
	var k: String = d.get("kind", "")
	var fp := FluidPort.new()
	fp.label = p.display_name()
	match k:
		"container": fp.cap = float(d.cap)
		"tank": fp.cap = float(d.cap); fp.accepts = ["gasoline", "diesel"]
		"radiator": fp.cap = float(d.cap); fp.accepts = ["water", "coolant"]
		"engine":
			fp.cap = float(d.get("oil_cap", 0.0)); fp.accepts = ["oil"]
		_: return null
	if fp.cap <= 0.0:
		return null
	fp._get = func() -> Dictionary: return {"type": p.fluid_type, "amount": p.fluid_amount}
	fp._set = func(t: String, a: float) -> void:
		p.fluid_type = t if a > 0.0001 else ""
		p.fluid_amount = a
		p.refresh_mass()
	return fp

static func of_vehicle(v: Vehicle, slot: String) -> FluidPort:
	if not v.parts.has(slot):
		return null
	var fp := FluidPort.new()
	fp.label = "%s (%s)" % [Data.part(v.parts[slot]).get("name", slot), slot]
	fp.cap = v.slot_cap(slot)
	if fp.cap <= 0.0:
		return null
	match slot:
		"tank": fp.accepts = ["gasoline", "diesel"]
		"engine": fp.accepts = ["oil"]
		"radiator": fp.accepts = ["water", "coolant"]
		_: return null
	fp._get = func() -> Dictionary:
		var f := v.slot_fluid(slot)
		return {"type": f.type, "amount": f.amount}
	fp._set = func(t: String, a: float) -> void: v.set_slot_fluid(slot, t, a)
	return fp

## Vehicle slot that a given fluid belongs in.
static func slot_for_fluid(t: String) -> String:
	match t:
		"gasoline", "diesel": return "tank"
		"oil": return "engine"
		"water", "coolant": return "radiator"
	return ""

static func transfer(src: FluidPort, dst: FluidPort, want: float) -> float:
	last_error = ""
	if src == null or dst == null:
		last_error = "nothing to transfer to/from"
		return 0.0
	if src.amount() <= 0.0001:
		last_error = "%s is empty" % src.label
		return 0.0
	var t := src.type()
	if not dst.accepts.has(t):
		last_error = "%s cannot hold %s" % [dst.label, t]
		return 0.0
	if dst.amount() > 0.0001 and dst.type() != t:
		last_error = "%s already holds %s (would mix with %s)" % [dst.label, dst.type(), t]
		return 0.0
	var moved := minf(want, minf(src.amount(), dst.room()))
	if moved <= 0.0:
		last_error = "%s is full" % dst.label
		return 0.0
	dst._set.call(t, dst.amount() + moved)
	src._set.call(t, src.amount() - moved)
	return moved
