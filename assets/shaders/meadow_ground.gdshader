shader_type spatial;

// Natural meadow ground: tiled grass with organic dirt patches and a worn
// winding dirt trail running from the launch pad across the field.

uniform sampler2D grass_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float tile_scale = 0.30;
uniform float dirt_trail_strength = 1.0;

varying vec3 world_pos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * noise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return v;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 w = world_pos.xz;
	vec2 uv = w * tile_scale;

	// Two grass layers at different scales hide repetition and add depth.
	vec3 grass_a = texture(grass_tex, uv).rgb;
	vec3 grass_b = texture(grass_tex, uv * 0.31 + vec2(0.37, 0.61)).rgb;
	float macro = fbm(w * 0.040 + vec2(4.3, 2.1));
	vec3 grass = mix(grass_a, grass_b * vec3(0.88, 0.95, 0.83), smoothstep(0.32, 0.72, macro));
	grass *= 0.80 + 0.40 * fbm(w * 0.16);

	// Winding dirt trail heading from the launch pad toward the shed.
	float trail_center = sin(w.y * 0.065) * 2.4 + sin(w.y * 0.15 + 0.7) * 0.6;
	float trail_width = 2.1 + 0.5 * fbm(w * 0.35);
	float trail = smoothstep(trail_width + 1.1, trail_width * 0.35, abs(w.x - trail_center));
	trail *= smoothstep(-38.0, -27.0, w.y) * smoothstep(38.0, 32.0, w.y);

	// Irregular bare-dirt patches scattered across the meadow.
	float patch = smoothstep(0.63, 0.80, fbm(w * 0.050 + vec2(11.0, 5.0)));
	// Small worn area around the launch pad.
	float pad_dirt = smoothstep(5.2, 2.2, distance(w, vec2(0.0, 26.0))) * 0.55;

	float dirt_mask = clamp(max(max(trail * dirt_trail_strength, patch), pad_dirt), 0.0, 1.0);
	vec3 dirt = texture(dirt_tex, uv * 1.12 + vec2(0.17, 0.43)).rgb;
	dirt *= 0.84 + 0.32 * fbm(w * 0.55);
	dirt = mix(dirt, dirt * vec3(0.78, 0.86, 0.62), 0.10 * (1.0 - trail));

	// Blend with a ragged, noise-broken edge.
	float blend = smoothstep(0.30, 0.68, dirt_mask + (fbm(w * 1.3) - 0.5) * 0.18);
	ALBEDO = mix(grass, dirt, blend);
	ROUGHNESS = 0.95;
	SPECULAR = 0.06;
}
