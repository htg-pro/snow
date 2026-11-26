extends Node3D
## CameraRig — the original Cinemachine rig with the exact master-data
## offsets: follow (0, 9.5, -11) aim (0, 1.8, 0), switching to the goal
## framing when the player approaches the finish.

var camera: Camera3D
var target: Node3D
var goal_z := 9e9
var use_goal_cam := false
var goal_sequence := false


func _ready() -> void:
	camera = Camera3D.new()
	# Original Unity gameplay camera used a 60 degree vertical field of view.
	camera.fov = 60.0
	camera.near = 0.3
	camera.far = 260.0
	add_child(camera)
	camera.make_current()


func snap_to(node: Node3D) -> void:
	target = node
	_update(true)


func _physics_process(delta: float) -> void:
	if target == null:
		return
	if is_instance_valid(target):
		use_goal_cam = target.position.z > goal_z - 18.0
	_update(false, delta)


func _update(snap: bool, delta: float = 0.0) -> void:
	if target == null or not is_instance_valid(target):
		return
	var follow := Params.NORMAL_GOAL_GIM_CAM_FOLLOW_OFFSET if goal_sequence else (Params.GOAL_CAM_FOLLOW_OFFSET if use_goal_cam else Params.CAM_FOLLOW_OFFSET)
	var aim := Params.NORMAL_GOAL_GIM_CAM_AIM_OFFSET if goal_sequence else (Params.GOAL_CAM_AIM_OFFSET if use_goal_cam else Params.CAM_AIM_OFFSET)
	var cam_pos: Vector3 = target.position + Vector3(follow.x, follow.y, follow.z)
	var look_at: Vector3 = target.position + aim
	if snap:
		camera.global_position = cam_pos
	else:
		var w := clampf(delta * 6.0, 0.0, 1.0)
		camera.global_position = camera.global_position.lerp(cam_pos, w)
	camera.look_at(look_at)
