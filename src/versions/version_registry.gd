# PROTOTYPE - NOT FOR PRODUCTION
# Question: can bird flight feel intuitive and enjoyable in VR without sickness?
# Date: 2026-12-15
class_name VersionRegistry
extends RefCounted
## The playable versions listed in data/versions.json, in menu order.
## Builds a ready FlightController for any entry.

const PATH := "res://data/versions.json"


## The whole parsed versions file.
static func data() -> Dictionary:
	return Tuning.read(PATH)


## Entries in menu order (those marked "hidden" are left out).
static func entries() -> Array:
	return data()["versions"].filter(func(e): return not e.get("hidden", false))


## The entry with this id, or the default entry when id is "" or unknown.
static func entry(id: String) -> Dictionary:
	var d := data()
	if id == "":
		id = d["default"]
	for e in d["versions"]:
		if e["id"] == id:
			return e
	push_error("VersionRegistry: unknown version %s" % id)
	return entry(d["default"])


## Index of id in menu order (-1 if absent).
static func index_of(id: String) -> int:
	var list := entries()
	for i in list.size():
		if list[i]["id"] == id:
			return i
	return -1


## Merged tuning for an entry.
static func tuning(e: Dictionary) -> Dictionary:
	return Tuning.load_cfg(e["tuning"], e.get("variant", ""))


## Comfort limits for an entry.
static func limits(e: Dictionary) -> Dictionary:
	return Tuning.read(e["limits"])


## A new controller for an entry, set up with its tuning.
static func make_controller(e: Dictionary) -> FlightController:
	var script: Script = load(e["controller"])
	var c: FlightController = script.new()
	c.setup(tuning(e))
	return c
