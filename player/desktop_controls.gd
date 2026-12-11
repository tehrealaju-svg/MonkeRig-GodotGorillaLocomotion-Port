extends Node
## No headset? This drives the monke's hands from the keyboard so you can test your map on a PC.
## Click the window to grab the mouse (Esc lets go). Mouse = look, W/S = arm-walk, Space = hop,
## L = longer arms, R = respawn. It only moves the HANDS: the real locomotion does the moving.
## Does nothing in VR.

const MOUSE_SPEED := 0.003
const STROKES_PER_SEC := 1.6

var _phase := 0.0
var _hop := 0.0

@onready var player: MonkePlayer = get_parent()


func _ready() -> void:
	process_physics_priority = -1  # set the hands before the player steps


func _unhandled_input(e: InputEvent) -> void:
	if player.vr:
		return
	if e is InputEventMouseButton and e.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif e is InputEventKey and e.pressed and e.physical_keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif e is InputEventKey and e.pressed and not e.echo and e.physical_keycode == KEY_R:
		player.teleport(player.respawn_at)
	elif e is InputEventKey and e.pressed and not e.echo and e.physical_keycode == KEY_SPACE:
		_hop = 0.3
	elif e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		player.look_yaw -= e.relative.x * MOUSE_SPEED
		player.look_pitch = clampf(player.look_pitch - e.relative.y * MOUSE_SPEED, -1.4, 1.4)


func _physics_process(dt: float) -> void:
	if player.vr:
		return
	var walk := int(Input.is_physical_key_pressed(KEY_W)) - int(Input.is_physical_key_pressed(KEY_S))
	if _hop > 0.0:
		_hop -= dt
		# both hands: plant in front, then shove down and back
		var k := 1.0 - clampf(_hop / 0.3, 0.0, 1.0)
		var p := Vector3(0.25, -0.35, -0.35).lerp(Vector3(0.25, -0.75, 0.15), k)
		_set_hands(Vector3(-p.x, p.y, p.z), p)
	elif walk != 0:
		_phase += dt * STROKES_PER_SEC * walk
		_set_hands(_stroke(-0.28, _phase), _stroke(0.28, _phase + 0.5))
	else:
		_set_hands(Vector3(-0.28, -0.3, -0.45), Vector3(0.28, -0.3, -0.45))


## One arm-walk cycle: half pulling back along the ground, half swinging forward through the air.
func _stroke(x: float, t: float) -> Vector3:
	var p := fposmod(t, 1.0)
	if p < 0.5:
		return Vector3(x, -0.6, lerpf(-0.55, 0.05, p * 2.0))
	var k := (p - 0.5) * 2.0
	return Vector3(x, -0.6 + sin(k * PI) * 0.35, lerpf(0.05, -0.55, k))


func _set_hands(left: Vector3, right: Vector3) -> void:
	player.flat_local[0] = left
	player.flat_local[1] = right
