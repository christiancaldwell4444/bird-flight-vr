# PROTOTYPE - NOT FOR PRODUCTION
# Question: do the controls do what the written spec says, through the real input path?
# Date: 2026-12-15
class_name ControlHarness
extends RefCounted
## Measures a version's control response against its control spec
## (e.g. data/v3/control_spec.json): one input stepped at a time from a trimmed
## state, driven through PosePuppet poses and the version's own pose reading.
## Effects are differences from an identical run without the input (same seed,
## same jitter), so slow trim drift is not mistaken for a response.
## No scene and no engine nodes: runs in unit tests and in the QA runner.

const DT := 1.0 / 72.0
const OUTPUTS := ["bank_deg", "nose_pitch_deg", "yaw_rate_deg", "speed", "climb", "brake", "path_turn_deg", "slip_deg", "wing_pitch_deg", "view_roll_deg", "view_pitch_deg"]
## Largest |effect| an output marked "none" may show.
const NONE_TOL := {"bank_deg": 1.0, "nose_pitch_deg": 1.0, "yaw_rate_deg": 0.5, "speed": 0.5, "climb": 0.3, "brake": 0.05, "path_turn_deg": 0.5, "slip_deg": 1.0, "wing_pitch_deg": 0.5, "view_roll_deg": 0.1, "view_pitch_deg": 0.6}
const SIGNED_KEYS := ["arm_deg", "head_yaw_deg", "head_pitch_deg", "head_roll_deg", "hand_pitch_deg", "sweep_deg"]
const LABELS := {"bank_deg": ["bank", "deg"], "nose_pitch_deg": ["nose", "deg"], "yaw_rate_deg": ["turn rate", "deg/s"],
	"speed": ["speed", "m/s"], "climb": ["climb", "m/s"], "brake": ["air brake", ""],
	"path_turn_deg": ["path turn", "deg/s"], "slip_deg": ["sideslip", "deg"], "wing_pitch_deg": ["wing pitch", "deg"], "view_roll_deg": ["view roll", "deg"], "view_pitch_deg": ["view pitch", "deg"]}

var entry: Dictionary
var spec: Dictionary
var defect := ""
var cfg_over: Dictionary = {}
## The way each simulated body physically faces (degrees left of tracking
## forward): never only tracking forward, as in real play.
const FACINGS := [0.0, 90.0, 180.0, 270.0, 135.0]
## Set to force one facing (frame-of-reference checks); NAN = by seed.
var facing := NAN
## QA canary: hand the controller raw tracking poses (the playtest 3 bug).
var skip_frame := false


func _init(p_entry: Dictionary, p_spec: Dictionary, p_defect: String = "", p_cfg: Dictionary = {}) -> void:
	entry = p_entry
	spec = p_spec
	defect = p_defect
	cfg_over = p_cfg


func _make() -> FlightController:
	var path: String = entry["controller"]
	if defect != "":
		path = entry["canary_controller"]
	var c: FlightController = (load(path) as Script).new()
	if defect != "":
		c.set("defect", defect)
	var t := VersionRegistry.tuning(entry)
	t.merge(cfg_over, true)
	c.setup(t)
	return c


## Stands the puppet somewhere in the room, facing some way (by seed, or forced).
static func place_puppet(pp: PosePuppet, sd: int, force_deg: float = 0.0) -> void:
	pp.facing_deg = FACINGS[(sd - 1) % FACINGS.size()] if sd > 0 else force_deg
	pp.stand = Basis(Vector3.UP, deg_to_rad(pp.facing_deg * 0.7 + 40.0)) * Vector3(0, 0, 1.0)


static func _merged(a: Dictionary, b: Dictionary) -> Dictionary:
	var m := a.duplicate()
	m.merge(b, true)
	return m


## One sample of the controller's outputs.
static func sample(c: FlightController) -> Dictionary:
	var d: Dictionary = c.debug_state()
	return {"bank_deg": float(d.get("bank_deg", 0.0)), "nose_pitch_deg": float(d.get("nose_pitch_deg", 0.0)),
		"yaw_rate_deg": float(d["yaw_rate_deg"]), "speed": float(d["speed"]), "climb": float(d["vertical_speed"]),
		"brake": float(d.get("brake", 0.0)), "bank_target_deg": float(d.get("bank_target_deg", 0.0)),
		"heading": float(d["heading"]), "velocity": d["velocity"],
		"path_turn_deg": float(d.get("path_turn_deg", 0.0)), "slip_deg": float(d.get("slip_deg", 0.0)),
		"wing_pitch_deg": float(d.get("wing_pitch_deg", 0.0)), "view_roll_deg": float(d.get("view_roll_deg", 0.0)),
		"view_pitch_deg": float(d.get("view_pitch_deg", 0.0)), "wing_control": float(d.get("wing_control", 1.0)),
		"drag_width": float(d.get("drag_width", 0.0)), "thrust_used": float(d.get("thrust_used", 0.0))}


