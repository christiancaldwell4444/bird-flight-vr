"""Planted-defect tests for asset_lint.py: each builds a crow with one known defect
and expects exactly that check to fail, plus a clean build that must pass.
A lint that cannot catch these is not trusted.

    python tools/blender/test_asset_lint.py      (bpy module installed; about 15 s)
"""
import copy
import json
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
SPEC = os.path.join(ROOT, "data", "asset_crow.json")


def drop_finger(s):
    s["wing"]["fingers"].pop()


def long_fingers(s):
    for f in s["wing"]["fingers"]:
        f[3] *= 1.8


def long_beak(s):
    s["beak"]["rings"][-1][0] = -0.24


def white_feathers(s):
    s["look"]["palette_srgb"]["feather"] = [0.9, 0.9, 0.9]


def no_perch(s):
    del s["poses"]["perch"]


def broken_loop(s):
    s["poses"]["flap"]["frames"][-1][1]["upperarm"] = [0, 10, 0]


CASES = [
    ("clean", None, None),
    ("drop_finger", drop_finger, "primary_fingers_per_wing"),
    ("long_fingers", long_fingers, "wingspan_m"),
    ("long_beak", long_beak, "beak_length_m"),
    ("white_feathers", white_feathers, "near_black"),
    ("no_perch", no_perch, "animation:perch"),
    ("broken_loop", broken_loop, "loop_seamless:flap"),
]


def main():
    with open(SPEC, encoding="utf-8") as f:
        base = json.load(f)
    failures = []
    tmp = tempfile.mkdtemp()
    for name, mutate, expect in CASES:
        spec = copy.deepcopy(base)
        if mutate:
            mutate(spec)
        sp = os.path.join(tmp, name + ".json")
        glb = os.path.join(tmp, name + ".glb")
        with open(sp, "w") as f:
            json.dump(spec, f)
        subprocess.run([sys.executable, os.path.join(HERE, "build_crow.py"), "--spec", sp, "--out", glb],
                       check=True, capture_output=True)
        out = os.path.join(tmp, name)
        subprocess.run([sys.executable, os.path.join(HERE, "asset_lint.py"), SPEC, glb, "--out", out],
                       capture_output=True)
        with open(os.path.join(out, "lint.json")) as f:
            failed = sorted(c["id"] for c in json.load(f)["checks"] if not c["pass"])
        want = [expect] if expect else []
        ok = failed == want
        print("%-15s %s  failed=%s" % (name, "ok " if ok else "BAD", failed))
        if not ok:
            failures.append(name)
    print("planted defects: %d of %d caught exactly" % (len(CASES) - len(failures), len(CASES)))
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
