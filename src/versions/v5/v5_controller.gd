# PROTOTYPE - NOT FOR PRODUCTION
# Question: which one change makes v4-C's gliding better still?
# Date: 2026-12-19
class_name V5Controller
extends V4Controller
## Version 5 (after playtest 4: v4-C was best by a wide margin). The base (A) is
## v4-C with slightly tighter banking, slightly more sink and a rest pose that
## also works seated. Each other variant adds one change, by data flag:
##   tilt_wings  (B) tilting the controllers pitches the wings (V5WingTilt)
##   view_rolls  (C) the player's view rolls with the bird's bank
##   wings_fly   (D) the wings steer all three axes (arm tilt, controller tilt,
##               arm sweep) and the head only fine-tunes them, unless yanked
## Builds on v4's frozen files; everything not overridden here is v4-C.

const HEAD_AXES := ["pitch", "yaw", "roll"]

var tilt: V5WingTilt
## Roll of the player's view, radians, + = right side down (variant C).
var view_bank := 0.0
## Variant D, per head axis: smoothed angle and decaying kick, degrees.
var _head := {"pitch": 0.0, "yaw": 0.0, "roll": 0.0}
var _kick := {"pitch": 0.0, "yaw": 0.0, "roll": 0.0}
var _head_known := false


func setup(config: Dictionary) -> void:
	super.setup(config)
	model = V5FlightModel.new(cfg)
	tilt = V5WingTilt.new(cfg)


func perch(new_heading: float) -> void:
	tilt.reset()
	_forget_head()
	view_bank = 0.0
	super.perch(new_heading)


func _forget_head() -> void:
	_head_known = false
	for k in HEAD_AXES:
		_kick[k] = 0.0


## Shares of 1: how far the arms are up, also for a seated player. Hands far
## apart count as up until they hang as low as in v4; hands close together
## (lap, armrests) count as resting much sooner.
func raised_at(drop: float, sep: float) -> float:
	var wide := smoothstep(_c("rest_narrow_sep"), _c("rest_wide_sep"), sep)
	return 1.0 - smoothstep(lerpf(_c("narrow_raised_drop"), _c("arms_raised_drop"), wide),
		lerpf(_c("narrow_rest_drop"), _c("arms_rest_drop"), wide), drop)


## Head roll in degrees, + = right ear down.
static func head_roll_deg(head: Transform3D) -> float:
	return -rad_to_deg(asin(clampf(head.basis.x.y, -1.0, 1.0)))


## Horizontal angle of the line between the hands, + = left hand forward.
static func sweep_deg(left: Vector3, right: Vector3) -> float:
	var d := right - left
	return rad_to_deg(atan2(d.z, maxf(d.x, 0.3)))


## Readings -> controls: v4-C's, then this variant's one change.
func controls_from(r: Dictionary) -> Dictionary:
	var out := super.controls_from(r)
	var auth := float(r["raised"])
	var both := dead((float(r.get("tilt_l_deg", 0.0)) + float(r.get("tilt_r_deg", 0.0))) * 0.5, _c("tilt_deadzone_deg"))
	out["wing_pitch_deg"] = 0.0
	if cfg["tilt_wings"]:
		var most := _c("wing_pitch_max_deg")
		out["wing_pitch_deg"] = clampf(both * _c("wing_pitch_gain") * _c("wing_pitch_sensitivity"), -most, most) * auth
	if cfg["wings_fly"]:
		var h := _c("head_authority")
		var max_pitch := _c("max_pitch_deg")
		out["pitch_target_deg"] = clampf(both * _c("tilt_nose_gain") + h * _fine("pitch", r), -max_pitch, max_pitch) * auth
		# Left hand forward turns right; looking left turns left.
		var sweep := clampf(dead(float(r.get("sweep_deg", 0.0)), _c("sweep_deadzone_deg")) * _c("sweep_gain"), -_c("sweep_max_deg"), _c("sweep_max_deg"))
		out["rudder_deg_s"] = (sweep - h * _fine("yaw", r)) * auth
		var max_bank := _c("max_bank_deg")
		out["bank_target_deg"] = clampf(float(out["bank_target_deg"]) + h * _fine("roll", r) * auth, -max_bank, max_bank)
	return out


## Variant D: what one head axis asks for. Small within the normal range, more
## beyond head_big_deg, plus the kick of a fast yank.
func _fine(axis: String, r: Dictionary) -> float:
	var x := float(r.get("head_%s_deg" % axis, 0.0))
	return dead(x, _c("fine_%s_deadzone_deg" % axis)) * _c("fine_%s_gain" % axis) \
		+ dead(x, _c("head_big_deg")) * _c("big_%s_gain" % axis) + float(_kick[axis])


