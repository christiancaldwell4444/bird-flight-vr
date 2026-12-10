# PROTOTYPE - NOT FOR PRODUCTION
# Question: can arm-driven bird flight (flap, glide, bank, dive) feel intuitive and enjoyable in VR without sickness?
# Date: 2026-12-10
extends Node
## Plays every scenario in data/qa_scenarios.json through the real game scene
## (physics, collisions, rings, vignette, fade) with a scripted bot, then
## writes per-run telemetry CSVs, results.json and report.md to qa-out/.
## Run headless:  godot --headless --path . --xr-mode off --fixed-fps 72 res://src/qa/qa_runner.tscn
## The runner never trusts exit codes alone: results.json carries a run id and
## the scenario count, and tools/qa.ps1 checks both.

const MAIN := preload("res://src/main.tscn")
const OUT := "res://qa-out"

var limits: Dictionary
var dt := 1.0 / 72.0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	limits = Tuning.limits()
	dt = 1.0 / float(Engine.physics_ticks_per_second)
	var f := FileAccess.open("res://data/qa_scenarios.json", FileAccess.READ)
	var scenarios: Array = JSON.parse_string(f.get_as_text())["scenarios"]
	var only := _arg("--only")
	var results: Array = []
	for s in scenarios:
		if only != "" and s["name"] != only:
			continue
		var res: Dictionary = await _play(s)
		results.append(res)
		print("[QA] %s: %s" % [s["name"], "PASS" if res["pass"] else "FAIL"])
	var all_ok := true
	for r in results:
		all_ok = all_ok and r["pass"]
	var summary := {
		"run_id": int(Time.get_unix_time_from_system()),
		"engine": Engine.get_version_info()["string"],
		"scenarios_expected": scenarios.size() if only == "" else 1,
		"scenarios_run": results.size(),
		"pass": all_ok,
		"results": results,
	}
	var out := FileAccess.open(OUT + "/results.json", FileAccess.WRITE)
	out.store_string(JSON.stringify(summary, "  "))
	out.close()
	_write_report(summary)
	print("[QA] done: %s" % ("PASS" if all_ok else "FAIL"))
	get_tree().quit(0 if all_ok else 1)


func _arg(key: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(key + "="):
			return a.substr(key.length() + 1)
	return ""


func _play(s: Dictionary) -> Dictionary:
	Main.boot_mode = "bot"
	Main.boot_variant = s.get("variant", "")
	var main: Main = MAIN.instantiate()
	add_child(main)
	await get_tree().physics_frame
	var bird: BirdRig = main.bird
	if s.has("start"):
		var st: Dictionary = s["start"]
		bird.global_position = Course.vec(st["pos"]) - Vector3(0, 1.6, 0)
		bird.model.perch(deg_to_rad(float(st["heading_deg"])))
		bird.global_basis = Basis(Vector3.UP, bird.model.heading)
	bird.recording = true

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
				intent = _autopilot(bird, main.course)
			else:
				intent = {"spread": float(step.get("spread", 1.0)), "bank": float(step.get("bank", 0.0)),
					"pitch": float(step.get("pitch", 0.0)), "flap": 0.0}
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
	var ok: bool = lint["pass"]
	for k in checks:
		ok = ok and checks[k]["pass"]
	_write_csv(s["name"], rows)
	main.queue_free()
	await get_tree().process_frame
	return {"name": s["name"], "tests": s.get("tests", ""), "pass": ok, "checks": checks,
		"comfort": lint, "ticks": rows.size()}


var _ap_flap_cd := 0.0


func _autopilot(bird: BirdRig, course: Course) -> Dictionary:
	var m := bird.model
	var target := course.ring_centers[course.next_ring]
	var pos := bird.camera.global_position
	var d := target - pos
	var err := wrapf(Course.heading_to(pos, target) - m.heading, -PI, PI)
	var bank := clampf(-err * 2.5, -1.0, 1.0)
	var horiz := Vector2(d.x, d.z).length()
	var want_deg := rad_to_deg(atan2(d.y, maxf(horiz, 1.0)))
	var pitch := want_deg / (float(m.cfg["max_climb_deg"]) if want_deg > 0.0 else float(m.cfg["max_dive_deg"]))
	pitch = clampf(pitch * 1.5, -1.0, 1.0)
	_ap_flap_cd -= dt
	var flap := 0.0
	if m.perched or ((m.speed < 12.0 or (d.y > 0.0 and m.speed < 18.0)) and _ap_flap_cd <= 0.0):
		flap = 1.0
		_ap_flap_cd = 0.8
	if m.perched:
		pitch = -1.0
	return {"spread": 1.0, "bank": bank, "pitch": pitch, "flap": flap}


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
	lines.append("")
	lines.append("| Scenario | What it tests | Result | Failed checks |")
	lines.append("|---|---|---|---|")
	for r in summary["results"]:
		var failed := PackedStringArray()
		for k in r["checks"]:
			if not r["checks"][k]["pass"]:
				failed.append("%s (got %s, want %s)" % [k, str(r["checks"][k]["value"]), str(r["checks"][k]["want"])])
		for k in r["comfort"]["rules"]:
			var rule: Dictionary = r["comfort"]["rules"][k]
			if not rule["pass"]:
				failed.append("%s (got %s, limit %s)" % [k, str(rule["value"]), str(rule["limit"])])
		lines.append("| %s | %s | %s | %s |" % [r["name"], r["tests"], "PASS" if r["pass"] else "FAIL",
			", ".join(failed) if failed.size() > 0 else "none"])
	lines.append("")
	lines.append("## Comfort measurements (worst value per rule across all runs)")
	lines.append("")
	lines.append("| Rule | Worst value | Limit | Measures |")
	lines.append("|---|---|---|---|")
	var worst := {}
	for r in summary["results"]:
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
