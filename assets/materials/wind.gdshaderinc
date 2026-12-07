// Wind for plants, flags and sails (WindSway sets these per model). Looks only: nothing
// here moves where things are for the game. Colours work like vertex_colour.tres: the
// vertex colour (sRGB) times `albedo`; a mesh without vertex colours just uses `albedo`.

uniform vec4 albedo : source_color = vec4(1.0);
uniform float roughness = 1.0;
uniform float specular = 0.3;
uniform bool use_vertex_colour = true;
// The lever: how far along `lever_axis` (model space) a vertex is, from `lever_start`
// over `lever_length`, raised to `lever_power`. 0 = stays put (the trunk's foot), 1 = moves most.
uniform vec3 lever_axis = vec3(0.0, 1.0, 0.0);
uniform float lever_start = 0.0;
uniform float lever_length = 3.0;
uniform float lever_power = 2.0;
uniform float sway = 0.15;     // metres at the top: the slow lean with the wind
uniform float flutter = 0.04;  // metres at the top: the quick shake of leaves and cloth
uniform float speed = 1.2;
// When not zero, the push goes this way (model space), e.g. a sail's belly; else downwind.
uniform vec3 push_axis = vec3(0.0);
// Closer to the camera than this, the model thins out (dithered), so leaves never fill the
// screen when the camera passes through a palm's crown.
uniform float near_fade = 4.0;

const vec3 WIND = vec3(0.8, 0.0, 0.6);  // the sea breeze, the same in every scene

vec3 srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void vertex() {
	float l = clamp((dot(VERTEX, lever_axis) - lever_start) / lever_length, 0.0, 1.0);
	l = pow(l, lever_power);
	vec3 at = NODE_POSITION_WORLD;
	float phase = at.x * 0.37 + at.z * 0.23;          // neighbours do not move in step
	float gust = 0.6 + 0.4 * sin(TIME * 0.31 + phase * 0.2);
	vec3 dir = length(push_axis) > 0.0 ? normalize(push_axis)
		: normalize(transpose(mat3(MODEL_MATRIX)) * WIND);
	float lean = 0.55 + 0.45 * sin(TIME * speed + phase);
	VERTEX += dir * (sway * l * lean * gust);
	float shake = sin(TIME * speed * 5.3 + VERTEX.x * 3.7 + VERTEX.z * 2.9 + phase);
	VERTEX += (dir * 0.6 + vec3(0.0, 0.8, 0.0)) * (flutter * l * shake * gust);
}

void fragment() {
	float keep = clamp((length(VERTEX) - near_fade * 0.5) / (near_fade * 0.5), 0.0, 1.0);
	vec2 cell = mod(floor(FRAGCOORD.xy), 4.0);
	float bayer = mod(cell.x * 4.0 + cell.y * 9.0 + cell.x * cell.y * 3.0, 16.0) / 16.0;
	if (keep < 1.0 && keep <= bayer) {
		discard;
	}
	ALBEDO = albedo.rgb * (use_vertex_colour ? srgb_to_linear(COLOR.rgb) : vec3(1.0));
	ROUGHNESS = roughness;
	SPECULAR = specular;
}

// The game's soft cartoon shading (as Toon / vertex_colour.tres): a soft step between light
// and shade, the shade left to the sky's cool ambient light, and a thin bright rim.
uniform float toon_roughness = 0.3;
uniform float rim = 0.25;
uniform float rim_tint = 0.6;

void light() {
	float n_dot_l = dot(NORMAL, LIGHT);
	float band = smoothstep(-toon_roughness, max(toon_roughness, 0.01), n_dot_l);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * band / PI;
	float n_dot_v = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float edge = pow(max(1e-4, 1.0 - n_dot_v), max(0.0, (1.0 - toon_roughness) * 16.0));
	DIFFUSE_LIGHT += edge * rim * mix(vec3(1.0), ALBEDO, rim_tint) * LIGHT_COLOR * ATTENUATION / PI;
}
