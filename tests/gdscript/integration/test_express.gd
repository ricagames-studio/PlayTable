extends GutTest

const Scene := preload("res://games/cruzadinha_express/ExpressGame.tscn")
const Pointer := preload("res://tests/gdscript/integration/pointer_events.gd")
const SAVE := "cruzadinha_pt_v1"
var vp: SubViewport
var game
var settings: Dictionary
var locale: String
var elo: int


func before_each() -> void:
	PlayerProfile.flush()
	settings = SaveManager.snapshot()
	locale = TranslationServer.get_locale()
	elo = LeagueSystem.current_elo
	TranslationServer.set_locale("pt_BR")
	SaveManager.erase_setting(SAVE)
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
	await wait_process_frames(6)


func after_each() -> void:
	game.queue_free()
	await wait_process_frames(2)
	TranslationServer.set_locale(locale)
	SaveManager.restore(settings)
	DifficultyManager.reload()
	PlayerProfile.load_profile()
	LeagueSystem.current_elo = elo


func _tap(b: Control, finger := 0) -> void:
	Pointer.tap(vp, b.get_global_rect().get_center(), finger)
	await wait_process_frames(2)


func _type(word: String) -> void:
	for c in word:
		var key := InputEventKey.new()
		key.keycode = c.unicode_at(0)
		key.unicode = c.unicode_at(0)
		key.pressed = true
		vp.push_input(key, true)


func test_category_and_back_destination() -> void:
	assert_eq(GameCatalog.categoria(game.game_id), &"training")
	assert_eq(game.menu_scene_path, "res://core/telas/MenuTreino.tscn")
	var menu = load(game.menu_scene_path).instantiate()
	vp.add_child(menu)
	await wait_process_frames(5)
	assert_not_null(menu.find_child("Jogo_cruzadinha_express", true, false))
	var tab := menu.find_child("Categoria_training", true, false) as Button
	var strip := tab.get_parent().get_parent() as ScrollContainer
	assert_true(strip.get_global_rect().encloses(tab.get_global_rect()),
		"A aba de treino %s deve caber na faixa %s" % [tab.get_global_rect(), strip.get_global_rect()])
	assert_eq(GameMenu.get_game_intro_path(GameCatalog.find_by_id(game.game_id)),
		"res://games/cruzadinha_express/intro.jpg")


func test_open_from_training_profile() -> void:
	var profile = load("res://core/telas/PerfilScreen.tscn").instantiate()
	vp.add_child(profile)
	await wait_process_frames(6)
	var training := profile.find_child("Training", true, false) as Control
	assert_not_null(training)
	if not training:
		return
	var games := training.find_children("*", "Button", true, false)
	assert_eq(games.size(), 1)
	if games.is_empty():
		return
	games[0].pressed.emit()
	await wait_process_frames(5)
	var row := profile.find_child("Trilha_cruzadinha_express", true, false) as Button
	assert_not_null(row)
	if not row:
		return
	assert_string_contains(row.accessibility_name, "Cruzadinha Express")
	row.pressed.emit()
	await wait_process_frames(5)
	var play := profile.find_child("BtnJogar", true, false) as Button
	assert_not_null(play)
	if not play:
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


func test_minigame_real_input_and_crossing() -> void:
	assert_eq(game.game_id, "cruzadinha_express")
	assert_has(GamificationManager.TRAINING_GAMES, game.game_id)
	assert_eq(game.state.pack, "dia")
	await _tap(game.get_node("Rodada/Temas"))
	await wait_process_frames(5)
	await _tap(game._sheet.content.get_node("mini"))
	assert_eq(game.state.words.size(), 4)
	await _tap(game._keys.get_node("S"))
	await _tap(game._keys.get_node("O"), -1)
	_type("L")
	assert_eq(game.state.letters.left(3), "SOL")
	assert_eq(int(game.state.word), 1)
	for n in [1, 0]:
		Pointer.tap(vp, game.board.global_position + game.board.center_of(2), 1)
		assert_eq(int(game.state.word), n)
	Pointer.tap(vp, game.board.global_position + game.board.center_of(2), 1)
	assert_eq(int(game.state.word), 1)
	game.show_rules()
	_type("X")
	assert_eq(game.state.letters[8], " ")
	game.hide_rules()
	_type("ÚX")
	await _tap(game.get_node("Acoes/Conferir"))
	assert_eq(game.state.marks[8], "+")
	assert_eq(game.state.marks[14], "!")
	assert_eq(int(game.state.errors), 1)
	await _tap(game._keys.get_node("Apagar"))
	assert_eq(game.state.letters[14], " ")
	_type("AMORAR")
	assert_true(game.game_over)
	assert_eq(game._training_points, 0)
	assert_eq(int(game.state.streak), 0)
	assert_true(game._summary.visible)
	await _tap(game._continue)
	assert_false(game.game_over)


