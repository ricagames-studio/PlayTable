extends GutTest

const Pointer := preload("res://tests/gdscript/integration/pointer_events.gd")
const Scene := preload("res://games/caca_palavras/WordSearchGame.tscn")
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
	SaveManager.erase_setting("word_search_v1_0_solo")
	SaveManager.erase_setting("word_search_v1_0_duel")
	SaveManager.set_setting("word_search_duel", false)
	DifficultyManager.set_level("caca_palavras", 3)
	vp = SubViewport.new()
	vp.size = Vector2i(720, 1280)
	vp.handle_input_locally = true
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child_autofree(vp)
	await _mount()


func _mount() -> void:
	game = Scene.instantiate()
	vp.add_child(game)
	await wait_process_frames(4)


func after_each() -> void:
	await wait_process_frames(3)
	TranslationServer.set_locale(_locale)
	SaveManager.restore(_settings)
	DifficultyManager.reload()
	PlayerProfile.load_profile()
	LeagueSystem.current_elo = _elo


func _point(index: int) -> Vector2:
	return game.board.global_position + game.board.center_of(index)


func _trace(i: int, finger := -1) -> void:
	var cells: Array = game.state.words[i].cells
	Pointer.drag(vp, _point(int(cells[-1])), _point(int(cells[0])), finger)


func test_drag_and_two_taps(finger = use_parameters([-1, 0])) -> void:
	assert_eq(game.state.words.size(), 8)
	var cells: Array = game.state.words[0].cells
	var start := _point(int(cells[0]))
	var end := _point(int(cells[-1]))
	Pointer.drag(vp, start, end, finger, true)
	Pointer.drag(vp, start, Vector2(0, 0), finger)
	assert_eq(int(game.state.save.errors), 0)
	assert_eq(int(game.state.found), 0)
	Pointer.drag(vp, _point(0), _point(1), finger)
	assert_eq(int(game.state.save.errors), 1)
	_trace(0, finger)
	assert_eq(int(game.state.found), 1)
	var score := int(game.state.scores[0])
	Pointer.drag(vp, start, end, finger)
	assert_eq(int(game.state.scores[0]), score)
	assert_eq(int(game.state.save.errors), 1)
	cells = game.state.words[1].cells
	Pointer.tap(vp, _point(int(cells[0])), finger)
	Pointer.tap(vp, _point(int(cells[-1])), finger)
	assert_eq(int(game.state.found), 2)
	assert_gt(int(game.state.scores[0]), score)


func test_buttons_and_theme_picker() -> void:
	Pointer.tap(vp, game._topics.get_global_rect().get_center(), 0)
	await wait_process_frames(4)
	assert_true(is_instance_valid(game._sheet))
	if not is_instance_valid(game._sheet):
		return
	var grid: GridContainer = game._sheet.content.get_child(0)
	assert_eq(grid.get_child_count(), 12)
	var choice := grid.get_child(1) as Button
	assert_gt(choice.size.x, 280.0)
	Pointer.tap(vp, choice.get_global_rect().get_center(), -1)
	await wait_process_frames(3)
	assert_eq(game._topic, 1)
	Pointer.tap(vp, game._hint.get_global_rect().get_center(), 0)
	assert_eq(int(game.state.hints), 2)
	Pointer.tap(vp, game._mode.get_global_rect().get_center(), 0)
	assert_true(game.duel)
	assert_eq(int(game.state.hints), 3)


func test_resume_hint_and_separate_duel() -> void:
	_trace(0)
	game._give_hint()
	assert_eq(int(game.state.hints), 2)
	var saved: Dictionary = game.state.duplicate(true)
	game._change_mode()
	assert_true(game.duel)
	assert_eq(int(game.state.found), 0)
	_trace(0, 0)
	assert_true(game.state.cpu)
	_trace(1)
	assert_eq(int(game.state.found), 1)
	game._change_mode()
	assert_eq(game.state, saved)
	game.queue_free()
	await wait_process_frames(2)
	await _mount()
	assert_eq(game.state, saved)
	game._change_mode()
	assert_true(game.state.cpu)
	game._opponent()
	assert_eq(int(game.state.found), 2)
	assert_gt(int(game.state.scores[1]), 0)
	game.restart_game()
	game._opponent()
	assert_eq(int(game.state.found), 0)


func test_complete_duel_and_profile() -> void:
	game._change_mode()
	var before := int(PlayerProfile.get_stat("training_points"))
	for i in game.state.words.size():
		if game.state.words[i].owner == 0:
			_trace(i, 0)
			game._opponent()
	assert_true(game.game_over)
	assert_gt(int(game.state.scores[1]), 0)
	var bonus := 10 if game.state.scores[0] > game.state.scores[1] else 0
	assert_eq(int(PlayerProfile.get_stat("training_points")), before + int(game.state.scores[0]) + 6 + bonus)
	assert_false(SaveManager.has_setting(game._key()))
	assert_string_contains(game._ultimo_resultado[0], tr("TRAINING_TITLE"))
	PlayerProfile.flush()
	PlayerProfile.load_profile()
	assert_eq(int(PlayerProfile.get_stat("training_points")), before + int(game.state.scores[0]) + 6 + bonus)


