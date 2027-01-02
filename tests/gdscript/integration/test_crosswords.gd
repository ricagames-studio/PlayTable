extends GutTest

const Scene := preload("res://games/palavras_cruzadas/CrosswordsGame.tscn")
const Pointer := preload("res://tests/gdscript/integration/pointer_events.gd")
var vp: SubViewport
var game
var _settings: Dictionary
var _locale: String
var _elo: int


func before_each() -> void:
	PlayerProfile.flush()
	_settings = SaveManager.snapshot()
	_locale = TranslationServer.get_locale()
	_elo = LeagueSystem.current_elo
	TranslationServer.set_locale("pt_BR")
	SaveManager.erase_setting("crosswords_pt_v1")
	vp = SubViewport.new()
	vp.size = Vector2i(720, 1280)
	vp.handle_input_locally = true
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child_autofree(vp)
	await _mount()


func _mount() -> void:
	if is_instance_valid(game):
		game.queue_free()
		await wait_process_frames(2)
	game = Scene.instantiate()
	vp.add_child(game)
	await wait_process_frames(5)


func after_each() -> void:
	game.queue_free()
	await wait_process_frames(3)
	TranslationServer.set_locale(_locale)
	SaveManager.restore(_settings)
	DifficultyManager.reload()
	PlayerProfile.load_profile()
	LeagueSystem.current_elo = _elo


func _point(i: int) -> Vector2:
	return game.wheel.global_position + game.wheel.center_of(i)


func _trace(word: String, finger := 0, cancel := false) -> void:
	var used := []
	var previous := Vector2.ZERO
	for letter in word:
		var i: int = game.wheel.letters.find(letter)
		while i >= 0 and i in used:
			i = game.wheel.letters.find(letter, i + 1)
		assert_gte(i, 0, word)
		if i < 0:
			return
		var point := _point(i)
		if used.is_empty():
			Pointer.press(vp, point, finger)
		else:
			Pointer.move(vp, previous, point, finger)
		previous = point
		used.append(i)
	Pointer.press(vp, previous, finger, false, cancel)


func _tap(control: Control, finger := 0) -> void:
	Pointer.tap(vp, control.get_global_rect().get_center(), finger)


func _finish() -> void:
	for word in game.state.board.words:
		_trace(word.entry.key)
	assert_true(game.game_over)
	await wait_process_frames(4)


func _next() -> void:
	_tap(game.btn_restart)
	await wait_process_frames(4)
	assert_false(game.game_over)


func test_touch_mouse_backtrack_cancel_repeat_and_resume(finger = use_parameters([-1, 0])) -> void:
	assert_eq(game.game_id, "palavras_cruzadas")
	assert_true(game.rules_panel.has_content())
	assert_eq(int(game.state.total), 21000)
	assert_eq(game.wheel.letters, "MAOR")
	_trace("MAR", finger, true)
	assert_eq(game.state.progress.found.size(), 0)
	Pointer.press(vp, _point(0), finger)
	Pointer.move(vp, _point(0), _point(2), finger)
	Pointer.tap(vp, _point(3), 2)
	assert_eq(game._message.text, "MO")
	Pointer.move(vp, _point(2), _point(0), finger)
	assert_eq(game._message.text, "M")
	Pointer.move(vp, _point(0), _point(1), finger)
	Pointer.move(vp, _point(1), _point(3), finger)
	Pointer.press(vp, _point(3), finger, false)
	assert_eq(game.state.progress.found.size(), 1)
	assert_eq(game.board._solved.size(), 3)
	_trace("MAR", finger)
	_trace("ARO", finger)
	_trace("ARO", finger)
	assert_eq(game.state.progress.extras, ["ARO"])
	assert_eq(int(game.state.progress.coins), 41)
	assert_eq(int(game.state.progress.streak), 2)
	_trace("RMO", finger)
	assert_eq(int(game.state.progress.streak), 0)
	assert_eq(int(game.state.progress.mistakes), 1)
	_tap(game._hint, finger)
	assert_eq(int(game.state.progress.coins), 29)
	assert_eq(game.state.progress.revealed.size(), 1)
	_tap(game.wheel, finger)
	assert_ne(game.wheel.letters, "MAOR")
	var progress: Dictionary = game.state.progress.duplicate(true)
	await _mount()
	assert_eq(game.state.progress, progress)
	_trace("AMOR", finger)
	assert_eq(game.state.progress.found.size(), 2)


