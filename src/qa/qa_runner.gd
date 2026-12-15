# PROTOTYPE - NOT FOR PRODUCTION
# Question: can arm-driven bird flight (flap, glide, bank, dive) feel intuitive and enjoyable in VR without sickness?
# Date: 2026-12-10
extends Node
## Plays every version's scenarios (data/versions.json) through the real game scene
## (physics, collisions, rings, vignette, fade) with a scripted bot, then
## writes per-run telemetry CSVs, results.json and report.md to qa-out/.
## Run headless:  godot --headless --path . --xr-mode off --fixed-fps 72 res://src/qa/qa_runner.tscn
## The runner never trusts exit codes alone: results.json carries a run id and
## the scenario count, and tools/qa.ps1 checks both.

const MAIN := preload("res://src/main.tscn")
const OUT := "res://qa-out"

var dt := 1.0 / 72.0


func _ready() -> void:
	_run.call_deferred()


## Runs every version's scenarios (data/versions.json), each against its own
## comfort limits, then the version's cross-scenario relations.
func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	dt = 1.0 / float(Engine.physics_ticks_per_second)
	var only := _arg("--only")
	var only_version := _arg("--version")
	var versions: Array = []
	var expected := 0
	var run := 0
	var all_ok := true
	for e in VersionRegistry.entries():
		if e.get("scenarios", "") == "" or (only_version != "" and e["id"] != only_version):
			continue
		var file := Tuning.read(e["scenarios"])
		var limits := VersionRegistry.limits(e)
		var results: Array = []
		for s in file["scenarios"]:
			if only != "" and s["name"] != only:
				continue
			expected += 1
			var res: Dictionary = await _play(e, s, limits)
			results.append(res)
			run += 1
			print("[QA] %s/%s: %s" % [e["id"], s["name"], "PASS" if res["pass"] else "FAIL"])
		var relations := _relations(file.get("relations", []), results)
		var ok := true
		for r in results:
			ok = ok and r["pass"]
		for r in relations:
			ok = ok and r["pass"]
		all_ok = all_ok and ok
		versions.append({"id": e["id"], "label": e["label"], "pass": ok, "results": results, "relations": relations})
	var summary := {
		"run_id": int(Time.get_unix_time_from_system()),
		"engine": Engine.get_version_info()["string"],
		"scenarios_expected": expected,
		"scenarios_run": run,
		"pass": all_ok and run > 0,
		"versions": versions,
	}
	var out := FileAccess.open(OUT + "/results.json", FileAccess.WRITE)
	out.store_string(JSON.stringify(summary, "  "))
	out.close()
	_write_report(summary)
	print("[QA] done: %s" % ("PASS" if summary["pass"] else "FAIL"))
	get_tree().quit(0 if summary["pass"] else 1)


