class_name GorillaLocomotion
extends RefCounted
## Line-by-line port of the official Gorilla Locomotion (Another-Axiom/GorillaLocomotion,
## Player.cs, MIT). Same iterative sphere casts, slide factor, precision, head check,
## unstick check, velocity history and jump rules.
## Collision comes from `world`, an object with
##   sphere_cast(origin, radius, direction, distance) -> {} or {point, normal, distance, collider}
##   ray_cast(origin, direction, distance) -> {} or {point, normal, distance, collider}
## (Unity semantics: shapes already overlapping the start are ignored), so tests run headless.

const LEFT := 0
const RIGHT := 1

var world
var max_arm_length := 1.5
var unstick_distance := 1.0
var velocity_limit := 0.4
var max_jump_speed := 6.5
var jump_multiplier := 1.2  # was 1.1: a little extra fling (Ambrose)
var minimum_raycast_distance := 0.05
var default_slide_factor := 0.03
var default_precision := 0.995
var head_radius := 0.15
var velocity_history_size := 8  # the Gorilla Rig prefab's value
var disable_movement := false

var hand_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]  # lastLeft/RightHandPosition
var touching: Array[bool] = [false, false]                   # wasLeft/RightHandTouching
var ghost: Array[bool] = [false, false]  # phasing out through a face it met from behind (world.phasing): no collision till clear
var _last_head := Vector3.ZERO
var _last_position := Vector3.ZERO
var _history: Array[Vector3] = []
var _vel_index := 0
var _avg := Vector3.ZERO  # denormalizedVelocityAverage
var _started := false


func reset(hands: Array[Vector3]) -> void:
	hand_pos = [hands[0], hands[1]]
	touching = [false, false]
	ghost = [false, false]
	_started = false
	_history.clear()
	_avg = Vector3.ZERO


func any_touching() -> bool:
	return touching[LEFT] or touching[RIGHT]


func clamp_to_arm(head: Vector3, target: Vector3) -> Vector3:
	if (target - head).length() < max_arm_length:
		return target
	return head + (target - head).normalized() * max_arm_length


## Update(). head = head collider centre, raw = controller positions, body = rig position.
## Returns {move: Vector3 (add to the body), stop: bool (zero the velocity), jump: Vector3 or null}.
func step(head: Vector3, raw: Array[Vector3], body: Vector3, dt: float) -> Dictionary:
	if not _started:
		_started = true
		_last_head = head
		_last_position = body
		_history.resize(velocity_history_size)
		_history.fill(Vector3.ZERO)
		_vel_index = 0
	var cur: Array[Vector3] = [clamp_to_arm(head, raw[0]), clamp_to_arm(head, raw[1])]
	var colliding: Array[bool] = [false, false]
	var first: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var stop := false
	var start: Array[Vector3] = [hand_pos[0], hand_pos[1]]
	if world.has_method("depenetrate"):  # start every sweep from outside the ground (casts ignore overlaps)
		for i in 2:
			if not ghost[i]:
				hand_pos[i] = world.depenetrate(hand_pos[i], minimum_raycast_distance)
	for i in 2:
		if ghost[i]:
			continue
		var travel := cur[i] - hand_pos[i] + Vector3.DOWN * 2.0 * 9.8 * dt * dt
		var r: Variant = _iterative(hand_pos[i], minimum_raycast_distance, travel, default_precision, true)
		if r != null:
			first[i] = (hand_pos[i] - cur[i]) if touching[i] else (r - cur[i])
			stop = true
			colliding[i] = true
	var move: Vector3
	if (colliding[0] or touching[0]) and (colliding[1] or touching[1]):
		move = (first[0] + first[1]) / 2.0
	else:
		move = first[0] + first[1]
	# check valid head movement
	var hr: Variant = _iterative(_last_head, head_radius, head + move - _last_head, default_precision, false)
	if hr != null:
		move = hr - _last_head
		var d := head - _last_head + move
		if not world.ray_cast(_last_head, d, d.length() + head_radius * default_precision * 0.999).is_empty():
			move = _last_head - head
	# the rig moves with the body
	head += move
	cur[0] += move
	cur[1] += move
	_last_head = head
	for i in 2:
		var single := not ((colliding[0] or touching[0]) and (colliding[1] or touching[1]))
		var r: Variant = null if ghost[i] else _iterative(hand_pos[i], minimum_raycast_distance, cur[i] - hand_pos[i], default_precision, single)
		if r != null:
			hand_pos[i] = r
			colliding[i] = true
		else:
			hand_pos[i] = cur[i]
	if world.has_method("phasing"):  # one-sided world: a hand behind a face phases out without a yank
		for i in 2:
			ghost[i] = not colliding[i] and world.phasing(ghost[i], start[i], hand_pos[i], minimum_raycast_distance)
	if world.has_method("depenetrate"):  # a hand never rests inside ground; free the instant tracking rises
		for i in 2:
			if not ghost[i]:
				hand_pos[i] = world.depenetrate(hand_pos[i], minimum_raycast_distance)
	_store_velocities(body + move, dt)
	var jump: Variant = null
	if (colliding[0] or colliding[1]) and not disable_movement and _avg.length() > velocity_limit:
		jump = _avg.normalized() * max_jump_speed if _avg.length() * jump_multiplier > max_jump_speed else _avg * jump_multiplier
	# unstick a hand that got left far behind
	for i in 2:
		var to := cur[i] - head
		if colliding[i] and (cur[i] - hand_pos[i]).length() > unstick_distance \
				and world.sphere_cast(head, minimum_raycast_distance * default_precision, to, to.length() - minimum_raycast_distance).is_empty():
			hand_pos[i] = cur[i]
			colliding[i] = false
	touching = colliding
	return {"move": move, "stop": stop, "jump": jump}