func test_taps_lookup_and_crossing_clue() -> void:
	for i in [0, 1, 3]:
		Pointer.tap(vp, _point(i), 0)
	_tap(game.wheel)
	assert_eq(game.state.progress.found.size(), 1)
	var cross: int = int(game.state.board.words[0].cells[0])
	Pointer.tap(vp, game.board.global_position + game.board.center_of(cross), 0)
	await wait_process_frames(3)
	assert_true(is_instance_valid(game._sheet))
	if not is_instance_valid(game._sheet):
		return
	assert_eq(game._sheet.content.get_child_count(), 4)
	assert_eq(game._clue, 0)
	assert_true(game.voltar_do_aparelho())
	await wait_process_frames(2)
	_tap(game._book, -1)
	await wait_process_frames(3)
	assert_eq(game._lookup("ação").text, "AÇÃO")
	assert_eq(game._lookup("ACAO").text, "AÇÃO")
	var search: LineEdit = game._sheet.content.get_node("Buscar")
	search.text_changed.emit("AMOR")
	assert_string_contains(game._sheet.content.get_child(2).text, "AMOR")
	assert_true(game.voltar_do_aparelho())


func test_first_stage_guide_with_extra_word() -> void:
	var before := int(PlayerProfile.get_stat("training_points"))
	for word in ["MAR", "ARO", "AMOR", "RAMO"]:
		_trace(word)
	assert_true(game.game_over)
	assert_eq(int(game.state.progress.score), 29)
	assert_eq(int(game.state.progress.coins), 53)
	assert_eq(int(PlayerProfile.get_stat("training_points")), before + 41)


func test_training_and_next_stage_pay_once() -> void:
	var before := int(PlayerProfile.get_stat("training_points"))
	await _finish()
	assert_true(game._meaning.is_visible_in_tree())
	assert_eq(game._meaning.text, game.state.board.words[-1].entry.meaning)
	var earned := int(game.state.progress.coins)
	assert_eq(earned, 47)
	assert_has(PlayerProfile.unlocked_achievements, "ACH_CROSSWORDS")
	assert_gt(int(PlayerProfile.get_stat("record_palavras_cruzadas")), 0)
	var after := int(PlayerProfile.get_stat("training_points"))
	assert_eq(after, before + int(game.state.progress.score) + 12)
	await _mount()
	assert_eq(int(game.state.progress.level), 2)
	assert_eq(int(game.state.progress.coins), earned)
	assert_eq(int(PlayerProfile.get_stat("training_points")), after)


func test_all_bonus_interactions_and_pause() -> void:
	await _finish()
	await _next()
	_trace("GATO")
	assert_eq(game.track.kind, "ufo")
	var coins := int(game.state.progress.coins)
	var remaining := int(game.track.remaining)
	game._dictionary()
	game._process(0.2)
	assert_eq(int(game.track.remaining), remaining)
	game.voltar_do_aparelho()
	Pointer.tap(vp, game.track.global_position + game.track.target().get_center(), 0)
	assert_eq(game.track.kind, "")
	assert_eq(int(game.state.progress.coins), coins + 6)
	_trace("GOTA")
	_trace("ATO")
	await wait_process_frames(3)
	await _next()
	_trace("DIA")
	assert_eq(game.track.kind, "fuse")
	_trace("DVA")
	assert_eq(int(game.track.remaining), 2)
	coins = int(game.state.progress.coins)
	_trace("VIDA")
	assert_eq(int(game.state.progress.coins), coins + 9)
	assert_eq(game.track.kind, "")
	_trace("VIA")
	await wait_process_frames(3)
	await _next()
	_trace("ARCO")
	assert_eq(game.track.kind, "monster")
	coins = int(game.state.progress.coins)
	Pointer.tap(vp, game.track.global_position + game.track.target().get_center(), 0)
	assert_true(game.track.second)
	Pointer.tap(vp, game.track.global_position + game.track.target().get_center(), -1)
	assert_eq(int(game.state.progress.coins), coins + 10)
	assert_eq(game.track.kind, "")


