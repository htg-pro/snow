extends CharacterBody3D
## Racer — the original's Character MVP condensed: movement (player swipe /
## NPC profile), the growing snowball (0.18 scale per snow, limit 20, spin
## 240 deg/s), snow gathering (+1 per snow_increase_distance meters) and the
## gimmick-zone rules (bridge/skate/circus drain snow; stairs/slope consume
## per step; items: speedup x1.5 for 15 s, needle pops, portal skips).

signal snow_changed(count: int)
signal fell

const SkinMeshes := preload("res://scripts/world/skin_meshes.gd")

## Character body colors, exact _Color values from the recovered materials
## Resources/materials/character/{Player,NPC1,NPC2,NPC3}.mat
const PLAYER_COLOR := Color(0.990566, 0.0, 0.0)
const NPC_COLORS := [
	Color(0.033430457, 1.0, 0.0),   # NPC1 green
	Color(0.057249546, 0.0, 1.0),   # NPC2 blue
	Color(0.46446085, 0.0, 1.0),    # NPC3 purple
]

var is_player := false
var character_id := 0          # 0 = player, 1..3 = NPC slot (drives the color)
var body_color := PLAYER_COLOR
var display_name := ""
var snow_count := 0
var snow_gather_progress := 0.0
var gather_distance := Params.SNOW_INCREASE_DISTANCE
var limit_snow := Params.LIMIT_SNOW_COUNT
var base_speed := Params.MOVE_SPEED
var rotate_speed := Params.ROTATE_SPEED
var alive := true
var goal_reached := false

# npc profile
var npc_research_min := 4
var npc_research_max := 8
var npc_change_dir_speed := 30.0
var npc_target_x := 0.0
var npc_decision_timer := 0.0
var npc_chase := false

var _sprite: Sprite3D
var _name: Label3D
var _ball: MeshInstance3D
var _patches: Array = []
var _gimmicks: Array = []
var _items: Array = []
var _steer := 0.0            # -1..1 from input
var _in_gimmick: Dictionary = {}
var _consumed_dist := 0.0
var _snow_frac := 0.0
var _air_time := 0.0
var _ball_spin := 0.0
var _lane := 0              # bridge chute lane (0 = player, 1..3 rival)
var _ride_phase := 0.0      # elapsed time in current ride/after-gimmick
var _ride_total := 0.0      # phase duration target
var _ride_skip := 0.0       # forward z given once a ride completes
var _bridge_road: MeshInstance3D  # active colored chute road
var _bridge_roads: Array = []      # one road for each bridge in this racer's lane
var _stair_frac := 0.0
var _slope_crested := false
var _trap_drain := 0.0


func setup_as_player(skin_id: int) -> void:
	is_player = true
	display_name = "You"
	character_id = 0
	body_color = PLAYER_COLOR
	_lane = 0
	limit_snow = Params.LIMIT_SNOW_COUNT
	# ReadyState gives the starting snow (boost_start_snow_count)
	snow_count = int(Params.BOOST_START_SNOW_COUNT)
	_set_snow(snow_count)
	_build_visual(skin_id, false)
	position = Vector3(0, 1.0, 0)


func _set_snow(c: int) -> void:
	snow_count = clampi(c, 0, limit_snow)
	_update_ball()
	snow_changed.emit(snow_count)


func setup_as_npc(profile: Dictionary, npc_name: String, color: Color, skin_id: int, slot: int) -> void:
	is_player = false
	display_name = npc_name
	character_id = slot
	body_color = color
	_lane = slot          # 1..3 -> rival chute lanes
	# NPCs gather from zero (no boost), tuned per-NpcDTO
	snow_count = 0
	npc_research_min = int(profile.get("research_min_snow_count", 4))
	npc_research_max = int(profile.get("research_max_snow_count", 8))
	limit_snow = int(profile.get("limit_snow_count", 8))
	base_speed = float(profile.get("move_speed", 6.0))
	rotate_speed = float(profile.get("rotate_speed", 30.0))
	gather_distance = float(profile.get("snow_increase_distance", 7.0))
	npc_change_dir_speed = float(profile.get("change_direction_speed", 30.0))
	npc_chase = randf() * 100.0 < float(profile.get("chase_probability", 100.0))
	_build_visual(skin_id, true)


