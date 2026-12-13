class_name Credits
extends CanvasLayer
## In-game credits screen (F2). Texts are also in README.md.

const TEXT := """FORREST - CREDITS

Vehicle model
"Polski Fiat (Fiat 126p)" by Martin Trafas (Bexxie), Sketchfab - licence CC BY 4.0
https://sketchfab.com/3d-models/polski-fiat-fiat-126p-edc1b9d866484e048b4c54d917cca900
Modified: decimated, materials merged, rigged, textures recompressed.

Textures
PBR texture sets from ambientCG.com (Creative Commons CC0 1.0): Grass004, Ground037, Rock058, Rock064,
Asphalt031, Bark014, Bricks097, Concrete034, Planks037A, RoofingTiles013A, Metal038, Plastic013A, Wood099 and others
(full list in README.md).

Models and code
Weapons, parts, buildings, terrain and world generation: made for this game (Blender + procedural GDScript).

Built with Godot Engine 4 (MIT licence) and Blender.

[F2] close"""

var panel: Control

func _ready() -> void:
	layer = 30
	panel = ColorRect.new()
	(panel as ColorRect).color = Color(0, 0, 0, 0.82)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := Label.new()
	l.text = TEXT
	l.position = Vector2(160, 90)
	l.add_theme_font_size_override("font_size", 20)
	panel.add_child(l)
	add_child(panel)
	panel.visible = false

func toggle() -> void:
	panel.visible = not panel.visible
