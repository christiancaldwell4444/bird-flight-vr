# PROTOTYPE - NOT FOR PRODUCTION
# Question: can bird flight feel intuitive and enjoyable in VR without sickness?
# Date: 2026-12-10, version-agnostic since 2026-12-15
class_name BirdRig
extends CharacterBody3D
## The player's bird: XR origin, camera, hands, beak, vignette, fade, HUD and
## the version list. How the bird flies belongs to the active FlightController
## (data/versions.json); this rig only gathers input, moves, and keeps comfort.
##
## Comfort rules it enforces for every version (design/ledger.md):
##   C1 only yaw is ever applied to the rig, never roll or pitch. Two logged
##      overrides: a version may roll the view through view_roll() (O2) and
##      pitch it through view_pitch() (O3), both about the player's own head.
##   C4 a crash fades to black before contact and never clips through walls.
##   C5 the vignette closes with turning and acceleration.
##   C6 a beak gives a fixed reference in the lower view.
##   C8 on a perch nothing moves until the player launches.
## Modes: "xr" (headset), "desktop" (keyboard), "bot" (QA feeds bot_intent).

signal crashed

const VIGNETTE_SCENE := preload("res://addons/godot-xr-tools/effects/vignette.tscn")
const FADE_SCENE := preload("res://addons/godot-xr-tools/effects/fade.tscn")
## Beak colour: black (Luna, playtest 1: helpful, less distracting, crow).
const BEAK_COLOR := Color(0.05, 0.05, 0.06)

var mode := "desktop"
var entry: Dictionary = {}
var version_id := ""
var controller: FlightController
var cfg: Dictionary
var course: Course
var bot_intent: Dictionary = {}
## QA pose mode: raw head/hand transforms and triggers (PosePuppet.input()).
## When set it replaces bot_intent, so the version reads poses like in a headset.
var bot_pose: Dictionary = {}

var origin: XROrigin3D
var camera: XRCamera3D
var left: XRController3D
var right: XRController3D
var vignette: Node3D
var fade_node: Node3D
var hud: Label3D
var version_list: VersionList
var instruments: FlightInstruments
var recorder: SessionRecorder
## Where the player's head was when "forward" was last set (rig space).
var neutral_head := Transform3D(Basis(), Vector3(0, 1.6, 0))
var altitude := 0.0
var head_shape: CollisionShape3D

var vignette_radius := 1.0
var fade := 0.0
var crash_state := ""  # "", "black", "fading_in"
var crash_timer := 0.0
var contact_this_tick := false
var flight_time := 0.0

var recording := false
var telemetry: Array[Dictionary] = []
var _t := 0.0
var _vig_hold := 0.0
var _last_yaw_rate := 0.0
var _last_speed := 0.0
var _tangential := 0.0
var _last_tel: Dictionary = {}
## Tracking space -> the player's body space (front = where the player faces).
var frame := BodyFrame.new()
## Re-align the frame on the next tick that has a real head pose.
var _align_pending := true
## Seconds the bird's front takes to follow the player's facing on a perch.
const PERCH_FOLLOW_S := 0.2
## Fastest the view rolls or pitches back to level (or in) after a version switch, degrees per second.
const VIEW_EASE_DEG := 60.0
## Right stick: how far counts as a flick, and how far back re-arms it.
const FLICK_ON := 0.7
const FLICK_OFF := 0.3
## Roll of the view right now, radians (0 except in versions with view_roll()).
var view_roll := 0.0
var _view_easing := false
var _last_view_roll := 0.0
## Pitch of the view right now, radians, + = up (0 except in versions with view_pitch()).
var view_pitch := 0.0
var _last_view_pitch := 0.0
## Each stick re-arms by itself: [left, right].
var _flick_armed := [true, true]
## Dial values the player chose, by version id, kept for the session.
var dials: Dictionary = {}
## Steps of the view-pitch share (left stick) and the chosen one, shared by all
## versions whose view pitches; NAN = as tuned.
const VIEW_PITCH_STEPS := [0.0, 0.25, 0.5, 0.75, 1.0]
var view_pitch_share := NAN


