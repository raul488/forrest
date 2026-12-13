class_name Hud
extends CanvasLayer
## Crosshair, context prompt, toasts, debug line, help overlay. Built in code (no scene needed).

var prompt: Label
var carried: Label
var debug: Label
var toast: Label
var help: Panel
var crosshair: Label
var drive_root: Control
var speed_lbl: Label
var rpm_lbl: Label
var status_lbl: Label
var bars: Dictionary = {}
var coords: Label
var distance_lbl: Label
var coins_lbl: Label
var clock_lbl: Label
var health_lbl: Label
var weapon_lbl: Label
var death_lbl: Label
var flash_rect: ColorRect
var _hit_t := 0.0
var _flash_a := 0.0
var _toast_t := 0.0

const HELP_TEXT := """FORREST - CONTROLS
W A S D  move / drive        Shift  sprint        Space  jump / handbrake        Mouse  look
F        pick up / drop.  On a door: hold it without removing it, mouse wheel opens/closes it (Shift+F removes a car door)
T / Y    with the Spout (lounge) and a container in hand: T pours into what you aim at, Y draws from it
LMB hold drag a loose object in 3D (mouse wheel = pull closer / push away)
RMB hold push the object (or car) you are aiming at
LMB tap  attack with the equipped weapon (hold = automatic fire on the Scorpion).  R reload  G drop weapon  wheel / 1-9 switch weapon
         F on a weapon equips it, F on ammo adds it to your reserve.  Sledgehammer: LMB swing, smashes car windows.
         (R inside a driver seat still starts the engine)  If a loose object is under the crosshair a TAP attacks
         and a HOLD (>0.2 s) drags it; with an empty hand LMB always grabs
E        place the carried part on the highlighted slot (green = fits, red = does not)
Z        weld the carried / aimed loose item onto the vehicle;  Z on welded cargo = unweld
Q        enter / exit a vehicle        R  start the engine (driver seat)        H  headlights (in a car)        L  flashlight
Trailer:  carry its drawbar tip to a car's rear bumper and press E (F on the trailer unhitches).
Bicycle:  carry a rim to the frame's wheel, E; then a tyre onto that rim, E.  Q to ride (W pedal, S brake, A D steer, Shift sprint).
F1  this help      F2  credits      F3  debug info      F5 save      F9 load      Esc  release mouse

Assemble the Fiat: carry parts to the car, look for green ghost boxes, press E.
Wheels, engine, gearbox, radiator, battery, tank and a driver seat are required to drive."""

