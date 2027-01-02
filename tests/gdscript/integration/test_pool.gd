extends GutTest

const Scene := preload("res://games/sinuca/PoolGame.tscn")
const Pointer := preload("res://tests/gdscript/integration/pointer_events.gd")

func after_each() -> void:
	NetworkManager.leave()


func after_all() -> void:
	# A suíte resolve uma Copa inteira antes que a vinheta da derrota acabe.
	# Encerra os efeitos e deixa o mixer liberar a reprodução antes de sair.
	for player in AudioManager.sfx_players:
		player.stop()
	await wait_physics_frames(3)


func _game():
	# A GUI do próprio runner fica no viewport raiz. Assim os botões
	# recebem os mesmos eventos de ponteiro que na cena do aplicativo.
	var screen := SubViewport.new()
	screen.size = Vector2i(720, 1280)
	screen.own_world_3d = true
	add_child_autofree(screen)
	var game = Scene.instantiate()
	screen.add_child(game)
	await get_tree().process_frame
	await get_tree().process_frame
	return game


func _rest(game) -> void:
	for step in 240:
		if not game.busy():
			break
		game._process(0.05)
	assert_false(game.busy(), "a tacada deve chegar ao repouso")


func test_mobile_cover_is_scoped_to_the_table_and_released_on_error_or_success() -> void:
	var path := "res://games/sinuca/PoolGame.tscn"
	SceneManager._show_cover("res://core/telas/MainMenu.tscn")
	assert_null(SceneManager._cover)
	for err in [OK, ERR_CANT_OPEN]:
		SceneManager._show_cover(path)
		var cover: Control = SceneManager._cover
		assert_true(cover.is_visible_in_tree())
		assert_eq(cover.get_parent(), SceneManager.overlay.veil)
		await SceneManager._hide_cover(path, err)
		assert_null(SceneManager._cover)
		assert_true(cover.is_queued_for_deletion())
		await get_tree().process_frame


func test_rotating_preserves_the_aim_and_the_short_edge_scale() -> void:
	var game = await _game()
	var portrait := Vector2i(720, 1280)
	var landscape := Vector2i(1280, 720)
	assert_eq(game.oriented_canvas(portrait, Vector2i(540, 1200)), portrait)
	assert_eq(game.oriented_canvas(portrait, Vector2i(1200, 540)), landscape)
	assert_eq(game.oriented_canvas(portrait, Vector2i(1024, 768)), landscape)
	assert_eq(game.oriented_canvas(landscape, Vector2i(768, 1024)), portrait)
	game.adjust(0.21)
	var aim: Vector2 = game.aim
	var before: PackedVector2Array = game.points.duplicate()
	for dims in [Vector2i(1600, 720), portrait]:
		game.get_viewport().size = dims
		await wait_process_frames(3)
		assert_eq(game.aim, aim)
		assert_eq(game.points, before)
		assert_gte(game.hud.shoot.size.y, 88.0)
		assert_almost_eq(game.table.pick(game.table.project(before[0])), before[0], Vector2.ONE * 0.00001)


func test_ball_geometry_and_initial_guide() -> void:
	var game = await _game()
	assert_eq(game.points.size(), 16)
	var camera: Camera3D = game.table.camera
	assert_true(camera.is_current())
	for p: Vector2 in game.points:
		assert_true(game.table.field.has_point(game.table.project(p)))
		assert_almost_eq(game.table.pick(game.table.project(p)), p, Vector2.ONE * 0.00001)
	var guide: Dictionary = JSON.parse_string(game.engine.guide(game.points[0], game.aim))
	assert_eq(int(guide.hit), 1)
	assert_true(guide.legal)
	assert_true(game.rules_panel.has_content())


