extends Node3D
## Main — app flow mirroring the original scene structure:
## Loading (boot, master fetch) -> HomePanel (InGame scene's menu) ->
## gameplay run -> ClearPanel (roulette bonus, auto-next) / GameOverPanel.

const GameWorld := preload("res://scripts/world/game_world.gd")

var world: GameWorld
var ui: CanvasLayer
var home_panel: Control
var hud: Control
var clear_panel: Control
var gameover_panel: Control
var shop_panel: Control

var _coin_label: Label
var _snow_label: Label
var _stage_label: Label
var _steer_hint: Label
var _world_root: Node3D


func _ready() -> void:
	randomize()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--autotest"):
			_run_autotest()
			return
		if a.begins_with("--render-smoke"):
			_run_render_smoke()
			return
		if a.begins_with("--ui-smoke"):
			_run_ui_smoke()
			return
	_build_ui()
	_show_home()
	# refresh master from the still-live original server (offline-safe)
	Cloud.refresh_master()
	Cloud.master_refreshed.connect(func(_ok): pass)


func _run_autotest() -> void:
	var t = load("res://tests/autotest.gd").new()
	var fails: int = t.run()
	# simulate one full run per stage through the real world code
	for i in MasterData.stage_count():
		GameState.current_level_index = i
		GameState.levels = MasterData.build_levels()
		var w := GameWorld.new()
		add_child(w)
		if w.player == null or not is_instance_valid(w.player):
			t._fail("stage %d: no player spawned" % (i + 1))
		if w.rivals.is_empty():
			t._fail("stage %d: no rivals spawned" % (i + 1))
		if w.track_length < 50.0:
			t._fail("stage %d: track too short (%.1f)" % [i + 1, w.track_length])
		if w.get_node_or_null("WorldEnvironment") == null:
			t._fail("stage %d: missing WorldEnvironment" % (i + 1))
		if w.get_node_or_null("DirectionalLight") == null:
			t._fail("stage %d: missing directional light" % (i + 1))
		if w.camera_rig == null or w.camera_rig.camera == null:
			t._fail("stage %d: missing gameplay camera" % (i + 1))
		var decor := w.get_node_or_null("Track/EnvironmentDecor")
		if decor == null:
			t._fail("stage %d: missing environment decor" % (i + 1))
		elif decor.get_node_or_null("Sea") == null or decor.get_node_or_null("FallingSnow") == null:
			t._fail("stage %d: incomplete environment decor" % (i + 1))
		w.queue_free()
		await get_tree().process_frame
	print("=== world build: %d stages OK ===" % MasterData.stage_count())
	# full gameplay simulation on stage 1: auto-steer toward nearest snow,
	# run until win or fall; verifies the whole loop end-to-end.
	GameState.current_level_index = 0
	GameState.levels = MasterData.build_levels()
	var sim := GameWorld.new()
	add_child(sim)
	var outcome := {}
	sim.run_finished.connect(func(win): outcome["win"] = win)
	var frames := 0
	while not outcome.has("win") and frames < 6000:
		if sim.player and is_instance_valid(sim.player):
			# steer toward the nearest snow patch ahead
			var best_x := sim.player.position.x
			var best_d := -1.0
			for patch in sim.player._patches:
				var pz: float = patch.global_position.z
				if pz > sim.player.position.z and pz < sim.player.position.z + 18.0:
					var d: float = pz - sim.player.position.z
					if best_d < 0.0 or d < best_d:
						best_d = d
						best_x = patch.global_position.x
			sim.player.set_steer(clampf((best_x - sim.player.position.x) * 0.4, -1.0, 1.0))
		await get_tree().physics_frame
		frames += 1
	if not outcome.has("win"):
		t._fail("simulation did not finish in 6000 frames (player z=%.1f goal=%.1f snow=%d alive=%s)" % [
			sim.player.position.z, sim._goal_z, sim.player.snow_count, sim.player.alive])
	else:
		print("=== sim: finished win=%s after %d frames (payout %d) ===" % [
			outcome["win"], frames, GameState.clear_payout(GameState.run_goal_snow)])
	sim.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	Sfx.stop_all()
	get_tree().quit(1 if t.failures > 0 else 0)