func _build_visual(skin_id: int, is_npc: bool) -> void:
	add_to_group("racers")
	# solid-color character from the recovered OBJ meshes: body + skin parts,
	# all shaded with the player/NPC color material (exact _Color values).
	var mat := StandardMaterial3D.new()
	mat.albedo_color = body_color
	for mi in SkinMeshes.build_parts(skin_id, mat):
		add_child(mi)

	# name label billboard (original NameCanvas); hidden when test flag is off
	_name = Label3D.new()
	_name.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name.no_depth_test = true
	_name.font_size = 60
	_name.outline_size = 12
	_name.modulate = Color(1, 1, 1)
	_name.position = Vector3(0, 2.35, 0)
	_name.text = display_name
	add_child(_name)
	_set_name_label(display_name)

	_ball = MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.5
	sph.height = 1.0
	sph.radial_segments = 20
	sph.rings = 10
	_ball.mesh = sph
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.92, 0.95, 1.0)
	bmat.roughness = 0.9
	_ball.material_override = bmat
	_ball.position = Vector3(0, -0.2, 0.4)
	add_child(_ball)
	_update_ball()

	var col := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.4
	shape.height = 1.6
	col.shape = shape
	col.position = Vector3(0, 1.2, 0)
	add_child(col)


func _set_name_label(text: String) -> void:
	if _name == null or not is_instance_valid(_name):
		return
	_name.text = text
	_name.visible = Params.TEST_DISPLAY_CHARA_NAME == 1


func set_steer(v: float) -> void:
	_steer = clampf(v, -1.0, 1.0)


var is_moving := false


func tick_player(delta: float, track_root: Node3D) -> void:
	if not alive:
		return
	_cache_nodes(track_root)
	set_steer(_swipe_input())
	_common_move(delta, true)


func tick_npc(delta: float, player: Node3D, track_root: Node3D, _track_len: float) -> void:
	if not alive:
		return
	_cache_nodes(track_root)
	_npc_think(delta, player)
	_common_move(delta, false)


var _swipe_start := Vector2.ZERO
var _swiping := false
var _steer_from_events := 0.0
var _key_left := false
var _key_right := false


func _unhandled_input(event: InputEvent) -> void:
	if not is_player:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_swiping = true
			_swipe_start = event.position
		else:
			_swiping = false
			_steer_from_events = 0.0
	elif event is InputEventScreenDrag and _swiping:
		_steer_from_events = clampf((event.position.x - _swipe_start.x) / 160.0, -1.0, 1.0)
	elif event is InputEventMouseButton:
		if event.pressed:
			_swiping = true
			_swipe_start = event.position
		else:
			_swiping = false
			_steer_from_events = 0.0
	elif event is InputEventMouseMotion and _swiping:
		_steer_from_events = clampf((event.position.x - _swipe_start.x) / 160.0, -1.0, 1.0)
	elif event is InputEventKey:
		if event.keycode == KEY_A or event.keycode == KEY_LEFT:
			_key_left = event.pressed
		if event.keycode == KEY_D or event.keycode == KEY_RIGHT:
			_key_right = event.pressed


func _swipe_input() -> float:
	# continuous swipe steering (original: DynamicJoystick / TouchManager).
	if _key_left:
		return -1.0
	if _key_right:
		return 1.0
	return _steer_from_events


func _npc_think(delta: float, player: Node3D) -> void:
	# Original NpcInput: gather until inside the research band, then chase
	# the course; chance to shadow the player (chase_probability).
	npc_decision_timer -= delta
	if npc_decision_timer <= 0.0:
		npc_decision_timer = randf_range(0.6, 1.4)
		if snow_count >= npc_research_max or (npc_chase and snow_count >= npc_research_min):
			# aim at the player's lane or nearest snow patch
			if npc_chase and player != null and player.alive:
				npc_target_x = clampf(player.position.x + randf_range(-3, 3), -7, 7)
			else:
				var p := _nearest_patch_x()
				npc_target_x = clampf(p, -7, 7)
		else:
			var p := _nearest_patch_x()
			npc_target_x = clampf(p, -7, 7)


func _nearest_patch_x() -> float:
	var best := 0.0
	var best_d := INF
	for patch in _patches:
		var pz: float = patch.global_position.z
		if pz > position.z - 1.0 and pz < position.z + 26.0:
			var d := absf(pz - position.z - 8.0)
			if d < best_d:
				best_d = d
				best = patch.global_position.x
	if best_d == INF:
		best = randf_range(-6, 6)
	return best


