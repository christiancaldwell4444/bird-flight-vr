# PROTOTYPE - NOT FOR PRODUCTION
# Question: can arm-driven bird flight (flap, glide, bank, dive) feel intuitive and enjoyable in VR without sickness?
# Date: 2026-12-10
class_name Main
extends Node3D
## Entry point. Starts in the headset when OpenXR is running, otherwise on the
## desktop with keyboard controls (A/D bank, W dive, S climb, Space flap,
## Shift tuck, V next version, R respawn). QA sets boot_mode = "bot" first.

static var boot_mode := ""
## Version id from data/versions.json ("" = the default).
static var boot_version := ""

var course: Course
var bird: BirdRig


func _ready() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.fog_enabled = true
	e.fog_density = 0.0006
	e.fog_light_color = Color(0.62, 0.70, 0.78)
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.shadow_enabled = false
	add_child(sun)

	course = Course.new()
	course.name = "Course"
	add_child(course)

	var mode := boot_mode
	if mode == "":
		mode = "desktop"
		var xr := XRServer.find_interface("OpenXR")
		if xr and xr.is_initialized():
			mode = "xr"
			get_viewport().use_xr = true
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
			var rate := float(xr.get("display_refresh_rate"))
			if rate > 0.0:
				Engine.physics_ticks_per_second = int(round(rate))

	bird = BirdRig.new()
	bird.name = "Bird"
	add_child(bird)
	bird.setup(mode, course, boot_version)
