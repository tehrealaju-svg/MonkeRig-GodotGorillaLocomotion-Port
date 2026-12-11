class_name MonkePlayer
extends CharacterBody3D
## Gorilla arm-push movement (player/gorilla_locomotion.gd) with an OpenXR rig, from Banana Quest.
## Without a headset the hands sit at flat_local (player/desktop_controls.gd moves them).
##
## Select the MonkePlayer node in the editor to change the movement values below.

const WORLD_MASK := 1  # physics layer 1 = things you can touch
const HAND_RADIUS := 0.025
const HEAD_RADIUS := 0.15
const TOUCH_CURL := 0.35
const TRIGGER_TOUCH_CURL := 0.1

@export_group("Movement")
@export var jump_multiplier := 1.2  ## how much a push flings you
@export var max_jump_speed := 6.5  ## m/s: the fastest a fling can be
@export var velocity_limit := 0.4  ## m/s: pushes slower than this do not fling
@export var max_arm_length := 1.5  ## m from the head a hand can reach
@export var arm_length := 1.0  ## multiplies your reach (left stick click / L cycles 1.0 - 1.5)
@export var slide_factor := 0.03  ## how much planted hands slide
@export var gravity := 9.81
@export var body_friction := 0.6  ## sliding to a stop on the ground
@export var ice_friction := 0.015  ## on bodies with metadata surface = "ice"
@export var ice_grip := 0.2  ## share of a hand push that steers you on ice
@export var fall_limit := -30.0  ## below this height you respawn

@export_group("Turning (right stick)")
@export_enum("SNAP", "SMOOTH", "NONE") var turn_mode := "SNAP"
@export var snap_degrees := 52.5
@export var smooth_speed := 217.5  ## degrees per second

const ARM_STEPS := [1.0, 1.1, 1.2, 1.3, 1.4, 1.5]

var loco := GorillaLocomotion.new()
var vr := false
var curl: Array = [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0]]  # [grip, trigger, thumb] per hand
var flat_local: Array[Vector3] = [Vector3(-0.28, -0.3, -0.45), Vector3(0.28, -0.3, -0.45)]
var flat_basis: Array[Basis] = [Basis.IDENTITY, Basis.IDENTITY]
var look_yaw := 0.0
var look_pitch := 0.0
var respawn_at := Vector3.ZERO

var _origin: XROrigin3D
var _cam: XRCamera3D
var _flat_cam: Camera3D
var _ctrl: Array[XRController3D] = []
var _hand_shape := SphereShape3D.new()
var _snap_ready := true
var _last_targets: Array[Vector3] = []
var _arm_click := false
var _stale_dt := 0.0

@onready var avatar: MonkeAvatar = get_node_or_null("MonkeAvatar")


func _ready() -> void:
	collision_layer = 2
	collision_mask = WORLD_MASK
	respawn_at = global_position
	loco.world = self
	loco.minimum_raycast_distance = HAND_RADIUS
	loco.head_radius = HEAD_RADIUS
	loco.jump_multiplier = jump_multiplier
	loco.max_jump_speed = max_jump_speed
	loco.velocity_limit = velocity_limit
	loco.default_slide_factor = slide_factor
	var body := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.17  # the model's lower body
	cap.height = 0.51  # the eyes end up 0.5 m off the floor
	body.shape = cap
	body.position.y = -0.245
	add_child(body)
	var head := CollisionShape3D.new()
	var ball := SphereShape3D.new()
	ball.radius = HEAD_RADIUS
	head.shape = ball
	add_child(head)
	var xr := XRServer.find_interface("OpenXR")
	vr = xr != null and xr.is_initialized() and DisplayServer.get_name() != "headless"
	if vr:
		get_viewport().use_xr = true
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		_origin = XROrigin3D.new()
		add_child(_origin)
		_cam = XRCamera3D.new()
		_cam.near = 0.03
		_origin.add_child(_cam)
		for t in [&"left_hand", &"right_hand"]:
			var c := XRController3D.new()
			c.tracker = t
			c.pose = &"aim"
			_origin.add_child(c)
			_ctrl.append(c)
		var best := 0.0
		if xr.has_method("get_available_display_refresh_rates"):
			for r in xr.get_available_display_refresh_rates():
				if not OS.has_feature("android"):
					best = maxf(best, float(r))  # PCVR: the max rate
				elif best == 0.0 or absf(float(r) - 90.0) < absf(best - 90.0):
					best = float(r)  # Quest: 90 Hz (or the closest the headset offers)
		if best > 0.0:  # physics steps at the display rate: the body stops trailing the view
			xr.display_refresh_rate = best
			Engine.physics_ticks_per_second = int(best)  # MUST match the display, or the view judders while moving
	else:
		_flat_cam = Camera3D.new()
		_flat_cam.fov = 80
		_flat_cam.near = 0.03
		add_child(_flat_cam)
		_flat_cam.make_current()
	if avatar:
		avatar.set_first_person(true)  # the camera sits inside your own head