func setup(p_mode: String, p_course: Course, p_version: String) -> void:
	mode = p_mode
	course = p_course
	_build_nodes()
	_use_version(p_version)
	respawn(true)
	if mode == "xr" or mode == "desktop":
		recorder = SessionRecorder.new()
		recorder.start(mode)


func _use_version(id: String) -> void:
	entry = VersionRegistry.entry(id)
	version_id = entry["id"]
	controller = VersionRegistry.make_controller(entry)
	cfg = controller.cfg
	if entry.has("dial"):
		controller.set_dial(entry["dial"]["key"], dial_value())
	if cfg.has("view_pitch_share") and not is_nan(view_pitch_share):
		controller.set_dial("view_pitch_share", view_pitch_share)
	version_list.refresh(version_id)


## Switches to another version: fade, then re-perch on the last ring passed.
## Physics state never carries across versions.
## Versions that can take over each other's flight (adopt()) swap instantly in
## mid-air instead, keeping all flight state, to be compared back to back.
func switch_version(id: String) -> void:
	var old := controller
	_use_version(id)
	_view_easing = true
	if controller.adopt(old):
		version_list.flash()
		return
	respawn()
	fade = 1.0
	crash_state = "fading_in"
	_apply_fade()
	version_list.flash()


## The current version's dial value (NAN if it has none).
func dial_value() -> float:
	if not entry.has("dial"):
		return NAN
	return float(dials.get(version_id, entry["dial"]["default"]))


## Steps the dial up (+1) or down (-1), stopping at its ends.
func step_dial(dir: int) -> void:
	if not entry.has("dial"):
		return
	var steps: Array = entry["dial"]["steps"]
	var i := 0
	for k in steps.size():
		if absf(float(steps[k]) - dial_value()) < absf(float(steps[i]) - dial_value()):
			i = k
	dials[version_id] = float(steps[clampi(i + dir, 0, steps.size() - 1)])
	controller.set_dial(entry["dial"]["key"], dial_value())


## The dial as shown on the instruments.
func dial_line() -> String:
	if not entry.has("dial"):
		return ""
	var d: Dictionary = entry["dial"]
	var text := ""
	if d.has("texts"):
		text = d["texts"][(d["steps"] as Array).map(func(x): return float(x)).find(dial_value())]
	else:
		text = str(d["format"]) % (dial_value() * float(d.get("scale", 1.0)))
	return "DIAL (right stick up/down): %s  %s" % [d["label"], text]


## Steps how much of the bird's pitch the view follows, up (+1) or down (-1).
func step_view_pitch(dir: int) -> void:
	if not cfg.has("view_pitch_share"):
		return
	var i := 0
	for k in VIEW_PITCH_STEPS.size():
		if absf(VIEW_PITCH_STEPS[k] - float(cfg["view_pitch_share"])) < absf(VIEW_PITCH_STEPS[i] - float(cfg["view_pitch_share"])):
			i = k
	view_pitch_share = VIEW_PITCH_STEPS[clampi(i + dir, 0, VIEW_PITCH_STEPS.size() - 1)]
	controller.set_dial("view_pitch_share", view_pitch_share)
	# A new share eases in like a version switch does.
	_view_easing = true


## The view-pitch setting as shown on the instruments ("" where the view never pitches).
func view_pitch_line() -> String:
	if not cfg.has("view_pitch_share"):
		return ""
	return "VIEW PITCH (left stick up/down): %d%%" % int(round(float(cfg["view_pitch_share"]) * 100.0))


## Moves through the version list (+1 next, -1 previous), wrapping.
func cycle_version(dir: int) -> void:
	var list := VersionRegistry.entries()
	var i := VersionRegistry.index_of(version_id)
	switch_version(list[posmod(i + dir, list.size())]["id"])


