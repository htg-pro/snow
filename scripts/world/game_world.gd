extends Node3D
## GameWorld — rebuilds the original's data-driven stage exactly like
## StageManager.CreateStage: chains fields from stage_content, inserts the
## gimmick after each field, spawns player + up to 4 rivals (npc_id_list),
## and finishes with the Normal goal gimmick.
##
## Presentation is 2.5D: solid 3D track, characters as billboard sprites.

signal run_finished(win: bool)
signal snow_changed(count: int)

const FieldSpec := preload("res://scripts/world/field_builder.gd")
const Racer := preload("res://scripts/world/racer.gd")
const CameraRig := preload("res://scripts/world/camera_rig.gd")
const SkinMeshes := preload("res://scripts/world/skin_meshes.gd")
const Visuals := preload("res://scripts/world/visuals.gd")
const WorldPresentation := preload("res://scripts/world/world_presentation.gd")

var level
var player: Racer
var rivals: Array = []
var camera_rig: CameraRig
var track_length := 0.0

var _racers_root: Node3D
var _track_root: Node3D
var _goal_z := 0.0
var _finished := false
var _barrels: Array = []
var _barrels_scanned := false
var _barrel_t := 0.0
var _goal_active := false
var _goal_ball: MeshInstance3D
var _goal_snow := 0
var _goal_reached_cubes := 0
var _goal_cubes: Array = []


func _ready() -> void:
	_track_root = Node3D.new()
	_track_root.name = "Track"
	add_child(_track_root)
	_racers_root = Node3D.new()
	_racers_root.name = "Racers"
	add_child(_racers_root)
	camera_rig = CameraRig.new()
	add_child(camera_rig)
	_build_level()


func _build_level() -> void:
	level = GameState.current_level()
	WorldPresentation.add_to(self, level.bg_id)
	var builder := FieldSpec.new()
	var z := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = level.id * 9973

	# start platform
	z = builder.build_start(_track_root, z)

	for i in level.fields.size():
		var lf = level.fields[i]
		var shape := MasterData.field_name(lf.field_id)
		var dim := _shape_size(shape)
		z = builder.build_field(_track_root, z, dim.x, dim.y, rng, shape)
		# items on this field
		if lf.show_speedup:
			builder.spawn_item(_track_root, z - dim.y * 0.5, "speedup")
		if lf.show_needle:
			builder.spawn_item(_track_root, z - dim.y * 0.6, "needle")
		if lf.show_shortcut and i > 0:
			builder.spawn_item(_track_root, z - dim.y * 0.7, "shortcut", level, i)
		# the gimmick that follows this field (gap/bridge/skate/stair/...)
		if lf.gimmick_id > 0:
			var gname := MasterData.gimmick_name(lf.gimmick_id)
			z = builder.build_gimmick(_track_root, z, gname)
		# after-gimmick: the exit ride (Gondora / SkiJump / Trolley)
		if lf.after_gimmick_id > 0:
			var aname := MasterData.after_gimmick_name(lf.after_gimmick_id)
			z = builder.build_after_gimmick(_track_root, z, aname)

	_goal_z = z
	z = builder.build_goal(_track_root, z)
	track_length = z
	builder.build_environment(_track_root, level.bg_id, track_length)

	_spawn_racers()
	camera_rig.goal_z = _goal_z
	camera_rig.snap_to(player)
	player.fell.connect(_on_player_fell)


func _on_player_fell() -> void:
	# fall animation: sink until below the kill plane, then end the run
	var t := get_tree().create_timer(0.8)
	t.timeout.connect(func():
		if not _finished:
			_finish(false))


func _shape_size(shape: String) -> Vector2:
	# "Rectangle_20x24" -> (20, 24); Dumbbell/Hall/Candy carry their own dims
	if "_" in shape:
		var dims := shape.get_slice("_", 1)
		if "x" in dims:
			return Vector2(float(dims.get_slice("x", 0)), float(dims.get_slice("x", 1)))
	match shape:
		"Dumbbell": return Vector2(20, 24)
		"Hall": return Vector2(24, 24)
		"Candy": return Vector2(30, 30)
	return Vector2(20, 24)


func _spawn_racers() -> void:
	player = Racer.new()
	player.setup_as_player(SaveData.selected_skin)
	_racers_root.add_child(player)
	player.snow_changed.connect(func(c): snow_changed.emit(c))

	var lane_x := [-6.0, -2.0, 2.0, 6.0]
	for i in mini(level.npc_ids.size(), 4):
		var npc_id: int = level.npc_ids[i]
		if npc_id <= 0:
			continue
		var profile := MasterData.npc_profile(npc_id)
		if profile.is_empty():
			continue
		var rival := Racer.new()
		# rival skin id cycles shop skins (release order); NPC body color
		# cycles the 3 NPC materials (green/blue/purple) like the original.
		var skin_id := _npc_skin_id(i)
		rival.setup_as_npc(profile, MasterData.npc_display_name(), Racer.NPC_COLORS[i % 3], skin_id, i + 1)
		rival.position = Vector3(lane_x[i], 0, -1.5 - i * 1.2)
		_racers_root.add_child(rival)
		rivals.append(rival)


func _skin_sprite(skin_id: int) -> Texture2D:
	var name := "skin_default"
	for d in MasterData.skins():
		if int(d["id"]) == skin_id:
			name = "skin_" + str(d["name"]).to_snake_case()
			if name == "skin_new_year_elf":
				name = "skin_elf"
			if name == "skin_hyper_casual":
				name = "skin_default"
			break
	return _load_tex("res://assets/sprites/characters/%s/portrait.png" % name)