func test_dragging_the_shaft_turns_the_real_cue_continuously_without_shooting() -> void:
	var game = await _game()
	var vp: SubViewport = game.get_viewport()
	for dims in [Vector2i(720, 1280), Vector2i(1600, 720)]:
		vp.size = dims
		await wait_process_frames(3)
		for finger in [-1, 2]:
			game.aim = Vector2.RIGHT
			game.preview()
			var ball: Vector2 = game.points[0]
			var initial_power: float = game.power
			var start: Vector2 = game.table.project(ball - Vector2(0.33, 0))
			Pointer.press(vp, start, finger)
			var last := start
			for angle in [0.18, 0.68, 1.4, 2.7, 3.35, 4.65, 5.72]:
				var direction := Vector2.RIGHT.rotated(angle)
				var current: Vector2 = game.table.project(ball - direction * 0.33)
				Pointer.move(vp, last, current, finger)
				assert_almost_eq(game.aim, direction, Vector2.ONE * 0.0001)
				var stick: Node3D = game.table.stick
				var tip := Vector2(stick.position.x, stick.position.z)
				assert_almost_eq(tip.direction_to(ball), direction, Vector2.ONE * 0.0001)
				assert_almost_eq(Vector2.RIGHT.rotated(-stick.rotation.y), direction, Vector2.ONE * 0.0001)
				assert_eq(game.power, initial_power)
				last = current
			Pointer.press(vp, last, finger, false)
			assert_false(game.busy())
			assert_eq(int(game.state.shots), 0)
			assert_eq(game.points[0], ball)


func test_pull_on_the_shaft_keeps_aim_and_can_return_to_cancel() -> void:
	var game = await _game()
	var vp: Viewport = game.get_viewport()
	var ball: Vector2 = game.points[0]
	var start: Vector2 = game.table.project(ball - Vector2(0.25, 0))
	for finger in [-1, 1]:
		var before: Vector3 = game.table.stick.position
		var power: float = game.power
		Pointer.press(vp, start, finger)
		assert_eq(game.table.stick.position, before)
		var pulled: Vector2 = game.table.project(ball - Vector2(0.46, 0))
		Pointer.move(vp, start, pulled, finger)
		assert_lt(game.table.stick.position.x, before.x)
		assert_eq(game.aim, Vector2.RIGHT)
		Pointer.move(vp, pulled, start, finger)
		Pointer.press(vp, start, finger, false)
		assert_false(game.busy())
		assert_eq(game.power, power)
		assert_eq(game.aim, Vector2.RIGHT)
		assert_eq(game.table.stick.position, before)
	Pointer.drag(vp, start, game.table.project(ball - Vector2(0.54, 0)), -1)
	assert_true(game.busy())
	_rest(game)
	assert_eq(int(game.state.shots), 1)


func test_one_drag_turns_loads_and_releases_the_cue_at_the_final_angle_and_power() -> void:
	for dims in [Vector2i(720, 1280), Vector2i(1600, 720)]:
		for finger in [-1, 3]:
			var game = await _game()
			var vp: SubViewport = game.get_viewport()
			vp.size = dims
			await wait_process_frames(3)
			var ball: Vector2 = game.points[0]
			var start: Vector2 = game.table.project(ball - Vector2(0.24, 0))
			var first := Vector2.RIGHT.rotated(0.44) if finger < 0 else Vector2.RIGHT
			var turn: Vector2 = game.table.project(ball - first * (0.24 if finger < 0 else 0.33))
			Pointer.press(vp, start, finger)
			Pointer.move(vp, start, turn, finger)
			var previous := turn
			# Começar girando ou puxando, depois mudar ambos sem soltar.
			for step in [Vector2(0.32, 0.75), Vector2(-0.22, 0.75), Vector2(0.14, 0.35)]:
				var direction := Vector2.RIGHT.rotated(step.x)
				var point: Vector2 = game.table.project(ball - direction * (0.24 + step.y * 0.38))
				Pointer.move(vp, previous, point, finger)
				assert_false(game.busy())
				assert_almost_eq(game.aim, direction, Vector2.ONE * 0.0001)
				assert_almost_eq(game.power, step.y, 0.0001)
				var stick: Node3D = game.table.stick
				assert_almost_eq(Vector2.RIGHT.rotated(-stick.rotation.y), direction, Vector2.ONE * 0.0001)
				previous = point
			Pointer.press(vp, previous, finger, false)
			assert_true(game.busy())
			if game.busy():
				var cmd: PackedFloat64Array = game._last_command
				assert_almost_eq(Vector2(cmd[2], cmd[3]), Vector2.RIGHT.rotated(0.14), Vector2.ONE * 0.0001)
				assert_almost_eq(cmd[4], 0.35, 0.0001)
				_rest(game)
				assert_eq(int(game.state.shots), 1)