## Perches, calibrates arm span, captures neutral, launches at the trim's
## speed and settles; then plays segments [{pose, dur}] and returns one sample
## per tick (plus "pos", integrated position).
func trial(trim_name: String, sd: int, segments: Array, jitter: float = 1.0, settle: float = -1.0, realism: bool = true) -> Array:
	var tr: Dictionary = spec["trims"][trim_name]
	if settle < 0.0:
		settle = float(tr.get("settle", 1.5))
	var base: Dictionary = tr["pose"]
	var c := _make()
	c.perch(0.0)
	var pp := PosePuppet.new(sd, realism)
	pp.jitter_scale = jitter
	place_puppet(pp, sd if is_nan(facing) else -1, facing)
	var fr := BodyFrame.new()
	if not skip_frame:
		fr.align(pp.input({}, 0.0)["head"])
		pp.rng.seed = sd
	var t := 0.0
	for i in int(0.4 / DT):
		c.step(fr.to_body(pp.input({"arms": "out", "spread": 1.0}, t)), DT)
		t += DT
	for i in int(0.6 / DT):
		c.step(fr.to_body(pp.input(_merged(base, {"rt": 0.0}), t)), DT)
		t += DT
	c.start_flying(float(tr["speed"]))
	for i in int(settle / DT):
		c.step(fr.to_body(pp.input(base, t)), DT)
		t += DT
	var rows: Array = []
	var pos := Vector3.ZERO
	var t0 := t
	var before := base
	for seg in segments:
		var goal := _merged(base, seg["pose"])
		var ramp := float(seg.get("ramp", 0.0))
		for i in int(round(float(seg["dur"]) / DT)):
			# A ramped input moves there over ramp seconds instead of jumping.
			var pose := goal
			if i * DT < ramp:
				pose = goal.duplicate()
				for k in SIGNED_KEYS:
					if goal.has(k) or before.has(k):
						pose[k] = lerpf(float(before.get(k, 0.0)), float(goal.get(k, 0.0)), (i + 1) * DT / ramp)
			var v := c.step(fr.to_body(pp.input(pose, t)), DT)
			pos += v * DT
			t += DT
			var s := sample(c)
			s["t"] = t - t0
			s["pos"] = pos
			rows.append(s)
		before = goal
	return rows


func _scaled(input: Dictionary, scale: float) -> Dictionary:
	var out := {}
	for k in input:
		out[k] = float(input[k]) * scale if k in SIGNED_KEYS else input[k]
	return out


## Effect curves of one step: input held for st.dur, then released for return_s.
func step_effects(st: Dictionary, sd: int, scale: float = 1.0, realism: bool = true) -> Dictionary:
	var ret := float(spec["return_s"])
	var treated := trial(st["trim"], sd, [{"pose": _scaled(st["input"], scale), "dur": st["dur"], "ramp": st.get("ramp", 0.0)}, {"pose": {}, "dur": ret, "ramp": st.get("ramp", 0.0)}], 1.0, -1.0, realism)
	var control := trial(st["trim"], sd, [{"pose": {}, "dur": float(st["dur"]) + ret}], 1.0, -1.0, realism)
	var n_in := int(round(float(st["dur"]) / DT))
	var out := {}
	for k in OUTPUTS:
		var e: Array = []
		for i in treated.size():
			e.append(float(treated[i][k]) - float(control[i][k]))
		var tail: Array = e.slice(maxi(0, n_in - int(0.5 / DT)), n_in)
		var steady: float = tail.reduce(func(a, b): return a + b, 0.0) / maxf(1.0, tail.size())
		var sgn := signf(steady) if steady != 0.0 else 1.0
		var t63 := INF
		var peak := 0.0
		var maxabs := 0.0
		for i in n_in:
			if t63 == INF and absf(steady) > 1e-6 and sgn * e[i] >= 0.63 * absf(steady):
				t63 = (i + 1) * DT
			peak = maxf(peak, sgn * e[i])
			maxabs = maxf(maxabs, absf(e[i]))
		out[k] = {"steady": steady, "t63": t63, "overshoot": (peak - absf(steady)) / absf(steady) if absf(steady) > 1e-6 else 0.0,
			"maxabs": maxabs, "end": absf(e[-1])}
	out["rows"] = treated.slice(0, n_in)
	return out


static func _chk(name: String, group: String, ok: bool, value: Variant, want: Variant) -> Dictionary:
	return {"name": name, "group": group, "pass": ok, "value": value, "want": want}


