shader_type sky;
// The painted day sky every scene shares (assets/materials/day_environment.tres): a deep
// blue overhead fading to a pale horizon, a soft sun, and puffy low-poly-style clouds made
// from noise (no textures). The clouds stand still, so the sky never has to be redrawn into
// a reflection map; the horizon colour is the haze colour, so far land melts into it.

uniform vec3 top : source_color = vec3(0.20, 0.47, 0.84);
uniform vec3 middle : source_color = vec3(0.42, 0.68, 0.93);
uniform vec3 horizon : source_color = vec3(0.66, 0.83, 0.96);
uniform vec3 cloud_light : source_color = vec3(1.0, 0.99, 0.96);
uniform vec3 cloud_shade : source_color = vec3(0.70, 0.79, 0.92);
uniform float cloud_cover : hint_range(0.0, 1.0) = 0.5;  // higher = fewer clouds
uniform float cloud_scale = 0.8;
uniform vec3 sun_colour : source_color = vec3(1.0, 0.93, 0.78);
uniform vec3 sun_haze : source_color = vec3(1.0, 0.86, 0.62);  // the warm sky round the sun

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * noise(p);
		p = p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}

void sky() {
	vec3 d = EYEDIR;
	float h = d.y;
	vec3 col = mix(horizon, middle, smoothstep(0.0, 0.16, h));
	col = mix(col, top, smoothstep(0.16, 0.75, h));
	if (h < 0.0) {
		col = horizon;
	}
	float s = max(dot(d, LIGHT0_DIRECTION), 0.0);
	col = mix(col, sun_haze, pow(s, 5.0) * 0.55 * (1.0 - smoothstep(0.0, 0.6, h)));
	col += sun_colour * pow(s, 40.0) * 0.35;
	col += sun_colour * smoothstep(0.9990, 0.9995, s) * 1.6;  // the sun's disc (bright enough to glow)
	if (h > 0.01) {
		vec2 uv = d.xz / (h + 0.15) * cloud_scale;
		float n = fbm(uv);
		float body = smoothstep(cloud_cover, cloud_cover + 0.035, n);
		// Lit on top, a cool shade on the underside: the shade follows how thin the cloud is.
		float thick = smoothstep(cloud_cover, cloud_cover + 0.28, n);
		vec3 c = mix(cloud_shade, cloud_light, thick);
		c = mix(c, sun_haze * 1.15, pow(s, 6.0) * 0.6 * (1.0 - thick * 0.5));  // lit edges near the sun
		body *= smoothstep(0.01, 0.14, h);  // clouds thin out towards the horizon
		col = mix(col, c, body * 0.96);
	}
	COLOR = col;
}