func test_canceling_a_diagonal_drag_restores_both_controls() -> void:
	var game = await _game()
	var vp: Viewport = game.get_viewport()
	var ball: Vector2 = game.points[0]
	var original: float = game.power
	var start: Vector2 = game.table.project(ball - Vector2(0.22, 0))
	var end: Vector2 = game.table.project(ball - Vector2.RIGHT.rotated(0.62) * 0.41)
	Pointer.press(vp, start, 1)
	Pointer.move(vp, start, end, 1)
	assert_almost_eq(game.power, 0.5, 0.0001)
	assert_almost_eq(game.aim.angle(), 0.62, 0.0001)
	Pointer.press(vp, end, 1, false, true)
	assert_false(game.busy())
	assert_eq(game.power, original)
	assert_eq(game.aim, Vector2.RIGHT)


func test_touch_mouse_cancel_and_single_release() -> void:
	var game = await _game()
	var vp: Viewport = game.get_viewport()
	game.request_mode("POOL_LOCAL")
	var cue: Vector2 = game.table.project(game.points[0])
	var target: Vector2 = game.table.project(Vector2(0.1, 0.1))
	Pointer.tap(vp, target, 1)
	assert_gt(game.aim.y, 0.1)
	Pointer.drag(vp, target, game.table.project(Vector2(0.5, 0)), -1)
	assert_almost_eq(game.aim.y, 0.0, 0.001)
	var pull: Vector2 = game.table.project(Vector2(-0.90, 0))
	Pointer.drag(vp, cue, pull, 1, true)
	assert_false(game.busy(), "cancelar não dispara")
	Pointer.drag(vp, cue, pull, 1)
	assert_true(game.busy())
	Pointer.press(vp, cue, -1, true, false, true)
	Pointer.press(vp, pull, -1, false, false, true)
	_rest(game)
	assert_eq(int(game.state.shots), 1, "mouse emulado não repete o toque")
	assert_ne(game.points[1], Vector2(0.5,0))


func _double_down(vp: Viewport, point: Vector2, finger: int) -> void:
	if finger < 0:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.button_mask = MOUSE_BUTTON_MASK_LEFT
		click.double_click = true
		click.position = point
		click.pressed = true
		vp.push_input(click, true)
	else:
		var touch := InputEventScreenTouch.new()
		touch.index = finger
		touch.double_tap = true
		touch.position = point
		touch.pressed = true
		vp.push_input(touch, true)


func test_quick_second_drag_on_cloth_aims_instead_of_zooming() -> void:
	var game = await _game()
	var vp: SubViewport = game.get_viewport()
	for dims in [Vector2i(720, 1560), Vector2i(1560, 720)]:
		vp.size = dims
		await wait_process_frames(3)
		for finger in [0, -1]:
			var ball: Vector2 = game.points[0]
			var start: Vector2 = game.table.project(ball + Vector2(0.5, 0))
			Pointer.tap(vp, start, finger)
			_double_down(vp, start, finger)
			var previous := start
			for offset in [Vector2(0.5, 0.1), Vector2(0.36, -0.27), Vector2(0, -0.22)]:
				var current: Vector2 = game.table.project(ball + offset)
				Pointer.move(vp, previous, current, finger)
				assert_almost_eq(game.aim, offset.normalized(), Vector2.ONE * 0.0001)
				previous = current
			Pointer.press(vp, previous, finger, false)
			assert_false(game.table.zoomed)
			assert_false(game.busy())
			game.table.reset_zoom()


