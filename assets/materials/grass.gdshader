shader_type spatial;
render_mode cull_disabled, shadows_disabled;
// Grass and wild flowers (GrassField). Each MultiMesh instance is a clump; its custom data
// is the ground's colour under it (rgb) and a height scale (a). UV.y goes 0 at the root to
// 1 at the tip; UV.x is 1 on flower petals (they take the instance colour).
// The root takes the ground's own colour, so the field and the ground under it read as
// one carpet; the tips turn a sunlit yellow-green, in broad patches, and glow when the
// camera looks towards the sun through them. Far from the camera the clumps sink away.

uniform bool flower = false;
uniform vec3 stem : source_color = vec3(0.34, 0.58, 0.20);
uniform vec3 tip_sun : source_color = vec3(0.86, 0.93, 0.42);   // sunlit tips
uniform vec3 tip_cool : source_color = vec3(0.50, 0.78, 0.30);  // tips in the greener patches
uniform float sway = 0.12;
uniform float fade_start = 16.0;
uniform float fade_end = 24.0;
uniform float toon_roughness = 0.3;

const vec3 WIND = vec3(0.8, 0.0, 0.6);

varying float tip;
varying vec3 tint;
varying float petal;
varying float patch;

vec3 srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void vertex() {
	tip = UV.y;
	petal = UV.x;
	tint = INSTANCE_CUSTOM.rgb;
	vec3 world = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float far = length(world - CAMERA_POSITION_WORLD);
	float keep = 1.0 - smoothstep(fade_start, fade_end, far);
	VERTEX.y *= INSTANCE_CUSTOM.a * keep;
	VERTEX *= step(0.04, keep);  // fully sunk: collapse to a point, no flat slivers on the ground
	patch = 0.5 + 0.25 * sin(world.x * 0.09 + 1.3) + 0.25 * sin(world.z * 0.07 - world.x * 0.03);
	float phase = world.x * 0.37 + world.z * 0.23;
	float gust = 0.55 + 0.45 * sin(TIME * 0.5 - world.x * 0.05 - world.z * 0.04);  // gusts roll across
	vec3 dir = normalize(transpose(mat3(MODEL_MATRIX)) * WIND);
	float bend = tip * tip;
	VERTEX += dir * sway * bend * gust * (0.7 + 0.3 * sin(TIME * 1.7 + phase));
	VERTEX.y -= sway * 0.4 * bend * gust;
}

void fragment() {
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);  // lit like the ground
	vec3 ground = srgb_to_linear(tint);
	if (flower) {
		ALBEDO = petal > 0.5 ? ground : srgb_to_linear(stem) * mix(0.75, 1.0, tip);
	} else {
		vec3 top = srgb_to_linear(mix(tip_cool, tip_sun, patch));
		ALBEDO = mix(ground, top, smoothstep(0.15, 1.0, tip) * 0.85);
	}
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

void light() {
	float band = smoothstep(-toon_roughness, toon_roughness, dot(NORMAL, LIGHT));
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * band / PI;
	// Looking towards the sun, the light shines through the tips.
	float through = pow(max(dot(-VIEW, LIGHT), 0.0), 3.0) * tip * (1.0 - petal);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * through * 0.45 / PI;
}
