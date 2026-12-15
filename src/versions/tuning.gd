# PROTOTYPE - NOT FOR PRODUCTION
# Question: can arm-driven bird flight (flap, glide, bank, dive) feel intuitive and enjoyable in VR without sickness?
# Date: 2026-12-10
class_name Tuning
extends RefCounted
## Reads a version's JSON data files (tuning, comfort limits, scenarios).
## Each version names its own files in data/versions.json, so tuning one
## version can never change another.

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
