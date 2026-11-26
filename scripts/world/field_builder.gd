extends RefCounted
## FieldBuilder — constructs the track segments from the original field shapes
## (Rectangle WxD, Dumbbell, Hall, Candy) and every gimmick type, with the
## exact dimensions and consumption constants from the master data.
##
## Geometry uses the recovered OBJ meshes (assets/meshes/) where they exist:
## field shapes scale to their master dims; the trolley cart, gondola cabin
## and mine rails are the original meshes. Bridge chutes and goal lane are
## built from the exact recovered material colors.

const Visuals := preload("res://scripts/world/visuals.gd")
const SkinMeshes := preload("res://scripts/world/skin_meshes.gd")

const SNOW_TEX := preload("res://assets/sprites/gameplay/track/snow.png")
const LAVA_TEX := preload("res://assets/sprites/gameplay/track/lava.png")
const GOAL_TEX := preload("res://assets/sprites/gameplay/track/goal_banner.png")
const PORTAL_TEX := preload("res://assets/sprites/gameplay/portal/portal.png")

const SNOW := Visuals.SNOW
const ROAD_H := 0.5

# parallel bridge chutes: player red center, rivals green/blue/purple
const LANE_X := [0.0, -5.0, 5.0, -10.0]
const LANE_COLORS := [
	Visuals.PLAYER_MAT_COLOR,
	Visuals.NPC_COLORS[0],
	Visuals.NPC_COLORS[1],
	Visuals.NPC_COLORS[2],
]


func build_start(root: Node3D, z: float, w := 16.0, d := 14.0) -> float:
	_platform(root, Vector3(0, -ROAD_H / 2.0, z + d / 2.0 - 4), Vector3(w, ROAD_H, d), SNOW, SNOW_TEX, Vector2(w / 8.0, d / 8.0))
	return z + d - 4


func build_field(root: Node3D, z: float, w: float, d: float, rng: RandomNumberGenerator, shape: String) -> float:
	# The solid field plate (visual shape + walking surface). Complex shapes
	# use their extracted mesh (Dumbbell/Hall/Candy); rectangles are boxes.
	if shape in ["Dumbbell_20x24", "Hall_24x24", "Candy_30x30"]:
		_field_shape(root, z, w, d, shape)
	_platform(root, Vector3(0, -ROAD_H / 2.0, z + d / 2.0), Vector3(w, ROAD_H, d), SNOW, SNOW_TEX, Vector2(w / 8.0, d / 8.0))

	# snow patches where racers gather snow (original: SnowPatch areas)
	var patch_rows := int(d / 6.0)
	for i in patch_rows:
		var count := rng.randi_range(3, 6)
		for j in count:
			var px := rng.randf_range(-w / 2.0 + 1.5, w / 2.0 - 1.5)
			var pz := z + 3.0 + float(i) * 6.0 + rng.randf_range(-1.5, 1.5)
			_snow_patch(root, Vector3(px, 0.03, pz), rng.randf_range(1.6, 2.6))
	return z + d


func _field_shape(root: Node3D, z: float, w: float, d: float, shape: String) -> void:
	var path_map := {
		"Dumbbell_20x24": "field_dumbbell.obj",
		"Hall_24x24": "field_hall.obj",
		"Candy_30x30": "field_candy.obj",
	}
	var m := Visuals.mesh(Visuals.MESH_PROPS + path_map[shape])
	if m == null:
		return
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = Visuals.solid_mat(SNOW)
	# scale to the field's WxD (the OBJ is a 1-unit-tall plate centered at origin)
	mi.scale = Vector3(maxf(w / 2.0, 0.1), 1.0, maxf(d / 2.0, 0.1))
	mi.position = Vector3(0, 0, z + d / 2.0)
	root.add_child(mi)