func _build_nodes() -> void:
	collision_layer = 1
	collision_mask = 1
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	head_shape = CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.5
	head_shape.shape = sphere
	head_shape.position = Vector3(0, 1.6, 0)
	add_child(head_shape)

	origin = XROrigin3D.new()
	add_child(origin)
	camera = XRCamera3D.new()
	camera.position = Vector3(0, 1.6, 0)
	camera.far = 2500.0
	camera.near = 0.05
	origin.add_child(camera)
	left = XRController3D.new()
	left.tracker = &"left_hand"
	left.pose = &"aim"
	origin.add_child(left)
	right = XRController3D.new()
	right.tracker = &"right_hand"
	right.pose = &"aim"
	origin.add_child(right)
	for hand in [left, right]:
		var m := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = Vector3(0.05, 0.03, 0.18)
		m.mesh = b
		hand.add_child(m)
	left.button_pressed.connect(_on_button.bind(-1))
	right.button_pressed.connect(_on_button.bind(1))

	# Beak (C6): small cone low in view, past the near-focus distance.
	var beak := MeshInstance3D.new()
	beak.name = "Beak"
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.035
	cone.height = 0.2
	beak.mesh = cone
	var bm := StandardMaterial3D.new()
	bm.albedo_color = BEAK_COLOR
	beak.material_override = bm
	beak.position = Vector3(0, -0.13, -0.32)
	beak.rotation_degrees = Vector3(-90, 0, 0)
	camera.add_child(beak)

	vignette = VIGNETTE_SCENE.instantiate()
	vignette.set("auto_adjust", false)
	camera.add_child(vignette)
	fade_node = FADE_SCENE.instantiate()
	camera.add_child(fade_node)

	# Instruments and the HUD line sit in the rig's space like a cockpit, never on the head.
	instruments = FlightInstruments.new()
	add_child(instruments)
	instruments.build(camera)
	instruments.set_neutral(neutral_head)
	hud = Label3D.new()
	hud.position = Vector3(0, 0.70, -2.0)
	hud.pixel_size = 0.0016
	hud.font_size = 34
	hud.outline_size = 8
	hud.no_depth_test = true
	hud.modulate = Color(1, 1, 1, 0.85)
	instruments.frame.add_child(hud)

	# Version list and controls card: in body space, ahead of the player.
	version_list = VersionList.new()
	version_list.name = "VersionList"
	add_child(version_list)

	if mode == "xr":
		var xr := XRServer.find_interface("OpenXR")
		if xr:
			# Headset put on, or the player used the headset's own recentre.
			for sig in [&"session_focussed", &"pose_recentered"]:
				if xr.has_signal(sig):
					xr.connect(sig, func() -> void:
						if sig == &"pose_recentered" or controller.perched:
							recenter())


func respawn(at_start: bool = false) -> void:
	if at_start and course:
		course.reset_progress()
		flight_time = 0.0
	var cp: Dictionary = course.checkpoint() if course else {"pos": Vector3(0, 122, 0), "heading": 0.0}
	place(cp["pos"], cp["heading"])
	_last_speed = 0.0
	_last_tel = controller.telemetry(0.0, 1.0)


## Perches the bird with the player's eyes near pos, the player's own facing
## towards heading (aligned on the next tick with a head pose).
func place(pos: Vector3, p_heading: float) -> void:
	global_position = pos - Vector3(0, 1.6, 0)
	controller.perch(p_heading)
	global_basis = Basis(Vector3.UP, controller.heading)
	view_roll = 0.0
	_last_view_roll = 0.0
	view_pitch = 0.0
	_last_view_pitch = 0.0
	_align_pending = true


## True once the headset (or the QA puppet) reports a real head pose.
func _head_valid() -> bool:
	if mode != "xr":
		return true
	var tr := XRServer.get_tracker(&"head") as XRPositionalTracker
	if tr == null:
		return false
	var p := tr.get_pose(&"default")
	return p != null and p.has_tracking_data


## Head pose in the rig's space, as seen (with any view tilt).
func head_pose() -> Transform3D:
	return origin.transform * camera.transform


## Head pose in body space: what the player's neck does, without view tilt.
func body_head() -> Transform3D:
	return frame.xform * camera.transform


## How the view is tilted with the bird: pitch, then roll about the pitched line of flight.
func view_tilt() -> Basis:
	return Basis(Vector3.RIGHT, view_pitch) * Basis(Vector3.FORWARD, view_roll)


## Places the tracking space: body frame, then the view tilt about the head, so
## the head itself never moves.
func _place_origin() -> void:
	var p := body_head().origin
	origin.transform = Transform3D(Basis(), p) * Transform3D(view_tilt(), Vector3.ZERO) \
		* Transform3D(Basis(), -p) * frame.xform