func test_flight_resumes_and_expires_during_a_swipe() -> void:
	await _finish()
	await _next()
	_trace("GATO")
	game._suspended = false
	for i in 8:
		game._process(0.25)
	var remaining := int(game.track.remaining)
	assert_eq(remaining, 8000)
	await _mount()
	assert_gt(int(game.track.remaining), 0)
	assert_lte(int(game.track.remaining), remaining)
	game._suspended = false
	Pointer.press(vp, _point(0), 0)
	Pointer.move(vp, _point(0), _point(1), 0)
	var preview := String(game._message.text)
	for i in 41:
		game._process(0.25)
	assert_eq(game.track.kind, "")
	assert_eq(game._message.text, preview)
	Pointer.press(vp, _point(1), 0, false, true)
	await _mount()
	assert_eq(game.track.kind, "")


func test_preview_cancel_and_full_reward() -> void:
	for i in 3:
		_tap(game._hint)
	assert_eq(int(game.state.progress.coins), 0)
	for completed in [false, true]:
		_tap(game._hint)
		await wait_process_frames(4)
		_tap(game._sheet.footer.get_child(0))
		await wait_process_frames(3)
		assert_true(game._watching)
		game._suspended = true
		var paused: float = game._watch_bar.value
		game._process(0.25)
		assert_eq(game._watch_bar.value, paused)
		game._suspended = false
		for i in (34 if completed else 8):
			game._process(0.25)
		assert_eq(int(game._demo._board.state.found), 3 if completed else 1)
		if not completed:
			game.voltar_do_aparelho()
		assert_false(game._watching)
		assert_eq(int(game.state.progress.coins), 24 if completed else 0)
		await wait_process_frames(3)
	_tap(game._hint)
	assert_eq(int(game.state.progress.coins), 12)


func test_other_previews_use_live_pieces_and_leave_the_round_alone() -> void:
	for stage in [2, 3]:
		await _finish()
		await _next()
		var saved: Dictionary = game.state.progress.duplicate(true)
		game._refill()
		game._watch()
		await wait_process_frames(4)
		game._suspended = false
		for i in 24:
			game._process(0.25)
		if stage == 2:
			assert_eq(game._demo._block.get_child(4).get_child(0).value, 7)
		else:
			assert_eq(game._demo._cards.size(), 4)
			assert_gt(int(game._demo._step), 5)
		assert_true(game.voltar_do_aparelho())
		await wait_process_frames(3)
		assert_eq(game.state.progress, saved)


func test_all_straight_swipes_skip_intermediate_tiles() -> void:
	for count in range(4, 10):
		game.wheel.set_letters("ABCDEFGIH".left(count))
		for i in count:
			for j in count:
				if i == j:
					continue
				var a := _point(i)
				var b := _point(j)
				Pointer.press(vp, a, 0)
				Pointer.move(vp, a, a.lerp(b, 0.5), 0)
				Pointer.move(vp, a.lerp(b, 0.5), b, 0)
				assert_eq(game.wheel.path, PackedInt32Array([i,j]), "%d: %d -> %d" % [count,i,j])
				Pointer.press(vp, b, 0, false, true)