func build_gimmick(root: Node3D, z: float, gname: String) -> float:
	var size := _gimmick_size(gname)
	var kind := gname.get_slice("_", 0)
	match kind:
		"Bridge":
			return _bridge(root, z, size)
		"SkateWater":
			return _skate(root, z, size, Visuals.ICE_BLUE, Params.SKATE_WATER_GIMMICK_MOVE_SPEED, "water")
		"SkateMagma":
			return _skate(root, z, size, Visuals.MAGMA, Params.SKATE_MAGMA_GIMMICK_MOVE_SPEED, "magma")
		"CircusMagma":
			return _circus_magma(root, z, size)
		"Stair":
			return _stairs(root, z, size)
		"Slope":
			return _slope(root, z, size)
	push_warning("unknown gimmick %s" % gname)
	return z + size


func _gimmick_size(gname: String) -> float:
	match gname.get_slice("_", 1):
		"S": return 12.0
		"M": return 18.0
		"L": return 24.0
	return 12.0


func _bridge(root: Node3D, z: float, length: float) -> float:
	# The signature gap: four parallel color-coded chutes (player red center,
	# rivals green/blue/purple). Each racer stretches its own road as it crosses
	# (see racer._bridge_move); snow is consumed to pave (0.6 per meter).
	var gap := Node3D.new()
	gap.name = "GimmickBridge"
	gap.position = Vector3(0, 0, z + length / 2.0)
	gap.set_meta("gimmick", "bridge")
	gap.set_meta("length", length)
	gap.set_meta("consume", Params.BRIDGE_GIMMICK_CONSUME_DISTANCE)
	gap.set_meta("speed", Params.BRIDGE_GIMMICK_MOVE_SPEED)
	gap.set_meta("start", z)
	root.add_child(gap)

	# the dark abyss between fields
	var abyss := MeshInstance3D.new()
	var ab := BoxMesh.new()
	ab.size = Vector3(30, 0.1, length)
	abyss.mesh = ab
	abyss.material_override = Visuals.solid_mat(Visuals.DARK_FLOOR)
	abyss.position = Vector3(0, -0.35, z + length / 2.0)
	root.add_child(abyss)

	# per-lane colored road (world-space), each starts collapsed at gap start
	for i in LANE_X.size():
		var road := MeshInstance3D.new()
		var rb := BoxMesh.new()
		rb.size = Vector3(4.4, 0.22, length)
		road.mesh = rb
		road.material_override = Visuals.solid_mat(LANE_COLORS[i % LANE_COLORS.size()])
		road.position = Vector3(LANE_X[i], -0.05, z)
		road.scale = Vector3(1, 1, 0.02)
		road.set_meta("bridge_road", true)
		road.set_meta("lane", i)
		road.set_meta("start", z)
		road.set_meta("depth", length)
		road.name = "BridgeRoad%d" % i
		root.add_child(road)

	# side guide rails at the outer edges
	_platform(root, Vector3(-12.5, -ROAD_H / 2.0, z + length / 2.0), Vector3(1, ROAD_H, length), Visuals.SNOW_GREY, null)
	_platform(root, Vector3(12.5, -ROAD_H / 2.0, z + length / 2.0), Vector3(1, ROAD_H, length), Visuals.SNOW_GREY, null)
	return z + length


func _skate(root: Node3D, z: float, length: float, col: Color, speed: float, kind: String) -> float:
	# SkateWater / SkateMagma: a fast lane (12 m/s) that still drains snow.
	var g := Node3D.new()
	g.name = "Gimmick" + kind.capitalize()
	g.position = Vector3(0, 0, z + length / 2.0)
	g.set_meta("gimmick", kind)
	g.set_meta("length", length)
	g.set_meta("speed", speed)
	g.set_meta("consume", Params.SKATE_WATER_GIMMICK_CONSUME_DISTANCE if kind == "water" else Params.SKATE_MAGMA_GIMMICK_CONSUME_DISTANCE)
	root.add_child(g)
	_platform(root, Vector3(0, -ROAD_H / 2.0 + 0.02, z + length / 2.0), Vector3(10, 0.1, length), col, LAVA_TEX if kind == "magma" else SNOW_TEX, Vector2(2, length / 6.0))
	return z + length