func test_drag_on_cloth_just_in_front_of_white_ball_only_aims() -> void:
	var game = await _game()
	var vp: Viewport = game.get_viewport()
	var ball: Vector2 = game.points[0]
	var before: float = game.power
	var start: Vector2 = game.table.project(ball + Vector2(0.06, 0.04))
	var end: Vector2 = game.table.project(ball + Vector2(0.3, 0.0))
	Pointer.press(vp, start, 0)
	Pointer.move(vp, start, end, 0)
	assert_almost_eq(game.aim, Vector2.RIGHT, Vector2.ONE * 0.0001)
	assert_eq(game.power, before)
	Pointer.press(vp, end, 0, false)
	assert_false(game.busy(), "mirar no pano não pode disparar")


func test_cloth_aim_follows_pointer_next_to_ball_and_beyond_table() -> void:
	var game = await _game()
	var vp: Viewport = game.get_viewport()
	var ball: Vector2 = game.points[0]
	var start: Vector2 = game.table.project(ball + Vector2(0.4, 0.1))
	var near: Vector2 = game.table.project(ball + Vector2(0, 0.035))
	var outside: Vector2 = game.table.project(ball + Vector2(0.3, -0.8))
	Pointer.press(vp, start, 0)
	Pointer.move(vp, start, near, 0)
	assert_almost_eq(game.aim, Vector2.DOWN, Vector2.ONE * 0.0001)
	Pointer.move(vp, near, outside, 0)
	assert_almost_eq(game.aim, Vector2(0.3, -0.8).normalized(), Vector2.ONE * 0.0001)
	Pointer.press(vp, outside, 0, false)
	assert_false(game.busy())


func test_zoomed_cloth_accepts_drag_in_the_visible_side_margin_and_spares_controls() -> void:
	var game = await _game()
	var vp: SubViewport = game.get_viewport()
	vp.size = Vector2i(1560, 720)
	await wait_process_frames(3)
	var field: Rect2 = game.table.field
	_double_down(vp, field.get_center(), 0)
	Pointer.press(vp, field.get_center(), 0, false)
	assert_true(game.table.zoomed)
	var start := Vector2(field.end.x + 30, field.get_center().y)
	assert_lt(absf(game.table.pick(start).x), 1.0)
	var end := start + Vector2(0, -120)
	Pointer.drag(vp, start, end, 0)
	var cue: Vector2 = game.table.project(game.points[0])
	assert_almost_eq(game.aim, cue.direction_to(end), Vector2.ONE * 0.0001)
	var before: Vector2 = game.aim
	Pointer.tap(vp, game.hud.meter.get_global_rect().get_center(), 0)
	assert_between(game.power, 0.30, 0.65)
	assert_eq(game.aim, before)
	assert_false(game.busy())


func test_canceling_a_cloth_drag_restores_aim_and_does_not_lock_the_next_touch() -> void:
	var game = await _game()
	var vp: Viewport = game.get_viewport()
	var ball: Vector2 = game.points[0]
	var start: Vector2 = game.table.project(ball + Vector2(0.5, 0.12))
	var end: Vector2 = game.table.project(ball + Vector2(0.3, 0.3))
	var before: Vector2 = game.aim
	Pointer.drag(vp, start, end, 0, true)
	assert_eq(game.aim, before)
	Pointer.drag(vp, start, end, 0)
	assert_almost_eq(game.aim, Vector2(1, 1).normalized(), Vector2.ONE * 0.0001)
	assert_false(game.busy())