func _ready() -> void:
	layer = 10
	crosshair = Label.new()
	crosshair.text = "+"
	crosshair.add_theme_font_size_override("font_size", 22)
	crosshair.add_theme_color_override("font_outline_color", Color.BLACK)
	crosshair.add_theme_constant_override("outline_size", 4)
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	crosshair.grow_horizontal = Control.GROW_DIRECTION_BOTH
	crosshair.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(crosshair)
	prompt = _label(Control.PRESET_CENTER_BOTTOM, Vector2(-400, -110), Vector2(800, 40), HORIZONTAL_ALIGNMENT_CENTER)
	carried = _label(Control.PRESET_CENTER_BOTTOM, Vector2(-400, -150), Vector2(800, 30), HORIZONTAL_ALIGNMENT_CENTER)
	toast = _label(Control.PRESET_CENTER_TOP, Vector2(-400, 40), Vector2(800, 40), HORIZONTAL_ALIGNMENT_CENTER)
	debug = _label(Control.PRESET_TOP_LEFT, Vector2(12, 8), Vector2(700, 200), HORIZONTAL_ALIGNMENT_LEFT)
	debug.visible = false
	coords = _label(Control.PRESET_BOTTOM_RIGHT, Vector2(-330, -40), Vector2(320, 30), HORIZONTAL_ALIGNMENT_RIGHT)
	distance_lbl = _label(Control.PRESET_TOP_RIGHT, Vector2(-330, 10), Vector2(320, 30), HORIZONTAL_ALIGNMENT_RIGHT)
	distance_lbl.visible = false
	coins_lbl = _label(Control.PRESET_TOP_RIGHT, Vector2(-330, 38), Vector2(320, 30), HORIZONTAL_ALIGNMENT_RIGHT)
	coins_lbl.visible = false
	clock_lbl = _label(Control.PRESET_TOP_RIGHT, Vector2(-330, 66), Vector2(320, 30), HORIZONTAL_ALIGNMENT_RIGHT)
	health_lbl = _label(Control.PRESET_BOTTOM_LEFT, Vector2(20, -44), Vector2(300, 30), HORIZONTAL_ALIGNMENT_LEFT)
	weapon_lbl = _label(Control.PRESET_BOTTOM_RIGHT, Vector2(-430, -72), Vector2(420, 30), HORIZONTAL_ALIGNMENT_RIGHT)
	flash_rect = ColorRect.new()
	flash_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash_rect.color = Color(0.8, 0, 0, 0)
	add_child(flash_rect)
	death_lbl = _label(Control.PRESET_CENTER, Vector2(-400, -60), Vector2(800, 120), HORIZONTAL_ALIGNMENT_CENTER)
	death_lbl.add_theme_font_size_override("font_size", 28)
	death_lbl.visible = false
	_build_drive_panel()
	help = Panel.new()
	help.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	help.custom_minimum_size = Vector2(1060, 520)
	help.size = Vector2(1060, 520)
	help.position = Vector2(-530, -230)
	help.visible = false
	var hl := Label.new()
	hl.text = HELP_TEXT
	hl.position = Vector2(20, 14)
	help.add_child(hl)
	add_child(help)

func _label(preset: int, pos: Vector2, size: Vector2, align: int) -> Label:
	var l := Label.new()
	l.set_anchors_and_offsets_preset(preset)
	l.position = pos
	l.size = size
	l.horizontal_alignment = align as HorizontalAlignment
	l.add_theme_color_override("font_color", Color.WHITE)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 5)
	add_child(l)
	return l

func _build_drive_panel() -> void:
	drive_root = VBoxContainer.new()
	drive_root.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	drive_root.position = Vector2(20, -230)
	drive_root.visible = false
	add_child(drive_root)
	speed_lbl = Label.new()
	speed_lbl.add_theme_font_size_override("font_size", 40)
	_outline(speed_lbl)
	drive_root.add_child(speed_lbl)
	rpm_lbl = Label.new()
	_outline(rpm_lbl)
	drive_root.add_child(rpm_lbl)
	for n in ["FUEL", "OIL", "WATER", "TEMP", "BATT"]:
		var row := HBoxContainer.new()
		var l := Label.new()
		l.text = n
		l.custom_minimum_size = Vector2(70, 0)
		_outline(l)
		row.add_child(l)
		var b := ProgressBar.new()
		b.custom_minimum_size = Vector2(180, 16)
		b.show_percentage = false
		b.max_value = 1.0
		row.add_child(b)
		var vl := Label.new()
		_outline(vl)
		row.add_child(vl)
		drive_root.add_child(row)
		bars[n] = {"bar": b, "label": vl, "row": row}
	status_lbl = Label.new()
	_outline(status_lbl)
	drive_root.add_child(status_lbl)

func _outline(l: Label) -> void:
	l.add_theme_color_override("font_color", Color.WHITE)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 5)

func _set_bar(n: String, frac: float, text: String, show := true) -> void:
	var b: Dictionary = bars[n]
	b.row.visible = show
	b.bar.value = clampf(frac, 0.0, 1.0)
	b.label.text = text

