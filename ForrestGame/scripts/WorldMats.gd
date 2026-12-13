class_name WorldMats
extends RefCounted
## Shader materials of the outdoor world (terrain, road, water, rock, bark, foliage). Main thread only (caches resources).
## Textures: ambientCG CC0 (assets/textures/<Id>_*.jpg) + the sprites made by tools/gen_textures.py.

static var _c := {}

static func tex(file: String) -> Texture2D:
	var p := "res://assets/textures/" + file
	return load(p) as Texture2D if ResourceLoader.exists(p) else null

static func _sm(shader: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/%s.gdshader" % shader) as Shader
	return m

static func terrain() -> ShaderMaterial:
	if _c.has("terrain"):
		return _c["terrain"]
	var m := _sm("terrain")
	m.resource_name = "terrain"
	m.set_shader_parameter("tex_forest", tex("terr_forest_color.png"))
	m.set_shader_parameter("tex_forest_n", tex("terr_forest_normal.png"))
	m.set_shader_parameter("tex_grass", tex("Grass004_color.jpg"))
	m.set_shader_parameter("tex_grass_n", tex("Grass004_normal.jpg"))
	m.set_shader_parameter("tex_dirt", tex("Ground106_color.jpg"))
	m.set_shader_parameter("tex_gravel", tex("Gravel043_color.jpg"))
	m.set_shader_parameter("tex_rock", tex("Rock051_color.jpg"))
	m.set_shader_parameter("tex_rock_n", tex("Rock051_normal.jpg"))
	m.set_shader_parameter("tex_noise", tex("noise_macro.png"))
	m.set_shader_parameter("c_meadow", Color(0.17, 0.26, 0.10))      # grass layer: darkened x0.55, olive / blue-green
	m.set_shader_parameter("c_forest", Color(0.14, 0.21, 0.09))
	_c["terrain"] = m
	return m

static func road() -> ShaderMaterial:
	if _c.has("road"):
		return _c["road"]
	var m := _sm("road")
	m.resource_name = "road"
	m.set_shader_parameter("tex_asphalt", tex("Asphalt031_color.jpg"))
	m.set_shader_parameter("tex_asphalt_n", tex("Asphalt031_normal.jpg"))
	m.set_shader_parameter("tex_asphalt_r", tex("Asphalt031_rough.jpg"))
	m.set_shader_parameter("tex_gravel", tex("Gravel043_color.jpg"))
	m.set_shader_parameter("tex_noise", tex("noise_macro.png"))
	_c["road"] = m
	return m

static func water() -> ShaderMaterial:
	if _c.has("water"):
		return _c["water"]
	var m := _sm("water")
	m.resource_name = "water"
	m.set_shader_parameter("tex_normal", tex("water_normal.png"))
	m.render_priority = 1
	_c["water"] = m
	return m

## Foliage cards / far-LOD crowns. kind: pine tree deda deda_disc far_pine far_tree far_deda grass fern lavender flower_y flower_r wheat
static func foliage(kind: String) -> ShaderMaterial:
	var key := "fol_" + kind
	if _c.has(key):
		return _c[key]
	var m := _sm("foliage")
	m.resource_name = key
	var t: Array = {
		"pine": ["fol_pine_spray.png", Color(0.30, 0.40, 0.35), Color(0.40, 0.45, 0.31), 0.42, 7.5, 0.02],
		"tree": ["fol_leaf_cluster.png", Color(0.40, 0.50, 0.35), Color(0.52, 0.52, 0.30), 0.45, 5.5, 0.05],
		"deda": ["fol_frond1.png", Color(0.46, 0.56, 0.55), Color(0.55, 0.56, 0.42), 0.45, 11.5, 0.04],
		"deda_disc": ["fol_frond.png", Color(0.40, 0.50, 0.50), Color(0.48, 0.52, 0.38), 0.45, 11.5, 0.04],
		"far_pine": ["fol_far_pine.png", Color(0.32, 0.43, 0.37), Color(0.42, 0.47, 0.33), 0.0, 7.5, 0.0],
		"far_tree": ["fol_far_leaf.png", Color(0.36, 0.47, 0.34), Color(0.46, 0.47, 0.28), 0.0, 5.5, 0.0],
		"far_deda": ["fol_far_leaf.png", Color(0.24, 0.42, 0.42), Color(0.32, 0.44, 0.34), 0.0, 11.5, 0.0],
		"grass": ["fl_grass.png", Color(0.44, 0.54, 0.40), Color(0.56, 0.58, 0.34), 0.5, 1.0, 0.012],
		"fern": ["fl_fern.png", Color(0.34, 0.45, 0.37), Color(0.44, 0.48, 0.32), 0.5, 1.0, 0.01],
		"lavender": ["fl_lavender.png", Color(0.62, 0.66, 0.62), Color(0.72, 0.7, 0.68), 0.5, 1.0, 0.012],
		"flower_y": ["fl_flower_y.png", Color(0.68, 0.68, 0.62), Color(0.78, 0.74, 0.58), 0.5, 1.0, 0.012],
		"flower_r": ["fl_flower_r.png", Color(0.68, 0.64, 0.64), Color(0.78, 0.7, 0.68), 0.5, 1.0, 0.012],
		"wheat": ["fl_wheat.png", Color(0.62, 0.6, 0.5), Color(0.72, 0.68, 0.5), 0.5, 1.2, 0.02],
	}[kind]
	m.set_shader_parameter("tex_albedo", tex(t[0]))
	m.set_shader_parameter("tint", t[1])
	m.set_shader_parameter("tint2", t[2])
	m.set_shader_parameter("alpha_cut", t[3])
	m.set_shader_parameter("wind_height", t[4])
	m.set_shader_parameter("flutter", t[5])
	if kind.begins_with("far_"):
		m.set_shader_parameter("ao_strength", 0.5)
		m.set_shader_parameter("translucency", 0.15)
	if t[4] < 2.0:
		m.set_shader_parameter("wind_strength", 0.06)
	_c[key] = m
	return m

## Bark: pine tree deda arch arch_moss
static func bark(kind: String) -> ShaderMaterial:
	var key := "bark_" + kind
	if _c.has(key):
		return _c[key]
	var m := _sm("bark")
	m.resource_name = key
	var id: String = {"pine": "Bark014", "tree": "Bark001", "deda": "Bark001", "arch": "Bark014", "arch_moss": "Bark014"}[kind]
	m.set_shader_parameter("tex_albedo", tex(id + "_color.jpg"))
	m.set_shader_parameter("tex_normal", tex(id + "_normal.jpg"))
	m.set_shader_parameter("tex_rough", tex(id + "_rough.jpg"))
	m.set_shader_parameter("tex_moss", tex("Moss002_color.jpg"))
	match kind:
		"pine":
			m.set_shader_parameter("tint", Color(0.55, 0.47, 0.41))
			m.set_shader_parameter("wind_height", 7.5)
		"tree":
			m.set_shader_parameter("tint", Color(0.9, 0.85, 0.78))
			m.set_shader_parameter("wind_height", 5.5)
		"deda":
			m.set_shader_parameter("tint", Color(0.92, 0.86, 0.78))
			m.set_shader_parameter("wind_height", 11.5)
			m.set_shader_parameter("wind_strength", 0.03)
		"arch":
			m.set_shader_parameter("tint", Color(0.62, 0.55, 0.48))
			m.set_shader_parameter("wind_strength", 0.0)
		"arch_moss":
			m.set_shader_parameter("tint", Color(0.62, 0.55, 0.48))
			m.set_shader_parameter("wind_strength", 0.0)
			m.set_shader_parameter("moss_amount", 1.0)
	_c[key] = m
	return m

## Rock variants for shaders/rock.gdshader: stone_a (Rock051, striated), stone_b (Rock058, dark slate), block (Rock064), mossy, tunnel
static func rock(variant: String) -> ShaderMaterial:
	var key := "rock_" + variant
	if _c.has(key):
		return _c[key]
	var m := _sm("rock")
	m.resource_name = key
	var d: Array = {
		"stone_a": ["Rock051", Vector3(0.461, 0.448, 0.382), 3.5, 0.35, Color(0.95, 0.93, 0.9)],
		"stone_b": ["Rock058", Vector3(0.307, 0.332, 0.356), 3.0, 0.18, Color(1.05, 1.0, 0.95)],
		"block": ["Rock064", Vector3(0.458, 0.428, 0.278), 4.0, 0.3, Color(0.9, 0.9, 0.9)],
		"mossy": ["Rock051", Vector3(0.461, 0.448, 0.382), 3.5, 0.95, Color(0.9, 0.9, 0.85)],
		"tunnel": ["Rock058", Vector3(0.307, 0.332, 0.356), 5.0, 0.22, Color(1.15, 1.08, 1.0)],
	}[variant]
	m.set_shader_parameter("tex_albedo", tex(d[0] + "_color.jpg"))
	m.set_shader_parameter("tex_normal", tex(d[0] + "_normal.jpg"))
	m.set_shader_parameter("tex_moss", tex("Moss002_color.jpg"))
	var mc: Vector3 = d[1]
	m.set_shader_parameter("mean_col", Color(mc.x, mc.y, mc.z))
	m.set_shader_parameter("tile", d[2])
	m.set_shader_parameter("moss_amount", d[3])
	m.set_shader_parameter("tint", d[4])
	_c[key] = m
	return m

## Generic UV-mapped PBR (concrete, steel, creosote wood) on shaders/bark.gdshader with the wind switched off.
static func pbr_uv(id: String, tint := Color.WHITE, normal_strength := 1.0) -> ShaderMaterial:
	var key := "uv_%s_%s" % [id, tint.to_html()]
	if _c.has(key):
		return _c[key]
	var m := _sm("bark")
	m.resource_name = key
	m.set_shader_parameter("tex_albedo", tex(id + "_color.jpg"))
	m.set_shader_parameter("tex_normal", tex(id + "_normal.jpg"))
	m.set_shader_parameter("tex_rough", tex(id + "_rough.jpg"))
	m.set_shader_parameter("tex_moss", tex("Moss002_color.jpg"))
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("normal_strength", normal_strength)
	m.set_shader_parameter("wind_strength", 0.0)
	_c[key] = m
	return m

static func wire() -> StandardMaterial3D:
	if _c.has("wire"):
		return _c["wire"]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.06, 0.06, 0.065)
	m.roughness = 0.45
	m.metallic = 0.5
	_c["wire"] = m
	return m

static func ceramic() -> StandardMaterial3D:
	if _c.has("ceramic"):
		return _c["ceramic"]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.62, 0.66, 0.6)
	m.roughness = 0.25
	_c["ceramic"] = m
	return m

static func steel() -> ShaderMaterial:
	if _c.has("steel"):
		return _c["steel"]
	var m := pbr_uv("Metal054A", Color(0.62, 0.64, 0.66), 0.6).duplicate() as ShaderMaterial
	m.set_shader_parameter("metallic", 0.75)
	_c["steel"] = m
	return m