## Variant D: a head movement away from forward that is faster than the yank
## speed builds a kick, which dies out over yank_decay_s.
func _read_yank(r: Dictionary, dt: float) -> void:
	var k := 1.0 - exp(-dt / _c("head_smooth_s"))
	for axis in HEAD_AXES:
		var x := float(r.get("head_%s_deg" % axis, 0.0))
		if not _head_known:
			_head[axis] = x
		var was := float(_head[axis])
		_head[axis] = was + (x - was) * k
		var rate := (float(_head[axis]) - was) / dt
		_kick[axis] = float(_kick[axis]) * exp(-dt / _c("yank_decay_s"))
		if rate * float(_head[axis]) > 0.0:
			var most := _c("yank_%s_max" % axis)
			_kick[axis] = clampf(float(_kick[axis]) + dead(rate, _c("yank_%s_speed_deg" % axis)) * _c("yank_gain") * dt, -most, most)
	_head_known = true


func step(input: Dictionary, dt: float) -> Vector3:
	var t := Vector2.ZERO
	if input.has("intent"):
		var it: Dictionary = input["intent"]
		readings = normalize_intent(it)
		t = Vector2.ONE * float(it.get("hand_pitch_deg", 0.0))
		readings["sweep_deg"] = float(it.get("sweep_deg", 0.0))
		readings["head_roll_deg"] = float(it.get("head_roll_deg", 0.0))
	elif not input.get("tracked", false):
		# Hands lost: glide straight on, nothing steers.
		readings = normalize_intent({"arm_authority": 0.0})
		_forget_head()
	else:
		var l: Transform3D = input["left"]
		var r: Transform3D = input["right"]
		var head: Transform3D = input["head"]
		readings = reader.read(head, l, r, float(input["lt"]), float(input["rt"]))
		readings["raised"] = raised_at(head.origin.y - (l.origin.y + r.origin.y) * 0.5, l.origin.distance_to(r.origin))
		readings["rest"] = 1.0 - float(readings["raised"])
		readings["arm_authority"] = float(readings["raised"]) * smoothstep(_c("arm_roll_spread_from"), _c("arm_roll_spread_full"), float(readings["spread"]))
		t = tilt.read(l, r, float(readings["raised"]), model.perched, dt)
		readings["sweep_deg"] = sweep_deg(l.origin, r.origin)
		readings["head_roll_deg"] = head_roll_deg(head)
	readings["tilt_l_deg"] = t.x
	readings["tilt_r_deg"] = t.y
	if cfg["wings_fly"] and not model.perched:
		_read_yank(readings, dt)
	_trim(dt)
	controls = controls_from(readings)
	model.step(controls, dt)
	if model.perched and not input.has("intent") and input.get("tracked", false):
		reader.follow_neutral(input["head"], dt)
	_roll_view(dt)
	_sync()
	return velocity


func _roll_view(dt: float) -> void:
	if not cfg["view_rolls"]:
		# The rig eases the view back to level after a switch.
		view_bank = 0.0
		return
	var want := model.bank * _c("view_roll_share")
	view_bank = V4FlightModel.follow(view_bank, want, _c("view_roll_tau_s"), deg_to_rad(_c("view_roll_rate_deg")), dt)


func view_roll() -> float:
	return view_bank


## Forward = where the player looks now, level wings = how the hands are held now.
func recenter(head: Transform3D) -> void:
	super.recenter(head)
	tilt.reset()
	_forget_head()


## Mid-air swap with v4 and v5 variants.
func adopt(other: FlightController) -> bool:
	if not super.adopt(other):
		return false
	_forget_head()
	view_bank = other.view_roll()
	if other is V5Controller:
		tilt = (other as V5Controller).tilt
		tilt.cfg = cfg
	else:
		tilt.reset()
	# Keeps the controls valid for this variant until the next tick.
	controls = controls_from(readings)
	return true


func desktop_intent(dt: float) -> Dictionary:
	var it := super.desktop_intent(dt)
	var k := func(key: Key) -> float: return 1.0 if Input.is_physical_key_pressed(key) else 0.0
	it["hand_pitch_deg"] = (k.call(KEY_DOWN) - k.call(KEY_UP)) * 30.0
	it["sweep_deg"] = (k.call(KEY_RIGHT) - k.call(KEY_LEFT)) * 35.0
	it["head_roll_deg"] = (k.call(KEY_X) - k.call(KEY_Z)) * 25.0
	return it


func debug_state() -> Dictionary:
	var d := super.debug_state()
	d["wing_pitch_deg"] = rad_to_deg((model as V5FlightModel).wing_pitch)
	d["tilt_l_deg"] = float(readings.get("tilt_l_deg", 0.0))
	d["tilt_r_deg"] = float(readings.get("tilt_r_deg", 0.0))
	d["tilt_used"] = bool(cfg["tilt_wings"]) or bool(cfg["wings_fly"])
	d["sweep_deg"] = float(readings.get("sweep_deg", 0.0))
	d["head_roll_deg"] = float(readings.get("head_roll_deg", 0.0))
	d["view_roll_deg"] = rad_to_deg(view_bank)
	# The turn the arms and head ask for, if the wings have the lift for it.
	var asked := rad_to_deg(V4FlightModel.G * tan(deg_to_rad(float(controls["bank_target_deg"]))) * _c("turn_tightness") / maxf(velocity.length(), 5.0))
	d["turn_asked_deg"] = clampf(asked + float(controls["rudder_deg_s"]), -_c("max_turn_rate_deg"), _c("max_turn_rate_deg"))
	return d