func test_pace_preferences_preserve_current_grid_and_skip_no_rewards() -> void:
	_trace("MAR")
	var before: Dictionary = game.state.progress.duplicate(true)
	_tap(game._pace)
	await wait_process_frames(5)
	var panel = game._sheet
	assert_eq(panel.title, "Ritmo de jogo")
	_tap(panel.content.get_node("Modos/challenge"))
	assert_true(game.voltar_do_aparelho())
	await wait_process_frames(3)
	assert_eq(game.state.progress, before)
	_tap(game._pace, -1)
	await wait_process_frames(5)
	panel = game._sheet
	_tap(panel.content.get_node("bonuses/Escolha").get_child(1))
	await wait_process_frames(2)
	assert_true(panel.content.get_node("bonuses/Escolha").get_child(1).button_pressed)
	assert_false(panel.content.get_node("bonuses/Escolha").get_child(0).button_pressed)
	_tap(panel.content.get_node("Modos/relaxed"))
	await wait_process_frames(2)
	assert_true(panel.content.get_node("Modos/relaxed").button_pressed)
	assert_false(panel.content.get_node("Modos/adaptive").button_pressed)
	_tap(panel.footer.get_node("Aplicar"))
	await wait_process_frames(4)
	assert_eq(game.state.progress.pace.mode, "relaxed")
	assert_false(game.state.progress.pace.bonuses)
	assert_eq(game.state.progress.found, before.found)
	assert_eq(game.wheel.letters, "MAOR")
	assert_eq(game._hint.text, "Grátis")
	_tap(game._hint)
	assert_eq(game.state.progress.coins, before.coins)
	assert_eq(game.state.progress.revealed.size(), 1)
	assert_eq(game.state.price, 12)
	await _mount()
	assert_eq(game.state.progress.pace.mode, "relaxed")
	assert_eq(int(game.state.progress.free_used), 1)
	assert_eq(game.state.price, 12)
	_trace("AMOR")
	_trace("RAMO")
	await wait_process_frames(4)
	await _next()
	assert_eq(game.state.price, 0)
	_trace("GATO")
	assert_eq(game.track.kind, "")


func test_adaptation_misses_no_time_penalty_and_fast_track() -> void:
	for i in 2:
		_trace("RMO")
	game._process(120.0)
	assert_eq(game.state.price, 12)
	_trace("RMO")
	assert_eq(game.state.price, 0)
	assert_eq(game.state.progress.revealed, [])
	_tap(game._pace)
	await wait_process_frames(5)
	var panel = game._sheet
	_tap(panel.content.get_node("support/Escolha").get_child(1))
	_tap(panel.footer.get_node("Aplicar"))
	await wait_process_frames(3)
	assert_eq(game.state.price, 12)
	await _mount()
	assert_false(game.state.progress.pace.support)
	_tap(game._pace)
	await wait_process_frames(5)
	panel = game._sheet
	_tap(panel.content.get_node("Modos/challenge"))
	await wait_process_frames(3)
	assert_false(panel.content.get_node("support").visible)
	_tap(panel.footer.get_node("Aplicar"))
	await wait_process_frames(3)
	assert_eq(game.state.progress.pace.mode, "challenge")
	await _finish()
	await _next()
	assert_eq(int(game.state.progress.level), 2)
	assert_eq(game.wheel.letters.length(), 6)
	var rack: String = game.wheel.letters
	_trace(game.state.board.words[0].entry.key)
	await _mount()
	assert_eq(game.wheel.letters, rack)
	assert_eq(game.state.progress.found.size(), 1)
	assert_eq(game.track.kind, "ufo")
	game._settings()
	var remaining: int = game.track.remaining
	game._process(0.2)
	assert_eq(game.track.remaining, remaining)
	assert_true(game.voltar_do_aparelho())