func _run_render_smoke() -> void:
	GameState.current_level_index = 0
	GameState.levels = MasterData.build_levels()
	var smoke_world := GameWorld.new()
	add_child(smoke_world)
	for i in 6:
		await get_tree().process_frame
	var image := get_viewport().get_texture().get_image()
	var output := "user://render_smoke.png"
	image.save_png(output)
	var sample_step := 8
	var samples := 0
	var lit := 0
	var colorful := 0
	var min_luma := 1.0
	var max_luma := 0.0
	for y in range(0, image.get_height(), sample_step):
		for x in range(0, image.get_width(), sample_step):
			var color := image.get_pixel(x, y)
			var luma := color.get_luminance()
			samples += 1
			min_luma = minf(min_luma, luma)
			max_luma = maxf(max_luma, luma)
			if luma > 0.04:
				lit += 1
			if maxf(color.r, maxf(color.g, color.b)) - minf(color.r, minf(color.g, color.b)) > 0.08:
				colorful += 1
	var lit_ratio := float(lit) / maxf(samples, 1)
	var color_ratio := float(colorful) / maxf(samples, 1)
	var passed := lit_ratio > 0.35 and max_luma - min_luma > 0.25 and color_ratio > 0.08
	print("=== render smoke: lit=%.3f range=%.3f color=%.3f path=%s ===" % [
		lit_ratio, max_luma - min_luma, color_ratio, ProjectSettings.globalize_path(output)])
	smoke_world.queue_free()
	await get_tree().process_frame
	Sfx.stop_all()
	get_tree().quit(0 if passed else 1)


## Layout regression check: every interactive control must stay inside the
## viewport at each supported aspect. Runs headless (containment is pure
## geometry); PNGs are only captured when a real renderer is present, since
## the dummy renderer blocks forever inside get_image().
const UI_SMOKE_SIZES: Array[Vector2i] = [
	Vector2i(720, 1280),    # design size, 9:16
	Vector2i(910, 1280),    # wider-than-design (desktop window)
	Vector2i(1080, 2340),   # 19.5:9 handset
	Vector2i(1440, 3200),   # 20:9 handset
]


func _run_ui_smoke() -> void:
	_build_ui()
	_show_home()
	var can_capture := DisplayServer.get_name() != "headless"
	var failures := 0
	for target in UI_SMOKE_SIZES:
		if can_capture:
			DisplayServer.window_set_size(target)
		else:
			get_viewport().set_size(target)
		_apply_safe_area()
		for i in 4:
			await get_tree().process_frame
		failures += await _ui_smoke_pass(target, can_capture)
	print("=== UI smoke: %s (%d layout failures across %d sizes) ===" % [
		"PASS" if failures == 0 else "FAIL", failures, UI_SMOKE_SIZES.size()])
	Sfx.stop_all()
	get_tree().quit(0 if failures == 0 else 1)