func test_practice_replay_undo_and_position() -> void:
	var game = await _game()
	game.request_mode("POOL_PRACTICE")
	await get_tree().process_frame
	var start: PackedVector2Array = game.points.duplicate()
	var vp: Viewport = game.get_viewport()
	var cue: Vector2 = game.table.project(game.points[0])
	var p := Vector2(-0.24, 0.2)
	Pointer.drag(vp, cue, game.table.project(p), -1)
	assert_almost_eq(game.points[0], p, Vector2.ONE * 0.001)
	Pointer.drag(vp, game.table.project(p), game.table.project(game.points[1]), 2, true)
	assert_almost_eq(game.points[0], p, Vector2.ONE * 0.001)
	start[0] = game.points[0]
	game.english = Vector2(0.2,-0.3)
	game.power = 0.54
	game.preview()
	game.hud._process(0.05)
	assert_eq(game.hud._prediction.size(), 2)
	var expected: Vector2 = game.hud._prediction[0][-1]
	game.shoot()
	_rest(game)
	var end: PackedVector2Array = game.points
	assert_ne(end, start)
	assert_almost_eq(end[0], expected, Vector2.ONE * 0.0001)
	game.replay()
	assert_true(game.busy())
	_rest(game)
	assert_eq(game.points, end)
	game.undo()
	assert_eq(game.points, start)
	assert_eq(game.english, Vector2(0.2,-0.3))
	assert_eq(game.power, 0.54)
	assert_eq(int(game.state.shots), 0)
	assert_false(game._result_reported)


func test_guest_rejects_invalid_shots_and_reproduces_host_break() -> void:
	NetworkManager._test_activate("sinuca", 2)
	var game = await _game()
	game.shoot()
	assert_false(game.busy())
	for cmd in [[], [0], [-0.5,0.,1.,0.,23.,0.,0.,-1.], ["x",0.,1.,0.,1.,0.,0.,-1.]]:
		NetworkManager._test_receive({"turn":0,"shot":cmd}, 1)
		assert_false(game.busy())
	var packet := {"turn":0,"shot":[-0.5,0.,1.,0.,0.88,0.,0.,-1.]}
	NetworkManager._test_receive(packet, 1)
	assert_true(game.net_busy())
	_rest(game)
	var host = ClassDB.instantiate("PlayTablePool")
	host.new_rack(false, NetworkManager.round_seed)
	assert_true(host.strike(PackedFloat64Array(packet.shot)))
	while host.advance(7):
		pass
	assert_eq(game.points, host.positions())
	assert_eq(game.state, JSON.parse_string(host.state()))
	NetworkManager._test_receive(packet, 1)
	assert_false(game.busy())


func test_cpu_answers_default_break_and_yields() -> void:
	var game = await _game()
	game.engine.new_rack(false, 0)
	game._sync_turn()
	game.shoot()
	_rest(game)
	assert_eq(int(game.state.turn), 2)
	assert_gt(game._think, 0.0)
	assert_eq(game._plan.size(), 8)
	for i in 40:
		game._process(0.05)
	assert_true(game.busy())
	_rest(game)
	assert_gte(int(game.state.shots), 2)


func test_zoom_and_recovery_from_interrupted_pull() -> void:
	var game = await _game()
	var vp: Viewport = game.get_viewport()
	var cue: Vector2 = game.table.project(game.points[0])
	var before: float = game.power
	Pointer.press(vp, cue, 1)
	Pointer.move(vp, cue, game.table.project(Vector2(-0.9, 0)), 1)
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	assert_eq(game.power, before)
	Pointer.press(vp, cue, 1, false)
	assert_false(game.busy())
	var target: Vector2 = game.table.project(game.points[8])
	_double_down(vp, target, 0)
	Pointer.press(vp, target + Vector2(1, 2), 0, false)
	assert_true(game.table.zoomed)
	var point: Vector2 = game.table.project(game.points[8])
	assert_almost_eq(game.table.pick(point), game.points[8], Vector2.ONE * 0.0001)
	game.shoot()
	assert_false(game.table.zoomed)


func test_force_bar_and_shoot_button() -> void:
	var game = await _game()
	var meter: Rect2 = game.hud.meter.get_global_rect()
	var vp: Viewport = game.get_viewport()
	Pointer.tap(vp, meter.get_center(), 2)
	assert_between(game.power, 0.30, 0.65)
	Pointer.tap(vp, game.hud.shoot.get_global_rect().get_center(), -1)
	assert_true(game.busy())
	_rest(game)
	assert_eq(int(game.state.shots), 1)


