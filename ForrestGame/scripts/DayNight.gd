class_name DayNight
extends Node3D
## Day/night cycle: owns the sun + moon DirectionalLight3D, the Environment (sky shader, ambient, fog, tonemap, glow).
## Everything is keyed on the hour of day (0-24) through Gradients built once; per-frame work is a few property sets.
## Sun path = real astronomy for 52 N at a spring/autumn declination (sunrise ~5:40, sunset ~18:20, noon sun ~42 deg).
## World axes: +X east, -Z north, +Y up (yaw 0 faces north).

signal lamps_changed(on: bool)

const SKY_SHADER := preload("res://shaders/sky.gdshader")
const SIN_LAT := 0.78801     # 52 N
const COS_LAT := 0.61566
const SIN_DEC := 0.069756    # declination +4 deg
const COS_DEC := 0.997564
const MOON_ENERGY := 0.32
const FOG_BEGIN_DAY := 120.0
const FOG_END_DAY := 400.0

static var current: DayNight   # the live instance (other code: DayNight.current.register_lamp(...))

var time_of_day := 9.0         # hours 0..24
var day_length_s := 1440.0     # real seconds per 24 h (24 min)
var day := 1
var time_scale := 1.0          # --day-speed multiplier
var running := true            # false = frozen clock (screenshots, gallery)
var cloud_cover := 0.4         # 0 clear .. 1 overcast
var lamps_on := false          # true while it is dark enough for street lamps (see register_lamp)

var sun: DirectionalLight3D
var moon: DirectionalLight3D
var env: Environment
var world_env: WorldEnvironment
var sky_mat: ShaderMaterial
var fog_enabled := false:
	set(v):
		fog_enabled = v
		if env != null:
			env.fog_enabled = v

var _sun_h := 1.0
var _moon_h := -1.0
var _night := 0.0
var _clock := ""
var _clock_min := -1
var _lamps: Array = []         # [Light3D, StandardMaterial3D or null]

var _g_zenith: Gradient
var _g_horizon: Gradient
var _g_glow: Gradient          # alpha = glow amount
var _g_sun: Gradient           # alpha = sun energy
var _g_ambient: Gradient       # alpha = ambient energy

func _ready() -> void:
	current = self
	add_to_group("daynight")   # Save.gd finds the clock through this group (time_of_day, day, set_time)
	_build_gradients()
	RenderingServer.directional_shadow_atlas_set_size(4096, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)   # soft edges hide the blocky stair-steps of the cascades
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = SKY_SHADER
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	sky.process_mode = Sky.PROCESS_MODE_REALTIME
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 5.0
	env.fog_enabled = fog_enabled
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_curve = 1.6
	env.fog_sky_affect = 0.0      # the sky shader draws its own horizon
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.glow_strength = 1.0
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.2
	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	add_child(world_env)
	sun = _make_light("Sun", 150.0, 0.2)
	moon = _make_light("Moon", 100.0, 0.25)
	moon.light_color = Color(0.58, 0.68, 1.0)
	set_time(time_of_day)

func _exit_tree() -> void:
	if current == self:
		current = null

func _make_light(n: String, shadow_dist: float, split1: float) -> DirectionalLight3D:
	var l := DirectionalLight3D.new()
	l.name = n
	l.shadow_enabled = true
	l.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	l.directional_shadow_max_distance = shadow_dist
	l.directional_shadow_split_1 = split1
	l.directional_shadow_blend_splits = true
	l.shadow_bias = 0.04
	l.shadow_normal_bias = 1.2
	l.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(l)
	return l

# ------------------------------------------------------------------ clock
func _process(dt: float) -> void:
	if running:
		advance(dt)

## Advances the clock by `dt` real seconds (x time_scale).
func advance(dt: float) -> void:
	time_of_day += dt * time_scale * 24.0 / day_length_s
	while time_of_day >= 24.0:
		time_of_day -= 24.0
		day += 1
	_apply()

func set_time(h: float) -> void:
	time_of_day = clampf(h, 0.0, 23.999)
	_apply()

## Sine of the sun's elevation: +1 overhead, 0 on the horizon, negative at night.
func sun_height() -> float:
	return _sun_h

func moon_height() -> float:
	return _moon_h

## True once the sun is ~6 degrees below the horizon (civil twilight over).
func is_night() -> bool:
	return _sun_h < -0.1

## 0 in full daylight .. 1 in the dark of night (smooth through twilight).
func night_factor() -> float:
	return _night

func clock_text() -> String:
	return _clock

## Street lamps / lit windows hook: the light is shown (and glow_mat emission enabled) while lamps_on. Cheap: no per-frame cost.
func register_lamp(l: Light3D, glow_mat: StandardMaterial3D = null) -> void:
	_lamps.append([l, glow_mat])
	_set_lamp(l, glow_mat, lamps_on)

func _set_lamp(l: Light3D, m: StandardMaterial3D, on: bool) -> void:
	if is_instance_valid(l):
		l.visible = on
	if m != null:
		m.emission_enabled = on

