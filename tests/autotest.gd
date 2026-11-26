extends RefCounted
## Autotest — run through the main scene (autoloads available):
##   godot --headless --path . -- --autotest=1
## Validates master data, level catalog, params, economy, save, cloud crypto
## and a full simulated stage run of every stage.

var failures := 0


func run() -> int:
	var save_snapshot := _snapshot_save()
	print("=== SnowRaceSprite autotest ===")
	_test_master_data()
	_test_level_catalog()
	_test_params()
	_test_economy()
	_test_save()
	_test_stage_geometry()
	_test_cloud_crypto()
	_test_gimmick_rules()
	_restore_save(save_snapshot)
	print("=== %s (failures: %d) ===" % ["PASS" if failures == 0 else "FAIL", failures])
	return failures


func _snapshot_save() -> Dictionary:
	return {
		"coins": SaveData.coins,
		"current_stage": SaveData.current_stage,
		"best_clear_stage": SaveData.best_clear_stage,
		"clear_count": SaveData.clear_count,
		"gameover_count": SaveData.gameover_count,
		"unlocked_skins": SaveData.unlocked_skins.duplicate(),
		"release_pool": SaveData.release_pool.duplicate(),
		"selected_skin": SaveData.selected_skin,
		"sound_enable": SaveData.sound_enable,
		"vibe_enable": SaveData.vibe_enable,
		"last_played_unix": SaveData.last_played_unix,
	}


func _restore_save(snapshot: Dictionary) -> void:
	SaveData.coins = snapshot["coins"]
	SaveData.current_stage = snapshot["current_stage"]
	SaveData.best_clear_stage = snapshot["best_clear_stage"]
	SaveData.clear_count = snapshot["clear_count"]
	SaveData.gameover_count = snapshot["gameover_count"]
	SaveData.unlocked_skins.assign(snapshot["unlocked_skins"])
	SaveData.release_pool.assign(snapshot["release_pool"])
	SaveData.selected_skin = snapshot["selected_skin"]
	SaveData.sound_enable = snapshot["sound_enable"]
	SaveData.vibe_enable = snapshot["vibe_enable"]
	SaveData.last_played_unix = snapshot["last_played_unix"]
	SaveData.save()
	GameState.sync_level_from_save()


func _fail(msg: String) -> void:
	failures += 1
	push_error("TEST FAIL: " + msg)
	print("FAIL: " + msg)


func _test_master_data() -> void:
	if MasterData.tables.is_empty():
		_fail("master data not loaded")
		return
	for table in ["parameter", "stage_order", "stage", "stage_content", "field",
			"gimmick", "after_gimmick", "npc", "npc_name", "skin", "box_coin"]:
		if MasterData.rows(table).is_empty():
			_fail("missing master table %s" % table)
	if MasterData.rows("parameter").size() != 118:
		_fail("parameter table should have 118 rows, got %d" % MasterData.rows("parameter").size())
	if MasterData.param("move_speed") != 7.0:
		_fail("move_speed should be 7")
	if MasterData.param("snow_ball_scale_diff") != 0.18:
		_fail("snow_ball_scale_diff should be 0.18")
	print("master data: tables + 118 params OK")


func _test_level_catalog() -> void:
	var levels := MasterData.build_levels()
	if levels.size() != 5:
		_fail("expected 5 stages, got %d" % levels.size())
		return
	for lvl in levels:
		if lvl.fields.size() != 6:
			_fail("stage %d should have 6 fields, got %d" % [lvl.id, lvl.fields.size()])
		if lvl.npc_ids.size() != 4:
			_fail("stage %d npc list wrong" % lvl.id)
	print("level catalog: 5 stages x 6 fields, npc lists OK")


func _test_params() -> void:
	if Params.LIMIT_SNOW_COUNT != 20: _fail("LIMIT_SNOW_COUNT")
	if absf(Params.CAM_FOLLOW_OFFSET.y - 9.5) > 0.001: _fail("cam follow y")
	if Params.BRIDGE_GIMMICK_CONSUME_DISTANCE != 0.6: _fail("bridge consume")
	if Params.TROLLEY_FIRST_DURATION != 1.4: _fail("trolley first")
	if Params.MOVE_SPEEDUP_TIME != 15.0: _fail("speedup time")
	print("params: original constants OK")


