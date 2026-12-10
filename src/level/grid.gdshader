// PROTOTYPE - NOT FOR PRODUCTION
// Grey-box ground: a world-space grid so speed and height read clearly (optic flow is intentional and measured).
shader_type spatial;
render_mode unshaded;

uniform vec3 base_a : source_color = vec3(0.36, 0.40, 0.36);
uniform vec3 base_b : source_color = vec3(0.30, 0.34, 0.30);
uniform vec3 line_col : source_color = vec3(0.55, 0.60, 0.55);
uniform float cell = 20.0;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz / cell;
	vec2 g = floor(p);
	float checker = mod(g.x + g.y, 2.0);
	vec3 col = mix(base_a, base_b, checker);
	vec2 f = abs(fract(p) - 0.5);
	float edge = 1.0 - smoothstep(0.47, 0.5, max(f.x, f.y));
	col = mix(line_col, col, edge);
	// fade the far grid into haze to reduce shimmer
	float d = length(world_pos - CAMERA_POSITION_WORLD);
	col = mix(col, vec3(0.62, 0.70, 0.78), clamp((d - 300.0) / 900.0, 0.0, 0.8));
	ALBEDO = col;
}
