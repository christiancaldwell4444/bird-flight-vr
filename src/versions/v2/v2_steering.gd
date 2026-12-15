# PROTOTYPE - NOT FOR PRODUCTION
# Question: does a blend of arm and head steering feel natural for bird flight in VR?
# Date: 2026-12-15
class_name V2Steering
extends RefCounted
## Blends arm tilt and head turn/tilt into one turn command (-1..1, + = right).
##
## Arms are the steady, fine control: a little tilt gives a moderate turn.
## The head barely steers inside a free-look cone, then a major head move
## nearly maxes the turn while the arms fine-tune it.
## Rate term: a quick change of either input adds a short kick that decays,
## so a fast tilt turns harder for a moment than the same tilt made slowly.

var cfg: Dictionary
var _arm_lp := 0.0
var _head_lp := 0.0
var _arm_kick := 0.0
var _head_kick := 0.0
var _primed := false


func _init(config: Dictionary) -> void:
	cfg = config


func c(key: String) -> float:
	return float(cfg[key])


## Arm share of the turn for a normalised arm tilt (-1..1).
func arm_part(x: float) -> float:
	return c("arm_weight") * signf(x) * pow(absf(x), c("arm_exponent"))


## Head share of the turn for a normalised head signal h (-1..1).
func head_part(h: float) -> float:
	var extreme := smoothstep(c("head_extreme_from"), 1.0, absf(h)) * signf(h)
	return c("head_weight") * h * h * h + c("head_extreme_gain") * extreme


## Clears the filters (on perch, or after a version switch).
func reset() -> void:
	_arm_lp = 0.0
	_head_lp = 0.0
	_arm_kick = 0.0
	_head_kick = 0.0
	_primed = false


## One tick: smooths both inputs, updates the decaying rate kicks, and
## returns the blended turn command.
func update(arm: float, head: float, dt: float) -> float:
	arm = clampf(arm, -1.0, 1.0)
	head = clampf(head, -1.0, 1.0)
	if not _primed:
		_arm_lp = arm
		_head_lp = head
		_primed = true
	var k := 1.0 - exp(-dt / maxf(c("input_smooth_s"), 1e-4))
	var arm_prev := _arm_lp
	var head_prev := _head_lp
	_arm_lp += (arm - _arm_lp) * k
	_head_lp += (head - _head_lp) * k
	var decay := exp(-dt / maxf(c("rate_decay_s"), 1e-4))
	# Kick = gain x how far the smoothed input moved this tick, decaying over rate_decay_s.
	_arm_kick = _arm_kick * decay + c("arm_rate_gain") * (_arm_lp - arm_prev)
	_head_kick = _head_kick * decay + c("head_rate_gain") * (_head_lp - head_prev)
	# Kicks and filters settle to exactly zero, so a still player never creeps round.
	if absf(_arm_kick) < 1e-4:
		_arm_kick = 0.0
	if absf(_head_kick) < 1e-4:
		_head_kick = 0.0
	if absf(_arm_lp - arm) < 1e-5:
		_arm_lp = arm
	if absf(_head_lp - head) < 1e-5:
		_head_lp = head
	var turn := arm_part(_arm_lp) + _arm_kick + head_part(_head_lp) + _head_kick
	return clampf(turn, -1.0, 1.0)
