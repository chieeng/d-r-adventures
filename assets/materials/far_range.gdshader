shader_type spatial;
render_mode unshaded, fog_disabled, cull_back;
// The far hills and mountains (far_range.glb): not lit and not fogged by the engine; the haze
// is painted here so the ranges stay soft blue-green instead of turning white in the fog.
// Faces turned to the sun are a little lighter, so their shapes still read.

uniform vec3 haze : source_color = vec3(0.62, 0.78, 0.90);
uniform float near_haze = 0.52;   // haze on the nearer hills (205 m)
uniform float far_haze = 0.72;    // haze on the mountains behind (300 m)
uniform vec3 sun_dir = vec3(0.6, 0.5, 0.2);

varying float dist;
varying vec3 world_normal;

vec3 srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	dist = length(world.xz);
	world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	float lit = 0.82 + 0.28 * max(dot(world_normal, normalize(sun_dir)), 0.0);
	float h = mix(near_haze, far_haze, smoothstep(240.0, 320.0, dist));
	vec3 base = COLOR.rgb * lit;
	ALBEDO = mix(base, srgb_to_linear(haze), h);
}
