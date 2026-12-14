class_name Mats
extends RefCounted
## PBR material library over assets/textures/<Id>_{color,normal,rough,metal}.jpg (ambientCG, CC0, 1K).
## Mats.pbr("Bricks097", 2.0) -> shared StandardMaterial3D. `tile_m` = metres one texture tile covers.
## Triplanar (default) needs no UVs: it works on procedural vertex-colour meshes. `vcol` multiplies the vertex colour in.

static var _cache := {}

static func has(id: String) -> bool:
	return FileAccess.file_exists("res://assets/textures/%s_color.jpg" % id)

static func tex(id: String, kind: String) -> Texture2D:
	var path := "res://assets/textures/%s_%s.jpg" % [id, kind]
	return load(path) as Texture2D if ResourceLoader.exists(path) else null

static func pbr(id: String, tile_m := 2.0, tint := Color.WHITE, triplanar := true, vcol := false, metal := 0.0) -> StandardMaterial3D:
	var key := "%s|%.3f|%s|%s|%s|%.2f" % [id, tile_m, tint.to_html(), triplanar, vcol, metal]
	if _cache.has(key):
		return _cache[key]
	var m := StandardMaterial3D.new()
	m.resource_name = id
	m.albedo_texture = tex(id, "color")
	m.albedo_color = tint
	var n := tex(id, "normal")
	if n != null:
		m.normal_enabled = true
		m.normal_texture = n
	var r := tex(id, "rough")
	if r != null:
		m.roughness_texture = r
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		m.roughness = 1.0
	var mt := tex(id, "metal")
	if mt != null:
		m.metallic_texture = mt
		m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		m.metallic = 1.0
	else:
		m.metallic = metal
	if m.metallic < 0.1:
		m.metallic_specular = 0.2   # dielectrics: no wet/glossy sky reflection indoors (there are no reflection probes)
	if id.begins_with("Corrugated"):
		# the ribs are ~4 cm apart at these tile sizes: full-strength normals + metal mirror the sky in razor-thin
		# bright/dark stripes (no reflection probes to give them anything but sky), so flatten them
		m.normal_scale = 0.3
		m.metallic = minf(m.metallic, 0.3)
		m.roughness = maxf(m.roughness, 0.6) if m.roughness_texture == null else 1.0
	m.vertex_color_use_as_albedo = vcol
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.uv1_scale = Vector3.ONE / tile_m if triplanar else Vector3.ONE
	m.uv1_triplanar = triplanar
	m.uv1_world_triplanar = triplanar
	_cache[key] = m
	return m