func _arg(key: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(key + "="):
			return a.substr(key.length() + 1)
	return ""


const STEP_KEYS := ["dur", "flap_every", "autopilot"]


func _play(e: Dictionary, s: Dictionary, limits: Dictionary) -> Dictionary:
	Main.boot_mode = "bot"
	Main.boot_version = e["id"]
	var main: Main = MAIN.instantiate()
	add_child(main)
	await get_tree().physics_frame
	var bird: BirdRig = main.bird
	if s.has("start"):
		var st: Dictionary = s["start"]
		bird.global_position = Course.vec(st["pos"]) - Vector3(0, 1.6, 0)
		bird.controller.perch(deg_to_rad(float(st["heading_deg"])))
		bird.global_basis = Basis(Vector3.UP, bird.controller.heading)
		if st.has("speed"):
			bird.controller.start_flying(float(st["speed"]))
	bird.recording = true
	var pilot: Object = null
	if e.get("autopilot", "") != "":
		pilot = (load(e["autopilot"]) as Script).new()

	var t := 0.0
	for step in s["steps"]:
		var dur := float(step["dur"])
		var every := float(step.get("flap_every", 0.0))
		var since_flap := 1e9
		var end_t := t + dur
		while t < end_t:
			var intent: Dictionary
			if step.get("autopilot", false):
				if main.course.finished():
					break
				intent = pilot.intent(bird, main.course, dt)
			else:
				intent = {"flap": 0.0}
				for k in step:
					if not (k in STEP_KEYS):
						intent[k] = step[k]
				if every > 0.0 and since_flap >= every:
					intent["flap"] = 1.0
					since_flap = 0.0
			since_flap += dt
			bird.bot_intent = intent
			await get_tree().physics_frame
			t += dt
	await get_tree().physics_frame

	var rows: Array = bird.telemetry.duplicate()
	var lint := ComfortLint.check(rows, limits, dt)
	var checks := _expect(s.get("expect", {}), rows)
	var windows := {}
	for w in s.get("windows", []):
		var v := _window_metric(rows, w)
		windows[w["name"]] = v
		var lo := float(w.get("min", -INF))
		var hi := float(w.get("max", INF))
		checks["window " + w["name"]] = _check(v >= lo and v <= hi, snappedf(v, 0.01), [w.get("min", "-"), w.get("max", "-")])
	var ok: bool = lint["pass"]
	for k in checks:
		ok = ok and checks[k]["pass"]
	_write_csv("%s.%s" % [e["id"], s["name"]], rows)
	main.queue_free()
	await get_tree().process_frame
	return {"name": s["name"], "tests": s.get("tests", ""), "pass": ok, "checks": checks,
		"windows": windows, "comfort": lint, "ticks": rows.size()}


## A measured value over rows whose time since the scenario start lies in
## [from, to]. Metrics: climb_rate, speed_start, speed_end, speed_max,
## speed_ratio (end / start), descent_max, yaw_rate_peak_deg, height_change_abs.
func _window_metric(rows: Array, w: Dictionary) -> float:
	if rows.is_empty():
		return NAN
	var t0: float = rows[0]["t"]
	var sel: Array = rows.filter(func(r): return r["t"] - t0 >= float(w["from"]) - 1e-6 and r["t"] - t0 <= float(w["to"]) + 1e-6)
	if sel.size() < 2:
		return NAN
	var a: Dictionary = sel[0]
	var b: Dictionary = sel[-1]
	match w["metric"]:
		"climb_rate":
			return (b["y"] - a["y"]) / maxf(b["t"] - a["t"], 1e-6)
		"speed_start":
			return a["speed"]
		"speed_end":
			return b["speed"]
		"speed_ratio":
			return b["speed"] / maxf(a["speed"], 1e-6)
		"speed_max":
			return sel.map(func(r): return r["speed"]).max()
		"descent_max":
			return -sel.map(func(r): return r["vertical_vel"]).min()
		"yaw_rate_peak_deg":
			return sel.map(func(r): return absf(r["yaw_rate_deg"])).max()
		"height_change_abs":
			return sel.map(func(r): return absf(r["y"] - a["y"])).max()
	push_error("unknown window metric %s" % w["metric"])
	return NAN


## Ratios between windows of different scenarios of one version.
## Each relation: {"name", "a": "scenario.window", "b": "scenario.window", "min_ratio", "max_ratio"}.
func _relations(rels: Array, results: Array) -> Array:
	var vals := {}
	for r in results:
		for k in r["windows"]:
			vals["%s.%s" % [r["name"], k]] = r["windows"][k]
	var out := []
	for rel in rels:
		if not (vals.has(rel["a"]) and vals.has(rel["b"])):
			continue
		var ratio := float(vals[rel["a"]]) / float(vals[rel["b"]]) if absf(float(vals[rel["b"]])) > 1e-6 else INF
		var lo := float(rel.get("min_ratio", -INF))
		var hi := float(rel.get("max_ratio", INF))
		out.append({"name": rel["name"], "tests": rel.get("tests", ""), "pass": ratio >= lo and ratio <= hi,
			"value": snappedf(ratio, 0.01), "want": [rel.get("min_ratio", "-"), rel.get("max_ratio", "-")]})
	return out


func _check(ok: bool, value: Variant, want: Variant) -> Dictionary:
	return {"pass": ok, "value": value, "want": want}


func _expect(e: Dictionary, rows: Array) -> Dictionary:
	var out := {}
	var flying: Array = rows.filter(func(r): return r["perched"] == 0 and r["crash_state"] == "")
	var contacts: Array = rows.filter(func(r): return r["contact"] == 1)
	if e.has("launched_within_s"):
		var first := -1.0
		for r in rows:
			if r["perched"] == 0:
				first = r["t"] - rows[0]["t"]
				break
		out["launched_within_s"] = _check(first >= 0.0 and first <= float(e["launched_within_s"]), first, e["launched_within_s"])
	if e.has("speed_range"):
		var lo := INF
		var hi := -INF
		for r in flying:
			lo = minf(lo, r["speed"])
			hi = maxf(hi, r["speed"])
		out["speed_range"] = _check(lo >= float(e["speed_range"][0]) and hi <= float(e["speed_range"][1]), [lo, hi], e["speed_range"])
	if e.has("min_vertical_vel"):
		var vmin := INF
		for r in flying:
			vmin = minf(vmin, r["vertical_vel"])
		out["min_vertical_vel"] = _check(vmin >= float(e["min_vertical_vel"]), vmin, e["min_vertical_vel"])
	if e.has("peak_speed_min"):
		var peak := 0.0
		for r in flying:
			peak = maxf(peak, r["speed"])
		out["peak_speed_min"] = _check(peak >= float(e["peak_speed_min"]), peak, e["peak_speed_min"])
	if e.has("swoop_gain_min"):
		# Height gained after the fastest moment: the swoop.
		var peak_i := 0
		for i in flying.size():
			if flying[i]["speed"] > flying[peak_i]["speed"]:
				peak_i = i
		var low := INF
		var high_after := -INF
		for i in range(peak_i, flying.size()):
			low = minf(low, flying[i]["y"])
		var low_seen := false
		for i in range(peak_i, flying.size()):
			if flying[i]["y"] <= low + 0.001:
				low_seen = true
			if low_seen:
				high_after = maxf(high_after, flying[i]["y"])
		var gain := high_after - low
		out["swoop_gain_min"] = _check(gain >= float(e["swoop_gain_min"]), gain, e["swoop_gain_min"])
	if e.has("altitude_gain_min"):
		var gain := 0.0
		if flying.size() > 0:
			gain = flying[-1]["y"] - flying[0]["y"]
		out["altitude_gain_min"] = _check(gain >= float(e["altitude_gain_min"]), gain, e["altitude_gain_min"])
	if e.has("heading_change_min_deg"):
		var total := 0.0
		for i in range(1, flying.size()):
			total += absf(wrapf(flying[i]["heading_deg"] - flying[i - 1]["heading_deg"], -180.0, 180.0))
		out["heading_change_min_deg"] = _check(total >= float(e["heading_change_min_deg"]), total, e["heading_change_min_deg"])
	if e.has("late_max_pitch_deg"):
		var late_max := -INF
		for i in range(flying.size() / 2, flying.size()):
			late_max = maxf(late_max, flying[i]["path_pitch_deg"])
		out["late_max_pitch_deg"] = _check(late_max <= float(e["late_max_pitch_deg"]), late_max, e["late_max_pitch_deg"])
	if e.get("no_crash", false):
		out["no_crash"] = _check(contacts.is_empty(), contacts.size(), 0)
	if e.has("crash_expected"):
		out["crash_expected"] = _check(contacts.is_empty() != bool(e["crash_expected"]), contacts.size(), ">=1")
	if e.get("respawned_perched", false):
		var ok := false
		var seen_contact := false
		for r in rows:
			if r["contact"] == 1:
				seen_contact = true
			elif seen_contact and r["perched"] == 1 and r["crash_state"] == "":
				ok = true
				break
		out["respawned_perched"] = _check(ok, ok, true)
	if e.has("rings_min"):
		var rings: int = rows[-1]["rings"] if rows.size() > 0 else 0
		out["rings_min"] = _check(rings >= int(e["rings_min"]), rings, e["rings_min"])
	return out


func _write_csv(scenario: String, rows: Array) -> void:
	if rows.is_empty():
		return
	var f := FileAccess.open("%s/%s.csv" % [OUT, scenario], FileAccess.WRITE)
	var keys: Array = rows[0].keys()
	f.store_line(",".join(PackedStringArray(keys)))
	for r in rows:
		var vals := PackedStringArray()
		for k in keys:
			vals.append(str(r[k]))
		f.store_line(",".join(vals))
	f.close()


func _write_report(summary: Dictionary) -> void:
	var lines := PackedStringArray()
	lines.append("# QA report: bird flight grey-box")
	lines.append("")
	lines.append("Run %d on Godot %s. Scenarios run: %d of %d. Overall: **%s**." % [
		summary["run_id"], summary["engine"], summary["scenarios_run"], summary["scenarios_expected"],
		"PASS" if summary["pass"] else "FAIL"])
	for v in summary["versions"]:
		lines.append("")
		lines.append("## %s (%s): %s" % [v["id"], v["label"], "PASS" if v["pass"] else "FAIL"])
		lines.append("")
		lines.append("| Scenario | What it tests | Result | Measured | Failed checks |")
		lines.append("|---|---|---|---|---|")
		for r in v["results"]:
			var failed := PackedStringArray()
			for k in r["checks"]:
				if not r["checks"][k]["pass"]:
					failed.append("%s (got %s, want %s)" % [k, str(r["checks"][k]["value"]), str(r["checks"][k]["want"])])
			for k in r["comfort"]["rules"]:
				var rule: Dictionary = r["comfort"]["rules"][k]
				if not rule["pass"]:
					failed.append("%s (got %s, limit %s)" % [k, str(rule["value"]), str(rule["limit"])])
			var measured := PackedStringArray()
			for k in r["windows"]:
				measured.append("%s %.2f" % [k, r["windows"][k]])
			lines.append("| %s | %s | %s | %s | %s |" % [r["name"], r["tests"], "PASS" if r["pass"] else "FAIL",
				", ".join(measured) if measured.size() > 0 else "-", ", ".join(failed) if failed.size() > 0 else "none"])
		if v["relations"].size() > 0:
			lines.append("")
			lines.append("| Relation | What it tests | Ratio | Wanted | Result |")
			lines.append("|---|---|---|---|---|")
			for rel in v["relations"]:
				lines.append("| %s | %s | %s | %s | %s |" % [rel["name"], rel["tests"], str(rel["value"]), str(rel["want"]), "PASS" if rel["pass"] else "FAIL"])
		lines.append("")
		lines.append("Comfort, worst value per rule across this version's runs:")
		lines.append("")
		lines.append("| Rule | Worst value | Limit | Measures |")
		lines.append("|---|---|---|---|")
		var worst := {}
		for r in v["results"]:
			for k in r["comfort"]["rules"]:
				var rule: Dictionary = r["comfort"]["rules"][k]
				if not worst.has(k) or (not rule["pass"]) or absf(rule["value"]) > absf(worst[k]["value"]):
					if not worst.has(k) or worst[k]["pass"]:
						worst[k] = rule
		for k in worst:
			lines.append("| %s | %s | %s | %s |" % [k, str(worst[k]["value"]), str(worst[k]["limit"]), worst[k]["note"]])
	lines.append("")
	lines.append("Not covered by this report: frame rate on the headset, how the motion feels, and comfort for real players. Those need a play session.")
	var f := FileAccess.open(OUT + "/report.md", FileAccess.WRITE)
	f.store_string("\n".join(lines))
	f.close()
