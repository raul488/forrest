class_name Tex
extends RefCounted
## Tiny procedural textures + cached materials (no external art needed).

static var _cache := {}

static func color_mat(c: Color, rough := 0.9, emissive := false) -> StandardMaterial3D:
	var key := "c%s%s%s" % [c.to_html(), rough, emissive]
	if _cache.has(key):
		return _cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	if emissive:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 2.0
	_cache[key] = m
	return m

static func _img_mat(key: String, img: Image, scale := Vector3(1, 1, 1)) -> StandardMaterial3D:
	if _cache.has(key):
		return _cache[key]
	img.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.uv1_triplanar = true
	m.uv1_scale = scale
	m.roughness = 0.95
	_cache[key] = m
	return m

static func brick() -> StandardMaterial3D:
	return Mats.pbr("Bricks097", 1.2) if Mats.has("Bricks097") else _brick_fallback()

static func _brick_fallback() -> StandardMaterial3D:
	if _cache.has("brick"):
		return _cache["brick"]
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	img.fill(Color(0.55, 0.5, 0.45))   # mortar
	for row in 8:
		var off := 0 if row % 2 == 0 else 8
		for col in 4:
			var x0 := (col * 16 + off) % 64
			var shade := 0.85 + 0.15 * float((row * 7 + col * 13) % 5) / 4.0
			for y in range(row * 8 + 1, row * 8 + 7):
				for x in range(x0 + 1, x0 + 15):
					img.set_pixel(x % 64, y, Color(0.62 * shade, 0.27 * shade, 0.2 * shade))
	return _img_mat("brick", img, Vector3(1.0, 1.0, 1.0))

static func planks() -> StandardMaterial3D:
	if Mats.has("WoodFloor051"):
		return Mats.pbr("WoodFloor051", 1.4)
	if _cache.has("planks"):
		return _cache["planks"]
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	for y in 64:
		for x in 64:
			var plank := x / 16
			var c := 0.45 + 0.06 * float((plank * 37) % 5) / 4.0 + 0.03 * sin(float(y) * 0.6 + plank)
			var edge := 0.6 if x % 16 == 0 else 1.0
			img.set_pixel(x, y, Color(c * 1.0 * edge, c * 0.72 * edge, c * 0.45 * edge))
	return _img_mat("planks", img, Vector3(0.5, 0.5, 0.5))

static func concrete() -> StandardMaterial3D:
	if Mats.has("Concrete034"):
		return Mats.pbr("Concrete034", 2.0)
	if _cache.has("concrete"):
		return _cache["concrete"]
	var img := Image.create(32, 32, false, Image.FORMAT_RGB8)
	for y in 32:
		for x in 32:
			var c := 0.52 + 0.06 * float((x * 17 + y * 31) % 7) / 6.0
			img.set_pixel(x, y, Color(c, c, c * 0.98))
	return _img_mat("concrete", img, Vector3(0.5, 0.5, 0.5))

static func grass(scale := 0.25) -> StandardMaterial3D:
	if Mats.has("Grass004"):
		return Mats.pbr("Grass004", 1.0 / maxf(scale, 0.05) * 0.75, Color(0.55, 0.62, 0.5))
	var key := "grass%s" % scale
	if _cache.has(key):
		return _cache[key]
	var img := Image.create(32, 32, false, Image.FORMAT_RGB8)
	for y in 32:
		for x in 32:
			var n := float((x * 13 + y * 29 + x * y) % 11) / 10.0
			img.set_pixel(x, y, Color(0.18 + 0.05 * n, 0.38 + 0.12 * n, 0.14 + 0.04 * n))
	return _img_mat(key, img, Vector3(scale, scale, scale))

## 128x128 painting of a cat (head, ears, eyes) for the bedroom wall.
static func cat_painting() -> StandardMaterial3D:
	if _cache.has("cat"):
		return _cache["cat"]
	var img := Image.create(128, 128, false, Image.FORMAT_RGB8)
	img.fill(Color(0.55, 0.7, 0.8))
	var fur := Color(0.85, 0.55, 0.2)
	for y in 128:
		for x in 128:
			var d := Vector2(x - 64, y - 70).length()
			if d < 34.0:
				img.set_pixel(x, y, fur)
			# ears (triangles)
			for sx in [-1, 1]:
				var ex: float = 64.0 + sx * 24.0
				if y > 22 and y < 52 and absf(x - ex) < (y - 22) * 0.55 and absf(x - ex) < 14:
					img.set_pixel(x, y, fur)
	for sx in [-1, 1]:
		var cx: int = 64 + sx * 13
		for y in range(60, 70):
			for x in range(cx - 4, cx + 5):
				img.set_pixel(x, y, Color(0.1, 0.5, 0.2))
		for y in range(61, 69):
			img.set_pixel(cx, y, Color.BLACK)
	for x in range(60, 69):
		for y in range(76, 79):
			img.set_pixel(x, y, Color(0.9, 0.4, 0.45))
	return _img_mat("cat", img)

static func glass() -> StandardMaterial3D:
	if _cache.has("glass"):
		return _cache["glass"]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.6, 0.8, 0.9, 0.25)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.1
	_cache["glass"] = m
	return m