## Checks of one step for one seed.
func step_checks(st: Dictionary, fx: Dictionary) -> Array:
	var out: Array = []
	var g: String = st["name"]
	for k in st["expect"]:
		var ex: Variant = st["expect"][k]
		var m: Dictionary = fx[k]
		if ex is String and ex == "none":
			out.append(_chk("%s: %s does not move" % [g, k], g, m["maxabs"] <= NONE_TOL[k], snappedf(m["maxabs"], 0.01), "<= %s" % NONE_TOL[k]))
			continue
		if ex.has("steady"):
			out.append(_chk("%s: %s steady" % [g, k], g, m["steady"] >= ex["steady"][0] and m["steady"] <= ex["steady"][1], snappedf(m["steady"], 0.01), ex["steady"]))
		if ex.has("peak"):
			out.append(_chk("%s: %s peak" % [g, k], g, m["maxabs"] >= ex["peak"][0] and m["maxabs"] <= ex["peak"][1], snappedf(m["maxabs"], 0.01), ex["peak"]))
		if ex.has("max_abs"):
			out.append(_chk("%s: %s stays small" % [g, k], g, m["maxabs"] <= float(ex["max_abs"]), snappedf(m["maxabs"], 0.01), "<= %s" % ex["max_abs"]))
		if ex.has("t63_max"):
			out.append(_chk("%s: %s time to 63%%" % [g, k], g, m["t63"] <= ex["t63_max"] and m["t63"] >= float(ex.get("t63_min", 0.0)), snappedf(m["t63"], 0.01), [ex.get("t63_min", 0.0), ex["t63_max"]]))
		elif ex.has("t63_min"):
			out.append(_chk("%s: %s time to 63%%" % [g, k], g, m["t63"] >= ex["t63_min"], snappedf(m["t63"], 0.01), [ex["t63_min"], "-"]))
		if ex.has("overshoot_max"):
			out.append(_chk("%s: %s overshoot" % [g, k], g, m["overshoot"] <= ex["overshoot_max"], snappedf(m["overshoot"], 0.001), "<= %s" % ex["overshoot_max"]))
	if st.has("turn_formula_tolerance"):
		out.append(_turn_formula(g, fx["rows"], float(st["turn_formula_tolerance"]), float(st.get("turn_formula_ratio", 1.0))))
	if st.has("roll_order"):
		out.append_array(_roll_order(g, fx, st["roll_order"]))
	var tol: Dictionary = spec["return_tolerance"]
	for k in tol:
		# A step that leaves the bird slower or faster may name what then stays changed.
		if k in st.get("lasting", []):
			continue
		out.append(_chk("%s: %s returns to trim" % [g, k], g, fx[k]["end"] <= float(tol[k]), snappedf(fx[k]["end"], 0.01), "<= %s" % tol[k]))
	return out


## Steady turn rate against a real level turn: g * tan(bank) / speed.
func _turn_formula(g: String, rows: Array, tol: float, want: float = 1.0) -> Dictionary:
	var tail: Array = rows.slice(-int(0.5 / DT))
	var ratio := 0.0
	for r in tail:
		ratio += float(r["yaw_rate_deg"]) / rad_to_deg(9.8 * tan(deg_to_rad(float(r["bank_deg"]))) / float(r["speed"]))
	ratio /= tail.size()
	return _chk("%s: turn rate / (g tan(bank) / speed)" % g, g, absf(ratio - want) <= tol, snappedf(ratio, 0.01), "%s +- %s" % [want, tol])


## A roll shows as bank first, then the path curving, then the nose following.
func _roll_order(g: String, fx: Dictionary, o: Dictionary) -> Array:
	var order := [float(fx["bank_deg"]["t63"]), float(fx["path_turn_deg"]["t63"]), float(fx["yaw_rate_deg"]["t63"])]
	var early := 0.0
	for i in int(float(o["early_s"]) / DT):
		early += absf(float(fx["rows"][i]["yaw_rate_deg"])) * DT
	return [_chk("%s: bank, then path, then nose (63%% times)" % g, g, order[0] <= order[1] and order[1] < order[2],
			order.map(func(x): return snappedf(x, 0.01)), "in that order"),
		_chk("%s: nose turn in the first %s s" % [g, o["early_s"]], g, early <= float(o["early_yaw_max_deg"]), snappedf(early, 0.01), "<= %s deg" % o["early_yaw_max_deg"])]


