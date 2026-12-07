shader_type spatial;
render_mode cull_back;
// The sea everywhere (home island, stations, Takbo, sailing). Looks only: waves roll and
// catch the light, with lighter crests; the surface itself stays flat for the game.
// Kept cheap for phones: three waves, and their slopes worked out directly (no extra samples).

uniform vec4 deep : source_color = vec4(0.13, 0.5, 0.72, 1.0);
uniform vec4 crest : source_color = vec4(0.36, 0.7, 0.88, 1.0);
uniform float roughness = 0.35;
uniform float specular = 0.2;
uniform float wave_scale = 1.0;   // bigger = longer waves
uniform float wave_speed = 1.0;
uniform float fade_distance = 140.0;  // far away the sea goes calm (no shimmer at the horizon)

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float calm = clamp(1.0 - length(world_pos - CAMERA_POSITION_WORLD) / fade_distance, 0.0, 1.0);
	float h = 0.0;
	vec2 slope = vec2(0.0);
	if (calm > 0.0) {
		float t = TIME * wave_speed;
		vec2 p = world_pos.xz / wave_scale;
		// h = 0.5 sin(a) + 0.45 sin(b) + 0.18 sin(c), with a, b, c straight lines across the sea
		float a = p.x * 0.31 + t * 1.1;
		float b = p.y * 0.23 + p.x * 0.12 - t * 0.85;
		float c = (p.x + p.y) * 0.75 + t * 1.9;
		h = 0.5 * sin(a) + 0.45 * sin(b) + 0.18 * sin(c);
		float ca = 0.5 * cos(a);
		float cb = 0.45 * cos(b);
		float cc = 0.18 * cos(c);
		slope = vec2(ca * 0.31 + cb * 0.12 + cc * 0.75, cb * 0.23 + cc * 0.75) / wave_scale;
	}
	vec3 n = normalize(vec3(-slope.x * 0.35 * calm, 1.0, -slope.y * 0.35 * calm));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ALBEDO = mix(deep.rgb, crest.rgb, smoothstep(0.7, 1.05, h) * calm * 0.55);
	ROUGHNESS = roughness;
	SPECULAR = specular;
}
