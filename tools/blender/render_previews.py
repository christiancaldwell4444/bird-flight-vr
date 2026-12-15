"""Render review images of an exported .glb (the delivered file, not the build scene).

    python tools/blender/render_previews.py <model.glb> <out_dir>
    blender --background --factory-startup --python tools/blender/render_previews.py -- <model.glb> <out_dir>

Views are named after design/qa-shots-checklist.md style: a fixed set, same
cameras every run, so two runs can be compared image to image. Lighting has a
strong rim light on purpose: a near-black bird disappears without one.
"""
import math
import os
import sys

import bpy
from mathutils import Vector

# name, pose, frame, camera location, look-at, lens mm, transparent background
VIEWS = [
    ("01_three_quarter_glide", "glide", 0, (0.75, -0.95, 0.55), (0.0, 0.0, 0.0), 50, False),
    ("02_top_silhouette", "glide", 0, (0.0, 0.0, 2.2), (0.0, 0.0, 0.0), 35, False),
    ("03_side_perch", "perch", 0, (1.05, 0.0, 0.08), (0.0, 0.0, -0.01), 60, False),
    ("04_front_glide", "glide", 0, (0.0, -1.6, 0.12), (0.0, 0.0, 0.02), 50, False),
    ("05_flap_up", "flap", 0, (0.0, -1.6, 0.12), (0.0, 0.0, 0.02), 50, False),
    ("06_flap_down", "flap", 4, (0.0, -1.6, 0.12), (0.0, 0.0, 0.02), 50, False),
    ("07_dive", "dive", 0, (0.75, -0.95, 0.55), (0.0, 0.0, 0.0), 50, False),
    ("08_head_closeup", "glide", 0, (0.16, -0.30, 0.10), (0.0, -0.14, 0.045), 50, False),
]


def args():
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    return a[0], a[1]


def look_at(obj, target):
    d = Vector(target) - obj.location
    obj.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()


def setup_scene():
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 32
    sc.cycles.use_denoising = True
    sc.render.resolution_x = 640
    sc.render.resolution_y = 640
    sc.render.film_transparent = False
    sc.view_settings.view_transform = "Standard"
    world = bpy.data.worlds.new("W")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.55, 0.6, 0.66, 1)
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.6
    sc.world = world
    for name, loc, energy, size in (("Key", (1.2, -1.0, 1.6), 150, 0.8),
                                    ("Rim", (-0.8, 1.4, 0.9), 40, 0.5),
                                    ("Fill", (-1.4, -1.2, 0.2), 40, 1.5)):
        ld = bpy.data.lights.new(name, "AREA")
        ld.energy = energy
        ld.size = size
        lo = bpy.data.objects.new(name, ld)
        lo.location = loc
        sc.collection.objects.link(lo)
        look_at(lo, (0, 0, 0))
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    cam.data.clip_start = 0.01
    sc.collection.objects.link(cam)
    sc.camera = cam
    return sc, cam


def main():
    glb, out = args()
    os.makedirs(out, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc, cam = setup_scene()
    bpy.ops.import_scene.gltf(filepath=os.path.abspath(glb))
    arm = next(o for o in sc.objects if o.type == "ARMATURE")
    arm.animation_data_create()
    for t in list(arm.animation_data.nla_tracks):
        arm.animation_data.nla_tracks.remove(t)
    actions = {a.name.split("_")[0].split(".")[0]: a for a in bpy.data.actions}
    for name, pose, frame, loc, target, lens, transparent in VIEWS:
        act = actions[pose]
        arm.animation_data.action = act
        if act.slots and arm.animation_data.action_slot is None:
            arm.animation_data.action_slot = act.slots[0]
        sc.frame_set(frame)
        cam.location = loc
        cam.data.lens = lens
        look_at(cam, target)
        sc.render.film_transparent = transparent
        sc.render.filepath = os.path.join(out, name + ".png")
        bpy.ops.render.render(write_still=True)
        print("rendered", name)


if __name__ == "__main__":
    main()
