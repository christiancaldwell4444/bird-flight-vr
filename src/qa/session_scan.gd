# PROTOTYPE - NOT FOR PRODUCTION
# Question: what did real play sessions show that the simulated bodies did not?
# Date: 2026-12-15
extends SceneTree
## Reads play-session logs (SessionRecorder CSVs under sessions/) and writes
## sessions/scan.md in plain language: time flown per version, turning while
## the input was neutral, fighting the controls, inputs pinned at their limit,
## time inside dead zones, where the head's forward really sat, crashes and
## comfort figures, where the player physically faced, and how much turning
## came from bank at low speed. It also replays the recorded poses through the
## current default version ("human replay").
## Run: godot --headless --path . -s res://src/qa/session_scan.gd -- --dir=sessions

var out := PackedStringArray()


func _init() -> void:
	var dir := "res://sessions"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.substr(6)
	var files := _csv_files(dir)
	out.append("Sessions scanned: %d (from %s)." % [files.size(), dir])
	if files.is_empty():
		out.append("")
		out.append("No session logs found. They are written from this build on, one per play, and collected with tools/pull-sessions.ps1.")
	for f in files:
		_scan(f)
	var w := FileAccess.open(dir.path_join("scan.md"), FileAccess.WRITE)
	if w:
		w.store_string("\n".join(out))
		w.close()
	print("\n".join(out))
	quit(0)


func _csv_files(dir: String) -> Array:
	var res: Array = []
	var d := DirAccess.open(dir)
	if d == null:
		return res
	d.include_hidden = false
	for sub in d.get_directories():
		res.append_array(_csv_files(dir.path_join(sub)))
	for f in d.get_files():
		if f.begins_with("session_") and f.ends_with(".csv"):
			res.append(dir.path_join(f))
	res.sort()
	return res


func _rows(path: String) -> Array:
	var f := FileAccess.open(path, FileAccess.READ)
	var head := f.get_csv_line()
	var rows: Array = []
	while not f.eof_reached():
		var l := f.get_csv_line()
		if l.size() != head.size():
			continue
		var r := {}
		for i in head.size():
			r[head[i]] = l[i]
		rows.append(r)
	return rows


static func _f(r: Dictionary, k: String) -> float:
	return float(r[k]) if r.has(k) and r[k] != "" else NAN


func _scan(path: String) -> void:
	var rows := _rows(path)
	out.append("")
	out.append("### %s" % path.get_file())
	if rows.size() < 2:
		out.append("Too short to read.")
		return
	var dt := (_f(rows[-1], "t") - _f(rows[0], "t")) / maxf(1.0, rows.size() - 1)
	var by_version := {}
	for r in rows:
		if not by_version.has(r["version"]):
			by_version[r["version"]] = []
		by_version[r["version"]].append(r)
	for v in by_version:
		_scan_version(v, by_version[v], dt)


func _scan_version(v: String, rows: Array, dt: float) -> void:
	var flying := rows.filter(func(r): return r["perched"] == "0" and r["crash_state"] == "")
	var crashes := 0
	for i in range(1, rows.size()):
		if rows[i]["crash_state"] == "black" and rows[i - 1]["crash_state"] != "black":
			crashes += 1
	out.append("")
	out.append("**%s**: %.0f s in this version, %.0f s flying, %d crash(es), rings reached %s." % [v, rows.size() * dt, flying.size() * dt, crashes, rows[-1]["rings"]])
	if flying.is_empty():
		return
	var max_yaw: float = flying.map(func(r): return absf(_f(r, "yaw_rate_deg"))).max()
	var max_acc: float = flying.map(func(r): return absf(_f(r, "tangential_accel"))).max()
	var hard := flying.filter(func(r): return absf(_f(r, "tangential_accel")) > 10.0).size()
	var vig: float = flying.map(func(r): return _f(r, "vignette")).min()
	out.append("- Comfort: fastest turn %.0f deg/s, hardest speed change %.1f m/s2, %.0f%% of flight above 10 m/s2, vignette closed to %.2f." % [max_yaw, max_acc, 100.0 * hard / flying.size(), vig])
	if is_nan(_f(flying[0], "bank_target_deg")):
		out.append("- This version logs no interpreted controls; only comfort figures are available.")
		return
	# Turning while the controls asked for nothing.
	var neutral_turn := flying.filter(func(r): return absf(_f(r, "bank_target_deg")) < 0.5 and absf(_f(r, "rudder_deg_s")) < 0.5 and absf(_f(r, "yaw_rate_deg")) > 1.0).size()
	out.append("- Turning while the controls were neutral: %.1f s (should be near 0; the bird settles from a turn within about a second)." % (neutral_turn * dt))
	# Fighting: bank target sign flips beyond 5 degrees.
	var flips := 0
	var last := 0.0
	for r in flying:
		var b := _f(r, "bank_target_deg")
		if absf(b) > 5.0:
			if last != 0.0 and signf(b) != signf(last):
				flips += 1
			last = b
	out.append("- Roll reversals (left-right-left beyond 5 degrees): %.1f per minute (high numbers mean fighting the controls)." % (flips / maxf(flying.size() * dt / 60.0, 1e-3)))
	var pinned_bank := flying.filter(func(r): return absf(_f(r, "bank_target_deg")) >= 59.5).size()
	var pinned_nose := flying.filter(func(r): return absf(_f(r, "pitch_target_deg")) >= 79.5).size()
	out.append("- Inputs at their limit: bank %.0f%% of flight, nose %.0f%% (often at the limit = not enough authority)." % [100.0 * pinned_bank / flying.size(), 100.0 * pinned_nose / flying.size()])
	var arm_dz := flying.filter(func(r): return absf(_f(r, "arm_deg")) < 5.0 and _f(r, "rest") < 0.5).size()
	var head_dz := flying.filter(func(r): return absf(_f(r, "head_yaw_deg")) < 10.0 and absf(_f(r, "head_pitch_deg")) < 8.0).size()
	out.append("- Inside dead zones: arms level %.0f%% of flight, head in the free-look ring %.0f%%." % [100.0 * arm_dz / flying.size(), 100.0 * head_dz / flying.size()])
	var hy: float = flying.map(func(r): return _f(r, "head_yaw_deg")).reduce(func(a, b): return a + b, 0.0) / flying.size()
	var hp: float = flying.map(func(r): return _f(r, "head_pitch_deg")).reduce(func(a, b): return a + b, 0.0) / flying.size()
	out.append("- Where the head sat on average, relative to forward: %.1f degrees %s, %.1f degrees %s." % [absf(hy), "left" if hy > 0 else "right", absf(hp), "up" if hp > 0 else "down"])
	_facing(flying)
	var slow := flying.filter(func(r): return _f(r, "speed") < 5.0 and absf(_f(r, "bank_deg")) > 5.0)
	if slow.is_empty():
		out.append("- Banked while slower than 5 m/s: never.")
	else:
		var most: float = slow.map(func(r): return absf(_f(r, "yaw_rate_deg"))).max()
		var turned := 0.0
		for r in slow:
			turned += absf(_f(r, "yaw_rate_deg")) * dt
		out.append("- Banked while slower than 5 m/s: %.0f s, turning up to %.0f deg/s and %.0f degrees in total (a glider at that speed would hardly turn)." % [slow.size() * dt, most, turned])
	_replay(rows)


