# PROTOTYPE - NOT FOR PRODUCTION
# Question: can arm-driven bird flight (flap, glide, bank, dive) feel intuitive and enjoyable in VR without sickness?
# Date: 2026-12-10
class_name Tuning
extends RefCounted
## Reads a version's JSON data files (tuning, comfort limits, scenarios).
## Each version names its own files in data/versions.json, so tuning one
## version can never change another.

const V1_TUNING := "res://data/v1/flight_tuning.json"
const V1_LIMITS := "res://data/v1/comfort_limits.json"


## Parsed JSON file as a Dictionary.
static func read(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("Tuning: cannot open %s" % path)
		return {}
	return JSON.parse_string(f.get_as_text())


## A tuning file's "common" values with the named variant's values laid over
## them. Files without variants return "common" alone.
static func load_cfg(path: String, variant_name: String = "") -> Dictionary:
	var t := read(path)
	var out: Dictionary = (t["common"] as Dictionary).duplicate()
	if t.has("variants"):
		if variant_name == "":
			variant_name = t["default_variant"]
		out.merge(t["variants"][variant_name], true)
	out["name"] = variant_name
	return out


## v1 helpers, kept so v1's own tests read exactly what they read before.
static func variant(variant_name: String = "") -> Dictionary:
	return load_cfg(V1_TUNING, variant_name)


static func limits() -> Dictionary:
	return read(V1_LIMITS)