func _test_economy() -> void:
	GameState.current_level_index = 0
	GameState.levels = MasterData.build_levels()
	# RateCubes: reached = clamp(snow/1, 0, 10), mult = 1 + 1*reached
	# full snow (20) -> mult 11 -> 1100 (+ random 0.8 roll -> x5 = 5500)
	var ok_payouts := 0
	for i in 40:
		var p := GameState.clear_payout(20)
		if p != 1100 and p != 5500:
			_fail("clear payout expected 1100/5500, got %d" % p)
			return
		ok_payouts += 1
	var p0 := GameState.clear_payout(0)
	if p0 != 100 and p0 != 500:
		_fail("zero-snow payout expected 100/500, got %d" % p0)
	var gp := GameState.gameover_payout()
	if gp != 200 and gp != 1000:
		_fail("gameover payout expected 200/1000, got %d" % gp)
	print("economy: RateCube payout OK (40 rolls: %d valid)" % ok_payouts)


func _test_save() -> void:
	SaveData.reset_progress()
	SaveData.add_coins(300)
	if SaveData.coins != 300: _fail("coins add")
	if not SaveData.buy_skin(2, 100): _fail("buy skin should succeed")
	if SaveData.selected_skin != 2: _fail("skin select")
	if SaveData.buy_skin(2, 100): _fail("double buy should fail")
	var rolled := SaveData.roll_gacha_skin()
	if rolled != 0 and rolled not in SaveData.unlocked_skins:
		_fail("gacha roll bookkeeping")
	print("save: coins/skins/gacha OK")


func _test_stage_geometry() -> void:
	var Builder := load("res://scripts/world/field_builder.gd")
	var builder = Builder.new()
	var root := Node3D.new()
	var z := 100.0
	var end: float = float(builder.build_after_gimmick(root, z, "Gondora"))
	var gondola: Node3D = root.get_node("AfterGondora")
	if not is_equal_approx(gondola.position.z, z + 8.0):
		_fail("gondola zone center")
	for child in gondola.get_children():
		if absf(child.position.z) > 8.01:
			_fail("gondola child should use local z, got %.1f" % child.position.z)
	if not is_equal_approx(end, z + 16.0):
		_fail("gondola end")

	var goal_start: float = end
	var goal_end: float = float(builder.build_goal(root, goal_start))
	var goal: Node3D = root.get_node("GoalGimmickNormal")
	if not is_equal_approx(goal.position.z, goal_start + 18.0):
		_fail("goal center")
	if not is_equal_approx(goal_end, goal_start + 36.0):
		_fail("goal length")
	var cubes := 0
	for child in goal.get_children():
		if child.has_meta("rate_cube"):
			cubes += 1
			if absf(child.position.z) > 14.0:
				_fail("RateCube should use local z, got %.1f" % child.position.z)
	if cubes != 10:
		_fail("goal should create 10 RateCubes, got %d" % cubes)
	root.free()

	# Clearing advances both the saved 1-based stage and runtime index once.
	SaveData.current_stage = 1
	SaveData.clear_count = 0
	GameState.levels = MasterData.build_levels()
	GameState.sync_level_from_save()
	GameState.advance_level()
	if SaveData.current_stage != 2 or GameState.current_level_index != 1:
		_fail("stage advance should move exactly once (save=%d runtime=%d)" % [
			SaveData.current_stage, GameState.current_level_index])
	if SaveData.clear_count != 1:
		_fail("stage clear should be recorded once")
	print("geometry: local transforms, goal lane, single progression OK")


