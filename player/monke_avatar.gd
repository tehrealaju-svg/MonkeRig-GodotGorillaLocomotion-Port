class_name MonkeAvatar
extends Node3D
## The rigged monke (assets/models/monke.glb). Faces -Z. Call pose() every frame.
## Hand transforms use the OpenXR "aim" convention: -Z along the fingers, +Y out the thumb side,
## origin at the palm centre. Palms then face inward (left hand +X, right hand -X).

const EYE := Vector3(0, 2.35, -0.6)  # model units
const NECK := Vector3(0, 1.5, 0)
const PALM := 0.33  # wrist to palm centre, model units
const MAX_STRETCH := 2.0  # the arm mesh can lengthen up to this much
const MAX_TWIST := 15.0  # degrees the head can turn before the body follows

## Fur tint: multiplies the monke's texture. White = as modelled.
@export var fur_color := Color.WHITE
## Elbow direction in body space, right arm (x flips for the left): out, down, a little back.
@export var elbow_pole := Vector3(0.6, -1.0, 0.35)
## Finger curl of a closed hand, in degrees.
@export var open_base_deg := 80.0
@export var open_tip_deg := 80.0
@export var open_thumb_deg := 55.0

var _first_person := false
var _body_yaw := INF
var _head := -1
var _arm := [[], []]  # [upper, lower, hand] per side, 0 = left
var _len := [[0.0, 0.0], [0.0, 0.0]]
var _neutral := [Basis.IDENTITY, Basis.IDENTITY]  # aim-convention frame of each T-pose hand
var _curl := [[], []]  # [bone, axis, is_thumb] per side

@onready var skeleton: Skeleton3D = find_child("Skeleton3D", true, false)
@onready var model: Node3D = $Model


func _ready() -> void:
	_flat_look()
	_head = skeleton.find_bone("Head")
	for i in 2:
		var s := "L" if i == 0 else "R"
		_arm[i] = [skeleton.find_bone("UpperArm." + s), skeleton.find_bone("LowerArm." + s), skeleton.find_bone("Hand." + s)]
		var u: Vector3 = skeleton.get_bone_global_rest(_arm[i][0]).origin
		var l: Vector3 = skeleton.get_bone_global_rest(_arm[i][1]).origin
		var h: Vector3 = skeleton.get_bone_global_rest(_arm[i][2]).origin
		_len[i] = [u.distance_to(l), l.distance_to(h)]
		var fingers := Vector3(signf(h.x), 0, 0)  # T-pose: straight out to the side, thumb up
		_neutral[i] = Basis(Vector3.UP.cross(-fingers), Vector3.UP, -fingers)
		var palm := Vector3.FORWARD  # T-pose palms face the front (-Z)
		for n: String in ["Finger1.", "Finger1Tip.", "Finger2.", "Finger2Tip.", "Thumb."]:
			var b := skeleton.find_bone(n + s)
			var d := skeleton.get_bone_global_rest(b).basis.y.normalized()
			_curl[i].append([b, d.cross(palm).normalized(), n == "Thumb."])


## Matte, crisp-pixel materials (own copies, so each monke can have its own fur colour).
func _flat_look() -> void:
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(s) as BaseMaterial3D
			if m == null:
				continue
			var c := m.duplicate() as BaseMaterial3D
			c.roughness = 1.0
			c.metallic = 0.0
			c.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			c.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
			c.albedo_color *= fur_color
			mi.set_surface_override_material(s, c)


## First person: the head bone shrinks away, because the camera sits inside it.
func set_first_person(on: bool) -> void:
	_first_person = on


