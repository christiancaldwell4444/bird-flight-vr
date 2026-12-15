# PROTOTYPE - NOT FOR PRODUCTION
# Question: can bird flight feel intuitive and enjoyable in VR without sickness?
# Date: 2026-12-15
class_name VersionList
extends Node3D
## The playable versions (left, current one marked) and what each control does
## in the current one (right). Body space, at eye level. Both show on the perch;
## after a mid-air switch the new version's controls show for a few seconds.

## Seconds the card stays up after a switch while flying.
var show_seconds := 5.0
var list_label: Label3D
var card_label: Label3D
var _timer := 0.0


func _init() -> void:
	list_label = _make(Vector3(-1.4, 0.0, -2.0))
	card_label = _make(Vector3(0.5, 0.0, -2.0))


func _make(pos: Vector3) -> Label3D:
	var l := Label3D.new()
	l.position = pos
	l.pixel_size = 0.0015
	l.font_size = 34
	l.outline_size = 10
	l.no_depth_test = true
	l.render_priority = 12
	l.outline_render_priority = 11
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.modulate = Color(1, 1, 1, 0.95)
	add_child(l)
	return l


## Position in the menu and how to change it, always on the instruments.
static func line(current_id: String) -> String:
	var n := VersionRegistry.entries().size()
	return "VERSION: %s  (%d of %d)    Y = next, B = previous" % [VersionRegistry.entry(current_id)["label"], VersionRegistry.index_of(current_id) + 1, n]


## Rewrites the list and card with current_id marked.
func refresh(current_id: String) -> void:
	var lines := PackedStringArray(["CHOOSE A VERSION", "Y (left hand): next    B (right hand): previous", ""])
	for e in VersionRegistry.entries():
		lines.append(("> %s" if e["id"] == current_id else "    %s") % (e["label"] as String).replace(": ", ":\n       "))
	list_label.text = "\n".join(lines)
	var cur := VersionRegistry.entry(current_id)
	var card := PackedStringArray(["CONTROLS, %s" % (cur["label"] as String).get_slice(":", 0), ""])
	for c in cur.get("card", []):
		card.append(c)
	card.append("")
	card.append("X (left hand): back to the last ring")
	card_label.text = "\n".join(card)


## Keeps the card up for show_seconds.
func flash() -> void:
	_timer = show_seconds


## Call every frame. eye = the player's neutral head position, body space.
func tick(dt: float, perched: bool, eye: Vector3 = Vector3(0, 1.6, 0)) -> void:
	_timer = maxf(0.0, _timer - dt)
	position = eye
	list_label.visible = perched
	card_label.visible = perched or _timer > 0.0
	# In flight the card moves up and out, clear of the height readouts.
	card_label.position = Vector3(0.5, 0.0, -2.0) if perched else Vector3(0.62, 0.48, -2.0)
	visible = list_label.visible or card_label.visible
