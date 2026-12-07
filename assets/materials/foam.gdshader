shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
// Foam where the sea meets the sand (the islands' "Foam" ring, tools/blender foam_ring).
// The vertex colour's alpha is how far out a point is: 0 at the sand, 1 at the outer edge.
// A soft white edge stays at the waterline, and a thin foam line rolls out and fades,
// over and over, a little out of step round the island so it looks like lapping waves.

uniform vec3 foam : source_color = vec3(1.0);
uniform float speed = 0.16;

varying float out_t;
varying vec3 world;

void vertex() {
	out_t = COLOR.a;
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float phase = sin(world.x * 0.19 + world.z * 0.13) * 0.25 + sin(world.x * 0.07 - world.z * 0.11) * 0.2;
	float wave = fract(TIME * speed + phase);
	float line = 1.0 - smoothstep(0.0, 0.07, abs(out_t - wave * 0.95));
	float edge = 1.0 - smoothstep(0.05, 0.3, out_t);
	ALBEDO = foam;
	ALPHA = clamp(edge * 0.8 + line * 0.75 * (1.0 - wave), 0.0, 1.0);
}