func _tilt_view(dt: float) -> void:
	var want := controller.view_roll()
	var want_pitch := controller.view_pitch()
	if _view_easing:
		view_roll = move_toward(view_roll, want, deg_to_rad(VIEW_EASE_DEG) * dt)
		view_pitch = move_toward(view_pitch, want_pitch, deg_to_rad(VIEW_EASE_DEG) * dt)
		_view_easing = not (is_equal_approx(view_roll, want) and is_equal_approx(view_pitch, want_pitch))
	else:
		view_roll = want
		view_pitch = want_pitch
	if view_roll != 0.0 or _last_view_roll != 0.0 or view_pitch != 0.0 or _last_view_pitch != 0.0:
		_place_origin()


## Turns the tracking space so the player's facing is the bird's front. The
## bird's own heading does not change.
func _align() -> void:
	_align_pending = false
	frame.align(camera.transform)
	_place_origin()
	neutral_head = body_head()
	controller.recenter(neutral_head)
	instruments.set_neutral(neutral_head)


## hand: -1 left controller, +1 right controller.
func _on_button(button: String, hand: int) -> void:
	if button == "by_button":
		# Y (left) = next version, B (right) = previous.
		cycle_version(1 if hand < 0 else -1)
	elif button == "ax_button" and crash_state == "":
		respawn()
	elif button == "primary_click":
		# Left stick click: instruments on/off. Right stick click: forward = where I look.
		if hand < 0:
			instruments.visible = not instruments.visible
		else:
			recenter()


func _unhandled_input(event: InputEvent) -> void:
	if mode != "desktop":
		return
	if event.is_action_pressed("desk_variant"):
		cycle_version(1)
	elif event.is_action_pressed("desk_respawn"):
		respawn()
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_F1:
			instruments.visible = not instruments.visible
		elif event.physical_keycode == KEY_C:
			recenter()
		elif event.physical_keycode == KEY_BRACKETRIGHT:
			step_dial(1)
		elif event.physical_keycode == KEY_BRACKETLEFT:
			step_dial(-1)
		elif event.physical_keycode == KEY_PERIOD:
			step_view_pitch(1)
		elif event.physical_keycode == KEY_COMMA:
			step_view_pitch(-1)


## Makes where the player faces now the bird's front, behind a short blink
## (the view turns; the bird's heading does not).
func recenter() -> void:
	_align_pending = true
	fade = 1.0
	_apply_fade()


## A stick pushed up or down: one step per flick. Right (hand 1) = the dial,
## left (hand 0) = the view-pitch share.
func _read_flick(y: float, hand: int = 1) -> void:
	if _flick_armed[hand] and absf(y) > FLICK_ON:
		_flick_armed[hand] = false
		if hand == 1:
			step_dial(1 if y > 0.0 else -1)
		else:
			step_view_pitch(1 if y > 0.0 else -1)
	elif absf(y) < FLICK_OFF:
		_flick_armed[hand] = true


func _gather_input(dt: float) -> Dictionary:
	var input := {
		"head": camera.transform, "left": left.transform, "right": right.transform,
		"lt": 0.0, "rt": 0.0, "tracked": false,
	}
	match mode:
		"bot":
			if bot_pose.is_empty():
				input["intent"] = bot_intent
			else:
				input = bot_pose.duplicate()
				# The camera follows the puppet's head, as the headset would.
				camera.transform = input["head"]
		"xr":
			input["tracked"] = left.get_has_tracking_data() and right.get_has_tracking_data()
			input["lt"] = left.get_float(&"trigger")
			input["rt"] = right.get_float(&"trigger")
			_read_flick(right.get_vector2(&"primary").y, 1)
			_read_flick(left.get_vector2(&"primary").y, 0)
		_:
			input["intent"] = controller.desktop_intent(dt)
	return input


