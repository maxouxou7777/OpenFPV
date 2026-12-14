shader_type canvas_item;

// Soft matte sage-green to dark-slate gradient with gentle grain and vignette.
uniform vec3 color_sage : source_color = vec3(0.47, 0.58, 0.49);
uniform vec3 color_slate : source_color = vec3(0.16, 0.21, 0.24);
uniform vec3 color_deep : source_color = vec3(0.08, 0.11, 0.13);
uniform float grain_strength = 0.014;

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

void fragment() {
	vec2 uv = UV;
	float t = clamp(uv.x * 0.55 + uv.y * 0.80, 0.0, 1.0);
	vec3 col = mix(color_sage, color_slate, smoothstep(0.0, 0.78, t));
	col = mix(col, color_deep, smoothstep(0.55, 1.05, uv.y) * 0.42);

	// Broad, very soft sage lift in the upper-left corner.
	col += color_sage * 0.09 * smoothstep(0.95, 0.05, distance(uv, vec2(0.18, 0.16)));
	// Soft cloud-like matte variation.
	float cloud = noise(uv * 3.1) * 0.6 + noise(uv * 7.3 + vec2(2.4, 1.1)) * 0.4;
	col *= 0.96 + cloud * 0.08;

	// Gentle vignette.
	float vig = smoothstep(0.36, 0.95, distance(uv, vec2(0.5, 0.5)));
	col *= 1.0 - 0.18 * vig;

	// Fine matte grain.
	float grain = hash(floor(FRAGCOORD.xy) + floor(TIME * 0.0)) - 0.5;
	col += grain * grain_strength;

	COLOR = vec4(clamp(col, 0.0, 1.0), 1.0);
}