## Riding something (the raft): everything moves with it, so the ride itself is no arm velocity.
func carry(d: Transform3D) -> void:
	for i in 2:
		hand_pos[i] = d * hand_pos[i]
	_last_head = d * _last_head
	_last_position = d * _last_position
	turn(rad_to_deg(d.basis.get_euler().y))


## Turn(): snap turn rotates the velocity history with the player.
func turn(degrees: float) -> void:
	var b := Basis(Vector3.UP, deg_to_rad(degrees))
	_avg = b * _avg
	for i in _history.size():
		_history[i] = b * _history[i]


func _store_velocities(pos: Vector3, dt: float) -> void:
	_vel_index = (_vel_index + 1) % velocity_history_size
	var oldest := _history[_vel_index]
	var v := (pos - _last_position) / maxf(dt, 1e-5)
	_avg += (v - oldest) / float(velocity_history_size)
	_history[_vel_index] = v
	_last_position = pos


static func _project_on_plane(v: Vector3, n: Vector3) -> Vector3:
	return v - n * v.dot(n)


func _iterative(start: Vector3, radius: float, movement: Vector3, precision: float, single_hand: bool) -> Variant:
	var hit := {}
	var c: Array = _collisions_sphere_cast(start, radius * precision, movement, precision)
	if c[0]:
		var end: Vector3 = c[1]
		hit = c[2]
		var first_pos := end
		var slip: float
		var col = hit.get("collider")
		if col is Object and col.has_meta("slip"):
			slip = col.get_meta("slip")
		else:
			slip = default_slide_factor if not single_hand else 0.001
		var proj := _project_on_plane(start + movement - first_pos, hit["normal"]) * slip
		c = _collisions_sphere_cast(end, radius, proj, precision * precision)
		if c[0]:
			return c[1]
		c = _collisions_sphere_cast(proj + first_pos, radius, start + movement - (proj + first_pos), precision * precision * precision)
		if c[0]:
			return c[1]
		return first_pos
	c = _collisions_sphere_cast(start, radius * precision * 0.66, movement.normalized() * (movement.length() + radius * precision * 0.34), precision * 0.66)
	if c[0]:
		return start
	return null


## [hit: bool, final_position, hit_info]
func _collisions_sphere_cast(start: Vector3, radius: float, movement: Vector3, precision: float) -> Array:
	var hit: Dictionary = world.sphere_cast(start, radius * precision, movement, movement.length() + radius * (1.0 - precision))
	if not hit.is_empty():
		var final: Vector3 = hit["point"] + hit["normal"] * radius
		var to := final - start
		var inner: Dictionary = world.sphere_cast(start, radius * precision * precision, to, to.length() + radius * (1.0 - precision * precision))
		if not inner.is_empty():
			final = start + to.normalized() * maxf(0.0, hit["distance"] - radius * (1.0 - precision * precision))
			hit = inner
		else:
			inner = world.ray_cast(start, to, to.length() + radius * precision * precision * 0.999)
			if not inner.is_empty():
				return [true, start, inner]
		return [true, final, hit]
	hit = world.ray_cast(start, movement, movement.length() + radius * precision * 0.999)
	if not hit.is_empty():
		return [true, start, hit]
	return [false, Vector3.ZERO, {}]
