shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D reflection_tex : source_color, filter_linear, repeat_disable;

uniform vec2 uv_scale = vec2(1.0, 1.0);
uniform float reflection_strength : hint_range(0.0, 2.0) = 1.15;
uniform float distortion_strength : hint_range(0.0, 0.08) = 0.018;
uniform float wetness : hint_range(0.0, 1.0) = 0.88;
uniform float normal_depth : hint_range(0.0, 2.0) = 0.75;
uniform float puddle_ripple_speed = 1.4;

void fragment() {
	vec2 uv = UV * uv_scale;

	vec3 alb = texture(albedo_tex, uv).rgb;
	vec3 n_map = texture(normal_tex, uv).rgb;
	float rough_tex = texture(roughness_tex, uv).r;

	// Puddle factor: smooth low-roughness regions act like obsidian mirrors
	float puddle = clamp(1.0 - smoothstep(0.04, 0.42, rough_tex), 0.0, 1.0);
	float eff_rough = mix(rough_tex, 0.03, puddle * wetness);

	// Subtle animated micro-ripple distortion on wet asphalt
	vec2 n_xy = (n_map.xy * 2.0 - 1.0);
	float ripple = sin(uv.x * 48.0 + TIME * puddle_ripple_speed) * cos(uv.y * 48.0 - TIME * (puddle_ripple_speed * 0.8));
	vec2 dist_offset = n_xy * distortion_strength * mix(0.35, 1.25, rough_tex)
		+ vec2(ripple * 0.0012 * puddle);

	// Exact mirrored planar reflection UV (mirrored Y across y=0 road plane)
	vec2 refl_uv = vec2(SCREEN_UV.x, 1.0 - SCREEN_UV.y) + dist_offset;
	refl_uv = clamp(refl_uv, vec2(0.002), vec2(0.998));

	// Soft 5-tap blur on rougher damp asphalt, crisp mirror inside puddles
	float blur_r = mix(0.0008, 0.0055, eff_rough);
	vec3 refl_c = texture(reflection_tex, refl_uv).rgb * 0.40;
	refl_c += texture(reflection_tex, clamp(refl_uv + vec2(blur_r, 0.0), vec2(0.002), vec2(0.998))).rgb * 0.15;
	refl_c += texture(reflection_tex, clamp(refl_uv - vec2(blur_r, 0.0), vec2(0.002), vec2(0.998))).rgb * 0.15;
	refl_c += texture(reflection_tex, clamp(refl_uv + vec2(0.0, blur_r), vec2(0.002), vec2(0.998))).rgb * 0.15;
	refl_c += texture(reflection_tex, clamp(refl_uv - vec2(0.0, blur_r), vec2(0.002), vec2(0.998))).rgb * 0.15;

	// Schlick Fresnel so grazing angles mirror neon signs & car taillights dramatically
	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 2.8);
	float mirror_weight = clamp(mix(0.28, 0.92, puddle) * wetness * mix(0.55, 1.0, fresnel), 0.0, 0.96);

	ALBEDO = alb * mix(1.0, 0.65, puddle * wetness);
	METALLIC = mix(0.04, 0.22, puddle * wetness);
	ROUGHNESS = clamp(eff_rough, 0.03, 0.92);
	SPECULAR = mix(0.55, 0.95, wetness);
	NORMAL_MAP = n_map;
	NORMAL_MAP_DEPTH = normal_depth * mix(1.0, 0.22, puddle);
	EMISSION = refl_c * mirror_weight * reflection_strength;
}
