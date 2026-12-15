# PROTOTYPE - NOT FOR PRODUCTION
# Question: does trigger flight with arm-spread grip and blended steering feel natural in VR?
# Date: 2026-12-15
class_name V2Controller
extends FlightController
## Version 2 (after playtest 1): right trigger flies, left trigger glides,
## arm spread is grip on the air, steering blends arm tilt and head.
## Pipeline: V2PoseReader (poses -> intent) -> V2Steering (turn) -> V2FlightModel.

var reader: V2PoseReader
var steering: V2Steering
var model: V2FlightModel
var _desk_spread := 0.5


func setup(config: Dictionary) -> void:
	super.setup(config)
	reader = V2PoseReader.new(cfg)
	steering = V2Steering.new(cfg)
	model = V2FlightModel.new(cfg)


func perch(new_heading: float) -> void:
	model.perch(new_heading)
	steering.reset()
	reader.span_max = 0.0
	_sync()


func start_flying(speed: float) -> void:
	model.start_flying(speed)
	_sync()


## Fills defaults and converts a JSON "look" array, so bots and the keyboard
## can give only the keys they care about.
static func normalize_intent(it: Dictionary) -> Dictionary:
	var look: Variant = it.get("look", Vector3(0, 0, -1))
	if look is Array:
		look = Vector3(float(look[0]), float(look[1]), float(look[2]))
	return {
		"spread": float(it.get("spread", 0.5)), "arm": float(it.get("arm", 0.0)),
		"head": float(it.get("head", 0.0)), "pitch": float(it.get("pitch", 0.0)),
		"lt": float(it.get("lt", 0.0)), "rt": float(it.get("rt", 0.0)),
		"look": (look as Vector3).normalized(), "rest": float(it.get("rest", 0.0)),
	}


func step(input: Dictionary, dt: float) -> Vector3:
	var it: Dictionary
	if input.has("intent"):
		it = normalize_intent(input["intent"])
	elif not input.get("tracked", false):
		# Hands lost: glide straight on, no thrust.
		it = normalize_intent({"lt": 1.0})
	else:
		if model.perched:
			reader.capture_neutral(input["head"])
		it = reader.read(input["head"], input["left"], input["right"], float(input["lt"]), float(input["rt"]))
	var turn := steering.update(it["arm"], it["head"], dt)
	model.step(turn, it["pitch"], it["spread"], it["lt"], it["rt"], it["look"], dt, it["rest"])
	_sync()
	return velocity


func _sync() -> void:
	heading = model.heading
	yaw_rate = model.yaw_rate
	perched = model.perched
	velocity = model.velocity


func desktop_intent(_dt: float) -> Dictionary:
	if Input.is_physical_key_pressed(KEY_1):
		_desk_spread = 0.0
	elif Input.is_physical_key_pressed(KEY_2):
		_desk_spread = 0.5
	elif Input.is_physical_key_pressed(KEY_3):
		_desk_spread = 1.0
	var k := func(key: Key) -> float: return 1.0 if Input.is_physical_key_pressed(key) else 0.0
	return {
		"spread": _desk_spread,
		"arm": k.call(KEY_D) - k.call(KEY_A),
		"head": k.call(KEY_E) - k.call(KEY_Q),
		"pitch": k.call(KEY_S) - k.call(KEY_W),
		"rt": k.call(KEY_SPACE),
		"lt": k.call(KEY_SHIFT),
	}


func hud_text() -> String:
	return "%d m/s" % int(round(velocity.length()))


func launch_hint() -> String:
	return "Pull the right trigger to fly.  Left trigger: glide.  Arms wider: more grip"


func telemetry(_prev_speed: float, _dt: float) -> Dictionary:
	return {
		"speed": model.velocity.length(),
		"tangential_accel": model.tangential_accel,
		"path_pitch_deg": rad_to_deg(model.pitch),
		"flap": 0,
	}
