# This project: Bird Flight VR (grey-box slice 1)

Read this section first; the template text below it is the general framework.

- Engine Godot 4.7, GDScript, Mobile renderer, OpenXR. Dev headset Quest 2, release target Quest 3/3S.
- Luna is the director: high-level decisions and taste only. Never ask Luna to debug, paste errors or run commands. Run, test and fix things yourself, then hand over a runnable build, the QA report and specific feedback questions.
- Light rigor: the only design docs are `design/game-brief.md` and `design/ledger.md`. Do not add more documents before code.
- **Versions (Luna's standing rule, 2026-12-14):** every build holds the current iteration plus the previous two, selectable in game (Y next, B previous; desktop V). `data/versions.json` lists them; each version lives in `src/versions/<id>/` with its own `data/<id>/` tuning, comfort limits and QA scenarios, and implements `FlightController` (`src/versions/flight_controller.gd`). Older versions are frozen: never edit their files; their QA must stay green unchanged. A new iteration is a new folder plus a versions.json entry; drop the oldest when a fourth would appear (v1 retired 2026-12-15, tag `v1-final`; v2 and v3 retired 2026-12-19, tags `v2-final`, `v3-final`). Entries with the same `iteration` are variants (v6-0/a/b/c/d share `src/versions/v6/`). Versions swap instantly in mid-air whenever `adopt()` accepts the other one (v4, v5 and v6 do). `"hidden": true` takes an entry out of the menu and the pilot runs but keeps its files (v4-a, v4-b, v5-a, v5-b, v5-c). `"dial"` names the one tuning value the player steps with the right stick. v6 builds on v5's frozen classes and v5 on v4's, so those folders must stay while v6 exists. The view rolls and pitches with the bird at 50% in every version from v6 on (ledger O2, O3). Shared code (rig, course, comfort, QA) must stay version-agnostic.
- Tunables live only in `data/**/*.json`. Comfort rules C1-C8 in the ledger are enforced by `src/qa/comfort_lint.gd`; never loosen a limit or a test to make QA pass. Fix the code, or raise the limit with Luna and log it under Overrides.
- Anything Luna approves after play goes in the brief's Keep list with its pinned values and becomes a regression check.
- QA, one command (Windows): `powershell -ExecutionPolicy Bypass -File tools/qa.ps1` → `qa-out/report.md`, `qa-out/stages.txt`, `qa-out/shots/*.png` (check shots against `design/qa-shots-checklist.md`). Exit codes are not trusted; the script checks fresh result files. The report has one section per version.
- Build: `tools/build.ps1` → `builds/windows/BirdFlight.exe` (PC VR via Link/Air Link) and `builds/quest/BirdFlight.apk`.
- Desktop look without a headset: `godot --path . --xr-mode off`. V next version, R respawn. A/D arm roll, W/S head pitch, Q/E head yaw, Space thrust, Shift air brake, 1/2/3 arm width. v5 and v6 add up/down arrows controller tilt, left/right arrows arm sweep, Z/X head tilt, [ and ] dial. v6: comma and full stop view pitch. All: F1 instruments, C recentre (headset: left / right stick click).
- QA for the current version goes through the real pose reading with simulated bodies (`src/qa/pose_puppet.gd`) and is measured against `data/<id>/control_spec.json` by `src/qa/control_harness.gd`; planted defects (`src/qa/canaries/`) must stay caught. Never feed the current version ready-made intents in QA.
- Controllers always receive poses in body space (`src/player/body_frame.gd`: -Z = the way the player faces). Never read tracking space as forward.
- Every kind of flight information is listed in `data/hud_catalogue.json`; add an entry before adding a readout.
- Play sessions are logged to `user://sessions/` (PC and Quest). `tools/pull-sessions.ps1 -Scan` collects them into `sessions/` (gitignored, Luna's motion data: never commit) and writes `sessions/scan.md`, which the QA report includes.
- Deploy to the Quest: `Play-on-Quest.bat` (rebuilds if stale, installs over USB, launches). PC VR: `Play-on-PC-VR.bat`.

# Claude Code Game Studios -- Game Studio Agent Architecture

Indie game development managed through 49 coordinated Claude Code subagents.
Each agent owns a specific domain, enforcing separation of concerns and quality.

## Technology Stack

- **Engine**: [CHOOSE: Web / Godot 4 / Unity / Unreal Engine 5]
- **Language**: [CHOOSE: TypeScript / GDScript / C# / C++ / Blueprint]
- **Version Control**: Git with trunk-based development
- **Build System**: [SPECIFY after choosing engine]
- **Asset Pipeline**: [SPECIFY after choosing engine]

> **Note**: Engine-specialist agents exist for Godot, Unity, and Unreal with
> dedicated sub-specialists. Use the set matching your engine.

## Project Structure

@.claude/docs/directory-structure.md

## Engine Version Reference

<!-- ENGINE-REFERENCE-IMPORT: the line under this comment is engine-specific,
     and there is none until an engine is set. /setup-engine, the grow's record
     step and /project-settings (engine.name) write
     @docs/engine-reference/<engine>/VERSION.md here for the chosen engine. Skills
     that need the pinned version read that file on demand either way. -->


## Technical Preferences

`project.yaml` at the repo root is the primary config store — engine, specialists,
naming, platform, performance, modes. Skills resolve it via `resolve_config`
(see `.claude/docs/config-resolution.md`).

`.claude/docs/technical-preferences.md` is the **legacy fallback**, read on demand
when a key is absent from `project.yaml`. It is not imported here: before
`/setup-engine` runs it is almost entirely `[TO BE CONFIGURED]` placeholders, and
after it runs `project.yaml` holds the real values.

## Coordination Rules

@.claude/docs/coordination-rules.md

## Collaboration Protocol

**User-driven collaboration, not autonomous execution.**
Every task follows: **Question -> Options -> Decision -> Draft -> Approval**

- Agents MUST ask "May I write this to [filepath]?" before using Write/Edit tools
  (exempt: `active.md` appends, agent memory, a subagent's new file at the path
  its orchestrating skill named; see `.claude/rules/agent-memory.md`)
- Agents MUST show drafts or summaries before requesting approval
- Multi-file changes require explicit approval for the full changeset
- No commits without user instruction
- A skipped or dismissed question is not an answer: act on nothing, re-ask in
  plain text and wait
- Started outside this file's folder? Warn first: hooks, deny rules and the
  ask-first mode load only when Claude Code starts here

See `docs/COLLABORATIVE-DESIGN-PRINCIPLE.md` for full protocol and examples.

> **First session?** Say "make me a game" (`/prototype`), or run `/start` to begin
> the guided onboarding flow.

## Coding Standards

@.claude/docs/coding-standards.md

## Context Management

Read `.claude/docs/context-management.md` on demand — it is a reference, not
session context. Two of its conventions are load-bearing and cited by name
elsewhere in the repo, so they are restated here rather than lost:

- **`production/session-state/active.md` is the session checkpoint.** The file is
  the memory, not the conversation. Read it first after any compaction, crash, or
  `/clear`.
- **Helpers in `.claude/scripts/` emit observations, never verdicts.** A script
  that scores or judges will eventually contradict a mode or override it cannot
  see. (Cited by `artifact-check.sh` and `adr-dep-graph.sh`.)
