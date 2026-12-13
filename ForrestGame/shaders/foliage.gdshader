shader_type spatial;
// Alpha-cut leaf / needle / frond cards and the solid far-LOD crowns. Vertex colour: r = ambient occlusion, g = flutter weight.
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
#include "res://shaders/wind.gdshaderinc"

uniform sampler2D tex_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform vec3 tint2 : source_color = vec3(1.0);       // per-instance variation goes tint -> tint2
uniform float alpha_cut = 0.5;                       // 0 = opaque (far LOD crowns)
uniform float flutter = 0.03;
uniform float translucency = 0.3;
uniform float ao_strength = 0.65;
uniform vec2 uv_scale = vec2(1.0);

varying float v_var;
varying float v_ao;

void vertex() {
	vec3 wo = MODEL_MATRIX[3].xyz;
	VERTEX += wind_offset(wo, VERTEX, flutter * COLOR.g);
	v_var = fract(sin(dot(wo.xz, vec2(12.9898, 78.233))) * 43758.5453);
	v_ao = COLOR.r;
}

void fragment() {
	vec2 uv = UV * uv_scale;
	vec4 t = texture(tex_albedo, uv);
	if (alpha_cut > 0.0) {
		vec2 ts = vec2(textureSize(tex_albedo, 0));
		vec2 dx = dFdx(uv * ts);
		vec2 dy = dFdy(uv * ts);
		float mip = max(0.0, 0.5 * log2(max(dot(dx, dx), dot(dy, dy))));
		ALPHA = t.a * (1.0 + mip * 0.2);            // keeps sprays from thinning out with distance
		ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	}
	vec3 c = t.rgb * mix(tint, tint2, v_var) * (0.88 + 0.24 * fract(v_var * 7.3));
	c *= 1.0 - ao_strength * (1.0 - v_ao);
	ALBEDO = c;
	ROUGHNESS = 0.85;
	SPECULAR = 0.12;
	BACKLIGHT = c * translucency;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;        // cards are lit by their (spherical) vertex normal from both sides
	}
}