## Move the monke somewhere without flinging it.
func teleport(pos: Vector3) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	loco.reset(_targets())


func head_transform() -> Transform3D:
	if vr:
		return _cam.global_transform
	return _flat_cam.global_transform


func hand_transform(i: int) -> Transform3D:
	var b: Basis = _ctrl[i].global_transform.basis if vr else Basis(Vector3.UP, look_yaw) * flat_basis[i]
	if vr and not loco.touching[i]:  # a free hand uses this frame's tracking, not the last physics step
		return Transform3D(b, _tracked_hand(i))
	return Transform3D(b, loco.hand_pos[i])


func _targets() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for i in 2:
		if vr:
			curl[i] = _curl_from(_ctrl[i])
			out.append(_tracked_hand(i))
		else:
			out.append(reach_scaled(global_position, global_position + Basis(Vector3.UP, look_yaw) * flat_local[i]))
	return out


## Arm length: the hand's offset from the head times arm_length. The head itself is untouched.
func reach_scaled(head: Vector3, hand: Vector3) -> Vector3:
	return head + (hand - head) * arm_length


func _tracked_hand(i: int) -> Vector3:
	return reach_scaled(_cam.global_position, _ctrl[i].global_position)


func cycle_arm_length() -> void:
	var next := 0
	for k in ARM_STEPS.size():
		if is_equal_approx(ARM_STEPS[k], arm_length):
			next = (k + 1) % ARM_STEPS.size()
	arm_length = ARM_STEPS[next]
	loco.reset(_targets())  # no lurch: the hands jump to their new reach


func _unhandled_input(e: InputEvent) -> void:
	if not vr and e is InputEventKey and e.pressed and not e.echo and e.physical_keycode == KEY_L:
		cycle_arm_length()


func _process(_dt: float) -> void:
	if vr:
		var down := _ctrl[0].is_button_pressed(&"primary_click")  # left stick click
		if down and not _arm_click:
			cycle_arm_length()
		_arm_click = down
	if avatar:
		var hands: Array[Transform3D] = [hand_transform(0), hand_transform(1)]
		avatar.pose(head_transform(), hands, curl)


## Resting on a sensor curls part way; pressing goes the rest of the way.
func _curl_from(c: XRController3D) -> Array:
	var trig := c.get_float(&"trigger")
	var trig_touch := c.is_button_pressed(&"trigger_touch") or trig > 0.01
	var thumb_on := c.is_button_pressed(&"ax_touch") or c.is_button_pressed(&"by_touch") or c.is_button_pressed(&"primary_touch")
	var thumb_down := c.is_button_pressed(&"ax_button") or c.is_button_pressed(&"by_button") or c.is_button_pressed(&"primary_click")
	return [pow(c.get_float(&"grip"), 0.6),  # Quest grips have no touch sensor: light squeezes show early
		lerpf(TRIGGER_TOUCH_CURL, 1.0, trig) if trig_touch else 0.0,
		1.0 if thumb_down else (TOUCH_CURL if thumb_on else 0.0)]