func _circus_magma(root: Node3D, z: float, length: float) -> float:
	var g := Node3D.new()
	g.name = "GimmickCircusMagma"
	g.position = Vector3(0, 0, z + length / 2.0)
	g.set_meta("gimmick", "circus")
	g.set_meta("length", length)
	g.set_meta("speed", Params.CIRCUS_MAGMA_GIMMICK_MOVE_SPEED)
	g.set_meta("consume", Params.CIRCUS_MAGMA_GIMMICK_CONSUME_DISTANCE)
	root.add_child(g)
	_platform(root, Vector3(0, -ROAD_H / 2.0, z + length / 2.0), Vector3(12, ROAD_H, length), Visuals.MAGMA, LAVA_TEX, Vector2(3, length / 6.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = int(z)
	for i in int(length / 7.0):
		var barrel := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.8
		cyl.bottom_radius = 0.8
		cyl.height = 1.6
		cyl.radial_segments = 10
		barrel.mesh = cyl
		barrel.material_override = Visuals.solid_mat(Color(0.35, 0.2, 0.15))
		barrel.position = Vector3(rng.randf_range(-4, 4), 0.8, -length / 2.0 + 4.0 + i * 7.0)
		# rolling barrels sweep across the magma lane; phase/speed vary per barrel
		# so the gaps between them open and close as you run through.
		barrel.rotation.z = PI / 2.0
		barrel.set_meta("barrel", true)
		barrel.set_meta("sweep_span", rng.randf_range(3.0, 4.5))
		barrel.set_meta("sweep_speed", rng.randf_range(0.7, 1.5))
		barrel.set_meta("sweep_phase", rng.randf_range(0.0, TAU))
		g.add_child(barrel)
	return z + length


func _stairs(root: Node3D, z: float, length: float) -> float:
	var g := Node3D.new()
	g.name = "GimmickStair"
	g.position = Vector3(0, 0, z + length / 2.0)
	g.set_meta("gimmick", "stair")
	g.set_meta("length", length)
	g.set_meta("speed", Params.STAIR_GIMMICK_MOVE_SPEED)
	g.set_meta("consume_count", Params.STAIR_GIMMICK_CONSUME_COUNT)
	root.add_child(g)
	var steps := int(length / 2.0)
	for i in steps:
		var h := 0.35 * (i + 1)
		_platform(root, Vector3(0, h - ROAD_H / 2.0 - 0.35 * i * 0.0, z + 1.0 + i * 2.0), Vector3(10, 0.7, 2.0), Color(0.85, 0.9, 0.98), null)
	return z + length + 0.7


func _slope(root: Node3D, z: float, length: float) -> float:
	var g := Node3D.new()
	g.name = "GimmickSlope"
	g.position = Vector3(0, 0, z + length / 2.0)
	g.set_meta("gimmick", "slope")
	g.set_meta("length", length)
	# top-of-slope z: the point where speed switches from ascent to descent
	# and 1 snow is consumed (slope_gimmick_consume_count).
	var up := length * 0.45
	g.set_meta("top_z", z + up)
	g.set_meta("speed_up", Params.SLOPE_GIMMICK_FORWARD_MOVE_SPEED)
	g.set_meta("speed_down", Params.SLOPE_GIMMICK_BACK_MOVE_SPEED)
	g.set_meta("consume_count", Params.SLOPE_GIMMICK_CONSUME_COUNT)
	root.add_child(g)
	var down := length * 0.55
	_ramp(root, Vector3(0, 0, z + up / 2.0), Vector3(10, up, 2.2), true)
	_ramp(root, Vector3(0, 2.2, z + up + down / 2.0), Vector3(10, down, 2.2), false)
	return z + length


func build_after_gimmick(root: Node3D, z: float, aname: String) -> float:
	match aname:
		"Gondora":
			return _gondora(root, z)
		"SkiJump":
			return _ski_jump(root, z)
		"Trolley":
			return _trolley(root, z)
	push_warning("unknown after-gimmick %s" % aname)
	return z + 12.0


func _gondora(root: Node3D, z: float) -> float:
	# gondola lift: cabin mesh (recovered) sliding along an overhead cable
	var g := Node3D.new()
	g.name = "AfterGondora"
	g.position = Vector3(0, 0, z + 8.0)
	g.set_meta("after", "gondora")
	g.set_meta("length", 16.0)
	g.set_meta("speed", Params.GONDORA_SPEED)
	root.add_child(g)
	var cabin := MeshInstance3D.new()
	cabin.mesh = Visuals.trolley_cart()
	cabin.material_override = Visuals.solid_mat(Color(0.85, 0.7, 0.45))
	cabin.position = Vector3(0, 1.2, 0)
	cabin.set_meta("gondora_cabin", true)
	g.add_child(cabin)
	# overhead cable + two support towers
	for tx in [-3.0, 3.0]:
		var tower := MeshInstance3D.new()
		var t := CylinderMesh.new()
		t.top_radius = 0.12
		t.bottom_radius = 0.12
		t.height = 10.0
		tower.mesh = t
		tower.material_override = Visuals.solid_mat(Visuals.SNOW_GREY)
		tower.position = Vector3(tx, 4.5, 0)
		g.add_child(tower)
	return z + 16.0


func _ski_jump(root: Node3D, z: float) -> float:
	var g := Node3D.new()
	g.name = "AfterSkiJump"
	g.position = Vector3(0, 0, z + 8.0)
	g.set_meta("after", "skijump")
	g.set_meta("length", 16.0)
	g.set_meta("speed", Params.SKI_JUMP_SKI_SPEED)
	g.set_meta("power", Params.SKI_JUMP_POWER)
	g.set_meta("duration", Params.SKI_JUMP_DURATION)
	root.add_child(g)
	_ramp(root, Vector3(0, 0, z + 4.0), Vector3(8, 8, 2.4), true)
	return z + 16.0


func _trolley(root: Node3D, z: float) -> float:
	var g := Node3D.new()
	g.name = "AfterTrolley"
	g.position = Vector3(0, 0, z + 9.0)
	g.set_meta("after", "trolley")
	g.set_meta("length", 18.0)
	g.set_meta("first", Params.TROLLEY_FIRST_DURATION)
	g.set_meta("middle", Params.TROLLEY_MIDDLE_DURATION)
	g.set_meta("last", Params.TROLLEY_LAST_DURATION)
	g.set_meta("jump_duration", Params.TROLLEY_JUMP_DURATION)
	g.set_meta("jump_power", Params.TROLLEY_JUMP_POWER)
	root.add_child(g)
	_platform(root, Vector3(0, 1.0, z + 8.0), Vector3(6, 0.3, 16), Visuals.WOOD, null)
	# the original self-propelling mine cart
	var cart := MeshInstance3D.new()
	cart.mesh = Visuals.trolley_cart()
	cart.material_override = Visuals.solid_mat(Visuals.WOOD)
	cart.position = Vector3(0, 1.5, -7.0)
	cart.set_meta("trolley_cart", true)
	g.add_child(cart)
	# rails
	var rails := MeshInstance3D.new()
	rails.mesh = Visuals.rails()
	rails.material_override = Visuals.solid_mat(Color(0.5, 0.5, 0.55))
	rails.position = Vector3(0, 0.4, 0)
	rails.scale = Vector3(0.35, 1.0, 0.4)
	rails.rotate_y(PI / 2.0)
	g.add_child(rails)
	return z + 18.0


func build_goal(root: Node3D, z: float) -> float:
	# NormalGoal: a gate followed by ten RateCubes. The parent is centered on
	# the full lane, so every child transform below is local to that center.
	const GOAL_LENGTH := 36.0
	var g := Node3D.new()
	g.name = "GoalGimmickNormal"
	g.position = Vector3(0, 0, z + GOAL_LENGTH / 2.0)
	g.set_meta("goal", true)
	g.set_meta("length", GOAL_LENGTH)
	root.add_child(g)
	_platform(root, Vector3(0, -ROAD_H / 2.0, z + GOAL_LENGTH / 2.0), Vector3(16, ROAD_H, GOAL_LENGTH), SNOW, SNOW_TEX, Vector2(2, 4.5))
	for i in 10:
		var cube := MeshInstance3D.new()
		var cb := BoxMesh.new()
		cb.size = Vector3(8, 0.5, 2.4)
		cube.mesh = cb
		cube.material_override = Visuals.solid_mat(Visuals.RATECUBE_COLORS[i % 6])
		cube.position = Vector3(0, 0.35, -13.0 + 3.0 * i)
		cube.set_meta("rate", 1.0 + Params.NORMAL_GOAL_RATE_INTERVAL * (i + 1))
		cube.set_meta("rate_cube", true)
		cube.set_meta("index", i)
		g.add_child(cube)
	var gate := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(12, 5)
	gate.mesh = q
	gate.material_override = Visuals.unlit(GOAL_TEX)
	gate.position = Vector3(0, 2.5, -16.0)
	g.add_child(gate)
	return z + GOAL_LENGTH


func build_environment(root: Node3D, bg_id: int, length: float) -> float:
	# The original InGame scene surrounded the course with sea, distant scenery,
	# and a light snowfall. Keep the ambience inexpensive for mobile rendering.
	var decor := Node3D.new()
	decor.name = "EnvironmentDecor"
	decor.set_meta("environment_decor", true)
	root.add_child(decor)

	var sea_colors := [
		Color(0.35, 0.72, 0.88),
		Color(0.30, 0.68, 0.76),
		Color(0.18, 0.24, 0.52),
		Color(0.38, 0.70, 0.64),
	]
	var sea := MeshInstance3D.new()
	var sea_mesh := BoxMesh.new()
	sea_mesh.size = Vector3(180.0, 0.2, length + 120.0)
	sea.mesh = sea_mesh
	sea.material_override = Visuals.solid_mat(sea_colors[wrapi(bg_id - 1, 0, sea_colors.size())])
	sea.position = Vector3(0, -0.85, length * 0.5)
	sea.name = "Sea"
	decor.add_child(sea)

	var rng := RandomNumberGenerator.new()
	rng.seed = bg_id * 1337
	var tree_mat := Visuals.solid_mat(Color(0.3, 0.55, 0.45) if bg_id != 3 else Color(0.45, 0.35, 0.28))
	for i in int(length / 10.0):
		var side := 1.0 if rng.randf() > 0.5 else -1.0
		var pine := Visuals.mesh(Visuals.MESH_PROPS + ("pine1.obj" if rng.randf() > 0.5 else "pine2.obj"))
		if pine == null:
			continue
		var tree := MeshInstance3D.new()
		tree.mesh = pine
		tree.material_override = tree_mat
		tree.scale = Vector3.ONE * rng.randf_range(0.8, 1.6)
		tree.position = Vector3(side * rng.randf_range(12, 26), 2.0, rng.randf_range(0, length))
		tree.rotation.z = side * deg_to_rad(rng.randf_range(3, 8))
		decor.add_child(tree)

	var snow := GPUParticles3D.new()
	snow.name = "FallingSnow"
	snow.amount = clampi(int(length * 0.45), 80, 240)
	snow.lifetime = 9.0
	snow.randomness = 0.65
	snow.position = Vector3(0, 13.0, length * 0.5)
	snow.visibility_aabb = AABB(Vector3(-36, -16, -length * 0.5), Vector3(72, 32, length))
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(30, 3, length * 0.5)
	process.direction = Vector3(0, -1, 0)
	process.spread = 18.0
	process.initial_velocity_min = 1.0
	process.initial_velocity_max = 2.2
	process.gravity = Vector3(0, -0.35, 0)
	process.scale_min = 0.55
	process.scale_max = 1.35
	snow.process_material = process
	var flake := QuadMesh.new()
	flake.size = Vector2(0.1, 0.1)
	var flake_mat := StandardMaterial3D.new()
	flake_mat.albedo_color = Color(1, 1, 1, 0.8)
	flake_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flake_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flake_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	flake.material = flake_mat
	snow.draw_pass_1 = flake
	decor.add_child(snow)
	return length


func spawn_item(root: Node3D, z: float, kind: String, level = null, field_index := 0) -> void:
	var item := Node3D.new()
	item.name = "Item" + kind.capitalize()
	item.set_meta("item", kind)
	var pos := Vector3(randf_range(-5, 5), 0.8, z)
	match kind:
		"speedup":
			item.position = pos
			_billboard(item, preload("res://assets/sprites/gameplay/fx/glow01.png"), 1.6, Color(1, 0.9, 0.3))
		"needle":
			item.position = pos
			_billboard(item, preload("res://assets/sprites/gameplay/fx/glow01.png"), 1.2, Color(1, 0.3, 0.3))
			item.rotate_y(randf() * TAU)
		"shortcut":
			item.position = Vector3(pos.x * 0.6, 1.4, z)
			_billboard(item, PORTAL_TEX, 3.0, Color(0.8, 1, 1))
			if level != null and field_index + 1 < level.fields.size():
				item.set_meta("skip_to", item.position.z + 26.0)
	root.add_child(item)


# ---------- primitives ----------

func _platform(root: Node3D, pos: Vector3, size: Vector3, col: Color, tex: Texture2D = null, uv_scale: Vector2 = Vector2(2, 2)) -> void:
	var m := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	m.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	if tex:
		mat.albedo_texture = tex
		mat.uv1_scale = Vector3(uv_scale.x, uv_scale.y, 1)
	m.material_override = mat
	m.position = pos
	m.name = "Platform"
	root.add_child(m)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	m.add_child(body)
	var col_shape := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col_shape.shape = shape
	body.add_child(col_shape)


func _ramp(root: Node3D, pos: Vector3, size: Vector3, up: bool) -> void:
	var m := MeshInstance3D.new()
	var prism := PrismMesh.new()
	prism.size = Vector3(size.x, 0.1, size.z)
	prism.left_to_right = 0.5 if up else -0.5
	m.mesh = prism
	m.material_override = Visuals.solid_mat(Color(0.88, 0.92, 0.98))
	m.position = pos
	m.scale = Vector3(1, 1, size.y / 2.0)
	root.add_child(m)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	m.add_child(body)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(size.x, 0.2, size.z)
	cs.shape = bs
	cs.position = Vector3(0, 0, size.y / 2.0 * (1 if up else -1))
	body.add_child(cs)


func _snow_patch(root: Node3D, pos: Vector3, radius: float) -> void:
	var patch := Node3D.new()
	patch.name = "SnowPatch"
	patch.position = pos
	patch.set_meta("patch", true)
	root.add_child(patch)
	var mesh := MeshInstance3D.new()
	var st := SphereMesh.new()
	st.radius = radius * 0.55
	st.height = radius * 0.7
	st.radial_segments = 10
	st.rings = 4
	mesh.mesh = st
	mesh.material_override = Visuals.snow_mat()
	patch.add_child(mesh)


func _billboard(parent: Node3D, tex: Texture2D, size_m: float, tint: Color) -> void:
	var sp := Sprite3D.new()
	sp.texture = tex
	sp.pixel_size = size_m / maxf(tex.get_width(), 1.0)
	sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sp.shaded = true
	sp.modulate = tint
	parent.add_child(sp)