func _physics_process(dt: float) -> void:
	_t += dt
	contact_this_tick = false
	var raw := _gather_input(dt)
	if _align_pending and _head_valid():
		_align()
	# Keep the collider on the player's real head position.
	head_shape.position = head_pose().origin

	if crash_state != "":
		_tick_crash(dt)
		_update_comfort(dt)
		_record({}, _last_tel)
		return

	if controller.perched and _head_valid():
		# On the perch the bird's front follows where the player faces: the bird
		# turns and the tracking space counter-turns, so the world stays still.
		var d := frame.follow(camera.transform, PERCH_FOLLOW_S, dt)
		_place_origin()
		controller.turn_on_perch(d)
		global_basis = Basis(Vector3.UP, controller.heading)
		neutral_head = body_head()
		instruments.set_neutral(neutral_head)
	var input := frame.to_body(raw)
	var prev_head := camera.global_position
	var vel := controller.step(input, dt)
	_tilt_view(dt)
	if not controller.perched:
		flight_time += dt
	var tel := controller.telemetry(_last_speed, dt)
	_tangential = float(tel["tangential_accel"])
	_last_speed = float(tel["speed"])
	_last_tel = tel

	# C4: fade before impact if the path ahead is blocked.
	var danger := vel.length() > 0.0 and test_move(global_transform, vel * float(cfg["crash_lookahead"]))
	fade = move_toward(fade, 1.0 if danger else 0.0, float(cfg["crash_fade_rate"]) * dt)

	var col := move_and_collide(vel * dt)
	global_basis = Basis(Vector3.UP, controller.heading)
	if col:
		_begin_crash()
	elif course:
		course.track(prev_head, camera.global_position)

	_update_comfort(dt)
	_update_hud()
	_update_instruments(dt)
	_record(input.get("intent", {}), tel)
	_last_view_roll = view_roll
	_last_view_pitch = view_pitch
	if recorder:
		recorder.log_tick(self, input, dt)


func _update_instruments(dt: float) -> void:
	if not instruments.visible:
		return
	var from := camera.global_position
	var space := get_world_3d().direct_space_state
	var below := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -3000, 0), collision_mask, [get_rid()]))
	altitude = from.y - (below["position"] as Vector3).y if below else from.y
	# Seconds until the present path meets something solid (looks 4 s ahead).
	var impact := INF
	var v := controller.velocity
	if v.length() > 2.0:
		var ahead := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + v * 4.0, collision_mask, [get_rid()]))
		if ahead:
			impact = from.distance_to(ahead["position"]) / v.length()
	var ring: Variant = null
	if course and not course.finished():
		ring = global_transform.affine_inverse() * course.ring_centers[course.next_ring]
	instruments.refresh(controller.debug_state(), {
		"altitude": altitude, "heading": controller.heading, "dt": dt, "head": head_pose(), "ring": ring,
		"rings": course.next_ring if course else 0, "ring_count": course.ring_centers.size() if course else 0,
		"time": flight_time, "impact_s": impact, "perched": controller.perched, "version": VersionList.line(version_id),
		"dial": dial_line(), "view_roll": view_roll, "view_pitch": view_pitch, "view_pitch_line": view_pitch_line(),
	})


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE or what == NOTIFICATION_WM_CLOSE_REQUEST:
		if recorder:
			recorder.close()


func _begin_crash() -> void:
	contact_this_tick = true
	fade = 1.0
	crash_state = "black"
	crash_timer = float(cfg["respawn_black_time"])
	_apply_fade()
	crashed.emit()


func _tick_crash(dt: float) -> void:
	crash_timer -= dt
	if crash_state == "black":
		fade = 1.0
		if crash_timer <= 0.0:
			respawn()
			crash_state = "fading_in"
	elif crash_state == "fading_in":
		fade = move_toward(fade, 0.0, dt / float(cfg["respawn_fade_in"]))
		if fade <= 0.0:
			crash_state = ""
	_apply_fade()


func _apply_fade() -> void:
	XRToolsFade.set_fade(self, Color(0, 0, 0, fade))


func _process(dt: float) -> void:
	version_list.tick(dt, controller.perched, neutral_head.origin)
	version_list.basis = view_tilt()


