shader_type spatial;
render_mode cull_disabled;
// Ponds, tide pools and streams on the islands (the models' "Water" meshes): the painted
// vertex colours as before, plus slow ripples of light that drift across the water so it
// no longer looks like a still sheet. Only the blue-green water moves: the lily pads and
// bank stones that share the mesh keep their colours (their blue is not above their red).
// Shaded like assets/materials/vertex_colour.tres. No textures; a few sines a pixel.

uniform float ripple_scale = 1.0;   // bigger = wider ripples
uniform float ripple_speed = 1.0;
uniform float ripple_light = 0.16;  // how bright the ripples' crests are
uniform vec3 sky : source_color = vec3(0.76, 0.86, 0.86);

varying vec3 world_at;

void vertex() {
	world_at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float water = smoothstep(0.02, 0.1, COLOR.b - COLOR.r);
	vec2 p = world_at.xz / ripple_scale;
	float t = TIME * ripple_speed;
	float a = sin(p.x * 2.1 + sin(p.y * 1.3 + t * 0.7) + t * 0.9);
	float b = sin(p.y * 2.4 - t * 0.6 + sin(p.x * 1.1 - t * 0.4));
	float crest = smoothstep(0.45, 0.95, a * b);
	float swell = 0.5 + 0.5 * sin(p.x * 0.6 + p.y * 0.45 + t * 0.5);
	vec3 base = COLOR.rgb;  // already linear here: the models' material turns the painted sRGB colours
	base *= 1.0 + water * (swell - 0.5) * 0.12;
	ALBEDO = mix(base, sky, water * crest * ripple_light);
	ROUGHNESS = 0.3;
	SPECULAR = 0.0;
}

void light() {
	float n_dot_l = dot(NORMAL, LIGHT);
	float band = smoothstep(-0.3, 0.3, n_dot_l);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * band / PI;
}
