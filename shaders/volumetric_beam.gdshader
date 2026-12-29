shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

uniform vec4 beam_color : source_color = vec4(1.0, 0.72, 0.35, 1.0);
uniform float intensity : hint_range(0.0, 4.0) = 0.75;
uniform float edge_softness : hint_range(0.5, 6.0) = 2.2;
uniform float dust_speed = 0.35;

varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// Soft Fresnel fade so cone edges dissolve smoothly into the night air
	float ndotv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float edge_fade = pow(clamp(ndotv, 0.0, 1.0), edge_softness);

	// Longitudinal falloff along cylinder/cone UV.y (0 = bulb tip, 1 = wide far end)
	float tip_fade = smoothstep(0.0, 0.14, UV.y);
	float tail_fade = pow(clamp(1.0 - UV.y, 0.0, 1.0), 1.65);

	// Subtle drifting mist/rain dust streaks illuminated inside the light shaft
	float mist_a = sin(v_world_pos.x * 0.7 + v_world_pos.y * 1.4 - TIME * dust_speed * 2.2);
	float mist_b = cos(v_world_pos.z * 0.65 - v_world_pos.y * 1.1 + TIME * dust_speed * 1.6);
	float mist = 0.78 + 0.22 * (mist_a * mist_b);

	// Support per-instance MultiMesh color tinting
	vec3 tint = beam_color.rgb * COLOR.rgb;
	float alpha = edge_fade * tip_fade * tail_fade * mist * intensity * beam_color.a;

	ALBEDO = tint * alpha;
	ALPHA = clamp(alpha, 0.0, 1.0);
}