## Frames of reference: whichever way the player stands in the room, thrust goes
## where they face and arms and head read the same.
func facing_check(sd: int) -> Array:
	if not spec.has("facing"):
		return []
	var fc: Dictionary = spec["facing"]
	var out: Array = []
	var saved := facing
	var ref: Array = []
	for deg in fc["degrees"]:
		facing = float(deg)
		var rows := trial("cruise", sd, [{"pose": {"arm_deg": 20.0, "head_pitch_deg": 20.0, "head_yaw_deg": 25.0}, "dur": 1.0}])
		var last: Dictionary = rows[-1]
		var got := [last["bank_deg"], last["nose_pitch_deg"], last["yaw_rate_deg"]]
		if ref.is_empty():
			ref = got
		var diff := 0.0
		for i in 3:
			diff = maxf(diff, absf(float(got[i]) - float(ref[i])))
		out.append(_chk("facing: same response facing any way", "facing", diff <= float(fc["response_tolerance"]), snappedf(diff, 0.01), "<= %s" % fc["response_tolerance"]))
		rows = trial("rest", sd, [{"pose": {"arms": "out", "spread": 0.5, "rt": 1.0}, "dur": 1.0}])
		var v: Vector3 = rows[-1]["velocity"]
		# The player's gaze in the world: the rig's heading times the body-space head.
		var pp := PosePuppet.new(sd, false)
		place_puppet(pp, -1, facing)
		var fr := BodyFrame.new()
		if not skip_frame:
			fr.align(pp.input({}, 0.0)["head"])
		var look: Vector3 = (Basis(Vector3.UP, float(rows[-1]["heading"])) * fr.xform.basis) * -(pp.input({}, 0.0)["head"] as Transform3D).basis.z
		var ang := rad_to_deg(Vector2(v.x, v.z).angle_to(Vector2(look.x, look.z)))
		out.append(_chk("facing: thrust goes where the player faces (deg off)", "facing", absf(ang) <= float(fc["thrust_tolerance_deg"]), snappedf(absf(ang), 0.1), "<= %s" % fc["thrust_tolerance_deg"]))
	facing = saved
	return out


## Height traded for speed and back: look down, then up.
func energy_check(sd: int) -> Array:
	if not spec.has("energy"):
		return []
	var e: Dictionary = spec["energy"]
	var key: String = e.get("key", "head_pitch_deg")
	var rows := trial("cruise", sd, [{"pose": {key: e["down_deg"]}, "dur": e["down_s"]}, {"pose": {key: e["up_deg"]}, "dur": e["up_s"]}])
	var v0: float = rows[0]["speed"]
	var low := 0
	for i in rows.size():
		if (rows[i]["pos"] as Vector3).y < (rows[low]["pos"] as Vector3).y:
			low = i
	var depth: float = -(rows[low]["pos"] as Vector3).y
	var at_low: float = rows[low]["speed"]
	var kept := (at_low * at_low - v0 * v0) / (2.0 * 9.8 * depth)
	var back := 0.0
	for i in range(low, rows.size()):
		if rows[i]["speed"] < v0:
			break
		back = (rows[i]["pos"] as Vector3).y + depth
	return [_chk("energy: share of a dive kept as speed", "energy", kept >= float(e["dive_kept_min"]) and kept <= 1.02, snappedf(kept, 0.01), [e["dive_kept_min"], 1.02]),
		_chk("energy: share of the height regained by a zoom", "energy", back / depth >= float(e["zoom_back_min"]), snappedf(back / depth, 0.01), ">= %s" % e["zoom_back_min"]),
		_chk("energy: dive depth (m)", "energy", depth > 10.0, snappedf(depth, 0.1), "> 10")]


## Steady sink and the gentle stall.
func glide_check(sd: int) -> Array:
	if not spec.has("glide"):
		return []
	var g: Dictionary = spec["glide"]
	var out: Array = []
	var rows := trial("cruise", sd, [{"pose": {}, "dur": 10.0}])
	var sink := -((rows[-1]["pos"] as Vector3).y - (rows[int(5.0 / DT)]["pos"] as Vector3).y) / 5.0
	out.append(_chk("glide: level sink at 15 m/s (m/s)", "glide", sink >= g["sink"][0] and sink <= g["sink"][1], snappedf(sink, 0.01), g["sink"]))
	rows = trial("stall", sd, [{"pose": {}, "dur": 4.0}])
	var drop := 0.0
	var jerk := 0.0
	for i in range(1, rows.size()):
		drop = maxf(drop, -float(rows[i]["climb"]))
		jerk = maxf(jerk, (float(rows[i - 1]["climb"]) - float(rows[i]["climb"])) / DT)
	out.append(_chk("glide: fastest fall when stalled (m/s)", "glide", drop <= float(g["stall_fall_max"]) and drop >= 2.0, snappedf(drop, 0.01), [2.0, g["stall_fall_max"]]))
	out.append(_chk("glide: the stall never drops harder than gravity (m/s2)", "glide", jerk <= 10.0, snappedf(jerk, 0.01), "<= 10"))
	return out


## The air brake in a bank tightens the turn (Luna, playtest 4).
func brake_turn_check(sd: int) -> Array:
	if not spec.has("brake_turn"):
		return []
	var b: Dictionary = spec["brake_turn"]
	# Tightest radius while still flying: held on, the brake ends in a stop.
	var radius := func(rows: Array) -> float:
		var best := INF
		for r in rows:
			if float(r["speed"]) >= float(b["min_speed"]) and absf(float(r["path_turn_deg"])) > 1.0:
				best = minf(best, float(r["speed"]) / deg_to_rad(absf(float(r["path_turn_deg"]))))
		return best
	var free := trial(b["trim"], sd, [{"pose": {}, "dur": DT}])
	var held := trial(b["trim"], sd, [{"pose": {"lt": 1.0}, "dur": b["within_s"]}])
	var ratio: float = radius.call(held) / radius.call(free)
	return [_chk("brake in a bank: turn radius against no brake", "brake turn", ratio <= float(b["max_ratio"]), snappedf(ratio, 0.01), "<= %s" % b["max_ratio"])]


