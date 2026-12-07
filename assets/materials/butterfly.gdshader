shader_type spatial;
render_mode cull_disabled, unshaded, shadows_disabled;
// A butterfly for AmbientLife: two wing triangles (x < 0 and x > 0) that flap; each
// particle flaps a little out of step. Colour comes from the particle (COLOR).

void vertex() {
	float flap = sin(TIME * 15.0 + float(INSTANCE_ID) * 1.7);
	VERTEX.y += abs(VERTEX.x) * flap * 0.9;
	VERTEX.x *= 0.6 + 0.4 * abs(cos(TIME * 15.0 + float(INSTANCE_ID) * 1.7));
}

void fragment() {
	ALBEDO = COLOR.rgb;
}
