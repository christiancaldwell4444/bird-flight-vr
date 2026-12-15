"""Build the crow from data/asset_crow.json and export it as glTF binary.

Run headless, from the repo root, with either:
    blender --background --factory-startup --python tools/blender/build_crow.py -- [--spec S] [--out O]
    python tools/blender/build_crow.py [--spec S] [--out O]   (where the bpy module is installed)

Every shape comes from the spec, so the model is reproducible and every
proportion is a named, reviewable number. The .glb is the only output;
the .blend is never committed (the script is the source).
"""
import json
import math
import os
import sys

import bpy  # first: the pip bpy module registers bmesh and mathutils
import bmesh
from mathutils import Euler, Matrix, Vector

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SPEC_PATH = os.path.join(ROOT, "data", "asset_crow.json")
WING_BONES = ("upperarm", "forearm", "hand")
SIDE_BONES = WING_BONES + ("leg",)


class Part:
    """Accumulates one mesh: vertices, faces with a material slot, and bone weights."""

    def __init__(self):
        self.verts = []
        self.faces = []
        self.mats = []
        self.weights = []

    def add_vert(self, co, weights, mat_hint=None):
        self.verts.append(Vector(co))
        self.weights.append(dict(weights))
        return len(self.verts) - 1

    def add_face(self, idx, mat):
        self.faces.append(tuple(idx))
        self.mats.append(mat)

    def mirrored(self):
        """Copy of this part reflected to the right side (x -> -x, .L bones -> .R)."""
        m = Part()
        for co, w in zip(self.verts, self.weights):
            m.add_vert((-co.x, co.y, co.z), {_mirror_name(k): v for k, v in w.items()})
        for f, mat in zip(self.faces, self.mats):
            m.add_face(tuple(reversed(f)), mat)
        return m

    def extend(self, other):
        off = len(self.verts)
        self.verts += other.verts
        self.weights += other.weights
        for f, mat in zip(other.faces, other.mats):
            self.add_face([i + off for i in f], mat)


def _mirror_name(n):
    return n[:-2] + ".R" if n.endswith(".L") else n


def _side(weights, suffix=".L"):
    return {(k + suffix if k in SIDE_BONES else k): v for k, v in weights.items()}


def loft(part, rings, sides, weight_fn, mat, cap_start=True, cap_end=True):
    """Tube along y through elliptical rings [y, half_w, half_h, z]; vertex 0 of each ring is on top."""
    idx = []
    for y, hw, hh, zc in rings:
        w = weight_fn(y)
        row = []
        for k in range(sides):
            a = 2.0 * math.pi * k / sides
            row.append(part.add_vert((hw * math.sin(a), y, zc + hh * math.cos(a)), w))
        idx.append(row)
    for r in range(len(idx) - 1):
        a, b = idx[r], idx[r + 1]
        for k in range(sides):
            k2 = (k + 1) % sides
            part.add_face([a[k], a[k2], b[k2], b[k]], mat)
    if cap_start:
        part.add_face(list(reversed(idx[0])), mat)
    if cap_end:
        part.add_face(idx[-1], mat)


def tube(part, p0, p1, radius, sides, weights, mat):
    """Straight closed prism from p0 to p1."""
    p0, p1 = Vector(p0), Vector(p1)
    axis = (p1 - p0).normalized()
    ref = Vector((1, 0, 0)) if abs(axis.x) < 0.9 else Vector((0, 1, 0))
    u = axis.cross(ref).normalized()
    v = axis.cross(u)
    rows = []
    for p in (p0, p1):
        rows.append([part.add_vert(p + radius * (math.cos(2 * math.pi * k / sides) * u +
                                                 math.sin(2 * math.pi * k / sides) * v), weights)
                     for k in range(sides)])
    for k in range(sides):
        k2 = (k + 1) % sides
        part.add_face([rows[0][k], rows[0][k2], rows[1][k2], rows[1][k]], mat)
    part.add_face(list(reversed(rows[0])), mat)
    part.add_face(rows[1], mat)


