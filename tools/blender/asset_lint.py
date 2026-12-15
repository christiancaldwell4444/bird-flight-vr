"""Check an exported .glb against its spec in data/asset_<id>.json.

    python tools/blender/asset_lint.py data/asset_crow.json [model.glb] [--out qa-out/assets/crow]

Reads the delivered file itself (plain Python, no Blender, no engine), so it
tests what Godot will import, not the scene it was built from. Writes
lint.json and lint.md to --out and exits 1 if any check fails. Limits come
only from the spec: never loosen one here to make a check pass.
"""
import json
import math
import os
import struct
import sys

COMP = {5120: "b", 5121: "B", 5122: "h", 5123: "H", 5125: "I", 5126: "f"}
NCOMP = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


def load_glb(path):
    with open(path, "rb") as f:
        data = f.read()
    magic, version, _length = struct.unpack_from("<III", data, 0)
    if magic != 0x46546C67 or version != 2:
        raise ValueError("not a glTF 2.0 binary")
    jlen = struct.unpack_from("<I", data, 12)[0]
    gltf = json.loads(data[20:20 + jlen])
    off = 20 + jlen
    blen = struct.unpack_from("<I", data, off)[0]
    return gltf, data[off + 8:off + 8 + blen]


def accessor(gltf, binv, idx):
    acc = gltf["accessors"][idx]
    view = gltf["bufferViews"][acc["bufferView"]]
    n = NCOMP[acc["type"]]
    fmt = COMP[acc["componentType"]]
    size = struct.calcsize(fmt)
    stride = view.get("byteStride", size * n)
    base = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
    out = []
    for i in range(acc["count"]):
        v = struct.unpack_from("<" + fmt * n, binv, base + i * stride)
        if acc.get("normalized") and fmt in "BH":
            v = tuple(c / (255.0 if fmt == "B" else 65535.0) for c in v)
        out.append(v if n > 1 else v[0])
    return out


