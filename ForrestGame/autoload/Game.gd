extends Node
## Global game state + input map (actions are registered in code so project.godot stays tiny).

signal credits_requested
var world_seed := 126126

const ACTIONS := {
	"move_forward": [KEY_W], "move_back": [KEY_S], "move_left": [KEY_A], "move_right": [KEY_D],
	"jump": [KEY_SPACE], "interact": [KEY_F], "place": [KEY_E], "weld": [KEY_Z],
	"start_engine": [KEY_R], "enter_vehicle": [KEY_Q], "toggle_help": [KEY_F1], "toggle_debug": [KEY_F3],
	"accelerate": [KEY_W, KEY_UP], "brake_reverse": [KEY_S, KEY_DOWN],
	"steer_left": [KEY_A, KEY_LEFT], "steer_right": [KEY_D, KEY_RIGHT], "handbrake": [KEY_SPACE],
	"sprint": [KEY_SHIFT], "pour": [KEY_T], "draw": [KEY_Y], "release_mouse": [KEY_ESCAPE], "drop_weapon": [KEY_G],
	"headlights": [KEY_H], "flashlight": [KEY_L],
}

func _ready() -> void:
	for a in ACTIONS:
		if not InputMap.has_action(a):
			InputMap.add_action(a)
		for k in ACTIONS[a]:
			var e := InputEventKey.new()
			e.physical_keycode = k
			InputMap.action_add_event(a, e)
