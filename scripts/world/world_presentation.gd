extends RefCounted
## WorldPresentation — recreates the original InGame scene's sky, ambient fill,
## and directional key light for the dynamically-built Godot world.


static func add_to(root: Node3D, bg_id: int) -> void:
	var top_colors := [
		Color(0.24, 0.55, 0.88),
		Color(0.16, 0.48, 0.74),
		Color(0.035, 0.06, 0.18),
		Color(0.30, 0.55, 0.68),
	]
	var horizon_colors := [
		Color(0.78, 0.91, 1.0),
		Color(0.70, 0.88, 0.96),
		Color(0.28, 0.22, 0.48),
		Color(0.76, 0.88, 0.91),
	]
	var palette_index := wrapi(bg_id - 1, 0, top_colors.size())
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = top_colors[palette_index]
	sky_material.sky_horizon_color = horizon_colors[palette_index]
	sky_material.ground_bottom_color = top_colors[palette_index].darkened(0.45)
	sky_material.ground_horizon_color = horizon_colors[palette_index].darkened(0.18)
	var sky := Sky.new()
	sky.sky_material = sky_material

	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_color = Color(0.78, 0.86, 1.0)
	environment.ambient_light_energy = 0.8 if bg_id != 3 else 0.55
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world_environment := WorldEnvironment.new()
	world_environment.name = "WorldEnvironment"
	world_environment.environment = environment
	root.add_child(world_environment)

	var sun := DirectionalLight3D.new()
	sun.name = "DirectionalLight"
	sun.rotation_degrees = Vector3(-52, -32, 0)
	sun.light_color = Color(1.0, 0.94, 0.84) if bg_id != 3 else Color(0.72, 0.78, 1.0)
	sun.light_energy = 1.25 if bg_id != 3 else 0.85
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 90.0
	root.add_child(sun)