def slab(part, stations, mat):
    """Thin cambered plate (a feather or wing panel).

    stations: list of (le, te, camber, thickness, weights); le and te are 3D points on the
    two long edges. Each station gets 4 vertices: leading edge, upper and lower surface at
    35 % chord, trailing edge. Sharp edges, closed ends.
    """
    rows = []
    for le, te, camber, thick, w in stations:
        le, te = Vector(le), Vector(te)
        mid = le.lerp(te, 0.35)
        up = Vector((0, 0, 1))
        rows.append([
            part.add_vert(le, w),
            part.add_vert(mid + up * (camber + thick * 0.5), w),
            part.add_vert(te, w),
            part.add_vert(mid + up * (camber - thick * 0.5), w),
        ])
    for i in range(len(rows) - 1):
        a, b = rows[i], rows[i + 1]
        for k in range(4):
            k2 = (k + 1) % 4
            part.add_face([a[k], a[k2], b[k2], b[k]], mat)
    part.add_face(list(reversed(rows[0])), mat)
    part.add_face(rows[-1], mat)


def ico(part, centre, radius, weights, mat):
    """Icosahedron (20 triangles): eyes."""
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=1, radius=radius)
    off = len(part.verts)
    for v in bm.verts:
        part.add_vert(Vector(centre) + v.co, weights)
    for f in bm.faces:
        part.add_face([off + v.index for v in f.verts], mat)
    bm.free()


def wing_z(spec, x):
    j = spec["wing"]["joints_x"]
    return 0.025 + (x - j["shoulder"]) * math.tan(math.radians(spec["wing"]["dihedral_deg"]))


def build_parts(spec):
    FEATHER, KERATIN, EYE = 0, 1, 2
    body, head, beak = Part(), Part(), Part()

    def body_w(y):
        if y <= -0.075:
            return {"neck": 1.0}
        if y <= -0.055:
            return {"neck": 0.5, "spine": 0.5}
        if y >= 0.105:
            return {"spine": 0.3, "tail": 0.7}
        if y >= 0.08:
            return {"spine": 0.7, "tail": 0.3}
        return {"spine": 1.0}

    loft(body, spec["body"]["rings"], spec["body"]["ring_sides"], body_w, FEATHER)

    # Left wing panel, then its primary "fingers"; mirrored for the right.
    wing = Part()
    st = []
    for x, le_y, te_y, camber, thick, w in spec["wing"]["stations"]:
        z = wing_z(spec, x)
        st.append(((x, le_y, z), (x, te_y, z), camber, thick, _side(w)))
    slab(wing, st, FEATHER)
    for bx, by, sweep, length, width in spec["wing"]["fingers"]:
        s = math.radians(sweep)
        d = Vector((math.cos(s), math.sin(s), 0))
        perp = Vector((-math.sin(s), math.cos(s), 0))
        base = Vector((bx, by, wing_z(spec, bx)))
        fs = []
        for t, wf in ((0.0, 1.0), (0.35, 0.95), (0.7, 0.8), (0.9, 0.55), (1.0, 0.15)):
            c = base + d * (t * length) + Vector((0, 0, 0.012 * t * t))
            hw = 0.5 * width * wf
            fs.append((c - perp * hw, c + perp * hw, 0.002, 0.004, {"hand.L": 1.0}))
        slab(wing, fs, FEATHER)

    # Legs: tarsus and four toes (three forward, one back).
    lg = spec["legs"]
    leg = Part()
    lw = {"leg.L": 1.0}
    tube(leg, lg["hip"], lg["ankle"], lg["tarsus_half_width"], 4, lw, KERATIN)
    ank = Vector(lg["ankle"])
    for ang, length in lg["toes"]:
        a = math.radians(ang)
        d = Vector((math.sin(a), -math.cos(a), 0))
        perp = Vector((d.y, -d.x, 0))
        hw = lg["toe_width"] * 0.5
        ts = []
        for t, wf in ((0.0, 1.0), (0.8, 0.8), (1.0, 0.3)):
            c = ank + d * (t * length) + Vector((0, 0, -0.004))
            ts.append((c - perp * hw * wf, c + perp * hw * wf, 0.0, 0.004, lw))
        slab(leg, ts, KERATIN)

    for side in (wing, leg):
        body.extend(side)
        body.extend(side.mirrored())

    # Tail: one rounded fan.
    t = spec["tail"]
    ts = []
    for y, hw, thick in t["stations"]:
        w = {"spine": 0.5, "tail": 0.5} if y < 0.1 else {"tail": 1.0}
        ts.append(((-hw, y, t["z"]), (hw, y, t["z"]), t["camber"], thick, w))
    slab(body, ts, FEATHER)

    # Head, eyes, nasal bristles.
    hd = spec["head"]
    loft(head, hd["rings"], hd["ring_sides"],
         lambda y: {"head": 0.5, "neck": 0.5} if y > -0.08 else {"head": 1.0}, FEATHER)
    e = hd["eye"]
    for sx in (1, -1):
        ico(head, (sx * e["pos"][0], e["pos"][1], e["pos"][2]), e["radius"], {"head": 1.0}, EYE)
    nb = hd["nasal_bristles"]
    bs = []
    for y, wf in ((nb["y_start"], 0.6), (0.5 * (nb["y_start"] + nb["y_end"]), 1.0), (nb["y_end"], 1.0)):
        bs.append(((-nb["half_width"] * wf, y, nb["z"]), (nb["half_width"] * wf, y, nb["z"]),
                   nb["height"] * 0.5, nb["height"], {"head": 1.0}))
    slab(head, bs, FEATHER)

    loft(beak, spec["beak"]["rings"], spec["beak"]["ring_sides"], lambda y: {"head": 1.0}, KERATIN)
    return {"Crow_Body": body, "Crow_Head": head, "Crow_Beak": beak}


