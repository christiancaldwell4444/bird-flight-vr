# PROTOTYPE - NOT FOR PRODUCTION
# Question: can bird flight feel intuitive and enjoyable in VR without sickness?
# Date: 2026-12-15
class_name VersionList
extends Label3D
## World-space list of the playable versions, current one marked.
## Shown while perched, and for a few seconds after each switch.

## Seconds the list stays up after a switch while flying.
var show_seconds := 4.0
var _timer := 0.0


func _init() -> void:
	pixel_size = 0.0014
	font_size = 36
	outline_size = 8
	no_depth_test = true
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	modulate = Color(1, 1, 1, 0.92)


## Rewrites the list with current_id marked.
func refresh(current_id: String) -> void:
	var lines := PackedStringArray(["Versions  (Y next, B previous)"])
	for e in VersionRegistry.entries():
		var mark := ">" if e["id"] == current_id else "  "
		lines.append("%s %s" % [mark, e["label"]])
	text = "\n".join(lines)


## Keeps the list up for show_seconds.
func flash() -> void:
	_timer = show_seconds


## Call every frame; perched keeps it visible.
func tick(dt: float, perched: bool) -> void:
	_timer = maxf(0.0, _timer - dt)
	visible = perched or _timer > 0.0