func _ui_smoke_pass(target: Vector2i, can_capture: bool) -> int:
	var visible := get_viewport().get_visible_rect()
	var failures := 0
	var base := "user://ui_smoke_%dx%d" % [target.x, target.y]

	_show_home()
	await get_tree().process_frame
	var home_controls: Array[Control] = [_coin_label]
	var logos := home_panel.find_children("*", "TextureRect", true, false)
	if logos.is_empty():
		failures += 1
		push_error("UI smoke: home logo missing")
	else:
		home_controls.append(logos[0])
	for child in home_panel.find_children("*", "Button", true, false):
		home_controls.append(child)
	failures += _check_controls("home", target, visible, home_controls)
	if can_capture:
		get_viewport().get_texture().get_image().save_png(base + "_home.png")

	_show_shop()
	await get_tree().process_frame
	var shop_controls: Array[Control] = []
	for child in shop_panel.find_children("*", "Button", true, false):
		shop_controls.append(child)
	failures += _check_controls("shop", target, visible, shop_controls)
	if can_capture:
		get_viewport().get_texture().get_image().save_png(base + "_shop.png")

	shop_panel.visible = false
	clear_panel.visible = true
	await get_tree().process_frame
	var result_controls: Array[Control] = []
	for child in clear_panel.find_children("*", "Button", true, false):
		result_controls.append(child)
	failures += _check_controls("result", target, visible, result_controls)
	if can_capture:
		get_viewport().get_texture().get_image().save_png(base + "_result.png")
	clear_panel.visible = false

	print("  %-6s %dx%d viewport=%dx%d %s" % [
		"OK" if failures == 0 else "FAIL", target.x, target.y,
		roundi(visible.size.x), roundi(visible.size.y),
		"" if failures == 0 else "(%d off-viewport)" % failures])
	return failures


func _check_controls(screen: String, target: Vector2i, bounds: Rect2, controls: Array[Control]) -> int:
	var failures := 0
	for control in controls:
		if not _control_inside(bounds, control):
			failures += 1
			push_error("UI smoke %dx%d: %s control '%s' outside viewport %s: %s" % [
				target.x, target.y, screen, control.name, bounds, control.get_global_rect()])
	return failures


func _control_inside(bounds: Rect2, control: Control) -> bool:
	return control.is_visible_in_tree() and bounds.encloses(control.get_global_rect())


func _build_ui() -> void:
	ui = CanvasLayer.new()
	ui.layer = 10
	add_child(ui)
	_safe_root = MarginContainer.new()
	_safe_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.add_child(_safe_root)
	_apply_safe_area()

	var font := load("res://assets/fonts/Orbitron_Bold_480.ttf")

	home_panel = Control.new()
	home_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_safe_root.add_child(home_panel)
	_bg_panel(home_panel, Color(0.62, 0.78, 0.92))

	var logo := TextureRect.new()
	logo.texture = load("res://assets/sprites/ui/menus/snow_logo.png")
	logo.set_anchors_preset(Control.PRESET_TOP_WIDE)
	logo.offset_left = 20.0
	logo.offset_top = 80.0
	logo.offset_right = -20.0
	logo.offset_bottom = 500.0
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	home_panel.add_child(logo)

	# Anchored to the bottom centre. Offsets (not `position`) must be used here:
	# `position` is parent-relative, so assigning it after an anchor preset puts
	# the control at negative coordinates instead of relative to the anchor.
	var press := _btn(home_panel, "PRESS TO START", Vector2.ZERO, Vector2(400, 110), Color(0.1, 0.35, 0.7))
	press.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	press.offset_left = -200.0
	press.offset_right = 200.0
	press.offset_top = -250.0
	press.offset_bottom = -140.0
	press.pressed.connect(_start_run)

	var shop_btn := _btn(home_panel, "SKINS", Vector2.ZERO, Vector2(400, 96), Color(0.15, 0.5, 0.3))
	shop_btn.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	shop_btn.offset_left = -200.0
	shop_btn.offset_right = 200.0
	shop_btn.offset_top = -125.0
	shop_btn.offset_bottom = -29.0
	shop_btn.pressed.connect(_show_shop)

	_coin_label = _label(home_panel, "", Vector2(24, 24), 34, font)
	_coin_label.text = "COINS  %d" % SaveData.coins

	hud = Control.new()
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.visible = false
	_safe_root.add_child(hud)
	_stage_label = _label(hud, "STAGE 1", Vector2(24, 24), 36, font)
	_snow_label = _label(hud, "SNOW 0", Vector2(24, 76), 30, font)
	_coin_label2 = _label(hud, "COINS 0", Vector2(24, 118), 26, font)
	_steer_hint = _label(hud, "swipe to steer", Vector2.ZERO, 22, font)
	_steer_hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_steer_hint.offset_left = -150.0
	_steer_hint.offset_right = 150.0
	_steer_hint.offset_top = -100.0
	_steer_hint.offset_bottom = -60.0
	_steer_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_steer_hint.modulate = Color(1, 1, 1, 0.55)

	clear_panel = _result_panel("STAGE CLEAR!", Color(0.2, 0.6, 0.3))
	gameover_panel = _result_panel("GAME OVER", Color(0.8, 0.25, 0.2))
	shop_panel = _build_shop(font)


