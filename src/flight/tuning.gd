# PROTOTYPE - NOT FOR PRODUCTION
# Question: can arm-driven bird flight (flap, glide, bank, dive) feel intuitive and enjoyable in VR without sickness?
# Date: 2026-12-10
class_name Tuning
extends RefCounted
## Loads data/flight_tuning.json and data/comfort_limits.json.

const TUNING_PATH := "res://data/flight_tuning.json"
const LIMITS_PATH := "res://data/comfort_limits.json"


static func _read(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	return JSON.parse_string(f.get_as_text())


static func raw() -> Dictionary:
	return _read(TUNING_PATH)


static func limits() -> Dictionary:
	return _read(LIMITS_PATH)


## Common values with the named variant's values laid over them.
static func variant(variant_name: String = "") -> Dictionary:
	var t := raw()
	if variant_name == "":
		variant_name = t["default_variant"]
	var out: Dictionary = (t["common"] as Dictionary).duplicate()
	out.merge(t["variants"][variant_name], true)
	out["name"] = variant_name
	return out


static func variant_order() -> Array:
	return raw()["variant_order"]