# ------------------------------------------------------------------ astronomy
func _sun_vec(h: float) -> Vector3:
	var ha := (h - 12.0) * TAU / 24.0
	var c := cos(ha)
	var up := SIN_LAT * SIN_DEC + COS_LAT * COS_DEC * c
	var east := -COS_DEC * sin(ha)
	var north := COS_LAT * SIN_DEC - SIN_LAT * COS_DEC * c
	return Vector3(east, up, -north)

static func _grad(keys: Array) -> Gradient:
	var g := Gradient.new()
	var offs := PackedFloat32Array()
	var cols := PackedColorArray()
	for k: Array in keys:
		offs.append(float(k[0]) / 24.0)
		cols.append(k[1])
	g.offsets = offs
	g.colors = cols
	return g

func _build_gradients() -> void:
	var night_z := Color(0.012, 0.018, 0.055)
	_g_zenith = _grad([[0.0, night_z], [4.2, Color(0.014, 0.022, 0.07)], [5.0, Color(0.06, 0.08, 0.20)], [5.7, Color(0.16, 0.24, 0.50)],
		[6.4, Color(0.20, 0.38, 0.74)], [8.0, Color(0.19, 0.42, 0.84)], [12.0, Color(0.17, 0.40, 0.84)], [16.5, Color(0.20, 0.41, 0.80)],
		[17.5, Color(0.21, 0.36, 0.68)], [18.2, Color(0.17, 0.24, 0.48)], [18.9, Color(0.09, 0.11, 0.30)], [19.7, Color(0.04, 0.05, 0.16)],
		[21.0, Color(0.015, 0.02, 0.07)], [24.0, night_z]])
	var night_h := Color(0.035, 0.05, 0.11)
	_g_horizon = _grad([[0.0, night_h], [4.2, Color(0.04, 0.055, 0.12)], [5.0, Color(0.16, 0.14, 0.26)], [5.5, Color(0.55, 0.38, 0.45)],
		[5.9, Color(0.95, 0.58, 0.42)], [6.4, Color(0.96, 0.74, 0.58)], [7.2, Color(0.82, 0.80, 0.80)], [8.5, Color(0.68, 0.80, 0.92)],
		[12.0, Color(0.70, 0.82, 0.95)], [16.5, Color(0.74, 0.82, 0.92)], [17.5, Color(0.96, 0.80, 0.62)], [18.1, Color(1.0, 0.58, 0.32)],
		[18.6, Color(0.80, 0.38, 0.34)], [19.2, Color(0.38, 0.24, 0.38)], [20.0, Color(0.12, 0.12, 0.26)], [21.0, Color(0.045, 0.06, 0.13)],
		[24.0, night_h]])
	_g_glow = _grad([[0.0, Color(0.4, 0.3, 0.6, 0.0)], [4.8, Color(0.5, 0.3, 0.6, 0.0)], [5.4, Color(0.95, 0.40, 0.45, 0.45)],
		[5.9, Color(1.0, 0.50, 0.22, 0.95)], [6.6, Color(1.0, 0.66, 0.42, 0.5)], [7.8, Color(1.0, 0.8, 0.6, 0.0)],
		[16.8, Color(1.0, 0.75, 0.5, 0.0)], [17.6, Color(1.0, 0.62, 0.30, 0.35)], [18.2, Color(1.0, 0.42, 0.16, 0.95)],
		[18.8, Color(0.95, 0.28, 0.30, 0.75)], [19.5, Color(0.5, 0.2, 0.4, 0.35)], [20.3, Color(0.3, 0.2, 0.4, 0.0)],
		[24.0, Color(0.4, 0.3, 0.6, 0.0)]])
	_g_sun = _grad([[0.0, Color(1, 0.4, 0.2, 0.0)], [5.3, Color(1.0, 0.4, 0.2, 0.0)], [5.9, Color(1.0, 0.56, 0.30, 0.55)],
		[6.6, Color(1.0, 0.74, 0.50, 0.95)], [7.6, Color(1.0, 0.88, 0.72, 1.15)], [9.0, Color(1.0, 0.95, 0.85, 1.25)],
		[12.0, Color(1.0, 0.97, 0.92, 1.3)], [15.0, Color(1.0, 0.95, 0.86, 1.25)], [16.8, Color(1.0, 0.85, 0.66, 1.05)],
		[17.6, Color(1.0, 0.68, 0.40, 0.9)], [18.1, Color(1.0, 0.48, 0.20, 0.55)], [18.5, Color(1.0, 0.34, 0.14, 0.12)],
		[18.8, Color(1.0, 0.3, 0.1, 0.0)], [24.0, Color(1, 0.4, 0.2, 0.0)]])
	var night_a := Color(0.28, 0.36, 0.60, 0.55)
	_g_ambient = _grad([[0.0, night_a], [4.2, night_a], [5.2, Color(0.40, 0.42, 0.60, 0.55)], [5.9, Color(0.75, 0.62, 0.62, 0.7)],
		[6.6, Color(0.70, 0.74, 0.85, 0.85)], [8.0, Color(0.66, 0.72, 0.82, 0.95)], [12.0, Color(0.64, 0.70, 0.80, 1.0)],
		[16.5, Color(0.62, 0.72, 0.90, 0.95)], [17.6, Color(0.80, 0.68, 0.65, 0.8)], [18.2, Color(0.80, 0.55, 0.55, 0.65)],
		[18.8, Color(0.55, 0.42, 0.55, 0.55)], [19.5, Color(0.35, 0.38, 0.62, 0.55)], [21.0, night_a], [24.0, night_a]])

