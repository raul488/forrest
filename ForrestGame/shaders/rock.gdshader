shader_type spatial;
// Triplanar rock with moss on upward faces (props, tunnel rock, boulders). World-space mapping from a 1024 m periodic origin.
// Vertex colour: rgb = strata / ambient occlusion tint, a = moss bias.
uniform sampler2D tex_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_moss : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform vec3 mean_col : source_color = vec3(0.46, 0.45, 0.38);
uniform float tile = 3.0;
uniform float moss_amount = 0.35;
uniform vec3 moss_tint : source_color = vec3(0.34, 0.50, 0.24);
uniform float moss_tile = 1.2;
uniform float normal_strength = 1.0;
uniform float roughness = 0.85;

varying vec3 wnrm;
varying vec3 lp3;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	lp3 = wp - floor(wp / 1024.0) * 1024.0;
}

void fragment() {
	vec3 N = normalize(wnrm);
	vec3 bw = pow(abs(N), vec3(5.0));
	bw /= (bw.x + bw.y + bw.z);
	float tl = 1024.0 / max(1.0, round(1024.0 / tile));
	vec2 uvx = lp3.zy / tl;
	vec2 uvy = lp3.xz / tl;
	vec2 uvz = lp3.xy / tl;
	vec3 col = texture(tex_albedo, uvx).rgb * bw.x + texture(tex_albedo, uvy).rgb * bw.y + texture(tex_albedo, uvz).rgb * bw.z;
	col = col / mean_col * tint * COLOR.rgb;
	col = clamp(col, vec3(0.0), vec3(1.6)) * mean_col;
	// moss on up-facing surfaces, broken up by the rock's own brightness
	float lum = dot(col, vec3(0.333));
	float up = smoothstep(0.35, 0.85, N.y + (COLOR.a - 0.5) * 0.8 - (lum - 0.35) * 0.6);
	float m = clamp(moss_amount * up * 1.6, 0.0, 1.0);
	if (m > 0.01) {
		vec3 mc = texture(tex_moss, lp3.xz / (1024.0 / round(1024.0 / moss_tile))).rgb * moss_tint;
		col = mix(col, mc, m);
	}
	ALBEDO = col;
	ROUGHNESS = mix(roughness, 0.95, m);
	SPECULAR = 0.25;
	vec2 nx = texture(tex_normal, uvx).rg * 2.0 - 1.0;
	vec2 ny = texture(tex_normal, uvy).rg * 2.0 - 1.0;
	vec2 nz = texture(tex_normal, uvz).rg * 2.0 - 1.0;
	vec3 pert = vec3(0.0, -nx.y, nx.x) * bw.x * sign(N.x + 1e-4) + vec3(ny.x, 0.0, -ny.y) * bw.y + vec3(nz.x, -nz.y, 0.0) * bw.z * sign(N.z + 1e-4);
	N = normalize(N + pert * normal_strength * (1.0 - m * 0.75));
	NORMAL = normalize((VIEW_MATRIX * vec4(N, 0.0)).xyz);
}