## With its own new input held still, a variant flies exactly as the base.
func one_change_check(sd: int) -> Array:
	if not spec.has("one_change"):
		return []
	var out: Array = []
	for o in spec["one_change"] if spec["one_change"] is Array else [spec["one_change"]]:
		out.append(_one_change(o, sd))
	return out


## o.cfg (optional) switches this variant's own change off, to show nothing else differs.
func _one_change(o: Dictionary, sd: int) -> Dictionary:
	var segs: Array = o["poses"].map(func(p): return {"pose": p, "dur": o["dur"]})
	var base := ControlHarness.new(VersionRegistry.entry(o["base"]), spec)
	var a := base.trial(o["trim"], sd, segs)
	var saved := cfg_over
	cfg_over = _merged(cfg_over, o.get("cfg", {}))
	var b := trial(o["trim"], sd, segs)
	cfg_over = saved
	var worst := 0.0
	for i in a.size():
		for k in ["bank_deg", "nose_pitch_deg", "yaw_rate_deg", "speed", "climb", "brake"]:
			worst = maxf(worst, absf(float(a[i][k]) - float(b[i][k])))
	return _chk("one change: largest difference from %s" % o["base"], "one change", worst <= float(o["tolerance"]), snappedf(worst, 0.001), "<= %s" % o["tolerance"])


## The same thing done at several arm widths (spec "width"). Each entry names
## a trim, the widths, an input (or none), what to read (metric) and how (of):
##   effect = steady change against no input, peak = its largest, end = the
##   value itself at the end, tightness = turn rate against a plain level turn.
## law: rising or falling with every step of width, same = no difference beyond tol.
## first / last: allowed range at the narrowest and the widest.
func width_check(sd: int, only: String = "") -> Array:
	var out: Array = []
	for w in spec.get("width", []):
		if only != "" and w["name"] != only:
			continue
		var vals: Array = w["spreads"].map(func(s): return _at_width(w, float(s), sd))
		var shown: Array = vals.map(func(v): return snappedf(v, 0.01))
		var g: String = w["name"]
		if w["law"] == "same":
			var gap: float = vals.max() - vals.min()
			out.append(_chk("%s: same at every arm width" % g, g, gap <= float(w["tol"]), shown, "within %s" % w["tol"]))
		else:
			var sgn := -1.0 if w["law"] == "falling" else 1.0
			var ok := true
			for i in range(1, vals.size()):
				ok = ok and (vals[i] - vals[i - 1]) * sgn > 0.0
			out.append(_chk("%s: %s with arm width" % [g, "grows" if sgn > 0.0 else "falls"], g, ok, shown, w["law"]))
		for end in [["first", 0], ["last", -1]]:
			if w.has(end[0]):
				var r: Array = w[end[0]]
				out.append(_chk("%s: %s" % [g, "arms in" if end[1] == 0 else "arms out"], g, vals[end[1]] >= r[0] and vals[end[1]] <= r[1], shown[end[1]], r))
	return out


func _at_width(w: Dictionary, spread: float, sd: int) -> float:
	var kept_spec := spec
	var kept_cfg := cfg_over
	spec = spec.duplicate(true)
	spec["trims"][w["trim"]]["pose"]["spread"] = spread
	cfg_over = _merged(cfg_over, w.get("cfg", {}))
	var got := 0.0
	match w["of"]:
		"end", "tightness":
			var rows := trial(w["trim"], sd, [{"pose": w.get("input", {}), "dur": w["dur"]}])
			if w["of"] == "end":
				got = absf(float(rows[-1][w["metric"]]))
			else:
				got = float(_turn_formula("", rows, INF)["value"])
		_:
			var fx := step_effects({"trim": w["trim"], "input": w["input"], "dur": w["dur"], "ramp": w.get("ramp", 0.0)}, sd)
			got = absf(float(fx[w["metric"]]["steady" if w["of"] == "effect" else "maxabs"]))
	spec = kept_spec
	cfg_over = kept_cfg
	return got

