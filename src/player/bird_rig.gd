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
##   C1 only yaw is ever applied to the rig, never roll or pitch.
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

var origin: XROrigin3D
var camera: XRCamera3D
var left: XRController3D
var right: XRController3D
var vignette: Node3D
var fade_node: Node3D
var hud: Label3D
var version_list: VersionList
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


func setup(p_mode: String, p_course: Course, p_version: String) -> void:
	mode = p_mode
	course = p_course
	_build_nodes()
	_use_version(p_version)
	respawn(true)


func _use_version(id: String) -> void:
	entry = VersionRegistry.entry(id)
	version_id = entry["id"]
	controller = VersionRegistry.make_controller(entry)
	cfg = controller.cfg
	version_list.refresh(version_id)


## Switches to another version: fade, then re-perch on the last ring passed.
## Physics state never carries across versions.
func switch_version(id: String) -> void:
	_use_version(id)
	respawn()
	fade = 1.0
	crash_state = "fading_in"
	_apply_fade()
	version_list.flash()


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

	hud = Label3D.new()
	hud.position = Vector3(0, -0.42, -1.3)
	hud.rotation_degrees = Vector3(-15, 0, 0)
	hud.pixel_size = 0.0012
	hud.font_size = 40
	hud.outline_size = 8
	hud.no_depth_test = true
	hud.modulate = Color(1, 1, 1, 0.85)
	camera.add_child(hud)

	# Version list: in the rig's space (yaw only), ahead and a little low.
	version_list = VersionList.new()
	version_list.name = "VersionList"
	version_list.position = Vector3(0.0, 1.15, -1.6)
	version_list.rotation_degrees = Vector3(-20, 0, 0)
	origin.add_child(version_list)


func respawn(at_start: bool = false) -> void:
	if at_start and course:
		course.reset_progress()
		flight_time = 0.0
	var cp: Dictionary = course.checkpoint() if course else {"pos": Vector3(0, 122, 0), "heading": 0.0}
	global_position = (cp["pos"] as Vector3) - Vector3(0, 1.6, 0)
	controller.perch(cp["heading"])
	global_basis = Basis(Vector3.UP, controller.heading)
	_last_speed = 0.0
	_last_tel = controller.telemetry(0.0, 1.0)


## hand: -1 left controller, +1 right controller.
func _on_button(button: String, hand: int) -> void:
	if button == "by_button":
		# Y (left) = next version, B (right) = previous.
		cycle_version(1 if hand < 0 else -1)
	elif button == "ax_button" and crash_state == "":
		respawn()


func _unhandled_input(event: InputEvent) -> void:
	if mode != "desktop":
		return
	if event.is_action_pressed("desk_variant"):
		cycle_version(1)
	elif event.is_action_pressed("desk_respawn"):
		respawn()


func _gather_input(dt: float) -> Dictionary:
	var input := {
		"head": camera.transform, "left": left.transform, "right": right.transform,
		"lt": 0.0, "rt": 0.0, "tracked": false,
	}
	match mode:
		"bot":
			input["intent"] = bot_intent
		"xr":
			input["tracked"] = left.get_has_tracking_data() and right.get_has_tracking_data()
			input["lt"] = left.get_float(&"trigger")
			input["rt"] = right.get_float(&"trigger")
		_:
			input["intent"] = controller.desktop_intent(dt)
	return input


func _physics_process(dt: float) -> void:
	_t += dt
	contact_this_tick = false
	# Keep the collider on the player's real head position.
	head_shape.position = camera.position

	if crash_state != "":
		_tick_crash(dt)
		_update_comfort(dt)
		_record({}, _last_tel)
		return

	var input := _gather_input(dt)
	var prev_head := camera.global_position
	var vel := controller.step(input, dt)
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
	_record(input.get("intent", {}), tel)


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
	version_list.tick(dt, controller.perched)


func _update_comfort(dt: float) -> void:
	# C5: close with yaw rate and acceleration, open again after a short hold.
	var yaw_part := absf(rad_to_deg(controller.yaw_rate)) / float(cfg["vignette_yaw_full_deg"])
	var accel_part := absf(_tangential) / float(cfg["vignette_accel_full"])
	var closure := clampf(maxf(yaw_part, accel_part) * float(cfg["vignette_strength"]), 0.0, 1.0)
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
	var rings: String = "%d/%d" % [course.next_ring, course.ring_centers.size()] if course else "-"
	var line := "%s   rings %s   %d s" % [entry["label"], rings, int(flight_time)]
	var extra := controller.hud_text()
	if extra != "":
		line += "   " + extra
	if controller.perched:
		line += "\n" + controller.launch_hint()
	elif course and course.finished():
		line += "\nCourse complete!  Press X to restart from the last ring"
	hud.text = line


func _record(intent: Dictionary = {}, tel: Dictionary = {}) -> void:
	if not recording:
		return
	var e := global_basis.get_euler()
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
		"rig_roll_deg": rad_to_deg(e.z),
		"rig_pitch_deg": rad_to_deg(e.x),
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
	})
