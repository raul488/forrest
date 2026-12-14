shader_type spatial;
// Lake surface: depth tint (from the depth buffer), fresnel, two scrolling normal layers, glossy sun/sky specular, shore foam.
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;
uniform sampler2D tex_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec3 shallow_col : source_color = vec3(0.14, 0.42, 0.38);
uniform vec3 deep_col : source_color = vec3(0.02, 0.10, 0.15);
uniform float depth_scale = 0.55;
uniform float ripple = 0.32;

varying vec2 lp;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	lp = wp.xz - floor(MODEL_MATRIX[3].xz / 1024.0) * 1024.0;   // base from the quad's centre: no wrap inside a quad
}

void fragment() {
	vec2 n1 = texture(tex_normal, lp / 16.0 + vec2(0.020, 0.012) * TIME).rg * 2.0 - 1.0;
	vec2 n2 = texture(tex_normal, lp / 5.12 + vec2(-0.034, 0.022) * TIME).rg * 2.0 - 1.0;
	vec2 n3 = texture(tex_normal, lp / 1.6 + vec2(0.05, -0.04) * TIME).rg * 2.0 - 1.0;
	vec2 nxy = (n1 + n2 * 0.7 + n3 * 0.25) * ripple;
	vec3 wn = normalize(vec3(nxy.x, 1.0, -nxy.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);

	float raw = texture(depth_tex, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, raw * 2.0 - 1.0);
#else
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, raw);
#endif
	vec4 sv = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	sv.xyz /= sv.w;
	float diff = max((-sv.z) - (-VERTEX.z), 0.0);

	float deepness = 1.0 - exp(-diff * depth_scale);
	vec3 col = mix(shallow_col, deep_col, deepness);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	float foam = (1.0 - smoothstep(0.0, 0.35, diff)) * (0.5 + 0.5 * n3.x);
	ALBEDO = mix(col, vec3(0.8, 0.85, 0.85), foam * 0.6);
	ALPHA = clamp(mix(0.30, 0.94, deepness) + fres * 0.35 + foam * 0.4, 0.0, 1.0);
	ROUGHNESS = 0.03;
	SPECULAR = 0.9;
	METALLIC = 0.0;
}