## Driving HUD: speed, RPM (only if a tachometer is fitted), fuel, oil, water/temp, battery, engine state.
func update_drive(v: Vehicle) -> void:
	drive_root.visible = true
	var g := "R" if v.gear < 0 else str(v.gear + 1)
	speed_lbl.text = "%d km/h   gear %s" % [absf(v.speed_kmh()), g]
	rpm_lbl.visible = v.parts.has("tacho")
	rpm_lbl.text = "RPM %d / %d" % [v.rpm, float(v.engine_stat("max_rpm", 0.0))]
	var elec := v.fuel_type() == "electricity"
	var tf := v.slot_fluid("tank")
	_set_bar("FUEL", tf.amount / maxf(tf.cap, 0.1), "%.1f L %s" % [tf.amount, tf.type], v.parts.has("tank") and not elec)
	var of := v.slot_fluid("engine")
	_set_bar("OIL", of.amount / maxf(of.cap, 0.1), "%.1f/%.1f L" % [of.amount, of.cap], of.cap > 0.0)
	var rf := v.slot_fluid("radiator")
	_set_bar("WATER", rf.amount / maxf(rf.cap, 0.1), "%.1f/%.1f L %s" % [rf.amount, rf.cap, rf.type], v.parts.has("radiator"))
	_set_bar("TEMP", (v.temp_c - 20.0) / 110.0, "%d C" % int(v.temp_c), float(v.engine_stat("heat", 0.0)) > 0.0)
	_set_bar("BATT", v.battery_frac(), "%d%%" % int(v.battery_frac() * 100.0), v.parts.has("battery"))
	if v.engine_on:
		status_lbl.text = "ENGINE ON   mass %.0f kg   top %.0f km/h" % [v.mass, v.top_speed_kmh()]
	else:
		var why := v.start_issue()
		status_lbl.text = "ENGINE OFF - [R] to start" + (("\n" + (v.stall_reason if v.stall_reason != "" else why)) if (v.stall_reason != "" or why != "") else "")

func set_distance(m: float) -> void:
	distance_lbl.visible = true
	distance_lbl.text = "DISTANCE  %.2f km" % (m / 1000.0) if m >= 1000.0 else "DISTANCE  %d m" % int(m)

## "08:30  Day 1" (DayNight.clock_text(), only rebuilt once a minute).
func set_clock(text: String) -> void:
	clock_lbl.text = text

func set_health(h: float) -> void:
	health_lbl.text = "HEALTH  %d" % ceili(h)
	health_lbl.add_theme_color_override("font_color", Color(1, 0.35, 0.3) if h < 35.0 else Color.WHITE)

func set_weapon(t: String) -> void:
	weapon_lbl.text = t

## Red screen flash (damage); fades by itself.
func flash(c: Color) -> void:
	flash_rect.color = c
	_flash_a = c.a

func hit_marker() -> void:
	crosshair.add_theme_color_override("font_color", Color(1, 0.2, 0.2))
	_hit_t = 0.15

func show_death(t: String) -> void:
	death_lbl.text = t
	death_lbl.visible = true
	flash(Color(0.5, 0, 0, 0.6))

func hide_death() -> void:
	death_lbl.visible = false

func set_coins(c: int) -> void:
	coins_lbl.visible = c > 0 or coins_lbl.visible
	coins_lbl.text = "COINS  %d" % c

func hide_drive() -> void:
	drive_root.visible = false

func show_toast(text: String, secs := 3.0) -> void:
	toast.text = text
	_toast_t = secs

func toggle_help() -> void:
	help.visible = not help.visible

func _process(dt: float) -> void:
	if _hit_t > 0.0:
		_hit_t -= dt
		if _hit_t <= 0.0:
			crosshair.remove_theme_color_override("font_color")
	if _flash_a > 0.0 and not death_lbl.visible:
		_flash_a = maxf(_flash_a - dt * 1.2, 0.0)
		flash_rect.color.a = _flash_a
	if _toast_t > 0.0:
		_toast_t -= dt
		if _toast_t <= 0.0:
			toast.text = ""