func _npc_skin_id(slot: int) -> int:
	# rivals wear the shop skins in release order (2..9), cycling by slot
	var ordering := [5, 3, 7, 6, 8, 9, 2, 4]
	return ordering[slot % ordering.size()]


func _load_tex(path: String) -> Texture2D:
	var t := load(path)
	return t if t else preload("res://assets/sprites/characters/skin_default/portrait.png")


func _physics_process(delta: float) -> void:
	if _finished or player == null:
		return
	GameState.tick_speedup(delta)
	_tick_barrels(delta)

	if _goal_active:
		_tick_goal(delta)
		return

	player.tick_player(delta, _track_root)
	for r in rivals:
		r.tick_npc(delta, player, _track_root, track_length)
	# Snowball combat: resolve each pair once; strictly larger balls win.
	for r in rivals:
		player.try_knock(r)
	for i in rivals.size():
		for j in range(i + 1, rivals.size()):
			rivals[i].try_knock(rivals[j])
	Sfx.walk_tick(delta, player.is_moving)

	if player.position.z >= _goal_z and player.position.y <= 0.05:
		_start_goal_sequence()
	elif player.position.y < -12.0:
		_finish(false)


## CircusMagma barrels sweep back and forth across the magma lane so the safe
## gaps open and close as the racers run through (original: rotating obstacles).
func _tick_barrels(delta: float) -> void:
	_barrel_t += delta
	if _barrels.is_empty():
		if _barrels_scanned:
			return
		_barrels_scanned = true
		for g in _track_root.get_children():
			if g.has_meta("gimmick") and str(g.get_meta("gimmick")) == "circus":
				for b in g.get_children():
					if b.has_meta("barrel"):
						_barrels.append(b)
	for b in _barrels:
		if not is_instance_valid(b):
			continue
		var span: float = float(b.get_meta("sweep_span", 3.5))
		var spd: float = float(b.get_meta("sweep_speed", 1.0))
		var phase: float = float(b.get_meta("sweep_phase", 0.0))
		b.position.x = sin(_barrel_t * spd + phase) * span
		# roll about the sweep axis, matching the direction of travel
		b.rotation.y = cos(_barrel_t * spd + phase) * spd * 2.0


func _start_goal_sequence() -> void:
	if _goal_active or _finished:
		return
	_goal_active = true
	GameState.goto(GameState.State.GOAL_GIMMICK)
	_goal_snow = player.snow_count
	GameState.run_goal_snow = _goal_snow
	player.goal_reached = true
	player.visible = false
	camera_rig.goal_sequence = true
	camera_rig.use_goal_cam = true
	_goal_ball = MeshInstance3D.new()
	_goal_ball.name = "GoalBall"
	var mesh := SphereMesh.new()
	mesh.radius = 0.8
	mesh.height = 1.6
	mesh.radial_segments = 20
	mesh.rings = 10
	_goal_ball.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Visuals.SNOW
	mat.roughness = 0.92
	_goal_ball.material_override = mat
	var scale_value: float = maxf(1.0, Params.SNOW_BALL_DEFAULT_SCALE + Params.SNOW_BALL_SCALE_DIFF * maxi(_goal_snow - 1, 0))
	_goal_ball.scale = Vector3.ONE * scale_value
	_goal_ball.position = Vector3(0, 0.8 * scale_value, _goal_z)
	_racers_root.add_child(_goal_ball)
	_goal_cubes.clear()
	var goal_lane := _track_root.get_node_or_null("GoalGimmickNormal")
	if goal_lane:
		for child in goal_lane.get_children():
			if child.has_meta("rate_cube"):
				_goal_cubes.append(child)
	camera_rig.snap_to(_goal_ball)


func _tick_goal(delta: float) -> void:
	if _goal_ball == null or not is_instance_valid(_goal_ball):
		_finish(true)
		return
	var max_cubes := mini(10, _goal_snow / maxi(int(Params.NORMAL_GOAL_CONSUME_COUNT), 1))
	var stop_z := _goal_z + 3.5 + 3.0 * max_cubes
	_goal_ball.position.z = minf(stop_z, _goal_ball.position.z + Params.NORMAL_GOAL_BALL_SPEED * delta)
	_goal_ball.rotation.x -= delta * Params.NORMAL_GOAL_BALL_SPEED
	var passed := 0
	if _goal_ball.position.z >= _goal_z + 5.0:
		passed = clampi(int((_goal_ball.position.z - (_goal_z + 5.0)) / 3.0) + 1, 0, max_cubes)
	if passed > _goal_reached_cubes:
		var consume := maxi(int(Params.NORMAL_GOAL_CONSUME_COUNT), 1)
		for cube_index in range(_goal_reached_cubes, passed):
			if cube_index < _goal_cubes.size() and is_instance_valid(_goal_cubes[cube_index]):
				_goal_cubes[cube_index].visible = false
			Sfx.play("hit")
		_goal_reached_cubes = passed
		var remaining := maxi(_goal_snow - passed * consume, 0)
		var new_scale := maxf(0.35, Params.SNOW_BALL_DEFAULT_SCALE + Params.SNOW_BALL_SCALE_DIFF * maxi(remaining - 1, 0))
		_goal_ball.scale = Vector3.ONE * new_scale
		_goal_ball.position.y = 0.8 * new_scale
	if _goal_ball.position.z >= stop_z - 0.01:
		_finish(true)


func _finish(win: bool) -> void:
	_finished = true
	GameState.run_snow_peak = maxi(GameState.run_snow_peak, player.snow_count)
	if win:
		Sfx.play("cheer")
		Haptics.medium()
	else:
		Sfx.play("explosion")
		Haptics.heavy()
	run_finished.emit(win)