var _coin_label2: Label
var _shop_grid: GridContainer


func _build_shop(font: Font) -> Control:
	var panel := Control.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.visible = false
	_safe_root.add_child(panel)
	_bg_panel(panel, Color(0.9, 0.94, 0.98))
	var title := _label(panel, "SKIN SHOP", Vector2.ZERO, 48, font)
	title.set_anchors_preset(Control.PRESET_CENTER_TOP)
	title.offset_left = -220.0
	title.offset_right = 220.0
	title.offset_top = 34.0
	title.offset_bottom = 106.0
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var back := _btn(panel, "BACK", Vector2.ZERO, Vector2(180, 84), Color(0.4, 0.4, 0.45))
	back.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	back.offset_left = 24.0
	back.offset_right = 204.0
	back.offset_top = -104.0
	back.offset_bottom = -20.0
	back.pressed.connect(func():
		panel.visible = false
		home_panel.visible = true
		_coin_label.text = "COINS  %d" % SaveData.coins)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.offset_left = 40.0
	scroll.offset_top = 130.0
	scroll.offset_right = -40.0
	scroll.offset_bottom = -125.0
	panel.add_child(scroll)
	_shop_grid = GridContainer.new()
	_shop_grid.columns = 3
	scroll.add_child(_shop_grid)
	_refresh_shop()
	return panel


func _refresh_shop() -> void:
	for c in _shop_grid.get_children():
		c.queue_free()
	for d in MasterData.skins():
		var sid: int = d["id"]
		var cell := PanelContainer.new()
		cell.custom_minimum_size = Vector2(196, 250)
		var vb := VBoxContainer.new()
		cell.add_child(vb)
		var tex := TextureRect.new()
		tex.texture = load("res://assets/sprites/characters/%s/portrait.png" % _skin_dir(str(d["name"])))
		tex.custom_minimum_size = Vector2(150, 150)
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		vb.add_child(tex)
		vb.add_child(_label(null, str(d["name"]), Vector2.ZERO, 22))
		var owned: bool = sid in SaveData.unlocked_skins
		var price := int(d["coin"])
		var btn: Button
		if owned:
			btn = _btn(null, "SELECT" if SaveData.selected_skin != sid else "USING", Vector2.ZERO, Vector2(180, 56), Color(0.2, 0.5, 0.35))
			btn.pressed.connect(func():
				SaveData.selected_skin = sid
				SaveData.save()
				_refresh_shop())
		else:
			btn = _btn(null, "%d c" % price, Vector2.ZERO, Vector2(180, 56), Color(0.75, 0.5, 0.1))
			btn.pressed.connect(func():
				if SaveData.buy_skin(sid, price):
					Haptics.medium()
					_refresh_shop()
					_coin_label.text = "COINS  %d" % SaveData.coins)
		vb.add_child(btn)
		_shop_grid.add_child(cell)


func _skin_dir(skin_name: String) -> String:
	match skin_name:
		"HyperCasual": return "skin_default"
		"NewYearElf": return "skin_elf"
		_: return "skin_" + skin_name.to_snake_case()


