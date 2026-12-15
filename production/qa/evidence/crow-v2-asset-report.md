# Asset report: crow

- build: PASS
- validator: PASS
- lint: PASS
- lint_tests: PASS
- renders: PASS

# Asset lint: crow

**PASS** · assets/characters/crow/crow.glb · 187 KB

| Check | Result | Value | Limit |
|---|---|---|---|
| triangles | pass | 1028 | 3000 |
| materials | pass | 1 | 1 |
| draw_calls | pass | 3 | 3 |
| bones | pass | 12 | 16 |
| textures | pass | 0 | 0 |
| influences_per_vertex | pass | 4 | 4 |
| weights_normalised | pass | 0 | 0 |
| degenerate_triangles | pass | 0 | 0 |
| mesh_node_identity:Crow_Beak | pass | identity | identity |
| mesh_node_identity:Crow_Body | pass | identity | identity |
| mesh_node_identity:Crow_Head | pass | identity | identity |
| length_m | pass | 0.46 | [0.4, 0.53] |
| wingspan_m | pass | 0.902 | [0.85, 1.0] |
| beak_length_m | pass | 0.05 | [0.04, 0.065] |
| faces_plus_z | pass | beak is frontmost | beak tip is the +Z extreme |
| tail_length_m | pass | 0.175 | [0.14, 0.2] |
| primary_fingers_per_wing | pass | 5 | [5, 6] |
| vertex_colours | pass | 0 primitives without COLOR_0 | 0 |
| near_black | pass | 0.11% of surface light | at most 1% (the eyes) |
| animation:glide | pass | present | present |
| animation:dive | pass | present | present |
| animation:flap | pass | present | present |
| loop_seamless:flap | pass | 0.0 | 0.001 |
| animation:perch | pass | present | present |

3D review page: qa-out/assets/crow/review.html
Shots: qa-out/assets/crow/shots/ (check against design/qa-shots-checklist.md, Crow section)
