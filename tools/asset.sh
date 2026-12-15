#!/usr/bin/env bash
# One command for a 3D asset: build from spec -> glTF-Validator -> lint -> renders.
#   tools/asset.sh crow            build, check and render the crow
#   tools/asset.sh crow --test     also run the planted-defect tests of the lint
# Runs anywhere Python 3.11+ and Node exist (the cloud container included):
# Blender comes from the pip "bpy" module in .tools/bpy, so no Blender install
# is needed. Outputs: the .glb named in data/asset_<id>.json, and
# qa-out/assets/<id>/ (report.md, lint.json, validator.json, shots/*.png, review.html).
set -uo pipefail
ID="${1:?asset id, e.g. crow}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOOLS="$ROOT/.tools"
PY="$TOOLS/bpy/bin/python"
SPEC="$ROOT/data/asset_$ID.json"
OUT="$ROOT/qa-out/assets/$ID"
BPY_VERSION="5.3.1"

if [ ! -x "$PY" ]; then
  echo "== Installing Blender as a Python module (bpy $BPY_VERSION, one time)"
  python3 -m venv "$TOOLS/bpy" && "$PY" -m pip install -q "bpy==$BPY_VERSION" pillow || exit 1
fi
if [ ! -d "$TOOLS/node_modules/gltf-validator" ]; then
  (cd "$TOOLS" && npm install -s --no-save --prefix "$TOOLS" gltf-validator >/dev/null) || echo "   (glTF-Validator unavailable)"
fi
rm -rf "$OUT"; mkdir -p "$OUT/shots"; STAMP="$OUT/.start"; touch "$STAMP"; sleep 1
GLB="$ROOT/$("$PY" -c "import json,sys;print(json.load(open(sys.argv[1]))['output'])" "$SPEC")"
declare -A STAGE

echo "== Build"
"$PY" "$ROOT/tools/blender/build_$ID.py" --spec "$SPEC" --out "$GLB" > "$OUT/build.log" 2>&1
[ -f "$GLB" ] && [ "$GLB" -nt "$STAMP" ] && STAGE[build]=PASS || STAGE[build]=FAIL

echo "== glTF-Validator"
[ "${STAGE[build]}" = PASS ] || { echo "   build failed, see $OUT/build.log"; }
GLTF_VALIDATOR="$TOOLS/node_modules/gltf-validator" node "$ROOT/tools/blender/validate_gltf.js" "$GLB" "$OUT/validator.json" \
  && STAGE[validator]=PASS || STAGE[validator]=FAIL

echo "== Lint"
"$PY" "$ROOT/tools/blender/asset_lint.py" "$SPEC" "$GLB" --out "$OUT" > /dev/null
[ "$OUT/lint.json" -nt "$STAMP" ] && "$PY" -c "import json,sys;sys.exit(0 if json.load(open(sys.argv[1]))['pass'] else 1)" "$OUT/lint.json" \
  && STAGE[lint]=PASS || STAGE[lint]=FAIL

if [ "${2:-}" = "--test" ]; then
  echo "== Lint planted-defect tests"
  "$PY" "$ROOT/tools/blender/test_asset_lint.py" > "$OUT/lint_tests.log" 2>&1 && STAGE[lint_tests]=PASS || STAGE[lint_tests]=FAIL
fi

echo "== Renders"
"$PY" "$ROOT/tools/blender/render_previews.py" "$GLB" "$OUT/shots" > "$OUT/render.log" 2>&1
"$PY" "$ROOT/tools/blender/contact_sheet.py" "$OUT/shots" >> "$OUT/render.log" 2>&1
N=$(find "$OUT/shots" -name '*.png' -newer "$STAMP" | wc -l)
[ "$N" -ge 9 ] && STAGE[renders]=PASS || STAGE[renders]=FAIL

"$PY" "$ROOT/tools/blender/review_page.py" "$SPEC" "$GLB" "$OUT/lint.json" "$OUT/review.html" >> "$OUT/render.log" 2>&1

{
  echo "# Asset report: $ID"; echo
  for k in build validator lint lint_tests renders; do [ -n "${STAGE[$k]:-}" ] && echo "- $k: ${STAGE[$k]}"; done
  echo; cat "$OUT/lint.md" 2>/dev/null
  echo; echo "3D review page: qa-out/assets/$ID/review.html"
  echo "Shots: qa-out/assets/$ID/shots/ (check against design/qa-shots-checklist.md, Crow section)"
} > "$OUT/report.md"
echo "== Summary"; grep '^- ' "$OUT/report.md"
grep -q FAIL "$OUT/report.md" && exit 1 || exit 0