func test_local_round_requires_a_called_pocket_and_restarts() -> void:
	var game = await _game()
	game.request_mode("POOL_LOCAL")
	game.engine.new_rack(false, 0)
	game._sync_turn()
	await get_tree().process_frame
	var called := false
	for i in 70:
		if game.game_over:
			break
		var cmd: PackedFloat64Array = game.engine.plan(10)
		game.points[0] = Vector2(cmd[0], cmd[1])
		game.aim = Vector2(cmd[2], cmd[3])
		game.power = cmd[4]
		if game.state.target == 8:
			assert_true(game.hud.shoot.disabled)
			game.shoot()
			assert_false(game.busy())
			var hole: Array = game.state.pockets[int(cmd[7])]
			Pointer.tap(game.get_viewport(), game.table.project(game.table.pocket_center(hole)), 1)
			assert_eq(game.called, int(cmd[7]))
			called = true
		game.shoot()
		_rest(game)
		await get_tree().process_frame
	assert_true(called)
	assert_true(game.game_over)
	assert_true(game._result_reported)
	game.restart_game()
	assert_eq(int(game.state.shots), 0)
	assert_true(game.can_control())


func test_career_only_counts_completed_competitive_games_and_reopens_the_selected_cue() -> void:
	var game = await _game()
	var old_stats := {}
	for key in game.RECORDS:
		if PlayerProfile.stats.has(key):
			old_stats[key] = PlayerProfile.get_stat(key)
		PlayerProfile.set_stat(key, 0)
	var old_cue: int = game._shaft
	game.change_style(1, 0)
	game.change_style(1, 5)
	assert_eq(game._shaft, 0)
	for mode in ["POOL_PRACTICE", "POOL_LOCAL"]:
		game.request_mode(mode)
		assert_eq(game._career(true, true, 8), "")
		assert_eq(PlayerProfile.get_stat("pool_matches"), 0)
	game.request_mode("POOL_AI")
	game.hud._open_menu()
	game.hud.sheet.content.get_node("Career").pressed.emit()
	await wait_process_frames(2)
	assert_true(game.hud.sheet.content.get_node("POOL_JADE").disabled)
	game.hud._back_to_menu()
	assert_true(game.hud.sheet.content.has_node("Career"))
	game.hud.close()
	game.state.winner = 2
	game.state.best = [2, 6]
	game._finish()
	assert_false(game.unlocked(4), "a sequência do adversário não conta")
	assert_eq(PlayerProfile.get_stat("pool_run"), 2)
	game.request_mode("POOL_CUP")
	game.state.winner = 1
	game.state.best = [3, 0]
	game._finish()
	assert_true(game.unlocked(3))
	assert_true(game.unlocked(4))
	assert_false(game.unlocked(5))
	assert_eq(game._career(true, true, 7), "", "um resultado não pode ser pago duas vezes")
	for i in [1, 2]:
		game.restart_game()
		assert_eq(game.stage, i)
		game.state.winner = 1
		game._finish()
	assert_eq(PlayerProfile.get_stat("pool_matches"), 4)
	assert_eq(PlayerProfile.get_stat("pool_run"), 3)
	assert_eq(PlayerProfile.get_stat("pool_wins"), 3)
	assert_eq(PlayerProfile.get_stat("pool_titles"), 1)
	game.restart_game()
	game.hud._open_menu()
	game.hud._open_career()
	var gold: Button = game.hud.sheet.content.get_node("POOL_CROWN_CUE")
	assert_false(gold.disabled)
	gold.pressed.emit()
	assert_eq(game._shaft, 5)
	assert_false(game.hud.showing())
	var next = await _game()
	assert_eq(next._shaft, 5)
	game.change_style(1, old_cue)
	for key in game.RECORDS:
		PlayerProfile.stats.erase(key)
	PlayerProfile.stats.merge(old_stats)