## Every dial step: monotonic, and the turn stays within the comfort caps.
func dial_check(sd: int) -> Array:
	if not spec.has("dial_sweep") or defect != "":
		return []
	var d: Dictionary = entry["dial"]
	var st: Dictionary = spec["steps"].filter(func(s): return s["name"] == spec["dial_sweep"]["step"])[0]
	var vals: Array = []
	var mono := true
	var worst_yaw := 0.0
	var worst_acc := 0.0
	var worst_speed := 0.0
	var saved := cfg_over
	for v in d["steps"]:
		cfg_over = _merged(saved, {d["key"]: v})
		var fx := step_effects(st, sd)
		var got := absf(float(fx[spec["dial_sweep"]["metric"]]["steady"]))
		mono = mono and (vals.is_empty() or got >= float(vals[-1]) - 0.05)
		vals.append(snappedf(got, 0.1))
		# A hard everything-at-once flight at this dial value.
		var rows := trial("cruise", sd, [{"pose": {"arm_deg": 30.0, "hand_pitch_deg": 35.0, "sweep_deg": 40.0, "head_pitch_deg": 35.0}, "dur": 1.5},
			{"pose": {"arm_deg": -30.0, "hand_pitch_deg": -35.0, "head_yaw_deg": 45.0, "lt": 1.0}, "dur": 1.5}])
		for i in range(1, rows.size()):
			worst_yaw = maxf(worst_yaw, absf(float(rows[i]["yaw_rate_deg"])))
			worst_acc = maxf(worst_acc, absf(float(rows[i]["yaw_rate_deg"]) - float(rows[i - 1]["yaw_rate_deg"])) / DT)
			worst_speed = maxf(worst_speed, absf(float(rows[i]["speed"]) - float(rows[i - 1]["speed"])) / DT)
	cfg_over = saved
	var lim := VersionRegistry.limits(entry)
	return [_chk("dial: %s at %s" % [spec["dial_sweep"]["metric"], str(d["steps"])], "dial", mono and float(vals[-1]) > float(vals[0]), vals, "rising"),
		_chk("dial: fastest turn at any step", "dial", worst_yaw <= float(lim["C2_max_yaw_rate_deg"]), snappedf(worst_yaw, 0.1), "<= %s" % lim["C2_max_yaw_rate_deg"]),
		_chk("dial: hardest turn change at any step", "dial", worst_acc <= float(lim["C2_max_yaw_accel_deg"]), snappedf(worst_acc, 0.1), "<= %s" % lim["C2_max_yaw_accel_deg"]),
		_chk("dial: hardest speed change at any step", "dial", worst_speed <= float(lim["C3_max_tangential_accel"]), snappedf(worst_speed, 0.1), "<= %s" % lim["C3_max_tangential_accel"])]


## Mid-air switch from every other version that can hand over its flight: no jump in speed, direction, heading or attitude.
func switch_check(_sd: int) -> Array:
	var out: Array = []
	if not spec.has("switch"):
		return out
	for e in VersionRegistry.entries():
		if e["id"] == entry["id"] or not _make().adopt(VersionRegistry.make_controller(e)):
			continue
		var it := {"intent": {"arm_deg": 20.0, "head_pitch_deg": 15.0, "rt": 0.5}}
		var a := VersionRegistry.make_controller(e)
		a.perch(0.0)
		a.start_flying(18.0)
		for i in int(1.5 / DT):
			a.step(it, DT)
		var before := sample(a)
		var b := _make()
		var ok := b.adopt(a)
		b.step(it, DT)
		var after := sample(b)
		var dv := ((after["velocity"] as Vector3) - (before["velocity"] as Vector3)).length()
		var dh := absf(rad_to_deg(float(after["heading"]) - float(before["heading"])))
		var db := absf(float(after["bank_deg"]) - float(before["bank_deg"]))
		var worst := maxf(dv, maxf(dh, db))
		out.append(_chk("switch from %s: largest one-tick change (m/s, deg)" % e["id"], "switch", ok and worst <= float(spec["switch"]["max_step"]), snappedf(worst, 0.01), "<= %s" % spec["switch"]["max_step"]))
	return out


