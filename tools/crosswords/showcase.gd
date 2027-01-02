extends SceneTree

## Use tools/one_godot.sh giro -- --path . -s tools/crosswords/showcase.gd -- <pasta>.
## O perfil temporário recebe gestos de viewport e fases específicas de teste.
const Pointer := preload("res://tests/gdscript/integration/pointer_events.gd")
const SCENE := "res://games/palavras_cruzadas/CrosswordsGame.tscn"
var game
var viewport := SubViewport.new()
var destination: String
var failed := false
var fresh: String


func _initialize() -> void:
	destination = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(destination)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	# A janela de captura pode ficar em segundo plano no Mac. Só esta tela
	# de teste continua recebendo o toque sintético durante a pausa da janela.
	viewport.process_mode = Node.PROCESS_MODE_ALWAYS
	viewport.handle_input_locally = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	await process_frame
	TranslationServer.set_locale("pt_BR")
	await _resize(720, 1280)
	await _mount()
	fresh = game._engine.checkpoint()
	await _shot("inicio")
	game._settings()
	await _wait_seconds(0.35)
	await _shot("ritmo")
	game.voltar_do_aparelho()
	await _frames(4)
	_drag("MAR")
	_drag("ARO")
	await _wait_seconds(0.5)
	_drag("AMOR", true)
	await _shot("gesto")
	Pointer.press(viewport, _point(3), 0, false)
	await _wait_seconds(0.5)
	game._dictionary()
	await _wait_seconds(0.3)
	await _shot("dicionario")
	game.voltar_do_aparelho()
	await _frames(4)
	await _preview("busca", 4.2)
	_drag("RAMO")
	await _wait_seconds(0.65)
	await _shot("conclusao")
	game.restart_game()
	await _frames(8)
	_drag("GATO")
	await _wait_seconds(1.4)
	await _shot("ovni")
	await _preview("sudoku", 5.4)
	await _stage(3, "DAVI")
	_drag("DIA")
	await _wait_seconds(1.4)
	await _shot("dinamite")
	await _stage(4, "RCOA")
	_drag("ARCO")
	await _wait_seconds(1.4)
	await _shot("monstro")
	await _resize(1280, 720)
	await _stage(476, "ALSOHF")
	_drag("FOLHA")
	_drag("SOFA")
	await _wait_seconds(1.3)
	await _shot("celular-deitado")
	await _resize(1024, 1366)
	await _stage(2820, "EASODIF")
	_drag("DESAFIO")
	_drag("FIO")
	_drag("SEDA")
	await _wait_seconds(1.35)
	await _shot("tablet")
	await _resize(1366, 1024)
	await _shot("tablet-deitado")
	game._settings()
	await _wait_seconds(0.35)
	await _shot("ritmo-tablet")
	game.voltar_do_aparelho()
	await _frames(4)
	await _stage(21000, "IOVGETRRS")
	_drag("REGISTRO")
	_drag("VIGOR")
	_drag("VESTIR")
	await _wait_seconds(1.3)
	await _shot("ultima")
	await _resize(720, 1560)
	await _shot("ultima-celular")
	await _preview("previa", 5.1)
	game.queue_free()
	viewport.queue_free()
	await _frames(6)
	quit(1 if failed else 0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _preview(id: String, seconds: float) -> void:
	game._refill()
	game._watch()
	await _wait_seconds(seconds)
	await _shot(id)
	game.voltar_do_aparelho()
	await _frames(4)


func _wait_seconds(seconds: float) -> void:
	await create_timer(seconds).timeout


func _resize(w: int, h: int) -> void:
	var extent := Vector2i(w, h)
	viewport.size = extent
	await _frames(12)


func _mount() -> void:
	game = load(SCENE).instantiate()
	game.process_mode = Node.PROCESS_MODE_ALWAYS
	viewport.add_child(game)
	await _frames(16)


func _stage(level: int, order: String) -> void:
	game.queue_free()
	await _frames(3)
	var saved := fresh.replace('"level":1,', '"level":%d,' % level).replace("MAOR", order)
	root.get_node("SaveManager").set_setting("crosswords_pt_v1", saved)
	await _mount()
	if int(game.state.progress.level) != level:
		failed = true
		push_error("Fase incorreta %d" % level)


func _point(i: int) -> Vector2:
	return game.wheel.global_position + game.wheel.center_of(i)


func _drag(word: String, hold := false) -> void:
	var before: int = game.state.progress.found.size() + game.state.progress.extras.size()
	var used := []
	var prev := Vector2.ZERO
	for letter in word:
		var i: int = game.wheel.letters.find(letter)
		while i in used:
			i = game.wheel.letters.find(letter, i+1)
		if i < 0:
			push_error(word)
			failed = true
			return
		var point := _point(i)
		if used.is_empty():
			Pointer.press(viewport, point, 0)
		else:
			Pointer.move(viewport, prev, point, 0)
		prev = point
		used.append(i)
	if not hold:
		Pointer.press(viewport, prev, 0, false)
		if game.state.progress.found.size() + game.state.progress.extras.size() != before + 1:
			failed = true
			push_error("Gesto não registrado · " + word)


func _shot(id: String) -> void:
	await _frames(5)
	# No macOS a janela coberta pode deixar de receber frames de apresentação.
	RenderingServer.force_draw(false)
	var img := viewport.get_texture().get_image()
	if img.save_png(destination.path_join(id + ".png")) != OK:
		failed = true
	print("Giro ", id, " ", img.get_size(), " fase ", game.state.progress.level, " acertos ", game.state.progress.found)
