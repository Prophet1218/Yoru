extends Node
## Drift scoring: points grow with speed × angle × combo multiplier.
## A chain is banked after a short pause, and lost on a crash.

signal banked(points: int)
signal failed(points: int)

const GRACE := 1.6

var total := 0
var current := 0.0
var multiplier := 1
var angle := 0.0
var active := false
var _chain := 0.0
var _grace := 0.0


func update(delta: float, car) -> void:
	angle = absf(rad_to_deg(car.body_slip))
	active = car.speed > 7.0 and angle > 10.0 and angle < 110.0 and car.gear > 0
	if active:
		_chain += delta
		_grace = GRACE
		multiplier = mini(1 + int(_chain / 2.5), 8)
		current += car.speed * 3.6 * minf(angle, 70.0) * 0.06 * delta * multiplier
	elif current > 0.0:
		_grace -= delta
		if _grace <= 0.0:
			_bank()


func fail() -> void:
	if current <= 0.0:
		return
	var p := int(current)
	_clear()
	failed.emit(p)


func _bank() -> void:
	var p := int(current)
	total += p
	_clear()
	banked.emit(p)


func _clear() -> void:
	current = 0.0
	_chain = 0.0
	multiplier = 1
