# PROTOTYPE - NOT FOR PRODUCTION
# Question: can arm-driven bird flight (flap, glide, bank, dive) feel intuitive and enjoyable in VR without sickness?
# Date: 2026-12-10
extends Node
## Sight layer of the perception suite: saves fixed-pose screenshots for an
## agent (and Luna) to check against design/qa-shots-checklist.md.
## Needs a GPU, so run it windowed (not headless):
##   godot --path . --xr-mode off --resolution 1280x720 res://src/qa/shots.tscn

const MAIN := preload("res://src/main.tscn")
const OUT := "res://qa-out/shots"

## name, eye position, look-at target, vignette radius, fade
var poses := [
	["01_perch_start", Vector3(0, 122, -4), Vector3(0, 95, -60), 1.0, 0.0],
	["02_canyon_entry", Vector3(0, 32, -200), Vector3(0, 25, -320), 1.0, 0.0],
	["03_arch_approach", Vector3(245, 32, -380), Vector3(250, 28, -440), 1.0, 0.0],
	["04_hard_turn_vignette", Vector3(100, 72, -560), Vector3(170, 55, -580), 0.5, 0.0],
	["05_crash_fade_half", Vector3(0, 40, -320), Vector3(-32, 40, -320), 1.0, 0.5],
	["06_final_ring", Vector3(200, 75, -310), Vector3(180, 90, -260), 1.0, 0.0],
	["07_instruments", Vector3(0, 300, 400), Vector3(0, 290, 300), 1.0, 0.0],
	["08_warnings", Vector3(0, 60, 400), Vector3(0, 55, 300), 1.0, 0.0],
]

## Flight state shown on the instruments in shots 07 and 08.
const SHOT_STATE := {"speed": 18.0, "vertical_speed": 2.4, "heading_deg": 0.0, "bank_deg": 30.0,
	"nose_pitch_deg": 10.0, "thrust": 0.5, "brake": 0.12, "wing": 0.55, "rest": 0.0,
	"velocity": Vector3(2.0, 2.4, -17.6), "free_look_yaw_deg": 10.0, "free_look_pitch_deg": 8.0,
	"bank_target_deg": 42.0, "pitch_target_deg": 18.0, "slip_deg": -4.0, "path_turn_deg": 18.0,
	"lift_available": 2.6, "lift_needed": 1.15, "g_load": 1.2, "stall_speed": 9.7, "max_speed": 100.0, "arm_authority": 1.0,
	"turn_asked_deg": 27.0, "tilt_used": true, "wing_pitch_deg": 12.0, "tilt_l_deg": 22.0, "tilt_r_deg": 12.0,
	"wing_control": 0.82, "wing_control_max": 1.45, "head_control": 0.11, "width_drags": true, "width_thrusts": true,
	"drag_now": 3.4, "drag_width": 2.1, "thrust_used": 4.0, "thrust_ready": 8.0, "thrust_top": 21.0,
	"asked_split": {"bank": [38.0, 4.0], "nose": [15.0, 3.0], "turn": [0.0, -2.0]}}
## The same bird too slow, sinking towards a wall: warnings on.
const SHOT_SLOW := {"speed": 7.0, "vertical_speed": -3.5, "bank_deg": -12.0, "nose_pitch_deg": -8.0, "thrust": 0.0, "brake": 0.0,
	"needs_airspeed": true, "lift_available": 0.5, "slip_deg": 2.0, "path_turn_deg": -6.0, "velocity": Vector3(0.0, -3.5, -6.0),
	"bank_target_deg": -12.0, "pitch_target_deg": -10.0, "g_load": 0.6}


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	Main.boot_mode = "bot"
	Main.boot_version = "v6-d"
	var main: Main = MAIN.instantiate()
	add_child(main)
	await get_tree().physics_frame
	var bird := main.bird
	bird.set_physics_process(false)
	bird.set_process(false)
	for p in poses:
		var eye: Vector3 = p[1]
		var look: Vector3 = p[2]
		bird.global_position = eye - Vector3(0, 1.6, 0)
		bird.global_basis = Basis(Vector3.UP, Course.heading_to(eye, look))
		# Pitch the camera itself only for the screenshot, never in play.
		var horiz := Vector2(look.x - eye.x, look.z - eye.z).length()
		bird.camera.transform = Transform3D(Basis(), Vector3(0, 1.6, 0))
		bird.camera.rotation = Vector3(atan2(look.y - eye.y, horiz), 0, 0)
		bird.vignette.set("radius", p[3])
		bird.fade = p[4]
		bird._apply_fade()
		bird._update_hud()
		# The version list and controls card show on the perch (shot 01).
		var on_perch: bool = p[0] == "01_perch_start"
		bird.version_list.tick(0.0, on_perch)
		bird.hud.visible = p[0] in ["01_perch_start", "07_instruments", "08_warnings"]
		bird.instruments.visible = bird.hud.visible
		bird.instruments.set_neutral(Transform3D(Basis(), Vector3(0, 1.6, 0)))
		if bird.instruments.visible:
			var head_t := bird.camera.transform
			var state := bird.controller.debug_state()
			if not on_perch:
				# Looking a little right and down of forward, as a player checks the panel.
				head_t = Transform3D(Basis(Vector3.UP, deg_to_rad(-3.0)) * Basis(Vector3.RIGHT, deg_to_rad(-5.0)), Vector3(0, 1.6, 0))
				bird.camera.transform = head_t
				state = SHOT_STATE.duplicate()
				if p[0] == "08_warnings":
					state.merge(SHOT_SLOW, true)
			else:
				bird.camera.rotation = Vector3(deg_to_rad(-4.0), 0, 0)
				head_t = bird.camera.transform
			bird.instruments._text_wait = 0.0
			bird.instruments.refresh(state, {"altitude": eye.y, "heading": 0.0, "dt": 0.01, "head": head_t,
				"ring": Vector3(90, -15, -160) if not on_perch else Vector3(0, -25, -60), "rings": 3, "ring_count": 12, "time": 42.0,
				"impact_s": INF, "perched": on_perch, "version": VersionList.line(bird.version_id), "dial": bird.dial_line(), "view_roll": 0.0, "view_pitch_line": bird.view_pitch_line()})
		for i in 4:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_png("%s/%s.png" % [OUT, p[0]])
		print("[SHOTS] saved %s" % p[0])
	get_tree().quit(0)