func _update_comfort(dt: float) -> void:
	# C5: close with yaw rate and acceleration, open again after a short hold.
	var yaw_part := absf(rad_to_deg(controller.yaw_rate)) / float(cfg["vignette_yaw_full_deg"])
	var accel_part := absf(_tangential) / float(cfg["vignette_accel_full"])
	# A rolling or pitching view closes it too (only versions with view_roll() or view_pitch()).
	var roll_part := rad_to_deg(maxf(absf(view_roll - _last_view_roll), absf(view_pitch - _last_view_pitch))) / dt / float(cfg.get("view_roll_rate_deg", 120.0))
	var closure := clampf(maxf(maxf(yaw_part, roll_part), accel_part) * float(cfg["vignette_strength"]), 0.0, 1.0)
	var target := 1.0 - closure * (1.0 - float(cfg["vignette_min_radius"]))
	if target < vignette_radius:
		vignette_radius = move_toward(vignette_radius, target, float(cfg["vignette_close_rate"]) * dt)
		_vig_hold = float(cfg["vignette_open_delay"])
	elif _vig_hold > 0.0:
		_vig_hold -= dt
	else:
		vignette_radius = move_toward(vignette_radius, target, float(cfg["vignette_open_rate"]) * dt)
	vignette.set("radius", vignette_radius)
	_apply_fade()


func _update_hud() -> void:
	var line := ""
	if course:
		line = "rings %d of %d    %d s" % [course.next_ring, course.ring_centers.size(), int(flight_time)]
	var extra := controller.hud_text()
	if extra != "":
		line += "    " + extra
	if controller.perched:
		line = controller.perch_hint()
	elif course and course.finished():
		line += "    Course complete!  X: back to the last ring"
	hud.text = line


func _record(intent: Dictionary = {}, tel: Dictionary = {}) -> void:
	if not recording:
		return
	var e := global_basis.get_euler()
	var dbg := controller.debug_state()
	var yaw_acc := (controller.yaw_rate - _last_yaw_rate) / get_physics_process_delta_time()
	_last_yaw_rate = controller.yaw_rate
	telemetry.append({
		"t": _t,
		"x": global_position.x, "y": global_position.y + 1.6, "z": global_position.z,
		"speed": float(tel.get("speed", 0.0)),
		"heading_deg": rad_to_deg(controller.heading),
		"yaw_rate_deg": rad_to_deg(controller.yaw_rate),
		"yaw_accel_deg": rad_to_deg(yaw_acc),
		"path_pitch_deg": float(tel.get("path_pitch_deg", 0.0)),
		"tangential_accel": float(tel.get("tangential_accel", 0.0)),
		"vertical_vel": controller.velocity.y,
		"rig_roll_deg": rad_to_deg(e.z) + rad_to_deg(view_roll),
		"view_roll_rate_deg": rad_to_deg(view_roll - _last_view_roll) / get_physics_process_delta_time(),
		# 1 while an O2 version rolls the view, or the view eases back after one.
		"view_roll_o2": 1 if controller.cfg.get("view_rolls", false) or _view_easing else 0,
		"view_roll_easing": 1 if _view_easing else 0,
		"view_roll_share": float(cfg.get("view_roll_share", 0.0)) if cfg.get("view_rolls", false) else 0.0,
		"rig_pitch_deg": rad_to_deg(e.x) + rad_to_deg(view_pitch),
		"view_pitch_rate_deg": rad_to_deg(view_pitch - _last_view_pitch) / get_physics_process_delta_time(),
		"view_pitch_share": float(cfg.get("view_pitch_share", 0.0)),
		"vignette": vignette_radius,
		"fade": fade,
		"contact": 1 if contact_this_tick else 0,
		"crash_state": crash_state,
		"perched": 1 if controller.perched else 0,
		"rings": course.next_ring if course else 0,
		"flap": int(tel.get("flap", 0)),
		"spread": float(intent.get("spread", -1.0)),
		"bank": float(intent.get("bank", intent.get("arm", 0.0))),
		"pitch_in": float(intent.get("pitch", 0.0)),
		"bank_deg": float(dbg.get("bank_deg", 0.0)),
		"nose_pitch_deg": float(dbg.get("nose_pitch_deg", 0.0)),
		"bank_target_deg": float(dbg.get("bank_target_deg", 0.0)),
		"gaze_deg": rad_to_deg(BodyFrame.facing(camera.global_transform)),
		"rudder_deg_s": float(dbg.get("rudder_deg_s", 0.0)),
	})