## Runs the whole spec for the given seeds. Returns {pass, checks, table, measured}.
func run(seeds: Array = []) -> Dictionary:
	if seeds.is_empty():
		seeds = spec.get("seeds", [1])
	var checks: Array = []
	var table: Array = []
	var t63s := {}
	for st in spec["steps"]:
		var per_seed: Array = []
		for sd in seeds:
			var fx := step_effects(st, int(sd))
			per_seed.append(fx)
			checks.append_array(step_checks(st, fx))
			if st.get("mirror", false) and int(sd) == int(seeds[0]):
				# The code's own symmetry: a perfectly even body (uneven bodies
				# are covered by the neutral and jitter checks).
				var px := step_effects(st, int(sd), 1.0, false)
				var mx := step_effects(st, int(sd), -1.0, false)
				for k in ["bank_deg", "yaw_rate_deg", "nose_pitch_deg"]:
					var a: float = px[k]["steady"]
					var b: float = mx[k]["steady"]
					checks.append(_chk("%s: %s mirrors left/right" % [st["name"], k], st["name"], absf(a + b) <= 0.02 * absf(a) + 0.05, snappedf(a + b, 0.01), "|sum| <= 2%"))
			if st.has("monotonic") and int(sd) == int(seeds[0]):
				var prev := -INF
				var mono := true
				var vals: Array = []
				for f in st["monotonic"]:
					var v: float = absf(step_effects(st, int(sd), float(f))[st["primary"]]["steady"])
					vals.append(snappedf(v, 0.1))
					if v < prev - 0.1:
						mono = false
					prev = maxf(prev, v)
				checks.append(_chk("%s: more input never gives less %s" % [st["name"], st["primary"]], st["name"], mono, vals, "non-decreasing"))
		t63s[st["name"]] = per_seed.map(func(f): return f[st["primary"]]["t63"]).max()
		table.append({"name": st["name"], "plain": st["plain"], "result": _plain(st, per_seed)})
	for w in spec.get("width", []):
		var got: Array = w["spreads"].map(func(s): return snappedf(_at_width(w, float(s), int(seeds[0])), 0.01))
		table.append({"name": w["name"], "plain": w["plain"], "result": "arm width %s of reach: %s" % [str(w["spreads"]), str(got)]})
	checks.append_array(_harmony(t63s))
	for sd in seeds:
		checks.append_array(thrust_check(int(sd)))
		checks.append_array(neutral_checks(int(sd)))
		checks.append_array(jitter_check(int(sd)))
		checks.append_array(continuity_check(int(sd)))
		checks.append_array(facing_check(int(sd)))
		checks.append_array(energy_check(int(sd)))
		checks.append_array(glide_check(int(sd)))
		checks.append_array(brake_turn_check(int(sd)))
		checks.append_array(one_change_check(int(sd)))
		checks.append_array(width_check(int(sd)))
	checks.append_array(dial_check(int(seeds[0])))
	checks.append_array(switch_check(int(seeds[0])))
	var ok := true
	for ch in checks:
		ok = ok and ch["pass"]
	return {"pass": ok, "checks": checks, "table": table, "seeds": seeds}


func _harmony(t63s: Dictionary) -> Array:
	var h: Dictionary = spec["harmony"]
	var roll: float = t63s.get(h["roll"], INF)
	var slow := INF
	for n in h["slow"]:
		slow = minf(slow, float(t63s.get(n, INF)))
	var ratio := slow / roll if roll > 0.0 else 0.0
	return [_chk("harmony: roll at least %sx faster than pitch and yaw" % h["min_ratio"], "harmony", ratio >= float(h["min_ratio"]), snappedf(ratio, 0.1), ">= %s" % h["min_ratio"])]


## From hover with a level nose, full right trigger accelerates at the spec angle above the nose.
func thrust_check(sd: int) -> Array:
	var g: Dictionary = spec["thrust_geometry"]
	var rows := trial(g["trim"], sd, [{"pose": {"rt": 1.0}, "dur": DT}])
	var v: Vector3 = rows[0]["velocity"]
	var ang := rad_to_deg(atan2(v.y, Vector2(v.x, v.z).length()))
	var ok := absf(ang - float(g["angle_deg"])) <= float(g["tolerance_deg"]) and v.length() > 0.0
	return [_chk("thrust geometry: angle above the nose", "thrust geometry", ok, snappedf(ang, 0.1), "%s +- %s" % [g["angle_deg"], g["tolerance_deg"]])]


func neutral_checks(sd: int) -> Array:
	var n: Dictionary = spec["neutral"]
	var out: Array = []
	var rows := trial("rest", sd, [{"pose": {}, "dur": n["hover_s"]}])
	var drift: float = rows.map(func(r): return (r["pos"] as Vector3).length()).max()
	var turn: float = rows.map(func(r): return absf(r["yaw_rate_deg"])).max()
	out.append(_chk("neutral hover: position drift (m)", "neutral hover", drift <= float(n["drift_max_m"]), snappedf(drift, 0.001), "<= %s" % n["drift_max_m"]))
	out.append(_chk("neutral hover: turn rate", "neutral hover", turn == 0.0, snappedf(turn, 0.001), "exactly 0"))
	# From speed, drop to neutral: stops without turning.
	var spec2 := spec.duplicate(true)
	spec2["trims"]["rest_fast"] = {"pose": {"arms": "down"}, "speed": n["stop_from_speed"]}
	var saved := spec
	spec = spec2
	rows = trial("rest_fast", sd, [{"pose": {}, "dur": n["stop_within_s"]}], 1.0, 0.0)
	spec = saved
	var end_speed: float = rows[-1]["speed"]
	turn = rows.map(func(r): return absf(r["yaw_rate_deg"])).max()
	out.append(_chk("neutral from %s m/s: speed after %s s" % [n["stop_from_speed"], n["stop_within_s"]], "neutral stop", end_speed <= float(n["stop_speed_max"]), snappedf(end_speed, 0.01), "<= %s" % n["stop_speed_max"]))
	out.append(_chk("neutral from speed: turn rate", "neutral stop", turn == 0.0, snappedf(turn, 0.001), "exactly 0"))
	rows = trial("cruise", sd, [{"pose": {}, "dur": n["cruise_s"]}])
	var h0: float = rows[0]["heading"]
	var hd: float = rows.map(func(r): return absf(rad_to_deg(wrapf(float(r["heading"]) - h0, -PI, PI)))).max()
	out.append(_chk("neutral cruise heading drift (deg)", "neutral cruise heading", hd <= float(n["cruise_heading_drift_max_deg"]), snappedf(hd, 0.01), "<= %s" % n["cruise_heading_drift_max_deg"]))
	return out