## head: HMD (eyes). hands: [left, right] world transforms.
## curl: [[grip, trigger, thumb] left, right], each 0..1.
func pose(head: Transform3D, hands: Array[Transform3D], curl := [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0]]) -> void:
	var fwd := -head.basis.z
	fwd.y = 0
	if fwd.length_squared() < 1e-4:
		fwd = -head.basis.y
		fwd.y = 0
	var s: float = absf(model.scale.x)
	var neck := head.origin - head.basis.orthonormalized() * ((EYE - NECK) * s)
	var yaw := atan2(-fwd.x, -fwd.z)
	if _body_yaw == INF:
		_body_yaw = yaw
	var twist := wrapf(yaw - _body_yaw, -PI, PI)
	var limit := deg_to_rad(MAX_TWIST)
	if absf(twist) > limit:
		_body_yaw += twist - signf(twist) * limit
	global_transform = Transform3D(Basis(Vector3.UP, _body_yaw), neck - NECK * s)
	var sk := skeleton.global_transform
	var skb := sk.basis.orthonormalized()
	var hr := skeleton.get_bone_global_rest(_head)
	var hb := (skb.inverse() * head.basis.orthonormalized()) * hr.basis
	if _first_person:
		hb = hb * Basis.from_scale(Vector3.ONE * 0.001)
	skeleton.set_bone_global_pose(_head, Transform3D(hb, hr.origin))
	for i in 2:
		_ik(i, sk.affine_inverse() * hands[i].origin, skb.inverse() * hands[i].basis.orthonormalized())
		_fingers(i, curl[i])


func _ik(i: int, palm_target: Vector3, aim: Basis) -> void:
	var upper: int = _arm[i][0]
	var lower: int = _arm[i][1]
	var hand: int = _arm[i][2]
	var a: float = _len[i][0]
	var b: float = _len[i][1]
	var shoulder := skeleton.get_bone_global_rest(upper).origin
	var wrist := palm_target + aim.z * PALM  # +Z runs from the fingers back to the wrist
	var to := wrist - shoulder
	var stretch := clampf(to.length() / (a + b - 0.001), 1.0, MAX_STRETCH)  # long arms reach the hand
	a *= stretch
	b *= stretch
	var d := clampf(to.length(), absf(a - b) + 0.001, a + b - 0.001)
	var dir := to.normalized() if to.length_squared() > 1e-8 else Vector3.DOWN
	wrist = shoulder + dir * d  # out of reach: the arm stops at full length
	var pole := elbow_pole * Vector3(-1.0 if i == 0 else 1.0, 1, 1)
	var perp := pole - dir * pole.dot(dir)
	perp = perp.normalized() if perp.length_squared() > 1e-6 else Vector3.DOWN
	var along := (a * a - b * b + d * d) / (2.0 * d)
	var elbow := shoulder + dir * along + perp * sqrt(maxf(a * a - along * along, 0.0))
	_aim(upper, shoulder, (elbow - shoulder).normalized(), stretch)
	_aim(lower, elbow, (wrist - elbow).normalized(), stretch)
	var rest := skeleton.get_bone_global_rest(hand).basis
	skeleton.set_bone_global_pose(hand, Transform3D(aim * _neutral[i].inverse() * rest, wrist))


func _aim(bone: int, origin: Vector3, d: Vector3, stretch := 1.0) -> void:
	var rest := skeleton.get_bone_global_rest(bone).basis
	var b := Basis(Quaternion(rest.y.normalized(), d)) * rest
	if stretch != 1.0:  # lengthen along the bone (its +Y); the hand's global pose is set after, so it stays unscaled
		b = b * Basis.from_scale(Vector3(1, stretch, 1))
	skeleton.set_bone_global_pose(bone, Transform3D(b, origin))


func _fingers(i: int, c: Array) -> void:
	for n in 5:
		var e: Array = _curl[i][n]
		var bone: int = e[0]
		# Finger1 + tip: top finger (trigger). Finger2 + tip: lower finger (grip). Then the thumb.
		var amount: float = c[2] if e[2] else (c[1] if n < 2 else c[0])
		var deg := open_thumb_deg if e[2] else (open_tip_deg if n % 2 == 1 else open_base_deg)
		var gr := skeleton.get_bone_global_rest(bone).basis.get_rotation_quaternion()
		var q := Quaternion(e[1], deg_to_rad(deg) * amount)
		var rest := skeleton.get_bone_rest(bone).basis.get_rotation_quaternion()
		skeleton.set_bone_pose_rotation(bone, rest * (gr.inverse() * q * gr))
