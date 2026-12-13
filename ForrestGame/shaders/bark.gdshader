shader_type spatial;
// Bark / log material: UV mapped (u around, v along the limb), mesh tangents, optional moss on the upward-facing side.
// Vertex colour: rgb = tint / ambient occlusion, a = moss mask.
#include "res://shaders/wind.gdshaderinc"

uniform sampler2D tex_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_rough : hint_roughness_r, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_moss : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float normal_strength = 1.0;
uniform float metallic = 0.0;
uniform float moss_amount = 0.0;
uniform vec3 moss_tint : source_color = vec3(0.55, 0.75, 0.35);
uniform float moss_tile = 1.5;

varying vec3 wnrm;
varying vec3 wpos;

void vertex() {
	vec3 wo = MODEL_MATRIX[3].xyz;
	VERTEX += wind_offset(wo, VERTEX, 0.0);
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wpos = wpos - floor(wpos / 1024.0) * 1024.0;
}

void fragment() {
	vec3 a = texture(tex_albedo, UV).rgb * tint * COLOR.rgb;
	float up = clamp(wnrm.y, 0.0, 1.0);
	float m = moss_amount * smoothstep(0.15, 0.65, up + (COLOR.a - 0.5) * 0.9);
	if (m > 0.01) {
		vec3 mc = texture(tex_moss, wpos.xz / (1024.0 / round(1024.0 / moss_tile))).rgb * moss_tint;
		a = mix(a, mc, m);
	}
	ALBEDO = a;
	ROUGHNESS = mix(texture(tex_rough, UV).r, 0.95, m);
	SPECULAR = 0.2;
	METALLIC = metallic;
	vec2 nxy = texture(tex_normal, UV).rg * 2.0 - 1.0;
	vec3 n = vec3(nxy, sqrt(max(0.0, 1.0 - dot(nxy, nxy))));
	NORMAL_MAP = n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = normal_strength * (1.0 - m * 0.7);
}