func jitter_check(sd: int) -> Array:
	var j: Dictionary = spec["jitter"]
	var rows := trial("cruise", sd, [{"pose": {}, "dur": j["dur"]}], float(j["scale"]))
	var yr: float = rows.map(func(r): return absf(r["yaw_rate_deg"])).max()
	var bk: float = rows.map(func(r): return absf(r["bank_deg"])).max()
	return [_chk("jitter x%s: turn rate" % j["scale"], "jitter", yr <= float(j["yaw_rate_max_deg"]), snappedf(yr, 0.01), "<= %s" % j["yaw_rate_max_deg"]),
		_chk("jitter x%s: bank" % j["scale"], "jitter", bk <= float(j["bank_max_deg"]), snappedf(bk, 0.01), "<= %s" % j["bank_max_deg"])]


func continuity_check(sd: int) -> Array:
	var cc: Dictionary = spec["continuity"]
	var n := int(round(float(cc["dur"]) / DT))
	var segs: Array = []
	for i in n:
		segs.append({"pose": {"arm_deg": lerpf(float(cc["from_deg"]), float(cc["to_deg"]), float(i) / n)}, "dur": DT})
	# The curve itself, without tracking jitter (jitter has its own check).
	var rows := trial("cruise", sd, segs, 0.0)
	var jump := 0.0
	for i in range(1, rows.size()):
		jump = maxf(jump, absf(float(rows[i]["bank_target_deg"]) - float(rows[i - 1]["bank_target_deg"])))
	return [_chk("continuity: largest bank-target step per tick", "continuity", jump <= float(cc["max_step_deg"]), snappedf(jump, 0.01), "<= %s" % cc["max_step_deg"])]


## A plain-words line of what the step measured (median over seeds).
func _plain(st: Dictionary, per_seed: Array) -> String:
	var parts := PackedStringArray()
	for k in st["expect"]:
		var lab: Array = LABELS[k]
		var vals: Array = per_seed.map(func(f): return f[k]["steady"])
		vals.sort()
		var v: float = vals[vals.size() / 2]
		if st["expect"][k] is String:
			var mx: float = per_seed.map(func(f): return f[k]["maxabs"]).max()
			parts.append("%s unchanged (max %.1f %s)" % [lab[0], mx, lab[1]])
			continue
		var line := "%s %+.1f %s" % [lab[0], v, lab[1]]
		if k == st["primary"]:
			var t: float = per_seed.map(func(f): return f[k]["t63"]).max()
			line += " (63%% in %.2f s)" % t
		parts.append(line)
	return "; ".join(parts)


## Runs each canary (one planted defect) and reports whether its named check caught it.
func canaries(sd: int = 1) -> Array:
	var out: Array = []
	for cn in spec.get("canaries", []):
		var by_harness: bool = cn.has("cfg") or cn.get("skip_frame", false)
		var h := ControlHarness.new(entry, spec, "" if by_harness else cn["name"], cn.get("cfg", {}))
		h.skip_frame = cn.get("skip_frame", false)
		var res: Array = []
		var by: String = cn["caught_by"]
		match by:
			"thrust geometry":
				res = h.thrust_check(sd)
			"continuity":
				res = h.continuity_check(sd)
			"facing":
				res = h.facing_check(sd)
			"switch":
				res = h.switch_check(sd)
			"neutral cruise heading":
				res = h.neutral_checks(sd)
			"glide":
				res = h.glide_check(sd)
			"one change":
				res = h.one_change_check(sd)
			"neutral stop":
				res = h.neutral_checks(int(cn.get("seed", sd)))
			_:
				res = h.width_check(sd, by)
				for st in spec["steps"]:
					if st["name"] == by:
						res = h.step_checks(st, h.step_effects(st, sd))
						if st.get("mirror", false):
							pass
		var failed := res.filter(func(c): return not c["pass"] and (c["group"] == by or by in c["name"]))
		out.append({"name": cn["name"], "plain": cn["plain"], "caught_by": by, "caught": failed.size() > 0,
			"evidence": failed.map(func(c): return "%s (got %s, want %s)" % [c["name"], str(c["value"]), str(c["want"])])})
	return out
