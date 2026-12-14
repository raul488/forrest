shader_type spatial;
// Splat terrain for the streamed 64 m chunks (Compatibility renderer, 9 samplers).
// Vertex data from WorldGen.generate_chunk:
//   COLOR.r = meadow amount, COLOR.g = highland amount, COLOR.b = shore (sand / mud), COLOR.a = macro brightness noise
//   UV.x    = signed distance to the road centre line (m)
// Ground layers are mapped planar from the chunk-local world position `lp` (world xz mod 1024, exact because every
// tile size divides 1024), so nothing shimmers far from the origin and chunk seams stay continuous.

uniform sampler2D tex_forest : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_forest_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_grass : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_grass_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_dirt : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_gravel : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_rock : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_rock_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_noise : filter_linear_mipmap_anisotropic, repeat_enable;

// macro tints (sRGB) and the mean colour of each texture (so detail = texture / mean keeps the palette)
uniform vec3 c_forest : source_color = vec3(0.14, 0.21, 0.09);
uniform vec3 c_meadow : source_color = vec3(0.17, 0.26, 0.10);   // darkened x0.55, olive / blue-green
uniform vec3 c_rock : source_color = vec3(0.35, 0.34, 0.31);
uniform vec3 c_sand : source_color = vec3(0.44, 0.38, 0.26);
uniform vec3 c_dirt : source_color = vec3(0.30, 0.245, 0.17);
uniform vec3 c_gravel : source_color = vec3(0.30, 0.29, 0.28);
uniform vec3 m_forest : source_color = vec3(0.55, 0.48, 0.28);
uniform vec3 m_grass : source_color = vec3(0.378, 0.426, 0.19);
uniform vec3 m_dirt : source_color = vec3(0.462, 0.383, 0.282);
uniform vec3 m_gravel : source_color = vec3(0.419, 0.422, 0.406);
uniform vec3 m_rock : source_color = vec3(0.461, 0.448, 0.382);
uniform float tile_forest = 3.5;
uniform float tile_grass = 2.5;
uniform float tile_dirt = 4.0;
uniform float tile_gravel = 2.0;
uniform float tile_rock = 6.0;
uniform float normal_strength = 1.0;
uniform float detail_fade_start = 45.0;
uniform float detail_fade_end = 190.0;

varying vec3 wnrm;
varying vec2 lp;
varying float wy;
varying float roff;

float snap_tile(float t) {
	return 1024.0 / max(1.0, round(1024.0 / t));
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	lp = wp.xz - UV2;   // UV2 = this chunk's 1024 m wrap base (a per-vertex floor() stretched the cells on the wrap lines)
	wy = wp.y;
	roff = UV.x;
}

// two samples (axis-swapped 45 degree lattice at another scale) multiplied: no visible repetition 3..100 m
vec3 rel2(sampler2D t, vec2 p, float tile, vec3 avg, float far_mix) {
	float t1 = snap_tile(tile);
	float t2 = snap_tile(tile * 5.3);
	vec3 a = texture(t, p / t1).rgb / avg;
	vec3 b = texture(t, vec2(p.x + p.y, p.y - p.x) / t2).rgb / avg;
	return mix(a * mix(vec3(1.0), b, 0.6), vec3(1.0), far_mix);
}

vec2 nrm_xy(sampler2D t, vec2 uv) {
	return texture(t, uv).rg * 2.0 - 1.0;
}

