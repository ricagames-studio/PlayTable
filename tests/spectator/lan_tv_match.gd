extends SceneTree

## Uma partida real de Quatro em Linha na sala local, com o aplicativo inteiro
## como anfitrião, um convidado por socket e a tela em loopback.
##
##   godot --headless --path . -s tests/spectator/lan_tv_match.gd
##
## Grava perfil como uma partida comum: rode com um HOME temporário. Sai com 0
## quando tudo passa.

const RoomLink := preload("res://core/net/RoomLink.gd")
const Receiver := preload("res://core/spectator/TVLocalReceiver.gd")
const HostScene := preload("res://core/spectator/TVLocalHost.tscn")
const Screen := preload("res://core/spectator/TVLocalScreen.tscn")

var _net: Node
var _table: Node
var _panel: Node
var _guest := RoomLink.new()
var _screen := Receiver.new()
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Engine.max_fps = 60
	_net = root.get_node("NetworkManager")
	_panel = HostScene.instantiate()
	root.add_child(_panel)
	_check(not _panel.turn_on("127.0.0.1"), "sem partida não há TV")
	if await _enter() and await _connect_screen():
		await _check_match()
		await _check_rematch()
	await _check_standalone()
	_net.leave()
	await _until(func() -> bool: return _screen.phase == Receiver.Phase.ENDED, "sair da sala fecha a TV")
	_check(_screen.state().is_empty() and not _panel.broadcast.is_open(), "nada fica na tela")
	await _wait(300)
	_panel.queue_free()
	await process_frame
	# Assim como em tests/gdscript/release_audio.gd, libere os efeitos antes de sair.
	for player in root.get_node("AudioManager").sfx_players:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	await create_timer(0.25).timeout
	print("TV local na partida: ", "ok" if _failures == 0 else "%d falha(s)" % _failures)
	quit(0 if _failures == 0 else 1)


func _enter() -> bool:
	if not _net.host("quatro_em_linha"):
		_check(false, "sala local aberta")
		return false
	if not await _until(func() -> bool: return _net.in_lobby(), "anfitrião na sala"):
		return false
	_guest.open("ws://127.0.0.1:%d" % _net._hub.port, {"op": "join", "name": "Convidado"})
	return await _until(func() -> bool:
		_table = _net._table
		return _net.is_active() and is_instance_valid(_table) and _guest.playing(), "partida aberta")


func _connect_screen() -> bool:
	_check(not _net.tv_supported(), "a TV local nasce desligada")
	_check(_panel.turn_on("127.0.0.1"), "TV ligada")
	await _until(func() -> bool: return _net.tv_supported() and _guest.tv_supported(), "oferta nos dois aparelhos")
	var server: RefCounted = _panel.broadcast.server
	_check(_screen.pair(_panel.broadcast.shown_address(), server.code()), "código do painel")
	if not await _until(func() -> bool: return _screen.phase == Receiver.Phase.CONFIRMING, "tela pareada"):
		return false
	server.confirm(server.screens()[0]["id"])
	return await _until(func() -> bool: return _screen.phase == Receiver.Phase.READY, "tela confirmada")


func _check_match() -> void:
	await _play(0)
	await _wait(300)
	_check(_screen.state().is_empty(), "sem aceite nada sai")
	_panel.allow()
	await _wait(300)
	_check(_screen.state().is_empty(), "o aceite do anfitrião não basta")
	_guest.ask_tv(true, false)
	await _until(func() -> bool: return _screen.is_fresh(), "os dois aceitaram")
	_same_table("a primeira posição é a mesa de agora")
	_check(_net.tv_link() == "" and _net._tv == null, "nenhum endereço nem publicação na internet")

	await _hear(1)
	await _until(func() -> bool: return _screen.sequence() == 2, "lance do convidado")
	_same_table("lance do convidado")
	await _play(0)
	await _until(func() -> bool: return _screen.sequence() == 3, "lance do anfitrião")
	_same_table("lance do anfitrião")

	_panel.withdraw()
	await _until(func() -> bool: return _screen.state().is_empty(), "o anfitrião retira")
	_check(_net.is_active() and not _table.game_over, "a partida continua")
	await _agree()
	_same_table("novo aceite, mesa atual")

	await _hear(1)
	await _play(0)
	await _hear(1)
	await _play(0)   # quatro vermelhas na coluna 0
	await _until(func() -> bool: return _table.game_over, "fim da partida")
	await _until(func() -> bool: return _screen.state().is_empty(), "a transmissão acaba com a partida")
	_check(_screen.phase == Receiver.Phase.READY, "a tela continua pareada")


func _check_rematch() -> void:
	_net.request_restart()
	await _until(func() -> bool: return _net.round_number == 2 and not _table.game_over, "revanche")
	await _wait(400)
	_check(_screen.state().is_empty(), "a revanche nasce sem transmissão")
	await _agree()
	_same_table("mesa da revanche")

	# Recomeçar com a TV no ar também a encerra.
	_net.request_restart()
	await _until(func() -> bool: return _net.round_number == 3, "terceira rodada")
	await _until(func() -> bool: return _screen.state().is_empty(), "o aceite não passa para a outra rodada")


## A cena da tela abre sozinha e recusa um endereço da internet.
func _check_standalone() -> void:
	var scene := Screen.instantiate()
	root.add_child(scene)
	await process_frame
	_check(scene._form.visible and not scene._board.visible, "formulário")
	scene._address.text = "8.8.8.8"
	scene._code.text = "ABCDE-FGHJK"
	scene._connect_now()
	_check(scene.receiver.reason == "address" and scene._form.visible, "endereço da internet recusado")
	scene.queue_free()
	await process_frame


# ----------------------------------------------------------------- auxiliares

func _agree() -> void:
	await _until(func() -> bool: return _net._hub.tv_grant == 0 and not _guest.tv_wanted(), "aceites zerados")
	_panel.allow()
	_guest.ask_tv(true, false)
	await _until(func() -> bool: return _screen.is_fresh(), "todos aceitaram")


func _play(col: int) -> void:
	await _until(func() -> bool: return _table._my_side() != 0, "minha vez")
	_table._on_col_pressed(col)


func _hear(col: int) -> void:
	await _until(func() -> bool: return not _table.is_animating \
		and _table._lado_da_vez() == _net.remote_side(), "vez do convidado")
	var pieces: int = _table._pecas_no_tabuleiro()
	_guest.send({"k": "m", "r": _net.round_number, "p": {"col": col}})
	await _until(func() -> bool: return _table._pecas_no_tabuleiro() == pieces + 1, "jogada do convidado")


func _same_table(what: String) -> void:
	var board: Array = _screen.state().get("board", [])
	var equal: bool = board.size() == _table.board.cells.size()
	for i in mini(board.size(), _table.board.cells.size()):
		equal = equal and board[i] == int(_table.board.cells[i])
	_check(equal, what)


func _check(passed: bool, what: String) -> void:
	if not passed:
		_failures += 1
		printerr("FALHOU: ", what)


func _pump() -> void:
	_guest.poll(1.0 / 60.0)
	_screen.poll()


func _wait(ms: int) -> void:
	var limit := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < limit:
		_pump()
		await process_frame


func _until(ready: Callable, what: String) -> bool:
	var limit := Time.get_ticks_msec() + 20_000
	while not ready.call():
		if Time.get_ticks_msec() > limit:
			_check(false, "tempo esgotado: " + what)
			return false
		_pump()
		await process_frame
	return true
