# PROTOTYPE - NOT FOR PRODUCTION
# v1 (frozen): kept unchanged in behaviour so it can run beside newer versions. Do not tune.
# Question: can arm-driven bird flight (flap, glide, bank, dive) feel intuitive and enjoyable in VR without sickness?
# Date: 2026-12-15
class_name V1Controller
extends FlightController
## Version 1 (playtest 1): arms are wings. Spread to glide, tuck to dive,
## downstroke to flap. Variant "wings" banks with the arms, "gaze" with the head.
## Wraps the original V1FlightModel and V1WingInput without changing them.

var model: V1FlightModel
var wings: V1WingInput


func setup(config: Dictionary) -> void:
	super.setup(config)
	model = V1FlightModel.new(cfg)
	wings = V1WingInput.new(cfg)


func perch(new_heading: float) -> void:
	model.perch(new_heading)
	wings.span_max = 0.0
	_sync()


func step(input: Dictionary, dt: float) -> Vector3:
	var intent: Dictionary
	if input.has("intent"):
		intent = input["intent"]
	elif not input.get("tracked", false):
		intent = {"spread": 1.0, "bank": 0.0, "pitch": 0.0, "flap": 0.0}
	else:
		intent = wings.compute(input["head"], input["left"], input["right"], dt, cfg["steer"])
	model.step(intent, dt)
	_sync()
	return velocity


func _sync() -> void:
	heading = model.heading
	yaw_rate = model.yaw_rate
	perched = model.perched
	velocity = model.velocity


func desktop_intent(_dt: float) -> Dictionary:
	var bank := Input.get_action_strength("desk_bank_right") - Input.get_action_strength("desk_bank_left")
	var pitch := Input.get_action_strength("desk_climb") - Input.get_action_strength("desk_dive")
	var flap := 1.0 if Input.is_action_just_pressed("desk_flap") else 0.0
	var spread := 0.1 if Input.is_action_pressed("desk_tuck") else 1.0
	return {"spread": spread, "bank": bank, "pitch": pitch, "flap": flap}


func launch_hint() -> String:
	if cfg["steer"] == "head":
		return "Spread your arms, then flap or look down to launch"
	return "Spread your arms, then flap or tip your hands down to launch"


func telemetry(_prev_speed: float, _dt: float) -> Dictionary:
	return {
		"speed": model.speed,
		"tangential_accel": model.tangential_accel,
		"path_pitch_deg": rad_to_deg(model.path_pitch),
		"flap": 1 if model.flap_started else 0,
	}
