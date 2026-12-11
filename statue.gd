extends Node3D
## A second monke standing in the map, so you can see the model (in VR you only see your own arms).
## Delete it whenever you like.

@onready var avatar: MonkeAvatar = $MonkeAvatar


func _ready() -> void:
	var eyes := global_transform * Transform3D(Basis.IDENTITY, Vector3(0, 0.5, 0))
	var hands: Array[Transform3D] = [
		eyes * Transform3D(Basis.IDENTITY, Vector3(-0.3, -0.35, -0.25)),
		eyes * Transform3D(Basis.IDENTITY, Vector3(0.3, -0.35, -0.25))]
	avatar.pose(eyes, hands)