func _result_panel(title: String, col: Color) -> Control:
	var panel := Control.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.visible = false
	_safe_root.add_child(panel)
	_bg_panel(panel, Color(0, 0, 0, 0.55))
	var box := PanelContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.offset_left = -250.0
	box.offset_right = 250.0
	box.offset_top = -210.0
	box.offset_bottom = 210.0
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.97, 0.98, 1.0)
	st.set_corner_radius_all(22)
	box.add_theme_stylebox_override("panel", st)
	panel.add_child(box)
	var vb := VBoxContainer.new()
	box.add_child(vb)
	var t := _label(null, title, Vector2.ZERO, 52)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_color_override("font_color", col)
	vb.add_child(t)
	var payout := _label(null, "", Vector2.ZERO, 34)
	payout.name = "Payout"
	payout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(payout)
	var again := _btn(null, "RETRY", Vector2.ZERO, Vector2(420, 96), Color(0.1, 0.35, 0.7))
	again.name = "Again"
	again.pressed.connect(func(): _start_run())
	vb.add_child(again)
	var next := _btn(null, "NEXT", Vector2.ZERO, Vector2(420, 96), Color(0.15, 0.5, 0.3))
	next.name = "Next"
	next.pressed.connect(func():
		GameState.advance_level()
		_start_run())
	vb.add_child(next)
	return panel


func _show_home() -> void:
	RenderingServer.set_default_clear_color(Color(0.62, 0.78, 0.92))
	GameState.goto(GameState.State.HOME)
	home_panel.visible = true
	hud.visible = false
	clear_panel.visible = false
	gameover_panel.visible = false
	shop_panel.visible = false
	if _world_root:
		_world_root.queue_free()
		_world_root = null
	_coin_label.text = "COINS  %d" % SaveData.coins


func _show_shop() -> void:
	RenderingServer.set_default_clear_color(Color(0.9, 0.94, 0.98))
	_refresh_shop()
	home_panel.visible = false
	shop_panel.visible = true


func _start_run() -> void:
	RenderingServer.set_default_clear_color(Color(0.24, 0.55, 0.88))
	if _world_root:
		_world_root.queue_free()
	world = GameWorld.new()
	_world_root = world
	add_child(world)
	world.snow_changed.connect(func(c):
		_snow_label.text = "SNOW %d" % c
		GameState.run_snow_peak = maxi(GameState.run_snow_peak, c))
	world.run_finished.connect(_on_run_finished)
	home_panel.visible = false
	shop_panel.visible = false
	clear_panel.visible = false
	gameover_panel.visible = false
	hud.visible = true
	_stage_label.text = "STAGE %d" % SaveData.current_stage
	_snow_label.text = "SNOW %d" % world.player.snow_count
	_coin_label2.text = "COINS %d" % SaveData.coins
	GameState.run_goal_snow = 0
	GameState.run_snow_peak = world.player.snow_count
	GameState.speedup_timer = 0.0
	GameState.goto(GameState.State.PLAYING)


func _on_run_finished(win: bool) -> void:
	GameState.goto(GameState.State.WIN if win else GameState.State.LOSE)
	hud.visible = false
	var payout: int
	if win:
		payout = GameState.clear_payout(GameState.run_goal_snow)
		SaveData.add_coins(payout)
		clear_panel.visible = true
		gameover_panel.visible = false
		var t: Label = _find_label(clear_panel, "Payout")
		if t:
			t.text = "+%d coins" % payout
		# auto-next (ab test flag on): advance and offer next
		var n: Button = _find_btn(clear_panel, "Next")
		if n:
			n.text = "NEXT (auto in 2s)"
			_auto_next_in(2.0)
	else:
		payout = GameState.gameover_payout()
		SaveData.add_coins(payout)
		SaveData.on_gameover()
		clear_panel.visible = false
		gameover_panel.visible = true
		var t: Label = _find_label(gameover_panel, "Payout")
		if t:
			t.text = "+%d coins" % payout
	_coin_label2.text = "COINS %d" % SaveData.coins
	_cloud_flush()


var _auto_next_t := 0.0
var _auto_next_active := false
var _safe_root: MarginContainer


