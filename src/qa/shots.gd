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
]


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	Main.boot_mode = "bot"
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
		bird.camera.rotation = Vector3(atan2(look.y - eye.y, horiz), 0, 0)
		bird.vignette.set("radius", p[3])
		bird.fade = p[4]
		bird._apply_fade()
		bird._update_hud()
		# The version list shows on the perch only (shot 01).
		bird.version_list.visible = p[0] == "01_perch_start"
		for i in 4:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_png("%s/%s.png" % [OUT, p[0]])
		print("[SHOTS] saved %s" % p[0])
	get_tree().quit(0)
