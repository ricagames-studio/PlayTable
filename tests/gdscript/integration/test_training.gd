extends GutTest

const MENU := preload("res://core/telas/MenuJogos.tscn")
const TRAINING := preload("res://core/telas/MenuTreino.tscn")
const HOME := preload("res://core/telas/MainMenu.tscn")
var _stats: Dictionary
var _filters: Array
var _locale: String
var _owned: bool


func before_each() -> void:
	_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("pt_BR")
	_stats = PlayerProfile.stats.duplicate(true)
	_owned = PlayerProfile.server_owned
	PlayerProfile.stats = {"daily_date": Time.get_date_string_from_system()}
	_filters = [GameMenu._saved_mode, GameMenu._saved_progress, GameMenu._saved_players]
	GameMenu._saved_mode = 0
	GameMenu._saved_progress = 0
	GameMenu._saved_players = 0


func after_each() -> void:
	PlayerProfile.stats = _stats
	PlayerProfile.server_owned = _owned
	TranslationServer.set_locale(_locale)
	GameMenu._saved_mode = _filters[0]
	GameMenu._saved_progress = _filters[1]
	GameMenu._saved_players = _filters[2]


func _mount(scene: PackedScene, args := {}, extent := Vector2i(720, 1280)) -> Control:
	var viewport := SubViewport.new()
	viewport.size = extent
	add_child_autofree(viewport)
	var screen: Control = scene.instantiate()
	if screen.has_method("on_scene_args"):
		screen.on_scene_args(args)
	viewport.add_child(screen)
	await wait_process_frames(5)
	return screen


func _click(screen: Control, id: String) -> void:
	var button := screen.find_child(id, true, false) as Button
	assert_not_null(button, id)
	if button:
		assert_false(button.disabled, id)
		button.pressed.emit()
	await wait_process_frames(3)


func test_sections_eligibility_and_search() -> void:
	var eligible: Array[String] = []
	for game in GameCatalog.get_training_games():
		if game.has_mode(GameDefinition.Mode.SOLO):
			eligible.append(GameCatalog.game_id_of(game))
	eligible.sort()
	var scored := GamificationManager.TRAINING_GAMES.duplicate()
	scored.sort()
	assert_eq(eligible, scored)
	for games in [GameCatalog.get_training_games(), GameCatalog.get_board_games(), GameCatalog.get_card_games()]:
		var sections := GameCatalog.sections(games)
		assert_eq(sections.size(), 4)
		for section in sections:
			assert_ne(tr(section.title), section.title)
	var menu := await _mount(TRAINING) as GameMenu
	assert_eq(menu._jogos_filtrados("resta 1").map(GameCatalog.game_id_of), ["solitario"])
	assert_eq(menu._jogos_filtrados("treine seu cerebro").size(), 11)
	assert_eq(menu._jogos_filtrados("memoria e atencao").size(), 2)
	assert_eq(menu._jogos_filtrados("dados e blefe").size(), 3)
	assert_eq(menu._jogos_filtrados("palavras cruzadas").size(), 2)
	assert_eq(menu._jogos_filtrados("truco mineiro").size(), 1)


func test_friends_choose_six_and_view_pool_or_stop() -> void:
	var menu := await _mount(MENU, {"friends": true}) as GameMenu
	assert_eq(menu.filtro_modo, GameMenu.FRIENDS)
	assert_not_null(menu.get_node_or_null("FiltroOverlay"))
	assert_null(menu.find_child("Modo_" + str(GameDefinition.Mode.SOLO), true, false))
	assert_null(menu.find_child("Modo_" + str(GameDefinition.Mode.AI), true, false))
	await _click(menu, "Pessoas_6")
	await _click(menu, "BtnLimpar")
	assert_eq(menu.filtro_modo, GameMenu.FRIENDS)
	assert_eq(menu.filtro_pessoas, 0)
	await _click(menu, "Pessoas_6")
	var ids := menu._jogos_filtrados("").map(GameCatalog.game_id_of)
	assert_eq(ids, ["stop", "sinuca", "dados_blefe"])
	assert_eq(menu._jogos_filtrados("", GameDefinition.Mode.VERSUS).map(GameCatalog.game_id_of), ["stop"])
	assert_eq(menu._jogos_filtrados("", GameDefinition.Mode.ONLINE, 0, 8).map(GameCatalog.game_id_of), ["sinuca"])
	await _click(menu, "BtnVerJogos")
	await wait_seconds(0.30)
	await _click(menu, "Jogo_sinuca")
	assert_null(menu.find_child("BtnJogar", true, false))
	assert_not_null(menu.find_child("BtnJogarOnline", true, false))
	menu.voltar_do_aparelho()
	await wait_seconds(0.30)
	await _click(menu, "Jogo_stop")
	assert_not_null(menu.find_child("BtnJogar", true, false))
	assert_not_null(menu.find_child("BtnJogarOnline", true, false))
	var again := await _mount(MENU) as GameMenu
	assert_eq(again.filtro_pessoas, 6)
	await _click(again, "FiltroPessoas")
	assert_eq(again.filtro_pessoas, 0)
	assert_eq(again._jogos_filtrados("").size(), 29)
	var home_train := await _mount(TRAINING, {"clear_filters": true}) as GameMenu
	assert_eq(home_train._filtros_ativos(), 0)
	assert_not_null(home_train.find_child("BtnDesafio", true, false))