def bone_layout(spec):
    """(name, head, tail, parent) in rest pose; wings fully spread."""
    j = spec["wing"]["joints_x"]
    z = lambda x: wing_z(spec, x)
    lg = spec["legs"]
    bones = [
        ("spine", (0, 0.04, 0.0), (0, -0.06, 0.025), None),
        ("neck", (0, -0.06, 0.025), (0, -0.09, 0.042), "spine"),
        ("head", (0, -0.09, 0.042), (0, -0.15, 0.048), "neck"),
        ("tail", (0, 0.09, 0.016), (0, 0.25, 0.016), "spine"),
    ]
    for sx, sfx in ((1, ".L"), (-1, ".R")):
        bones += [
            ("upperarm" + sfx, (sx * j["shoulder"], 0, z(j["shoulder"])), (sx * j["elbow"], 0, z(j["elbow"])), "spine"),
            ("forearm" + sfx, (sx * j["elbow"], 0, z(j["elbow"])), (sx * j["wrist"], 0, z(j["wrist"])), "upperarm" + sfx),
            ("hand" + sfx, (sx * j["wrist"], 0, z(j["wrist"])), (sx * j["tip"], 0.02, z(j["tip"])), "forearm" + sfx),
            ("leg" + sfx, (sx * lg["hip"][0],) + tuple(lg["hip"][1:]), (sx * lg["ankle"][0],) + tuple(lg["ankle"][1:]), "spine"),
        ]
    return bones


def pose_rotation(bone, spec_rot):
    """Spec degrees -> armature-space rotation (see poses._doc in the spec)."""
    a, b, c = (math.radians(v) for v in spec_rot)
    base = bone.split(".")[0]
    right = bone.endswith(".R")
    if base in WING_BONES:
        # [twist about the bone, tip up, tip back]; left wing lies along +X.
        e = Euler((a, -b, c), "XYZ")
        if right:
            e = Euler((a, b, -c), "XYZ")
        return e.to_matrix().to_4x4()
    if base in ("spine", "neck", "head"):
        return Euler((-a, 0, 0), "XYZ").to_matrix().to_4x4()  # nose up
    return Euler((a, 0, 0), "XYZ").to_matrix().to_4x4()  # tail tip up, leg tucks back


def apply_pose(arm_obj, layout, rots):
    """Set every pose bone; rotations are about the bone head as seen in the rest pose, carried by the parent."""
    rest = {b.name: b.matrix_local.copy() for b in arm_obj.data.bones}
    posed = {}
    for name, head, _tail, parent in layout:
        base = name.split(".")[0]
        spec_rot = rots.get(base, (0, 0, 0))
        d = pose_rotation(name, spec_rot)
        h = Vector(head)
        local = Matrix.Translation(h) @ d @ Matrix.Translation(-h) @ rest[name]
        if parent:
            local = posed[parent] @ rest[parent].inverted() @ local
        posed[name] = local
        pb = arm_obj.pose.bones[name]
        pb.rotation_mode = "QUATERNION"
        pb.matrix = local
        bpy.context.view_layer.update()


def apply_shading(me, shading):
    """Last, switchable step: the style decides flat or smooth-by-angle normals."""
    if shading["mode"] == "flat":
        for p in me.polygons:
            p.use_smooth = False
        return
    for p in me.polygons:
        p.use_smooth = True
    me.set_sharp_from_angle(angle=math.radians(shading["angle_deg"]))


