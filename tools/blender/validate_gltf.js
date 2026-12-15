// Khronos glTF-Validator on a .glb: prints a JSON summary, exits 1 on any error.
// Needs: npm install gltf-validator (tools/asset.sh does this into .tools/).
const path = require("path");
const fs = require("fs");
const v = require(process.env.GLTF_VALIDATOR || "gltf-validator");
v.validateBytes(new Uint8Array(fs.readFileSync(process.argv[2]))).then((r) => {
  const s = { errors: r.issues.numErrors, warnings: r.issues.numWarnings,
    messages: r.issues.messages.map((m) => `${m.severity === 0 ? "ERROR" : "warn"} ${m.code} ${m.pointer || ""}`) };
  fs.writeFileSync(process.argv[3], JSON.stringify(s, null, 1));
  console.log(`glTF-Validator: ${s.errors} errors, ${s.warnings} warnings`);
  process.exit(s.errors ? 1 : 0);
});