## Yaw of a recorded head pose in its own space, degrees.
static func _head_yaw(r: Dictionary) -> float:
	var q := Quaternion(_f(r, "head_qx"), _f(r, "head_qy"), _f(r, "head_qz"), _f(r, "head_qw"))
	return rad_to_deg(BodyFrame.facing(Transform3D(Basis(q), Vector3.ZERO)))


func _facing(flying: Array) -> void:
	var sx := 0.0
	var sy := 0.0
	for r in flying:
		var a := deg_to_rad(_f(r, "facing_deg") if r.has("facing_deg") else _head_yaw(r))
		sx += cos(a)
		sy += sin(a)
	var mean := rad_to_deg(atan2(sy, sx))
	if flying[0].has("facing_deg"):
		out.append("- You physically faced %.0f degrees from the headset's own zero direction; the game turned itself to match." % absf(mean))
	else:
		out.append("- You physically faced %.0f degrees from the direction this build called forward, so forward thrust pushed %s." % [absf(mean), "backwards" if absf(mean) > 120.0 else ("sideways" if absf(mean) > 45.0 else "roughly where you faced")])


## Human replay: feeds the recorded poses and triggers through the default
## version, facing fixed, and says what the same movements would now do.
func _replay(rows: Array) -> void:
	var e := VersionRegistry.entry("")
	var c: FlightController = VersionRegistry.make_controller(e)
	c.perch(0.0)
	var fr := BodyFrame.new()
	var aligned := false
	var prev_t := _f(rows[0], "t")
	var flown := 0.0
	var slow_turn := 0.0
	var away := 0
	var thrusting := 0
	var slip := 0.0
	for r in rows:
		if r["tracked"] != "1":
			continue
		var t := _f(r, "t")
		var dt := clampf(t - prev_t, 1.0 / 90.0, 0.1)
		prev_t = t
		if r["perched"] == "1" and not c.perched:
			c.perch(0.0)
		var input := {"lt": _f(r, "lt"), "rt": _f(r, "rt"), "tracked": true}
		for k in ["head", "left", "right"]:
			var q := Quaternion(_f(r, k + "_qx"), _f(r, k + "_qy"), _f(r, k + "_qz"), _f(r, k + "_qw"))
			input[k] = Transform3D(Basis(q), Vector3(_f(r, k + "_px"), _f(r, k + "_py"), _f(r, k + "_pz")))
		if not aligned:
			fr.align(input["head"])
			aligned = true
		elif c.perched:
			c.turn_on_perch(fr.follow(input["head"], 0.2, dt))
		input = fr.to_body(input)
		c.step(input, dt)
		if c.perched:
			continue
		flown += dt
		var d: Dictionary = c.debug_state()
		if c.velocity.length() < 5.0 and absf(float(d["bank_deg"])) > 5.0:
			slow_turn += absf(rad_to_deg(c.yaw_rate)) * dt
		if c.velocity.length() > 5.0:
			slip = maxf(slip, absf(float(d.get("slip_deg", 0.0))))
		if _f(r, "rt") > 0.5 and c.velocity.length() > 2.0:
			thrusting += 1
			var front := Basis(Vector3.UP, c.heading) * Vector3.FORWARD
			if Vector2(c.velocity.x, c.velocity.z).dot(Vector2(front.x, front.z)) < 0.0:
				away += 1
	out.append("- The same movements replayed through %s: %.0f s flying; with the right trigger held you move away from your front %d%% of the time; banking while slow turns you %.0f degrees in total; largest sideslip above 5 m/s %.0f degrees." % [e["id"], flown, int(round(100.0 * away / maxf(1.0, thrusting))), slow_turn, slip])