# ------------------------------------------------------------------ the whole look, from time_of_day
func _apply() -> void:
	if env == null:
		return
	var f := time_of_day / 24.0
	var sv := _sun_vec(time_of_day)
	var mv := (-sv).rotated(Vector3.UP, 0.5)
	_sun_h = sv.y
	_moon_h = mv.y
	_night = 1.0 - smoothstep(-0.22, 0.03, _sun_h)

	var sc := _g_sun.sample(f)
	var sun_e := sc.a * smoothstep(-0.03, 0.08, _sun_h)
	sun.visible = sun_e > 0.01
	sun.light_energy = sun_e
	sun.light_color = Color(sc.r, sc.g, sc.b)
	sun.look_at_from_position(Vector3.ZERO, -sv, Vector3.UP if absf(sv.y) < 0.99 else Vector3.RIGHT)
	var moon_e := MOON_ENERGY * smoothstep(0.0, 0.15, _moon_h) * _night
	moon.visible = moon_e > 0.01
	moon.light_energy = moon_e
	moon.look_at_from_position(Vector3.ZERO, -mv, Vector3.UP if absf(mv.y) < 0.99 else Vector3.RIGHT)

	var zen := _g_zenith.sample(f)
	var hor := _g_horizon.sample(f)
	var glow := _g_glow.sample(f)
	var amb := _g_ambient.sample(f)
	env.ambient_light_color = Color(amb.r, amb.g, amb.b)
	env.ambient_light_energy = amb.a
	env.ambient_light_sky_contribution = 0.3 * (1.0 - _night)   # low: indoors and shade must not turn zenith-blue
	env.tonemap_exposure = lerpf(1.0, 1.35, _night)

	# fog follows the horizon colour; thicker at night and in the morning mist (~4:30-7:30)
	var lum := hor.r * 0.3 + hor.g * 0.5 + hor.b * 0.2
	var mist := exp(-pow((time_of_day - 6.0) / 1.5, 2.0)) * 0.9
	var k := maxf(mist, _night * 0.55)
	env.fog_light_color = hor.lerp(Color(lum, lum, lum), 0.15).lerp(Color(0.80, 0.82, 0.86), mist * 0.5)
	env.fog_depth_begin = lerpf(FOG_BEGIN_DAY, 25.0, k)
	env.fog_depth_end = lerpf(FOG_END_DAY, 200.0, k)

	var sun_vis := smoothstep(-0.12, 0.0, _sun_h)
	var lit := Color(sc.r, sc.g, sc.b).lerp(Color(0.5, 0.58, 0.85), _night) * lerpf(1.0, 0.16, _night)
	var star_ang := (time_of_day / 24.0 + day * 0.0027) * TAU
	var m := sky_mat
	m.set_shader_parameter(&"sun_dir", sv)
	m.set_shader_parameter(&"moon_dir", mv)
	m.set_shader_parameter(&"zenith_col", Color(zen.r, zen.g, zen.b))
	m.set_shader_parameter(&"horizon_col", Color(hor.r, hor.g, hor.b))
	m.set_shader_parameter(&"ground_col", Color(hor.r * 0.45, hor.g * 0.45, hor.b * 0.45))
	m.set_shader_parameter(&"glow_col", Color(glow.r, glow.g, glow.b))
	m.set_shader_parameter(&"glow_amt", glow.a)
	m.set_shader_parameter(&"sun_col", Color(sc.r, sc.g, sc.b))
	m.set_shader_parameter(&"sun_vis", sun_vis)
	m.set_shader_parameter(&"moon_vis", smoothstep(0.0, 0.08, _moon_h) * smoothstep(0.1, 0.8, _night))
	m.set_shader_parameter(&"star_vis", smoothstep(0.35, 0.95, _night))
	m.set_shader_parameter(&"star_rot", Basis(Vector3(0.0, SIN_LAT, -COS_LAT), -star_ang))
	m.set_shader_parameter(&"cloud_cover", cloud_cover)
	m.set_shader_parameter(&"cloud_lit", lit)
	m.set_shader_parameter(&"cloud_dark", Color(zen.r, zen.g, zen.b).lerp(Color.WHITE, 0.35) * lerpf(0.65, 0.5, _night))

	var want_lamps := _night > 0.5
	if want_lamps != lamps_on:
		lamps_on = want_lamps
		_lamps = _lamps.filter(func(e: Array) -> bool: return is_instance_valid(e[0]))   # buildings come and go
		for e: Array in _lamps:
			_set_lamp(e[0], e[1], lamps_on)
		lamps_changed.emit(lamps_on)
	var mins := int(time_of_day * 60.0)
	if mins != _clock_min:
		_clock_min = mins
		@warning_ignore("integer_division")
		_clock = "%02d:%02d  Day %d" % [mins / 60, mins % 60, day]