func test_network_cup_completes_seven_tables_and_rejects_out_of_turn_shots() -> void:
	NetworkManager._test_activate("sinuca", 4, 8)
	var game = await _game()
	var cup = game.cup
	assert_not_null(cup)
	if cup == null:
		return
	assert_eq(cup.matches.size(), 4)
	assert_ne(cup.boards[0].positions(), cup.boards[1].positions())
	var start_matches := int(PlayerProfile.get_stat("pool_matches"))
	var start_best := int(PlayerProfile.get_stat("pool_run"))
	assert_ne(cup.side(), 0)
	var index: int = cup.featured
	var pair: Array = cup.matches[index].seats
	var bad := {"table":index, "turn":0, "shot":Array(game.engine.plan(9))}
	NetworkManager._test_receive(bad, int(pair[1]))
	assert_false(game.busy(), "quem fecha a dupla não pode abrir a mesa")
	NetworkManager._test_receive({"table":"0","turn":0,"shot":bad.shot}, int(pair[0]))
	assert_false(game.busy())
	game.hud._open_menu()
	assert_true(game.hud.showing())
	game.hud.close()
	var moves := 0
	for current in 7:
		assert_lt(current, cup.matches.size())
		if current >= cup.matches.size():
			break
		var board = cup.boards[current]
		for _n in 90:
			var state: Dictionary = JSON.parse_string(board.state())
			if state.winner != 0:
				break
			var sender := int(cup.matches[current].seats[int(state.turn) - 1])
			var cmd: PackedFloat64Array = board.plan(9)
			var packet := {"turn":int(state.shots),"table":current,"shot":Array(cmd)}
			if sender == game.net_seat():
				assert_eq(current, cup.featured)
				game.points[0] = Vector2(cmd[0], cmd[1])
				game.aim = Vector2(cmd[2], cmd[3])
				game.power = cmd[4]
				game.called = int(cmd[7])
				game.shoot()
				assert_true(cup.pending)
				assert_false(game.net_waiting_me())
				NetworkManager._deliver()
			else:
				NetworkManager._test_receive(packet, sender)
			if game.busy():
				_rest(game)
			moves += 1
			if JSON.parse_string(board.state()).shots != state.shots + 1:
				fail_test("a tacada da mesa %d não foi aplicada uma única vez" % current)
				return
		assert_ne(int(cup.matches[current].winner), 0)
		await get_tree().process_frame
	assert_true(game.game_over)
	assert_gt(moves, 7)
	assert_eq(cup.matches.size(), 7)
	assert_eq(cup.champion, int(cup.matches[6].winner))
	assert_eq(PlayerProfile.get_stat("pool_matches"), start_matches + 1)
	assert_eq(PlayerProfile.get_stat("pool_run"), maxi(start_best, cup.best_run()))
	assert_true(game._result_reported)


func test_cup_keeps_other_tables_live_after_forfeit() -> void:
	NetworkManager._test_activate("sinuca", 1, 8)
	var game = await _game()
	var cup = game.cup
	var index: int = cup.featured
	var other: int = cup.seat_for(3 - cup.side())
	NetworkManager._drop_player(other, 1)
	assert_false(game.game_over)
	assert_eq(int(cup.matches[index].winner), 1)
	assert_true(cup.watching())
	assert_false(cup.eliminated())
	assert_false(game.net_waiting_me())
	for i in cup.matches.size():
		if i != index and i != cup.featured:
			game.watch_table(i)
			assert_eq(cup.featured, i)
			assert_eq(game.engine, cup.boards[i])
			break
	assert_false(cup.watch(index))
	assert_false(cup.watch(7))
	game.hud._open_menu()
	assert_true(game.hud.showing())
	game.hud.close()


func test_host_sends_only_one_command() -> void:
	NetworkManager._test_activate("sinuca", 1)
	var game = await _game()
	assert_true(game.net_waiting_me())
	game.shoot()
	game.shoot()
	assert_eq(NetworkManager.sent_moves.size(), 1)
	assert_eq(NetworkManager.sent_moves[0].shot.size(), 8)
	assert_false(game.net_waiting_me())