func _common_move(delta: float, is_playing: bool) -> void:
	if goal_reached:
		return
	# knockdown stun: the original FallDown state stops movement briefly
	if _stun_timer > 0.0:
		_stun_timer -= delta
		is_moving = false
		return

	# rides (gondola/ski-jump/trolley) are timed — the character stays in place
	# while the ride carries it, then advances. No steering allowed inside.
	var gimmick := _active_gimmick()
	if not gimmick.is_empty() and (gimmick["kind"] == "gondora" or gimmick["kind"] == "skijump" or gimmick["kind"] == "trolley"):
		_ride_move(delta, gimmick)
		return

	# bridge: auto-run down the assigned chute, road stretches, snow drains.
	if not gimmick.is_empty() and gimmick["kind"] == "bridge":
		_bridge_move(delta, gimmick)
		return

	# leaving a slope re-arms the crest charge for the next one in the stage
	if gimmick.is_empty() or gimmick["kind"] != "slope":
		_slope_crested = false

	# horizontal steering (locked on slopes/stairs nav center line)
	var steer_speed := rotate_speed if is_player else npc_change_dir_speed
	var target_x: float
	if is_player:
		target_x = position.x + _steer * steer_speed * delta
	else:
		var dx := npc_target_x - position.x
		target_x = position.x + clampf(dx, -steer_speed * delta, steer_speed * delta)
	position.x = clampf(target_x, -7.4, 7.4)

	# forward speed (gimmick zones override)
	var speed := GameState.move_speed() if is_player else base_speed
	if not gimmick.is_empty():
		if gimmick["kind"] == "slope":
			# SlopeState: climb at slope_gimmick_forward_move_speed, then slide
			# down the far side at slope_gimmick_back_move_speed. Crossing the
			# crest costs slope_gimmick_consume_count snow (once).
			speed = _slope_speed(gimmick)
		else:
			speed = float(gimmick.get("speed", speed))

	var step := speed * delta
	position.z += step
	is_moving = step > 0.001

	# gravity / grounded: only when off a segment (fall into gap with no snow).
	if not _over_ground(position.z):
		velocity.y -= 22.0 * delta
		position.y += velocity.y * delta
		_air_time += delta
		if position.y < -13.0:
			_die()
			return
	else:
		position.y = move_toward(position.y, 0.0, 12.0 * delta)
		velocity.y = 0.0
		_air_time = 0.0

	# snow gathering: field surface (+1 per gather_distance m) and mounds
	if gimmick.is_empty() and _over_ground(position.z):
		snow_gather_progress += step
		while snow_gather_progress >= gather_distance:
			snow_gather_progress -= gather_distance
			if snow_count < limit_snow:
				snow_count += 1
				_update_ball()
				snow_changed.emit(snow_count)
	_collect_patches()

	# stairs consume snow per step (stair_gimmick_consume_count)
	if not gimmick.is_empty() and gimmick["kind"] == "stair":
		_stair_consume(delta, gimmick, step)
	# skate lanes and the circus floor drain snow per metre travelled
	# (skate_*_gimmick_consume_distance / circus_magma_gimmick_consume_distance)
	elif not gimmick.is_empty() and gimmick["kind"] in ["water", "magma", "circus"]:
		_drain_per_metre(float(gimmick.get("consume", 0.0)), step)
	# needle trap drains snow per snow_reduction_distance meters
	if _trap_drain > 0.0:
		_trap_drain -= step
		if _trap_drain <= 0.0:
			_trap_drain = Params.SNOW_REDUCTION_DISTANCE
			if snow_count > 0:
				snow_count -= 1
				_update_ball()
				snow_changed.emit(snow_count)

	# ball spin (240 deg/s at base scale)
	_ball_spin += deg_to_rad(Params.SNOW_BALL_ROTATE_SPEED) * delta
	_ball.rotation.z = -_ball_spin

	_check_items()