func test_cancel_extra_touch_and_ignore_emulated_mouse() -> void:
	var cells: Array = game.state.words[0].cells
	var a := _point(int(cells[0]))
	var b := _point(int(cells[-1]))
	Pointer.press(vp, a, 0)
	Pointer.tap(vp, _point(1), 1)
	Pointer.press(vp, a, -1, true, false, true)
	Pointer.move(vp, a, b, 0)
	Pointer.press(vp, b, 0, false)
	Pointer.press(vp, b, -1, false, false, true)
	assert_eq(int(game.state.found), 1)
	assert_eq(int(game.state.save.errors), 0)


func test_discard_before_mount() -> void:
	var pending := Scene.instantiate()
	pending.free()
	assert_no_new_orphans()


func test_solo_full_round_credits_training_only_once() -> void:
	PlayerProfile.set_stat("training_days", 6)
	PlayerProfile.set_stat("training_today", 99)
	var before := int(PlayerProfile.get_stat("training_points"))
	for i in game.state.words.size():
		_trace(i, i % 2 - 1)
	assert_true(game.game_over)
	assert_false(SaveManager.has_setting(game._key()))
	var points := int(game.state.scores[0]) + 16
	assert_eq(int(PlayerProfile.get_stat("training_points")), before + points)
	assert_eq(int(PlayerProfile.get_stat("training_days")), 7)
	assert_has(PlayerProfile.unlocked_achievements, "ACH_TRAINING_7")
	assert_eq(DifficultyManager.get_level("caca_palavras"), 4)
	assert_has(PlayerProfile.unlocked_achievements, "ACH_WORD_SEARCH")
	assert_gt(int(PlayerProfile.get_stat("record_caca_palavras")), 0)
	game.report_match_result(true, {"score": 500})
	_trace(0)
	assert_eq(int(PlayerProfile.get_stat("training_points")), before + points)
	assert_eq(int(PlayerProfile.get_stat("training_days")), 7)
	game.restart_game()
	assert_false(game.game_over)
	assert_eq(int(game.state.found), 0)
	assert_eq(int(game.state.save.recipe.level), 4)


func test_layout_and_languages() -> void:
	for language in ["pt_BR", "en", "es"]:
		TranslationServer.set_locale(language)
		game.queue_free()
		await wait_process_frames(2)
		await _mount()
		assert_eq(game._themes.size(), 12)
		assert_eq(game._themes[0], {"pt_BR":"Mar", "en":"Ocean", "es":"Mar"}[language])
		assert_ne(tr("GAME_WORD_SEARCH"), "GAME_WORD_SEARCH")
		DifficultyManager.set_level("caca_palavras", 10)
		game._change_mode()
		game.restart_game()
		for extent in [Vector2i(720, 1280), Vector2i(720, 1560), Vector2i(1280, 720),
				Vector2i(1024, 1366), Vector2i(1366, 1024), Vector2i(1920, 1080)]:
			vp.size = extent
			await wait_process_frames(4)
			var area: Rect2 = game.mobile_hud_metrics.content_rect
			var board: Rect2 = game.board.get_global_rect()
			for node in [game.board, game._header, game.words, game._controls]:
				assert_true(area.encloses(node.get_global_rect()), "%s %s %s" % [language, extent, node.name])
			assert_false(board.intersects(game.words.get_global_rect()))
			assert_false(board.intersects(game._header.get_global_rect()))
			assert_false(game.words.get_global_rect().intersects(game._controls.get_global_rect()))
			assert_gt(board.size.x, 480.0)


func test_other_training_games_and_day_rollover() -> void:
	var match_data := {"win": true, "difficulty": 5, "difficulty_delta": 1}
	for id in ["sudoku", "memoria", "campo_minado", "caminho_numerico"]:
		assert_eq(GamificationManager.training_points(id, match_data), 38)
	assert_eq(GamificationManager.training_points("poker", match_data), 0)
	assert_eq(GamificationManager.training_points("sudoku", {"win": true, "assisted": true}), 0)
	assert_eq(GamificationManager.training_points("memoria", {"win": true, "mode": "versus"}), 0)
	assert_eq(GamificationManager.training_points("caca_palavras", {"score": 31, "errors": 3}), 31)
	assert_eq(GamificationManager.training_points("caca_palavras", {"score": 31, "training_level": 5}), 41)
	assert_eq(GamificationManager.training_points("caca_palavras", {"score": 31, "abandoned": true}), 0)
	PlayerProfile.set_stat("daily_date", "2001-01-01")
	PlayerProfile.set_stat("training_today", 120)
	assert_eq(GamificationManager.training_today(), 0)
	PlayerProfile.roll_daily_bucket()
	assert_eq(int(PlayerProfile.get_stat("training_today")), 0)
