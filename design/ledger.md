<!-- PROTOTYPE - NOT FOR PRODUCTION -->
# Decision ledger: bird flight slice 1

Light rigor: core loop and comfort only. Status is **proposed** until Luna ratifies after play. Every rule has a test; "lint" means `src/qa/comfort_lint.gd`, run on every bot scenario. Numbers live in each version's `data/<version>/flight_tuning.json` and `comfort_limits.json` (v1 frozen in `data/v1/`, v2 in `data/v2/`).

## Core loop
| ID | Decision | Why (source) | Test | Status |
|---|---|---|---|---|
| L1 | Arms are wings: spread to glide, tuck to dive, downstroke to flap | Embodiment is the project's focus; XR Tools glide uses arm span and downstroke flap detection | unit tests in `tests/test_wing_input.gd` | proposed |
| L2 | Two steering variants compared side by side: A arms bank, B head tilt | Grey-box workshop: 2 or 3 variants, Luna picks; Eagle Flight found head steering precise | Luna's pick after play | proposed |
| L3 | Energy trade: diving gains speed, climbing loses it, flap adds a little of both | This is what makes a swoop; it is how gliders and birds fly | scenarios `dive_swoop`, `flap_climb` | proposed |
| L4 | Below stall speed the nose drops gently by itself | Prevents hovering exploits and sudden drops | scenario `stall_recovery` | proposed |
| L5 | Course of 12 hand-placed rings, each testing one move | Craft rule: placement by intent, not randomness | scenario `course_autopilot` | proposed |
| L6 | v2: right trigger flies (towards the look direction and the bird's front, plus lift); left trigger removes forward air resistance (glide). No arm flapping | Playtest 1: flapping caused most of the queasiness, needs space, arms do not flap naturally | v2 scenarios `launch_rt`, `level_climb`, `glide_lt` | proposed |
| L7 | v2: arm spread is grip on the air: air brake and thrust strength; normal at half spread, full spread with no left trigger hovers | Playtest 1: outstretched arms feel great but did nothing intuitive | v2 scenario `hover`, unit tests | proposed |
| L8 | v2 steering: arms 50% (concave: small tilt, moderate turn), head 50% (free look cone, a major head move about 90% of max); a quick tilt adds a short decaying kick | Playtest 1: natural steering is a blend of A and B | v2 scenarios `steer_*`, unit tests | proposed |
| L9 | v2 energy: air resistance slows to a stop; level idle holds height; nose-down dives with gravity (1.5 g along the front); nose-up costs speed; turns and pull-ups carve speed round | Playtest 1: dive and climb too slow; a swoop should be the best way up | v2 scenarios `full_dive`, `power_dive`, `swoop_climb`, `full_climb` | proposed |
| L10 | Every build holds the current iteration plus the previous two, selectable in game; older versions frozen, their QA kept green | Luna's standing rule (2026-12-14): A/B testing and modular, non-load-bearing systems | `tests/test_versions.gd`; v1 QA unchanged | ratified |

## Comfort
| ID | Rule | Why (source) | Test | Status |
|---|---|---|---|---|
| C1 | The game never rolls or pitches the player's view; only yaw and travel | Artificial pitch and roll are strong sickness triggers; Eagle Flight: the player always controls the camera | lint C1 | proposed |
| C2 | Yaw rate at most 50°/s and yaw acceleration at most 100°/s² | Meta: rotation is a main discomfort cause; smooth, consistent turning | lint C2, unit test | proposed, numbers provisional |
| C3 | Speed changes capped at 7 m/s², and above 4 m/s² no more than a quarter of flight time | Meta: keep accelerations brief and infrequent; Eagle Flight: no instant boosts or stops | lint C3, unit test | proposed, numbers provisional |
| C4 | A crash fades to black before contact; no wall is ever flown through | Eagle Flight: quick fade to black on collision | lint C4, scenario `crash_respawn` | proposed |
| C5 | Vignette closes with turning and speed change, opens after 0.5 s | Meta and Eagle Flight: peripheral blinders in fast turns | lint C5 | proposed |
| C6 | Beak visible low in view as a fixed reference; black (Luna, playtest 1: helpful, less distracting, crow) | Eagle Flight added a beak as a nose reference | screenshot 01 | ratified |
| C7 | Holds 72 fps on Quest 2 | Meta: consistent frame rate; Quest 2 is the performance floor | OVR Metrics on device (not yet automated) | proposed |
| C8 | On a perch nothing moves until the player launches | Player stays in control of all motion | lint C8 | proposed |

## Assets
| ID | Decision | Why (source) | Test | Status |
|---|---|---|---|---|
| A1 | Assets are built by script from a spec (`data/asset_<id>.json`) in Blender, exported as glTF binary; the script is the source, no .blend is kept | Reproducible and reviewable: every proportion is a named number; glTF is Godot's recommended 3D format | `tools/asset.sh <id>` build stage | proposed |
| A2 | Crow at real size (0.46 m long, 0.90 m span, American crow), +Z front, 1 unit = 1 m. The player sees the human-scale world 3 to 4 times larger (start 3.5, a world-scale tunable), so being a crow in a human world is the core sensation; the wings extend past the arms rather than matching them | Anatomy from Cornell All About Birds; Godot model front is +Z; scale is Luna's call 2026-12-15 (head size and view, not arm span, as the reference) | asset lint anatomy checks, `tests/test_crow_asset.gd`; magnification A/B in the headset | proposed |
| A3 | Crow budget: at most 3,000 triangles, 1 material, 3 draw calls, 16 bones, no textures | Quest 2 is the floor; a player body should cost a sliver of the frame; art-style thread's interim rules (one material, vertex colours) | asset lint budgets, 7 planted defects | proposed |
| A4 | Look is art style A, faceted low-poly: flat shading and the style palette, applied as the last build step | Luna picked style A 2026-12-15 (provisional until a headset check); this crow method is an initial test, a different method for crows and people comes later | asset lint colour check, review renders | proposed |

## Overrides
| ID | Rule | Change | Why | Re-check |
|---|---|---|---|---|
| O1 | C3 (v2 only; v1 keeps its limits) | Cap 7.2 to 21 m/s2; brief share from 25% above 4 m/s2 to 75% above 10 m/s2 | Luna, 2026-12-14: faster dive and climb requested after playtest 1 reported minimal queasiness (mostly from flapping). Course run measures 11% of flight above 1 g | Queasiness score in playtest 2 |

## Playtest log
- 2026-12-14, playtest 1 (Luna, Quest 2, v1): flight already gives a clear, tangible sensation. Minimal queasiness, mostly from flapping. Wants A and B blended, trigger propulsion, arm spread as grip, much faster dive, faster climb, black beak. Led to v2.