func test_hints_duo_clear_and_separate_saves() -> void:
	game._choose("mini")
	game._themes()
	game._mode(true)
	_type("SOL")
	assert_string_contains(game._index.text, "Vez de 2")
	await _tap(game._hint)
	assert_eq(int(game.state.score), 95)
	assert_eq(game.state.marks[8], "?")
	game._choose("brasil")
	assert_eq(int(game.state.score), 100)
	game._choose("mini")
	await _mount()
	assert_true(game.state.duo)
	assert_eq(game.state.pack, "mini")
	assert_eq(int(game.state.score), 95)
	await _tap(game._reset)
	await wait_process_frames(4)
	await _tap(game._sheet.footer.get_child(0))
	assert_eq(game.state.letters.strip_edges(), "U")
	assert_eq(int(game.state.score), 95)
	await _tap(game._clues)
	assert_true(game.voltar_do_aparelho())
	assert_false(game.game_over)


func test_daily_completion_once_and_themed_progress() -> void:
	# Uma segunda instância fornece as letras por revelação. A partida real
	# é resolvida pelo teclado, sem acesso ao gabarito pelo snapshot.
	for pack in ["dia", "brasil", "cinema"]:
		game._choose(pack)
		var duo: bool = pack == "brasil"
		if game.state.duo != duo:
			game._play("duo")
		assert_eq(game.state.duo, duo)
		var previous := GamificationManager.training_today()
		var oracle = ClassDB.instantiate("PlayTableExpress")
		oracle.start(game._today(), game._engine.checkpoint())
		for i in 81:
			oracle.play("hint", 0)
		var solved: Dictionary = JSON.parse_string(oracle.snapshot())
		assert_true(solved.finished)
		for i in 81:
			if game.game_over:
				break
			_type(solved.letters[int(game.state.cursor)])
		assert_true(game.game_over)
		assert_true(game._result_reported)
		assert_eq(int(game.state.streak), 1)
		var earned := GamificationManager.training_today()
		if duo:
			assert_eq(game._training_points, 0)
			assert_eq(earned, previous, "a dupla mantém o placar compartilhado fora do treino individual")
		else:
			assert_gt(game._training_points, 100)
		await _mount()
		assert_true(game.game_over)
		assert_false(game._result_reported)
		assert_eq(GamificationManager.training_today(), earned)
	game._more()
	assert_eq(int(game.state.levels.cinema[0]), 2)
	assert_false(game.game_over)
	assert_eq(int(game.state.streak), 1)


func test_layout_and_languages() -> void:
	for lang in ["pt_BR", "en", "es"]:
		TranslationServer.set_locale(lang)
		await _mount()
		assert_ne(tr("GAME_EXPRESS"), "GAME_EXPRESS")
		assert_ne(tr("CE_CLUES"), "CE_CLUES")
		for extent in [Vector2i(720, 1280), Vector2i(720, 1560), Vector2i(1280, 720),
				Vector2i(1024, 1366), Vector2i(1366, 1024), Vector2i(1706, 960)]:
			vp.size = extent
			await wait_process_frames(5)
			var area: Rect2 = game.mobile_hud_metrics.content_rect
			var nodes := [game.board, game._toolbar, game._actions, game._keys, game._ribbon, game._scroll]
			for i in nodes.size():
				if not nodes[i].visible:
					continue
				var box: Rect2 = nodes[i].get_global_rect()
				assert_true(area.encloses(box), "%s %s %s" % [lang, extent, nodes[i].name])
				for j in i:
					if nodes[j].visible:
						assert_false(box.intersects(nodes[j].get_global_rect()), "%s %s x %s" % [extent, nodes[i].name, nodes[j].name])
			assert_gt(game.board.spacing(), 44.0)
			for cell in game.board._numbers:
				assert_eq(game.board._cell_at(game.board.center_of(cell)), cell)
