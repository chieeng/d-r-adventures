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
	// Small ripples everywhere (also far out), so the sun breaks into a glittering path.
	vec2 rp = world_pos.xz * 0.9;
	vec2 ripple = vec2(sin(rp.x * 1.7 + TIME * 1.3 + sin(rp.y * 0.9)), sin(rp.y * 1.9 - TIME * 1.1 + sin(rp.x * 0.7))) * 0.08;
	vec3 n = normalize(vec3(-slope.x * 0.35 * calm + ripple.x, 1.0, -slope.y * 0.35 * calm + ripple.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ALBEDO = mix(deep.rgb, crest.rgb, smoothstep(0.7, 1.05, h) * calm * 0.55);
	ROUGHNESS = roughness;
	SPECULAR = specular;
	// Sun glints: small bright dots that twinkle on the near sea (none far away).
	vec2 cell = floor(world_pos.xz * 1.4);
	float seed = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
	vec2 inside = fract(world_pos.xz * 1.4) - 0.5;
	float dot_shape = 1.0 - smoothstep(0.05, 0.13, length(inside));
	float twinkle = smoothstep(0.75, 1.0, sin(TIME * 2.6 + seed * 40.0));
	EMISSION = vec3(1.0, 0.97, 0.88) * dot_shape * twinkle * step(0.9, seed) * calm * 1.1;
}

void light() {
	DIFFUSE_LIGHT += max(dot(NORMAL, LIGHT), 0.0) * ATTENUATION * LIGHT_COLOR / PI;
	vec3 half_way = normalize(LIGHT + VIEW);
	float glitter = pow(max(dot(NORMAL, half_way), 0.0), 220.0) * 4.0;
	float sheen = pow(max(dot(NORMAL, half_way), 0.0), 24.0) * 0.12;
	SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * (glitter + sheen);
}
