"""Write a self-contained 3D review page (turntable, poses, first-person view, lint table) for one asset.

    python tools/blender/review_page.py data/asset_crow.json model.glb lint.json out.html
"""
import base64
import json
import os
import sys

spec_path, glb, lint_path, out = sys.argv[1:5]
spec = json.load(open(spec_path, encoding="utf-8"))
lint = json.load(open(lint_path, encoding="utf-8"))
tpl = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "review_page.html"), encoding="utf-8").read()
title = "%s v%s" % (spec["id"].capitalize(), spec["version"])
page = (tpl.replace("__TITLE__", title)
        .replace("__SUBTITLE__", "Grey-box body for review. Final colours and shading come from the art style.")
        .replace("__ID__", spec["id"])
        .replace("__LINT__", json.dumps(lint).replace("</", "<\\/"))
        .replace("__GLB_B64__", base64.b64encode(open(glb, "rb").read()).decode()))
open(out, "w", encoding="utf-8").write(page)
print("review page:", out)