func _bridge_move(delta: float, gimmick: Dictionary) -> void:
	# BridgeState: auto-run the chute at bridge_gimmick_move_speed; steering
	# disabled. The colored road stretches under the racer as it advances;
	# 1 snow is consumed per bridge_gimmick_consume_distance meters built.
	var speed := float(gimmick.get("speed", Params.BRIDGE_GIMMICK_MOVE_SPEED))
	var consume := float(gimmick.get("consume", Params.BRIDGE_GIMMICK_CONSUME_DISTANCE))
	position.x = move_toward(position.x, _lane_x(), 10.0 * delta)
	var step := speed * delta
	position.z += step
	is_moving = true

	# consume snow while paving
	if snow_count > 0:
		_snow_frac += consume * step
		if _snow_frac >= 1.0:
			var take := int(_snow_frac)
			_snow_frac -= take
			snow_count = maxi(0, snow_count - take)
			_update_ball()
			snow_changed.emit(snow_count)
	# Choose the matching road for the bridge currently under this racer.
	_bridge_road = null
	for road in _bridge_roads:
		if road == null or not is_instance_valid(road):
			continue
		var start: float = float(road.get_meta("start", 0.0))
		var depth: float = float(road.get_meta("depth", 12.0))
		if position.z >= start - 0.5 and position.z <= start + depth + 0.5:
			_bridge_road = road
			break
	_stretch_bridge_road()
	if snow_count <= 0 and _over_ground(position.z) == false:
		_die()
		return

	# completed chute: continue to the field beyond automatically
	position.y = 0.0
	velocity.y = 0.0
	_ball_spin += deg_to_rad(Params.SNOW_BALL_ROTATE_SPEED) * delta
	_ball.rotation.z = -_ball_spin


func _stretch_bridge_road() -> void:
	# original UpdateRoadLength: road localScale.z = (posZ-startZ)/depth+0.02,
	# bridge "complete" at 0.97. Each racer stretches its own lane's road mesh.
	if _bridge_road == null or not is_instance_valid(_bridge_road):
		return
	var start: float = _bridge_road.get_meta("start", 0.0)
	var depth: float = float(_bridge_road.get_meta("depth", 12.0))
	var frac := (position.z - start) / depth + 0.02
	var scale := clampf(frac, 0.02, 1.0)
	_bridge_road.scale = Vector3(1, 1, scale if scale < 1.0 else 1.0)
	# keep the road centered under the racer as it grows from the gap start
	_bridge_road.position.z = start + depth * scale * 0.5


func _lane_x() -> float:
	# player (lane 0) center; rivals spread to their chute lanes
	match _lane:
		0: return 0.0
		1: return -5.0
		2: return 5.0
		_: return -10.0


func _ride_move(delta: float, gimmick: Dictionary) -> void:
	# GondoraState / SkiJumpState / TrolleyState: the ride carries the character
	# across the segment for a set duration (master params), elevating it; the
	# character is deposited at the far edge, then resumes Normal.
	var kind := str(gimmick["kind"])
	_ride_phase += delta
	is_moving = false
	# elevation while riding (gondola cabin / trolley cart / ski jump arc)
	position.y = 1.0 if kind == "trolley" else (1.2 if kind == "gondora" else 0.6)
	# advance through the segment over the ride duration
	var total := _ride_duration(gimmick, kind)
	var seg_len := maxf(gimmick["z1"] - gimmick["z0"], 1.0)
	position.z += seg_len * delta / maxf(total, 0.001)
	if _ride_phase >= total:
		_ride_phase = 0.0
		position.y = 0.0
		# Deposit just beyond the inclusive zone so the same ride cannot restart.
		position.z = float(gimmick["z1"]) + 0.05


func _ride_duration(gimmick: Dictionary, kind: String) -> float:
	match kind:
		"gondora":
			# distance / gondora_speed
			return maxf(gimmick["z1"] - gimmick["z0"], 1.0) / maxf(Params.GONDORA_SPEED, 0.1)
		"skijump":
			# ramp run at ski_speed, then the airborne arc (ski_jump_duration)
			return maxf(gimmick["z1"] - gimmick["z0"], 1.0) / maxf(Params.SKI_JUMP_SKI_SPEED, 0.1) \
				+ float(gimmick.get("duration", Params.SKI_JUMP_DURATION))
		"trolley":
			return float(gimmick.get("first", Params.TROLLEY_FIRST_DURATION)) \
				+ float(gimmick.get("middle", Params.TROLLEY_MIDDLE_DURATION)) \
				+ float(gimmick.get("last", Params.TROLLEY_LAST_DURATION)) \
				+ float(gimmick.get("jump_duration", Params.TROLLEY_JUMP_DURATION))
	return 3.0