func _apply_safe_area() -> void:
	if _safe_root == null or not is_instance_valid(_safe_root):
		return
	var visible := get_viewport().get_visible_rect().size
	var window_size := DisplayServer.window_get_size()
	if window_size.x <= 0 or window_size.y <= 0:
		_set_safe_margins(0, 0, 0, 0)
		return
	# Cutout/notch insets only exist on handhelds. On desktop
	# get_display_safe_area() reports the whole SCREEN (in screen coordinates),
	# which is typically far larger than our window - subtracting it from the
	# window size yields large negative margins, and a MarginContainer with a
	# negative margin lays its child out WIDER than itself, pushing the entire
	# UI off the viewport. So restrict this to mobile, clip to the window, and
	# never allow a negative inset.
	if OS.get_name() not in ["Android", "iOS"]:
		_set_safe_margins(0, 0, 0, 0)
		return
	var window_rect := Rect2i(Vector2i.ZERO, window_size)
	var safe := DisplayServer.get_display_safe_area()
	if safe.size.x <= 0 or safe.size.y <= 0:
		safe = window_rect
	safe = safe.intersection(window_rect)
	if safe.size.x <= 0 or safe.size.y <= 0:
		safe = window_rect
	var sx := visible.x / float(window_size.x)
	var sy := visible.y / float(window_size.y)
	_set_safe_margins(
		roundi(safe.position.x * sx),
		roundi(safe.position.y * sy),
		roundi((window_size.x - safe.end.x) * sx),
		roundi((window_size.y - safe.end.y) * sy))


func _set_safe_margins(left: int, top: int, right: int, bottom: int) -> void:
	_safe_root.add_theme_constant_override("margin_left", maxi(0, left))
	_safe_root.add_theme_constant_override("margin_top", maxi(0, top))
	_safe_root.add_theme_constant_override("margin_right", maxi(0, right))
	_safe_root.add_theme_constant_override("margin_bottom", maxi(0, bottom))


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_SIZE_CHANGED:
		_apply_safe_area()


func _auto_next_in(t: float) -> void:
	_auto_next_t = t
	_auto_next_active = true


func _process(delta: float) -> void:
	if _auto_next_active:
		_auto_next_t -= delta
		if _auto_next_t <= 0.0:
			_auto_next_active = false
			var n: Button = _find_btn(clear_panel, "Next")
			if n and clear_panel.visible:
				n.emit_signal("pressed")


func _cloud_flush() -> void:
	Cloud.sync_save()
	Cloud.submit_score()


func _find_label(root: Node, n: String) -> Label:
	for c in root.find_children("*", "Label", true, false):
		if c.name == n:
			return c
	return null


func _find_btn(root: Node, n: String) -> Button:
	for c in root.find_children("*", "Button", true, false):
		if c.name == n:
			return c
	return null


# ---------- ui primitives ----------

func _bg_panel(parent: Control, col: Color) -> void:
	var bg := ColorRect.new()
	bg.color = col
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	parent.add_child(bg)


func _label(parent: Control, text: String, pos: Vector2, size_px: int, font: Font = null) -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", Color(0.15, 0.2, 0.3))
	if font:
		l.add_theme_font_override("font", font)
	if parent:
		parent.add_child(l)
	return l


func _btn(parent: Control, text: String, pos: Vector2, size: Vector2, col: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.position = pos
	b.size = size
	var st := StyleBoxFlat.new()
	st.bg_color = col
	st.set_corner_radius_all(18)
	st.content_margin_left = 12
	st.content_margin_right = 12
	b.add_theme_stylebox_override("normal", st)
	var st2 := st.duplicate()
	st2.bg_color = col.lightened(0.18)
	b.add_theme_stylebox_override("hover", st2)
	b.add_theme_stylebox_override("pressed", st2)
	b.add_theme_color_override("font_color", Color(1, 1, 1))
	b.add_theme_color_override("font_hover_color", Color(1, 1, 1))
	b.add_theme_font_size_override("font_size", 30)
	if parent:
		parent.add_child(b)
	return b
