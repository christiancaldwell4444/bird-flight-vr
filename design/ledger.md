<!-- PROTOTYPE - NOT FOR PRODUCTION -->
# Decision ledger: bird flight slice 1

Light rigor: core loop and comfort only. Status is **proposed** until Luna ratifies after play. Every rule has a test; "lint" means `src/qa/comfort_lint.gd`, run on every bot scenario. Numbers live in `data/flight_tuning.json` and `data/comfort_limits.json`.

## Core loop
| ID | Decision | Why (source) | Test | Status |
|---|---|---|---|---|
| L1 | Arms are wings: spread to glide, tuck to dive, downstroke to flap | Embodiment is the project's focus; XR Tools glide uses arm span and downstroke flap detection | unit tests in `tests/test_wing_input.gd` | proposed |
| L2 | Two steering variants compared side by side: A arms bank, B head tilt | Grey-box workshop: 2 or 3 variants, Luna picks; Eagle Flight found head steering precise | Luna's pick after play | proposed |
| L3 | Energy trade: diving gains speed, climbing loses it, flap adds a little of both | This is what makes a swoop; it is how gliders and birds fly | scenarios `dive_swoop`, `flap_climb` | proposed |
| L4 | Below stall speed the nose drops gently by itself | Prevents hovering exploits and sudden drops | scenario `stall_recovery` | proposed |
| L5 | Course of 12 hand-placed rings, each testing one move | Craft rule: placement by intent, not randomness | scenario `course_autopilot` | proposed |

## Comfort
| ID | Rule | Why (source) | Test | Status |
|---|---|---|---|---|
| C1 | The game never rolls or pitches the player's view; only yaw and travel | Artificial pitch and roll are strong sickness triggers; Eagle Flight: the player always controls the camera | lint C1 | proposed |
| C2 | Yaw rate at most 50°/s and yaw acceleration at most 100°/s² | Meta: rotation is a main discomfort cause; smooth, consistent turning | lint C2, unit test | proposed, numbers provisional |
| C3 | Speed changes capped at 7 m/s², and above 4 m/s² no more than a quarter of flight time | Meta: keep accelerations brief and infrequent; Eagle Flight: no instant boosts or stops | lint C3, unit test | proposed, numbers provisional |
| C4 | A crash fades to black before contact; no wall is ever flown through | Eagle Flight: quick fade to black on collision | lint C4, scenario `crash_respawn` | proposed |
| C5 | Vignette closes with turning and speed change, opens after 0.5 s | Meta and Eagle Flight: peripheral blinders in fast turns | lint C5 | proposed |
| C6 | Beak visible low in view as a fixed reference | Eagle Flight added a beak as a nose reference | screenshot 01 | proposed |
| C7 | Holds 72 fps on Quest 2 | Meta: consistent frame rate; Quest 2 is the performance floor | OVR Metrics on device (not yet automated) | proposed |
| C8 | On a perch nothing moves until the player launches | Player stays in control of all motion | lint C8 | proposed |

## Overrides
None yet.