func _physics_process(dt: float) -> void:
	if global_position.y < fall_limit:
		teleport(respawn_at)
	if vr:
		_origin.global_position += global_position - _cam.global_position
		_turn(dt)
	else:
		rotation = Vector3.ZERO
		_flat_cam.rotation = Vector3(look_pitch, look_yaw, 0)
	loco.max_arm_length = max_arm_length * arm_length
	var targets := _targets()
	# Frame drops: two physics ticks in one frame see the SAME tracked hands. Stepping twice logged a
	# zero-velocity sample (weak pushes / jumps = "grippy"); wait for fresh tracking, then step the whole dt.
	var stale := vr and _last_targets.size() == 2 and targets[0] == _last_targets[0] and targets[1] == _last_targets[1]
	var res: Dictionary
	if stale:
		_stale_dt += dt
		res = {"move": Vector3.ZERO, "stop": loco.touching[0] or loco.touching[1], "jump": null}
	else:
		res = loco.step(global_position, targets, global_position, dt + _stale_dt)
		_stale_dt = 0.0
	_last_targets = targets
	var ice := loco.any_touching() and on_ice()
	_push_body((res["move"] as Vector3) * (ice_grip if ice else 1.0))  # ice: hands barely steer
	var stop: bool = res["stop"]
	if stop and ice:
		velocity.y = 0.0  # momentum keeps going on ice
		stop = false
	elif stop:
		velocity = Vector3.ZERO
	if res["jump"] != null:
		velocity = res["jump"]
	if not stop or res["jump"] != null:
		velocity.y -= gravity * dt
		move_and_slide()
		if is_on_floor() and not stop:
			var n := get_floor_normal()
			var along := velocity - n * velocity.dot(n)
			var slow := (ice_friction if ice or on_ice() else body_friction) * gravity * n.y * dt
			velocity -= along if along.length() <= slow else along.normalized() * slow


## Arm pushes move the body, but the BODY (capsule under the head) can't be shoved into the
## ground or a wall: locomotion only checks the head ball, so lifting a planted hand used to
## sink you into the floor. The move stops at contact and slides along what it hit.
func _push_body(move: Vector3) -> void:
	if move.length_squared() < 1e-10:
		return
	var hit := move_and_collide(move, true, 0.001)
	if hit == null:
		global_position += move
		return
	var done := hit.get_travel()
	global_position += done
	var rest := (move - done).slide(hit.get_normal())
	if rest.length_squared() > 1e-10 and move_and_collide(rest, true, 0.001) == null:
		global_position += rest


## Right stick turning.
func _turn(dt: float) -> void:
	var x := _ctrl[1].get_vector2(&"primary").x
	if turn_mode == "NONE":
		return
	if turn_mode == "SMOOTH":
		if absf(x) > 0.3:
			_rotate_view(-smooth_speed * x * dt)
		return
	if absf(x) < 0.3:
		_snap_ready = true
		return
	if not _snap_ready or absf(x) < 0.7:
		return
	_snap_ready = false
	_rotate_view(-snap_degrees * signf(x))


func _rotate_view(degrees: float) -> void:
	var pivot := _cam.global_position
	var t := _origin.global_transform
	t.origin -= pivot
	t = t.rotated(Vector3.UP, deg_to_rad(degrees))
	t.origin += pivot
	_origin.global_transform = t
	loco.turn(degrees)


# --- The "world" GorillaLocomotion talks to (sphere / ray casts against Godot physics) ----------

## Physics.SphereCast with Unity's rules, for GorillaLocomotion: overlaps at the start are ignored.
func sphere_cast(origin: Vector3, radius: float, direction: Vector3, distance: float) -> Dictionary:
	if direction.length_squared() < 1e-12 or distance <= 0.0:
		return {}
	var dir := direction.normalized()
	var space := get_world_3d().direct_space_state
	_hand_shape.radius = radius
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _hand_shape
	q.collision_mask = WORLD_MASK
	var ex: Array[RID] = [get_rid()]
	for attempt in 4:  # one-sided: a face met from behind is skipped and the sweep goes on
		q.exclude = ex
		q.transform = Transform3D(Basis(), origin)
		q.motion = dir * distance
		var r := space.cast_motion(q)
		if r[1] >= 1.0 or r[1] <= 0.0:
			return {}
		var d: float = r[1] * distance
		q.transform = Transform3D(Basis(), origin + dir * d)
		q.motion = Vector3.ZERO
		var info := space.get_rest_info(q)
		if info.is_empty():
			return {"point": origin + dir * (d + radius), "normal": -dir, "distance": d, "collider": null}
		var c: Vector3 = origin + dir * d
		if behind_face(c, info["point"] - c, radius + 0.02):
			ex.append(info["rid"])
			continue
		return {"point": info["point"], "normal": info["normal"], "distance": d, "collider": instance_from_id(info["collider_id"])}
	return {}