func test_friends_keep_their_group_size_when_opening_a_room() -> void:
	var lobby := await _mount(preload("res://core/telas/LobbyScreen.tscn"), {"game_id": "sinuca", "players": 6})
	await _click(lobby, "BtnNovoJogo")
	assert_eq(lobby._lugares, 6)
	assert_true((lobby.find_child("Lugares6", true, false) as Button).button_pressed)


func test_daily_streak_skill_and_gap() -> void:
	var service := GamificationManager
	var date := "2026-12-30"
	var game := service.training_challenge(date)
	service._training_log(game, 30, false, date)
	assert_false(service.training_completed(date))
	service._training_log(game, 40, true, date)
	assert_true(service.training_completed(date))
	assert_eq(service.training_streak(date), 1)
	assert_eq(service.training_streak("2026-12-31"), 1)
	assert_false(service.training_completed("2026-12-31"))
	assert_ne(service.training_challenge("2026-12-31"), game)
	var skill := GameCatalog.find_by_id(game).section
	assert_eq(service.training_skill(skill, date), {"points": 70, "today": 70})
	assert_eq(service.training_skill(skill, "2026-12-31"), {"points": 70, "today": 0})
	service._training_log("hanoi", 50, true, "2026-12-31")
	service._training_log("solitario", 40, true, "2027-01-01")
	assert_eq(service.training_streak("2027-01-01"), 3)
	assert_eq(service.training_streak("2027-01-03"), 0)
	service._training_log("sudoku", 35, true, "2027-01-03")
	assert_eq(service.training_streak("2027-01-03"), 1)


func test_personal_training_is_independent_of_official_rewards() -> void:
	PlayerProfile.server_owned = true
	var xp := PlayerProfile.lifetime_xp
	for id in ["solitario", "hanoi", "onde_esta_as"]:
		for invalid in [{"win": false}, {"win": true, "mode": "versus"}, {"win": true, "mode": "online"},
				{"win": true, "assisted": true}, {"win": true, "abandoned": true}]:
			assert_eq(GamificationManager.training_points(id, invalid), 0)
		GamificationManager._record_training(id, {"win": true, "difficulty": 4})
	assert_eq(GamificationManager.training_points("stop", {"win": true}), 0)
	assert_eq(GamificationManager.training_today(), 114)
	assert_eq(PlayerProfile.get_stat("training_days"), 1)
	assert_eq(GamificationManager.training_skill("MENU_SEC_LOGIC").today, 76)
	assert_eq(GamificationManager.training_skill("MENU_SEC_ATTENTION").today, 38)
	assert_eq(PlayerProfile.lifetime_xp, xp)
	GamificationManager._record_training("hanoi", {"win": true})
	assert_eq(PlayerProfile.get_stat("training_days"), 1)


func test_cloud_merge_keeps_daily_values_separate() -> void:
	GamificationManager._training_log("hanoi", 44, true, "2024-05-10")
	var old: Dictionary = PlayerProfile.get_stat("training_log").duplicate(true)
	GamificationManager._training_log("sudoku", 34, true, "2024-05-12")
	var current: Dictionary = PlayerProfile.get_stat("training_log").duplicate(true)
	CloudSaveSync._merge_training(old)
	CloudSaveSync._merge_training(current)
	assert_eq(PlayerProfile.get_stat("training_log"), current)
	PlayerProfile.stats["training_log"] = old
	CloudSaveSync._merge_training(current)
	assert_eq(PlayerProfile.get_stat("training_log"), current)


func test_titles_and_skill_panel_across_locales() -> void:
	for locale in ["pt_BR", "en", "es"]:
		TranslationServer.set_locale(locale)
		var home := await _mount(HOME)
		for key in ["training", "board", "cards"]:
			var card := home.find_child("Categoria_" + key, true, false) as Button
			assert_not_null(card)
			var title := card.find_child("Nome", true, false) as Label
			assert_gt(title.size.y, 20.0, locale + " " + key)
			assert_lte(title.get_line_count(), 2)
		assert_not_null(home.find_child("BtnComAmigos", true, false))
		var game := GamificationManager.training_challenge()
		PlayerProfile.set_stat("last_training_game", "hanoi" if game != "hanoi" else "sudoku")
		var train := await _mount(TRAINING)
		var tab := train.find_child("Categoria_training", true, false) as Button
		assert_eq(tab.accessibility_name, tr("TRAINING_TITLE"))
		assert_ne(tab.text, "MENU_TAB_TRAINING")
		for button: Button in tab.get_parent().get_children():
			assert_gte(button.get_global_rect().position.x, 0.0, locale + " " + button.name)
			assert_lte(button.get_global_rect().end.x, 720.0, locale + " " + button.name)
		assert_not_null(train.find_child("BtnUltimoTreino", true, false))
		await _click(train, "BtnHabilidades")
		var sheet := train.get_node_or_null("TrainingSkills")
		assert_not_null(sheet)
		assert_true(train.voltar_do_aparelho())
		for screen in [train, home]:
			screen.get_parent().queue_free()
