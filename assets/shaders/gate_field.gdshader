shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

// Translucent energy field drawn inside a race gate's opening.
// `intensity` is driven by PassThroughGate.gd: 0 for idle gates, a soft glow
// for cleared gates, and a bright scanline pulse for the active checkpoint.

uniform vec4 field_color : source_color = vec4(0.22, 0.85, 1.0, 1.0);
uniform float intensity = 0.0;

void fragment() {
	vec2 uv = UV;

	// Fade towards the frame so the field feels anchored inside the opening.
	float edge = smoothstep(0.0, 0.16, uv.x) * smoothstep(1.0, 0.84, uv.x)
		* smoothstep(0.0, 0.16, uv.y) * smoothstep(1.0, 0.84, uv.y);

	// Fine horizontal scan lines drifting downward.
	float scan = smoothstep(0.80, 1.0, 0.5 + 0.5 * sin((uv.y * 24.0 - TIME * 1.4) * 6.2831853));

	// Soft diagonal survey lines for a technical look.
	float diag = smoothstep(0.955, 1.0, 0.5 + 0.5 * sin((uv.x * 5.0 + uv.y * 3.0) * 6.2831853));

	// A single bright sweep travelling up the gate.
	float sweep_pos = fract(uv.y * 0.85 - TIME * 0.28);
	float sweep = smoothstep(0.90, 1.0, 1.0 - abs(sweep_pos * 2.0 - 1.0)) * 0.75;

	float a = (0.018 + scan * 0.070 + diag * 0.028 + sweep * 0.10) * edge * clamp(intensity, 0.0, 2.0);

	ALBEDO = field_color.rgb;
	ALPHA = clamp(a, 0.0, 0.45);
}