func _stair_consume(delta: float, gimmick: Dictionary, step: float) -> void:
	# StairState: each climbed step costs stair_gimmick_consume_count snow.
	# The staircase has one step every 2 m of depth.
	var consume_count := int(gimmick.get("consume_count", Params.STAIR_GIMMICK_CONSUME_COUNT))
	_stair_frac += step / 2.0
	if _stair_frac >= 1.0:
		_stair_frac -= 1.0
		if snow_count > 0:
			snow_count = maxi(0, snow_count - consume_count)
			_update_ball()
			snow_changed.emit(snow_count)


## SlopeState speed: ascending the near face runs at the forward speed; past the
## crest the character slides down the far face at the (much faster) back speed.
## Crossing the crest costs slope_gimmick_consume_count snow, charged once.
func _slope_speed(gimmick: Dictionary) -> float:
	var node = gimmick.get("node")
	var top_z: float = gimmick["z1"]
	var up_speed := Params.SLOPE_GIMMICK_FORWARD_MOVE_SPEED
	var down_speed := Params.SLOPE_GIMMICK_BACK_MOVE_SPEED
	var cost := int(Params.SLOPE_GIMMICK_CONSUME_COUNT)
	if node != null and is_instance_valid(node):
		top_z = float(node.get_meta("top_z", top_z))
		up_speed = float(node.get_meta("speed_up", up_speed))
		down_speed = float(node.get_meta("speed_down", down_speed))
		cost = int(node.get_meta("consume_count", cost))
	if position.z < top_z:
		return up_speed
	if not _slope_crested:
		_slope_crested = true
		if snow_count > 0:
			snow_count = maxi(0, snow_count - cost)
			_update_ball()
			snow_changed.emit(snow_count)
	return down_speed


## Shared per-metre snow drain used by the skate lanes and the circus floor:
## 1 snow per `consume` metres travelled, accumulated fractionally so a slow
## frame never over-charges.
func _drain_per_metre(consume: float, step: float) -> void:
	if consume <= 0.0 or snow_count <= 0:
		return
	_snow_frac += consume * step
	if _snow_frac >= 1.0:
		var take := int(_snow_frac)
		_snow_frac -= take
		snow_count = maxi(0, snow_count - take)
		_update_ball()
		snow_changed.emit(snow_count)


func _collect_patches() -> void:
	for patch in _patches:
		if patch == null or not is_instance_valid(patch):
			continue
		if patch.has_meta("taken"):
			continue
		var d := Vector2(patch.global_position.x - position.x, patch.global_position.z - position.z)
		if d.length() < 2.2:
			patch.set_meta("taken", true)
			patch.visible = false
			if snow_count < limit_snow:
				snow_count += 1
				_update_ball()
				snow_changed.emit(snow_count)
				if is_player:
					Sfx.play("walk")


func _cache_nodes(track_root: Node3D) -> void:
	if not _patches.is_empty() or track_root == null:
		return
	for n in track_root.get_children():
		if n.has_meta("patch"):
			_patches.append(n)
		elif n.has_meta("gimmick") or n.has_meta("after"):
			var info := {"kind": str(n.get_meta("gimmick", n.get_meta("after", ""))), "node": n,
				"z0": n.global_position.z - float(n.get_meta("length", 14.0)) / 2.0,
				"z1": n.global_position.z + float(n.get_meta("length", 14.0)) / 2.0,
				"speed": float(n.get_meta("speed", 0.0)),
				"consume": float(n.get_meta("consume", 0.0)),
				"consume_count": int(n.get_meta("consume_count", 0)),
				"first": float(n.get_meta("first", 0.0)),
				"middle": float(n.get_meta("middle", 0.0)),
				"last": float(n.get_meta("last", 0.0)),
				"jump_duration": float(n.get_meta("jump_duration", 0.0)),
				"jump_power": float(n.get_meta("jump_power", 0.0)),
				"duration": float(n.get_meta("duration", 0.0)),
				"power": float(n.get_meta("power", 0.0))}
			_gimmicks.append(info)
		elif n.has_meta("item"):
			_items.append(n)
	for n in track_root.get_children():
		if n.has_meta("bridge_road") and int(n.get_meta("lane", 0)) == _lane:
			_bridge_roads.append(n)


func _active_gimmick() -> Dictionary:
	for g in _gimmicks:
		if position.z >= g["z0"] and position.z <= g["z1"]:
			# normal gimmicks need a positive speed to be "active"; rides use
			# their own phase timers and are matched by kind.
			if g["kind"] in ["gondora", "skijump", "trolley"]:
				return g
			if g["speed"] > 0.0:
				return g
	return {}