## One-sided world for hands and the head check: a face only stops you from the side it renders on.
## True when `center` is behind the first surface along `toward` (within `reach`): the back of a
## trimesh face or inside a convex shape. The hand then phases through, and once it is out on the
## front side it collides as before. The body capsule is untouched, so you never fall through.
func behind_face(center: Vector3, toward: Vector3, reach: float) -> bool:
	if toward.length_squared() < 1e-12:
		return false
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(center, center + toward.normalized() * reach, WORLD_MASK, [get_rid()])
	q.hit_from_inside = true
	var any := space.intersect_ray(q)  # either side
	if any.is_empty():
		return false  # grazed an edge: keep it solid
	q.hit_back_faces = false
	q.hit_from_inside = false
	var front := space.intersect_ray(q)
	return front.is_empty() or center.distance_to(front["position"]) > center.distance_to(any["position"]) + 0.001


## Pushes a hand ball out of anything it overlaps. Unity's SphereCast ignores shapes already
## overlapping the start, so a hand that got inside ground used to follow through the floor.
func depenetrate(pos: Vector3, radius: float) -> Vector3:
	var space := get_world_3d().direct_space_state
	_hand_shape.radius = radius * 0.6  # only a real sink (>40% of the ball): resting contact and wall grips are left alone
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _hand_shape
	q.collision_mask = WORLD_MASK
	q.exclude = [get_rid()]
	q.margin = 0.0
	for it in 4:
		q.transform = Transform3D(Basis(), pos)
		var c := space.collide_shape(q, 8)
		if c.is_empty():
			break
		var push := Vector3.ZERO
		for k in range(0, c.size() - 1, 2):
			var v: Vector3 = c[k + 1] - c[k]  # our deepest point -> theirs: how far to move out
			if v.length_squared() > push.length_squared() and not behind_face(pos, -v, radius + 0.02):  # behind a face: leave it, it phases through
				push = v
		if push.length_squared() < 1e-10:
			break
		pos += push + push.normalized() * 0.0005
	return pos


## Is the hand ball at `to` (moved from `from` this tick) phasing through a face it met from behind?
## It stays a ghost (no grip, no push-out) until it is wholly clear of everything.
func phasing(was: bool, from: Vector3, to: Vector3, radius: float) -> bool:
	var space := get_world_3d().direct_space_state
	_hand_shape.radius = radius
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _hand_shape
	q.collision_mask = WORLD_MASK
	q.exclude = [get_rid()]
	q.margin = 0.0
	q.transform = Transform3D(Basis(), to)
	var c := space.collide_shape(q, 8)
	if c.is_empty():
		return false
	if was:
		return true
	for k in range(0, c.size() - 1, 2):
		if behind_face(to, c[k] - c[k + 1], radius + 0.02):
			return true
	return from.distance_squared_to(to) > 1e-10 and behind_face(from, to - from, from.distance_to(to))  # came up through a face this tick


func ray_cast(origin: Vector3, direction: Vector3, distance: float) -> Dictionary:
	if direction.length_squared() < 1e-12 or distance <= 0.0:
		return {}
	var q := PhysicsRayQueryParameters3D.create(origin, origin + direction.normalized() * distance, WORLD_MASK, [get_rid()])
	q.hit_back_faces = false  # one-sided like sphere_cast (Unity's queriesHitBackfaces default)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return {}
	return {"point": hit["position"], "normal": hit["normal"], "distance": origin.distance_to(hit["position"]), "collider": hit["collider"]}


## True when the thing under the body is ice (set metadata surface = "ice" on a StaticBody3D).
func on_ice() -> bool:
	var q := PhysicsRayQueryParameters3D.create(global_position, global_position + Vector3.DOWN * 2.5, WORLD_MASK, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return not hit.is_empty() and (hit["collider"] as Node).get_meta("surface", "") == "ice"
