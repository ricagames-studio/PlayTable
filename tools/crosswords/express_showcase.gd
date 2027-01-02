extends SceneTree

## tools/one_godot.sh express -- --path . -s tools/crosswords/express_showcase.gd -- <pasta>
const SCENE := "res://games/cruzadinha_express/ExpressGame.tscn"
const Pointer := preload("res://tests/gdscript/integration/pointer_events.gd")
var viewport := SubViewport.new()
var game
var output: String


func _initialize() -> void:
	output = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(output)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	viewport.size = Vector2i(720, 1280)
	viewport.process_mode = Node.PROCESS_MODE_ALWAYS
	viewport.handle_input_locally = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	await process_frame
	TranslationServer.set_locale("pt_BR")
	var menu = load("res://core/telas/MenuTreino.tscn").instantiate()
	viewport.add_child(menu)
	await _frames(8)
	await _shot("categoria", 720, 1280)
	menu.queue_free()
	await _frames(3)
	var profile = load("res://core/telas/PerfilScreen.tscn").instantiate()
	viewport.add_child(profile)
	await _frames(8)
	profile._training_games()
	await create_timer(0.35).timeout
	await _shot("treino", 720, 1280)
	profile.queue_free()
	await _frames(3)
	game = load(SCENE).instantiate()
	viewport.add_child(game)
	await _frames(12)
	if not game.has_method("_choose") or game.state.is_empty():
		push_error("Extensão da Cruzadinha Express ausente")
		quit(1)
		return
	await _shot("hoje", 720, 1280)
	game._themes()
	await create_timer(0.35).timeout
	await _shot("temas", 720, 1280)
	game._choose("mini")
	await _frames(6)
	await _type("SOLU")
	await _shot("miniatura", 720, 1280)
	await _shot("miniatura-desktop", 1706, 960)
	await _type("X")
	game._play("check")
	await _shot("conferir", 1280, 720)
	await _type("AMORAR")
	await _shot("resultado", 720, 1280)
	if not game.game_over:
		push_error("A miniatura não terminou")
		quit(1)
		return
	game._choose("comida")
	await _frames(4)
	for i in 4:
		game._play("hint")
	await _shot("comida", 720, 1560)
	await _shot("tablet", 1024, 1366)
	await _shot("tablet-deitado", 1366, 1024)
	await _shot("celular-deitado", 1280, 720)
	await _shot("desktop", 1706, 960)
	game._all_clues()
	await create_timer(0.35).timeout
	await _shot("pistas", 720, 1280)
	game.voltar_do_aparelho()
	game._choose("dia")
	await _frames(6)
	var oracle = ClassDB.instantiate("PlayTableExpress")
	oracle.start(game._today(), game._engine.checkpoint())
	for i in 81:
		oracle.play("hint", 0)
	var solved: Dictionary = JSON.parse_string(oracle.snapshot())
	game._play("hint")
	for i in 12:
		await _type(solved.letters[int(game.state.cursor)])
	await _shot("diaria", 720, 1280)
	for i in 81:
		if game.game_over:
			break
		game._play("type", solved.letters.unicode_at(int(game.state.cursor)))
	# Aguarde os avisos de conquistas para mostrar a sequência e a pontuação juntas.
	await create_timer(8.0).timeout
	await _shot("conclusao", 720, 1280)
	viewport.queue_free()
	await _frames(4)
	quit()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _type(letters: String) -> void:
	for letter in letters:
		var key: Button = game._keys.get_node(letter)
		Pointer.tap(viewport, key.get_global_rect().get_center(), 0)
		await _frames(2)


func _shot(id: String, w: int, h: int) -> void:
	viewport.size = Vector2i(w, h)
	await _frames(12)
	RenderingServer.force_draw(false)
	var file := output.path_join(id + ".png")
	var error := viewport.get_texture().get_image().save_png(file)
	print(id, " ", error, " ", viewport.size)
	if error != OK:
		quit(1)
