shader_type canvas_item;

uniform float vignette_strength : hint_range(0.0, 1.0) = 0.42;
uniform float vignette_softness : hint_range(0.1, 1.0) = 0.55;
uniform float drift_intensity : hint_range(0.0, 1.0) = 0.0;
uniform float grain_amount : hint_range(0.0, 0.12) = 0.025;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec2 centered = UV - vec2(0.5);
	float dist = length(centered * vec2(1.15, 1.0));
	float vig = smoothstep(0.32, 0.32 + vignette_softness, dist);

	// Subtle cinematic teal-magenta peripheral pulse during big drifts
	vec3 vig_col = mix(vec3(0.01, 0.02, 0.05), vec3(0.16, 0.01, 0.12), drift_intensity * 0.65);

	// Ultra-fine cinema film grain
	float grain = (hash12(UV * vec2(640.0, 360.0) + vec2(fract(TIME * 24.0) * 100.0)) - 0.5) * grain_amount;

	float alpha = clamp(vig * (vignette_strength + drift_intensity * 0.14) + abs(grain), 0.0, 0.72);
	COLOR = vec4(vig_col + vec3(max(0.0, grain)), alpha);
}