void fragment() {
	float d = -VERTEX.z;
	float far_a = smoothstep(detail_fade_start * 1.6, detail_fade_end * 1.6, d);      // albedo detail -> mean colour
	float far_n = smoothstep(detail_fade_start, detail_fade_end, d);                   // normal detail -> flat

	vec3 N = normalize(wnrm);
	float slope = 1.0 - N.y;
	vec3 nz1 = texture(tex_noise, lp / 341.3333).rgb;
	vec3 nz2 = texture(tex_noise, lp / 51.2).rgb;
	float n_lo = nz1.r;
	float n_mid = nz1.g;
	float n_hi = nz2.b;
	float n_edge = nz2.g;

	float meadow = COLOR.r;
	float hi = COLOR.g;
	float shore = COLOR.b;
	float nvar = COLOR.a;
	float rd = abs(roff);

	// ---- layer weights (noise-perturbed so the transitions are organic, not vertex-interpolated blurs)
	float w_rock = smoothstep(0.17, 0.40, slope + (n_hi - 0.5) * 0.10);
	w_rock = max(w_rock, hi * smoothstep(0.35, 0.65, n_mid + hi * 0.35) * 0.8);
	float w_grass = smoothstep(0.38, 0.62, meadow + (n_edge - 0.5) * 0.55);
	float w_sand = smoothstep(0.25, 0.75, shore + (n_hi - 0.5) * 0.4);
	float w_gravel = (1.0 - smoothstep(3.0, 4.5, rd + (n_edge - 0.5) * 1.6));
	float w_dirt = (1.0 - smoothstep(4.8, 8.0, rd + (n_mid - 0.5) * 4.0)) * 0.8;
	w_dirt = max(w_dirt * (1.0 - w_gravel), hi * 0.25 * (1.0 - w_rock) * smoothstep(0.3, 0.7, n_edge));

	// ---- ground layers
	vec3 ground;
	vec2 nxy = vec2(0.0);
	float rough = 0.92;
	{
		vec3 f_rel = rel2(tex_forest, lp, tile_forest, m_forest, far_a);
		vec3 f_col = c_forest * clamp(f_rel, vec3(0.25), vec3(2.6));
		vec2 f_n = nrm_xy(tex_forest_n, lp / snap_tile(tile_forest));
		ground = f_col;
		nxy = f_n * (1.0 - w_grass);
		if (w_grass > 0.003) {
			vec3 g_rel = rel2(tex_grass, lp, tile_grass, m_grass, far_a);
			vec3 g_col = c_meadow * clamp(g_rel, vec3(0.3), vec3(2.4));
			ground = mix(ground, g_col, w_grass);
			nxy += nrm_xy(tex_grass_n, lp / snap_tile(tile_grass)) * w_grass;
		}
	}
	if (w_dirt > 0.003) {
		vec3 r = texture(tex_dirt, lp / snap_tile(tile_dirt)).rgb / m_dirt;
		ground = mix(ground, c_dirt * clamp(mix(r, vec3(1.0), far_a), vec3(0.3), vec3(2.2)), w_dirt);
	}
	if (w_sand > 0.003) {
		vec3 r = texture(tex_dirt, lp / snap_tile(tile_dirt * 0.5)).rgb / m_dirt;
		ground = mix(ground, c_sand * clamp(mix(r, vec3(1.0), far_a), vec3(0.4), vec3(1.8)), w_sand);
		rough = mix(rough, 0.55, w_sand * 0.6);
	}
	if (w_gravel > 0.003) {
		vec3 r = texture(tex_gravel, lp / snap_tile(tile_gravel)).rgb / m_gravel;
		ground = mix(ground, c_gravel * clamp(mix(r, vec3(1.0), far_a), vec3(0.4), vec3(2.0)), w_gravel);
		rough = mix(rough, 0.85, w_gravel);
	}
	vec3 albedo = ground;
	if (w_rock > 0.003) {
		// triplanar rock: the vertical faces are where the planar ground layers would stretch
		vec3 bw = pow(abs(N), vec3(4.0));
		bw /= (bw.x + bw.y + bw.z);
		float tr = snap_tile(tile_rock);
		vec2 pxy = vec2(lp.x, wy);
		vec2 pzy = vec2(lp.y, wy);
		vec3 rx = texture(tex_rock, pzy / tr).rgb;
		vec3 rz = texture(tex_rock, pxy / tr).rgb;
		vec3 ry = texture(tex_rock, lp / tr).rgb;
		vec3 r = (rx * bw.x + rz * bw.z + ry * bw.y) / m_rock;
		vec3 rcol = c_rock * clamp(mix(r, vec3(1.0), far_a), vec3(0.3), vec3(2.2));
		albedo = mix(albedo, rcol, w_rock);
		vec2 nx = nrm_xy(tex_rock_n, pzy / tr);
		vec2 nz = nrm_xy(tex_rock_n, pxy / tr);
		vec2 ny = nrm_xy(tex_rock_n, lp / tr);
		// project each tangent-space normal onto world axes (UDN)
		vec3 pert = vec3(0.0, -nx.y, nx.x) * bw.x * sign(N.x + 1e-4);
		pert += vec3(nz.x, -nz.y, 0.0) * bw.z * sign(N.z + 1e-4);
		pert += vec3(ny.x, 0.0, -ny.y) * bw.y;
		N = normalize(N + pert * w_rock * 1.2 * (1.0 - far_n) * normal_strength);
		rough = mix(rough, 0.82, w_rock);
	}
	// planar-normal detail of the ground layers (UDN on the up axis)
	N = normalize(N + vec3(nxy.x, 0.0, -nxy.y) * (1.0 - w_rock) * 0.9 * (1.0 - far_n) * normal_strength);

	// ---- macro variation: per-vertex noise (2 m), 340 m and 128 m noise, wet darkening near the shore
	float macro = (0.80 + 0.40 * nvar) * (0.86 + 0.28 * n_lo) * (0.92 + 0.16 * n_mid);
	albedo *= macro;
	albedo *= mix(1.0, 0.72, shore * 0.6);

	ALBEDO = albedo;
	ROUGHNESS = rough;
	SPECULAR = 0.2;
	NORMAL = normalize((VIEW_MATRIX * vec4(N, 0.0)).xyz);
}