func _over_ground(z: float) -> bool:
	# gaps are only inside bridge gimmicks without snow
	for g in _gimmicks:
		if g["kind"] == "bridge" and z >= g["z0"] and z <= g["z1"]:
			return snow_count > 0
	return true


func _in_patch() -> bool:
	for patch in _patches:
		var d := Vector2(patch.global_position.x - position.x, patch.global_position.z - position.z)
		if d.length() < 2.6:
			return true
	return false


func _check_items() -> void:
	for item in _items:
		if item == null or not is_instance_valid(item):
			continue
		if item.global_position.distance_to(Vector3(position.x, item.global_position.y, position.z)) < 2.2:
			var kind := str(item.get_meta("item"))
			item.queue_free()
			_apply_item(kind, item)


func _apply_item(kind: String, item: Node3D) -> void:
	match kind:
		"speedup":
			GameState.speedup_timer = Params.MOVE_SPEEDUP_TIME
			Sfx.play("hyu")
			Haptics.light()
		"needle":
			# NeedleTrap: snow drains every snow_reduction_distance meters
			# walked on the spikes (not an instant halving).
			_trap_drain = Params.SNOW_REDUCTION_DISTANCE
			Sfx.play("hit")
			Haptics.heavy()
		"shortcut":
			if item.has_meta("skip_to"):
				position.z = maxf(position.z, float(item.get_meta("skip_to")))
				Sfx.play("skate")
				Haptics.light()
		"snowpiece":
			if snow_count < limit_snow:
				snow_count += 1
				_update_ball()
				snow_changed.emit(snow_count)


func _update_ball() -> void:
	if _ball == null:
		return
	if snow_count <= 0:
		_ball.visible = false
		return
	_ball.visible = true
	var s := Params.SNOW_BALL_DEFAULT_SCALE + Params.SNOW_BALL_SCALE_DIFF * (snow_count - 1)
	_ball.scale = Vector3(s, s, s)
	# ball rises scale_diff * count * 0.5 so it stays in front of the character
	_ball.position = Vector3(0, -0.2 + Params.SNOW_BALL_SCALE_DIFF * snow_count * 0.5, 0.4)


## Snowball combat (original CarrySnowBall): a strictly larger ball knocks
## the other character down (only in Normal state); the victim drops physics
## snow pieces worth +1 snow each to whoever picks them up.
func try_knock(other: Node3D) -> void:
	if other == null or not is_instance_valid(other):
		return
	if snow_count <= 0 or other.snow_count <= 0:
		return
	if absf(position.z - other.position.z) < 1.2 and absf(position.x - other.position.x) < 1.4:
		if snow_count > other.snow_count:
			other.knocked_out(snow_count)
		elif other.snow_count > snow_count:
			knocked_out(other.snow_count)


func knocked_out(by_count: int) -> void:
	if not alive:
		return
	var dropped: int = mini(int(snow_count / Params.SNOW_DROP_RATE), 8)
	snow_count = maxi(0, snow_count - dropped)
	_update_ball()
	snow_changed.emit(snow_count)
	Sfx.play("hit")
	if is_player:
		Haptics.heavy()
	# knockback + brief stun; the dropped pieces fall as pickups
	for i in dropped:
		_spawn_snow_piece()
	if snow_count <= 0 and by_count >= 0:
		# ball gone and beaten: fall down
		_stun_timer = 1.2


var _stun_timer := 0.0
var _piece_scene: PackedScene


func _spawn_snow_piece() -> void:
	if _piece_scene == null:
		var root := Node3D.new()
		var m := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = 0.35
		sph.height = 0.7
		sph.radial_segments = 8
		sph.rings = 4
		m.mesh = sph
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(1, 1, 1)
		m.material_override = mat
		root.add_child(m)
		root.set_meta("item", "snowpiece")
		_piece_scene = PackedScene.new()
		_piece_scene.pack(root)
		root.queue_free()
	var piece := _piece_scene.instantiate()
	piece.position = position + Vector3(randf_range(-2, 2), 1.5, randf_range(-1, 1))
	var placed := false
	if get_parent():
		get_parent().add_child(piece)
		placed = true
	# register the pickup with every racer on the course
	for r in get_tree().get_nodes_in_group("racers"):
		if r.has_method("_check_items") and "_items" in r:
			r._items.append(piece)


func _die() -> void:
	if not alive:
		return
	alive = false
	is_moving = false
	Sfx.play("explosion")
	fell.emit()