func _test_cloud_crypto() -> void:
	# the original master container: xor-0x31 inside a zip entry
	var payload := "{\"gameMaster\":{}}"
	var tmp := Cloud._temp_dir() + "/test_master.zip"
	var enc := PackedByteArray()
	for b in payload.to_utf8_buffer():
		enc.append(b ^ 0x31)
	var zp := ZIPPacker.new()
	var open_err: int = zp.open(tmp)
	if open_err != OK:
		_fail("cloud test: cannot open %s (%d)" % [tmp, open_err])
		return
	zp.start_file("x.json.encrypted")
	zp.write_file(enc)
	zp.close_file()
	zp.close()
	var packed: PackedByteArray = FileAccess.get_file_as_bytes(tmp)
	if packed.is_empty():
		_fail("cloud test zip was not written")
	var out := Cloud.decrypt_master_zip(packed)
	if out != payload:
		_fail("cloud xor-0x31 + zip container roundtrip")
	DirAccess.remove_absolute(tmp)
	print("cloud: xor-0.31 + zip container OK")


## Gimmick rules that were declared in the field data but never enforced by the
## racer: slope ascent/descent speeds plus the one-off crest charge, and the
## per-metre snow drain on the skate lanes and the circus floor.
func _test_gimmick_rules() -> void:
	var Racer := load("res://scripts/world/racer.gd")

	# --- slope: forward speed below the crest, back speed above it ---
	var r = Racer.new()
	r.setup_as_player(1)
	var slope_node := Node3D.new()
	slope_node.set_meta("top_z", 10.0)
	slope_node.set_meta("speed_up", Params.SLOPE_GIMMICK_FORWARD_MOVE_SPEED)
	slope_node.set_meta("speed_down", Params.SLOPE_GIMMICK_BACK_MOVE_SPEED)
	slope_node.set_meta("consume_count", Params.SLOPE_GIMMICK_CONSUME_COUNT)
	var slope := {"kind": "slope", "node": slope_node, "z0": 0.0, "z1": 20.0}

	r.position.z = 4.0
	var up: float = r._slope_speed(slope)
	if not is_equal_approx(up, Params.SLOPE_GIMMICK_FORWARD_MOVE_SPEED):
		_fail("slope ascent should use forward speed %.1f, got %.1f" % [
			Params.SLOPE_GIMMICK_FORWARD_MOVE_SPEED, up])

	var before: int = r.snow_count
	r.position.z = 12.0
	var down: float = r._slope_speed(slope)
	if not is_equal_approx(down, Params.SLOPE_GIMMICK_BACK_MOVE_SPEED):
		_fail("slope descent should use back speed %.1f, got %.1f" % [
			Params.SLOPE_GIMMICK_BACK_MOVE_SPEED, down])
	if r.snow_count != before - int(Params.SLOPE_GIMMICK_CONSUME_COUNT):
		_fail("crossing the slope crest should cost %d snow (%d -> %d)" % [
			int(Params.SLOPE_GIMMICK_CONSUME_COUNT), before, r.snow_count])
	# the crest charge fires once per slope, not once per frame
	var after_first: int = r.snow_count
	r._slope_speed(slope)
	r._slope_speed(slope)
	if r.snow_count != after_first:
		_fail("slope crest charged more than once (%d -> %d)" % [after_first, r.snow_count])
	slope_node.free()
	r.free()

	# --- skate / circus: 1 snow per `consume` metres travelled ---
	var r2 = Racer.new()
	r2.setup_as_player(1)
	var start: int = r2.snow_count
	var consume := Params.SKATE_WATER_GIMMICK_CONSUME_DISTANCE
	for i in 50:
		r2._drain_per_metre(consume, 0.1)   # 50 x 0.1 m = 5 m of lane
	var want := start - int(round(5.0 * consume))
	if r2.snow_count != want:
		_fail("skate drain: 5 m at %.2f/m should leave %d snow, got %d" % [
			consume, want, r2.snow_count])
	# an empty ball must not go negative
	r2.snow_count = 0
	r2._drain_per_metre(consume, 10.0)
	if r2.snow_count != 0:
		_fail("skate drain went negative: %d" % r2.snow_count)
	r2.free()
	print("gimmicks: slope speeds + crest charge, skate/circus drain OK")