func test_adaptive_order_resumes_after_four_clean_wins() -> void:
	for i in 4:
		await _finish()
		await _next()
	assert_eq(int(game.state.progress.level), 5)
	assert_eq(game.wheel.letters, "DREEV")
	_trace("DEVER")
	assert_eq(game.board._solved.size(), 5)
	await _mount()
	assert_eq(game.board._solved.size(), 5)
	assert_eq(game.wheel.letters, "DREEV")
	_trace("VERDE")
	assert_eq(game.state.progress.found.size(), 2)


func test_late_game_and_responsive_layout() -> void:
	var save: String = game._engine.checkpoint()
	save = save.replace('"level":1,', '"level":21000,').replace("MAOR", "IOVGETRRS")
	SaveManager.set_setting(game.SAVE, save)
	for lang in ["pt_BR", "en", "es"]:
		TranslationServer.set_locale(lang)
		await _mount()
		assert_eq(int(game.state.progress.level), 21000)
		assert_eq(game.wheel.letters.length(), 9)
		game._settings()
		await wait_process_frames(4)
		assert_eq(game._sheet.title, {"pt_BR": "Ritmo de jogo", "en": "Game pace", "es": "Ritmo de juego"}[lang])
		for extent in [Vector2i(720, 1280), Vector2i(720, 1560), Vector2i(1280, 720),
				Vector2i(1024, 1366), Vector2i(1366, 1024), Vector2i(1920, 1080), Vector2i(960, 960)]:
			vp.size = extent
			await wait_process_frames(4)
			var area: Rect2 = game.mobile_hud_metrics.content_rect
			var panel = game._sheet
			assert_true(panel._panel.get_global_rect().encloses(panel.footer.get_global_rect()))
			assert_lte(panel.content.size.x, panel._scroll.size.x + 1)
			assert_gte(game._pace.size.x, 88.0)
			var nodes := [game._row, game._banner, game.wheel, game.board]
			for i in nodes.size():
				var bounds: Rect2 = nodes[i].get_global_rect()
				assert_true(area.encloses(bounds), "%s %s %s" % [lang, extent, nodes[i].name])
				for j in i:
					assert_false(bounds.intersects(nodes[j].get_global_rect()), "%s %s %s" % [extent, nodes[i].name, nodes[j].name])
			assert_gt(game.board.spacing(), 25.0)
			for cell in game.board._cells:
				assert_eq(game.board._cell_at(game.board.center_of(cell)), cell)
		assert_true(game.voltar_do_aparelho())
		await wait_process_frames(2)
	_trace("REGISTRO")
	assert_eq(game.state.progress.found.size(), 1)
	for word in game.state.board.words.slice(1):
		_trace(word.entry.key)
	assert_true(game.game_over)
	await wait_process_frames(4)
	await _mount()
	assert_true(game.game_over)
	await _next()
	assert_eq(int(game.state.progress.level), 1)


func test_catalog_search() -> void:
	var menu: GameMenu = add_child_autofree(load("res://core/telas/MenuJogos.tscn").instantiate())
	for query in ["wow palavras", "palavras cruzadas", "giro de palavras"]:
		var matches := menu._jogos_filtrados(query, 0, GameMenu.Progresso.TODOS)
		assert_has(matches.map(GameCatalog.game_id_of), "palavras_cruzadas")
	menu._search.text = "wow palavras"
	menu._montar_lista()
	await wait_process_frames(4)
	var card := menu.find_child("Jogo_palavras_cruzadas", true, false) as Button
	assert_not_null(card)
	if card == null:
		return
	card.pressed.emit()
	await wait_process_frames(4)
	var play := menu.find_child("BtnJogar", true, false) as Button
	assert_not_null(play)
	if play == null:
		return
	var previous := SceneManager.scene_swapper
	var destinations := []
	SceneManager.scene_swapper = func(scene: Node) -> void:
		destinations.append(scene.scene_file_path)
		scene.free()
	play.pressed.emit()
	await wait_until(func() -> bool: return not SceneManager.is_navigating(), 3.0)
	SceneManager.scene_swapper = previous
	assert_eq(destinations, [Scene.resource_path])