def build(spec, out_path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene

    look = spec["look"]
    mat = bpy.data.materials.new(look["material"]["name"])
    mat.use_backface_culling = True  # closed meshes: exported as single-sided
    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    attr = nt.nodes.new("ShaderNodeAttribute")
    attr.attribute_type = "GEOMETRY"
    attr.attribute_name = "Col"
    nt.links.new(attr.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Base Color"].default_value = (1.0, 1.0, 1.0, 1.0)  # colour comes only from vertex colours
    bsdf.inputs["Roughness"].default_value = look["material"]["roughness"]
    bsdf.inputs["Metallic"].default_value = look["material"]["metallic"]
    srgb_to_lin = lambda c: ((c + 0.055) / 1.055) ** 2.4 if c > 0.04045 else c / 12.92
    palette = [tuple(srgb_to_lin(c) for c in look["palette_srgb"][k]) + (1.0,) for k in ("feather", "keratin", "eye")]

    layout = bone_layout(spec)
    arm_data = bpy.data.armatures.new("CrowRig")
    arm_obj = bpy.data.objects.new("Crow", arm_data)
    scene.collection.objects.link(arm_obj)
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="EDIT")
    for name, head, tail, parent in layout:
        eb = arm_data.edit_bones.new(name)
        eb.head, eb.tail = head, tail
        eb.roll = 0.0
        if parent:
            eb.parent = arm_data.edit_bones[parent]
            eb.use_connect = False
    bpy.ops.object.mode_set(mode="OBJECT")

    for oname, part in build_parts(spec).items():
        me = bpy.data.meshes.new(oname)
        me.from_pydata([tuple(v) for v in part.verts], [], part.faces)
        me.materials.append(mat)
        for poly, mi in zip(me.polygons, part.mats):
            poly.material_index = mi  # temporary: carries the palette slot through bmesh
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bmesh.ops.triangulate(bm, faces=bm.faces, quad_method="BEAUTY", ngon_method="BEAUTY")
        bm.to_mesh(me)
        bm.free()
        col = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
        for poly in me.polygons:
            for li in poly.loop_indices:
                col.data[li].color = palette[poly.material_index]
            poly.material_index = 0
        apply_shading(me, look["shading"])
        obj = bpy.data.objects.new(oname, me)
        scene.collection.objects.link(obj)
        obj.parent = arm_obj
        mod = obj.modifiers.new("Armature", "ARMATURE")
        mod.object = arm_obj
        groups = {}
        # remove_doubles may have merged vertices; weights are looked up by position.
        lookup = {}
        for co, w in zip(part.verts, part.weights):
            lookup[(round(co.x, 6), round(co.y, 6), round(co.z, 6))] = w
        for v in me.vertices:
            w = lookup[(round(v.co.x, 6), round(v.co.y, 6), round(v.co.z, 6))]
            for bone, val in w.items():
                if bone not in groups:
                    groups[bone] = obj.vertex_groups.new(name=bone)
                groups[bone].add([v.index], val, "REPLACE")

    # One action per pose, each kept on its own NLA track so the exporter writes them all.
    arm_obj.animation_data_create()
    for pname, pose in spec["poses"].items():
        if pname.startswith("_"):
            continue
        act = bpy.data.actions.new(pname)
        arm_obj.animation_data.action = act
        frames = pose["frames"]
        if len(frames) == 1:
            frames = [frames[0], [10, frames[0][1]]]
        for frame, rots in frames:
            apply_pose(arm_obj, layout, rots)
            for pb in arm_obj.pose.bones:
                pb.keyframe_insert("rotation_quaternion", frame=frame)
                pb.keyframe_insert("location", frame=frame)
        track = arm_obj.animation_data.nla_tracks.new()
        track.name = pname
        track.strips.new(pname, 0, act)
        track.mute = True
        arm_obj.animation_data.action = None
    for pb in arm_obj.pose.bones:
        pb.matrix_basis = Matrix.Identity(4)

    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        export_yup=True,
        export_skins=True,
        export_animations=True,
        export_animation_mode="ACTIONS",
        export_force_sampling=True,
        export_optimize_animation_size=False,
        export_materials="EXPORT",
        export_vertex_color="NAME",
        export_vertex_color_name="Col",
        export_all_vertex_colors=False,
        export_image_format="NONE",
    )
    print("wrote", out_path)


def main():
    spec_path = sys.argv[sys.argv.index("--spec") + 1] if "--spec" in sys.argv else SPEC_PATH
    with open(spec_path, encoding="utf-8") as f:
        spec = json.load(f)
    out = os.path.join(ROOT, spec["output"])
    if "--out" in sys.argv:
        out = sys.argv[sys.argv.index("--out") + 1]
    build(spec, out)


if __name__ == "__main__":
    main()
