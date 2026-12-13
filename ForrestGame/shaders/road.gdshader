shader_type spatial;
// Asphalt ribbon with worn crumbling edges, cracks, tyre tracks, dashed centre line and edge lines.
// UV.x = lateral offset from the centre line (m), UV.y = world z mod 1024 (m).
uniform sampler2D tex_asphalt : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_asphalt_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_asphalt_r : hint_roughness_r, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_gravel : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 asphalt_tint : source_color = vec3(0.62, 0.62, 0.64);
uniform vec3 gravel_tint : source_color = vec3(0.40, 0.37, 0.33);
uniform vec3 paint_col : source_color = vec3(0.86, 0.84, 0.74);
uniform float half_width = 3.2;
uniform float edge_line = 2.72;
uniform float dash_len = 9.0;
uniform float dash_on = 3.2;

varying vec2 rp;

void vertex() {
	rp = UV;
}

void fragment() {
	float u = rp.x;
	float s = rp.y;
	vec3 nz = texture(tex_noise, vec2(u * 0.7 + s * 0.021, s * 0.0195)).rgb;
	vec3 nz2 = texture(tex_noise, vec2(u * 0.19, s * 0.19)).rgb;
	float au = abs(u);
	// crumbling edge: the asphalt ends in a ragged line, a gravel strip shows through beyond it
	float edge = half_width - 0.32 - nz2.g * 0.35 - nz.b * 0.18;
	if (au > half_width - 0.02 || (au > edge + 0.25 && nz.g > 0.62)) {
		discard;
	}
	vec2 uv = vec2(u, s) / 3.0;
	vec3 a = texture(tex_asphalt, uv).rgb * asphalt_tint;
	vec3 a2 = texture(tex_asphalt, vec2(u + s, s - u) / 11.0).rgb;
	a *= mix(vec3(1.0), a2 / 0.47, 0.35);
	// tyre tracks polish the surface, patches and stains vary the tone
	float track = exp(-pow((au - 0.95) / 0.38, 2.0));
	a *= 1.0 - 0.18 * track * (0.5 + nz2.r);
	a *= 0.86 + 0.28 * nz.r * nz2.r + 0.12 * (nz2.g - 0.5);
	float crack_v = abs(nz.r - 0.5) + abs(nz.g - 0.5) * 0.3;
	float crack = (1.0 - smoothstep(0.004, 0.02, crack_v)) * step(0.55, nz2.b);
	a *= 1.0 - crack * 0.6;
	// gravel creeping onto the edge of the asphalt
	vec3 g = texture(tex_gravel, vec2(u, s) / 1.6).rgb * gravel_tint;
	float gw = smoothstep(edge - 0.55, edge + 0.15, au + (nz.g - 0.5) * 0.25);
	vec3 col = mix(a, g, gw * 0.85);
	float rough = mix(texture(tex_asphalt_r, uv).r * 0.3 + 0.62, 0.9, gw);
	// markings: dashed centre line + continuous edge lines, chipped by the noise
	float wear = smoothstep(0.25, 0.7, nz.g * 0.6 + nz2.r * 0.5 + 0.1);
	float dash = step(mod(s, dash_len), dash_on);
	float centre = (1.0 - smoothstep(0.06, 0.09, au)) * dash;
	float edge_l = smoothstep(edge_line - 0.075, edge_line - 0.05, au) * (1.0 - smoothstep(edge_line + 0.05, edge_line + 0.075, au));
	float paint = max(centre, edge_l) * wear * (1.0 - gw);
	col = mix(col, paint_col * (0.8 + 0.2 * nz.r), paint * 0.92);
	rough = mix(rough, 0.55, paint);
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = 0.3;
	vec2 nxy = texture(tex_asphalt_n, uv).rg * 2.0 - 1.0;
	vec3 wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	wn = normalize(wn + vec3(nxy.x, 0.0, -nxy.y) * 0.8 * (1.0 - paint * 0.6));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
}