def main():
    argv = sys.argv[1:]
    out_dir = None
    if "--out" in argv:
        i = argv.index("--out")
        out_dir = argv[i + 1]
        argv = argv[:i] + argv[i + 2:]
    spec_path = argv[0]
    root = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
    with open(spec_path, encoding="utf-8") as f:
        spec = json.load(f)
    glb = argv[1] if len(argv) > 1 else os.path.join(root, spec["output"])
    out_dir = out_dir or os.path.join(root, "qa-out", "assets", spec["id"])
    os.makedirs(out_dir, exist_ok=True)

    checks = []

    def check(cid, ok, value, limit, why=""):
        checks.append({"id": cid, "pass": bool(ok), "value": value, "limit": limit, "why": why})

    gltf, binv = load_glb(glb)
    b = spec["budget"]
    a = spec["anatomy_limits"]

    # Budgets
    tris = 0
    prims = 0
    degenerate = 0
    verts_by_mesh = {}
    weights_bad = 0
    influences_over = 0
    joints = gltf["skins"][0]["joints"] if gltf.get("skins") else []
    joint_names = [gltf["nodes"][j].get("name", "") for j in joints]
    tail_z = []
    finger_verts = []  # (pos) of vertices bound only to hand.L
    for mesh in gltf["meshes"]:
        allpos = []
        for p in mesh["primitives"]:
            prims += 1
            pos = accessor(gltf, binv, p["attributes"]["POSITION"])
            idx = accessor(gltf, binv, p["indices"]) if "indices" in p else list(range(len(pos)))
            if p.get("mode", 4) != 4:
                check("triangles_only", False, p.get("mode"), 4)
            tris += len(idx) // 3
            for t in range(0, len(idx), 3):
                pa, pb, pc = (pos[idx[t + k]] for k in range(3))
                u = [pb[k] - pa[k] for k in range(3)]
                v = [pc[k] - pa[k] for k in range(3)]
                cr = (u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0])
                if math.sqrt(sum(c * c for c in cr)) * 0.5 < 1e-9:
                    degenerate += 1
            if "JOINTS_1" in p["attributes"]:
                influences_over += len(pos)
            if "WEIGHTS_0" in p["attributes"]:
                wts = accessor(gltf, binv, p["attributes"]["WEIGHTS_0"])
                jts = accessor(gltf, binv, p["attributes"]["JOINTS_0"])
                for vi, (w, j) in enumerate(zip(wts, jts)):
                    if abs(sum(w) - 1.0) > 0.01:
                        weights_bad += 1
                    named = {joint_names[j[k]]: w[k] for k in range(4) if w[k] > 0.001}
                    if "tail" in named:
                        tail_z.append(pos[vi][2])
                    if named.get("hand.L", 0) > 0.999 and mesh["name"] == "Crow_Body":
                        finger_verts.append(pos[vi])
            allpos += pos
        verts_by_mesh[mesh["name"]] = allpos
    check("triangles", tris <= b["max_triangles"], tris, b["max_triangles"], b["_why"])
    check("materials", len(gltf.get("materials", [])) <= b["max_materials"], len(gltf.get("materials", [])), b["max_materials"])
    check("draw_calls", prims <= b["max_draw_calls"], prims, b["max_draw_calls"], "one per mesh primitive (mesh x material)")
    check("bones", len(joints) <= b["max_bones"], len(joints), b["max_bones"])
    check("textures", len(gltf.get("images", [])) <= b["textures_allowed"], len(gltf.get("images", [])), b["textures_allowed"])
    check("influences_per_vertex", influences_over == 0, "JOINTS_1 present" if influences_over else 4, b["max_influences_per_vertex"])
    check("weights_normalised", weights_bad == 0, weights_bad, 0, "vertices whose skin weights do not sum to 1")
    check("degenerate_triangles", degenerate == 0, degenerate, 0)

    # Mesh nodes must sit at the rig origin, so the anatomy below is in model metres.
    for n in gltf["nodes"]:
        if "mesh" in n:
            moved = any(k in n for k in ("translation", "rotation", "scale"))
            check("mesh_node_identity:" + n["name"], not moved, "moved" if moved else "identity", "identity")

    # Anatomy (glTF: +Y up, +Z is the model's front, as Godot expects)
    every = [p for ps in verts_by_mesh.values() for p in ps]
    xs, zs = [p[0] for p in every], [p[2] for p in every]
    length = max(zs) - min(zs)
    span = max(xs) - min(xs)
    check("length_m", a["length_m"][0] <= length <= a["length_m"][1], round(length, 3), a["length_m"])
    check("wingspan_m", a["wingspan_m"][0] <= span <= a["wingspan_m"][1], round(span, 3), a["wingspan_m"])
    beak = verts_by_mesh.get("Crow_Beak", [])
    if beak:
        bl = max(p[2] for p in beak) - min(p[2] for p in beak)
        check("beak_length_m", a["beak_length_m"][0] <= bl <= a["beak_length_m"][1], round(bl, 3), a["beak_length_m"])
        check("faces_plus_z", max(p[2] for p in beak) >= max(zs) - 1e-6, "beak is frontmost", "beak tip is the +Z extreme",
              "Godot's model front is +Z")
    else:
        check("beak_length_m", False, "no Crow_Beak mesh", a["beak_length_m"])
    if tail_z:
        tl = max(tail_z) - min(tail_z)
        check("tail_length_m", a["tail_length_m"][0] <= tl <= a["tail_length_m"][1], round(tl, 3), a["tail_length_m"])

    # Fingered primaries: islands of vertices bound only to hand.L, welded by position.
    key = lambda p: (round(p[0], 5), round(p[1], 5), round(p[2], 5))
    fingers = 0
    if finger_verts:
        parent = {}

        def find(k):
            while parent[k] != k:
                parent[k] = parent[parent[k]]
                k = parent[k]
            return k

        hand_keys = {key(p) for p in finger_verts}
        for k in hand_keys:
            parent[k] = k
        mesh = next(m for m in gltf["meshes"] if m["name"] == "Crow_Body")
        for p in mesh["primitives"]:
            pos = accessor(gltf, binv, p["attributes"]["POSITION"])
            idx = accessor(gltf, binv, p["indices"])
            for t in range(0, len(idx), 3):
                ks = [key(pos[idx[t + i]]) for i in range(3)]
                if all(k in hand_keys for k in ks):
                    for k in ks[1:]:
                        ra, rb = find(ks[0]), find(k)
                        if ra != rb:
                            parent[ra] = rb
        # The wing panel's outer stations are hand-only too, but only feathers reach past the panel's tip.
        panel_tip = max(st[0] for st in spec["wing"]["stations"])
        groups = {}
        for k in hand_keys:
            groups.setdefault(find(k), []).append(k)
        fingers = sum(1 for g in groups.values() if max(k[0] for k in g) > panel_tip + 0.015)
    lo, hi = a["primary_fingers_per_wing"]
    check("primary_fingers_per_wing", lo <= fingers <= hi, fingers, a["primary_fingers_per_wing"],
          spec["identity_features"]["fingered_primaries"])

    # Colour: all black, carried by vertex colours (COLOR_0, linear) times the material colour.
    # Measured by surface area, so the vertex count of a shading mode cannot sway it.
    area_light = area_all = 0.0
    no_colour = 0
    for mesh in gltf["meshes"]:
        for p in mesh["primitives"]:
            mat = gltf["materials"][p["material"]] if "material" in p else {}
            f = mat.get("pbrMetallicRoughness", {}).get("baseColorFactor", [1, 1, 1, 1])
            pos = accessor(gltf, binv, p["attributes"]["POSITION"])
            idx = accessor(gltf, binv, p["indices"])
            if "COLOR_0" not in p["attributes"]:
                no_colour += 1
                cols = [(1.0, 1.0, 1.0)] * len(pos)
            else:
                cols = accessor(gltf, binv, p["attributes"]["COLOR_0"])
            for t in range(0, len(idx), 3):
                tri = [idx[t + k] for k in range(3)]
                pa, pb, pc = (pos[i] for i in tri)
                u = [pb[k] - pa[k] for k in range(3)]
                v = [pc[k] - pa[k] for k in range(3)]
                cr = (u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0])
                area = math.sqrt(sum(c * c for c in cr)) * 0.5
                c = [sum(cols[i][k] for i in tri) / 3 for k in range(3)]
                lum = 0.2126 * c[0] * f[0] + 0.7152 * c[1] * f[1] + 0.0722 * c[2] * f[2]
                area_all += area
                if lum > 0.02:
                    area_light += area
    check("vertex_colours", no_colour == 0, "%d primitives without COLOR_0" % no_colour, 0, spec["look"]["_why"])
    light = area_light / max(area_all, 1e-12)
    check("near_black", light <= 0.01, "%.2f%% of surface light" % (100 * light), "at most 1% (the eyes)",
          spec["identity_features"]["all_black"])

    # Animations
    anims = {an["name"]: an for an in gltf.get("animations", [])}
    for pname, pose in spec["poses"].items():
        if pname.startswith("_"):
            continue
        check("animation:" + pname, pname in anims, "present" if pname in anims else "missing", "present")
        if pose.get("loop") and pname in anims:
            seam = 0.0
            an = anims[pname]
            for ch in an["channels"]:
                s = an["samplers"][ch["sampler"]]
                vals = accessor(gltf, binv, s["output"])
                first, last = vals[0], vals[-1]
                first = first if isinstance(first, tuple) else (first,)
                last = last if isinstance(last, tuple) else (last,)
                seam = max(seam, max(abs(x - y) for x, y in zip(first, last)))
            check("loop_seamless:" + pname, seam < 1e-3, round(seam, 5), 1e-3, "first and last frame match")

    ok = all(c["pass"] for c in checks)
    metrics = {"asset": spec["id"], "file": os.path.relpath(glb, root).replace("\\", "/"),
               "bytes": os.path.getsize(glb), "pass": ok, "checks": checks}
    with open(os.path.join(out_dir, "lint.json"), "w", encoding="utf-8") as f:
        json.dump(metrics, f, indent=1)
    lines = ["# Asset lint: %s" % spec["id"], "",
             "**%s** · %s · %d KB" % ("PASS" if ok else "FAIL", metrics["file"], metrics["bytes"] // 1024), "",
             "| Check | Result | Value | Limit |", "|---|---|---|---|"]
    for c in checks:
        lines.append("| %s | %s | %s | %s |" % (c["id"], "pass" if c["pass"] else "**FAIL**", c["value"], c["limit"]))
    with open(os.path.join(out_dir, "lint.md"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    print("\n".join(lines))
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
