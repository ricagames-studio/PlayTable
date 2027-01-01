extends SceneTree

## A TV da rede local de ponta a ponta em loopback: uma sala `LanHub` com dois
## jogadores de verdade, o emissor e as telas, tudo por sockets.
##
##   godot --headless --path . -s tests/spectator/lan_tv.gd
##
## Sai com 0 quando tudo passa e 1 quando algum caso falha.

const LanHub := preload("res://core/net/LanHub.gd")
const RoomLink := preload("res://core/net/RoomLink.gd")
const Wire := preload("res://core/spectator/TVLocalWire.gd")
const Broadcast := preload("res://core/spectator/TVLocalBroadcast.gd")
const Receiver := preload("res://core/spectator/TVLocalReceiver.gd")
const ConnectFour := preload("res://addons/jogos_core/spectator/jogos_spectator_connect_four.gd")
const Protocol := preload("res://addons/jogos_core/spectator/jogos_spectator_protocol.gd")

const ROOM_PORT := 48900
const TV_PORT := 48940

var _hub := LanHub.new()
var _players: Array[RoomLink] = []
var _tv := Broadcast.new()
var _screens: Array[Receiver] = []
var _raw: Array[WebSocketPeer] = []
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Engine.max_fps = 120
	await process_frame
	var observer := preload("res://tests/spectator/observer_profile.gd")
	var before := observer.snapshot(root)
	_check_wire()
	if await _open_room():
		await _check_pairing()
		await _check_consent()
		await _check_flow()
		await _check_gap()
		await _check_player_drop()
		await _check_screen_drop()
		await _check_revocation()
		await _check_next_match()
		await _check_closing()
	await process_frame
	_check(observer.snapshot(root) == before, "o receptor não evolui o perfil nem a carteira")
	print("TV local: ", "ok" if _failures == 0 else "%d falha(s)" % _failures)
	quit(0 if _failures == 0 else 1)


# --------------------------------------------------------------- sem ligação

func _check_wire() -> void:
	_check(Wire.ALPHABET.length() == 32, "alfabeto de cinco bits")
	for good: String in ["127.0.0.1", "10.0.0.2:80", " 192.168.1.5:47491 ", "172.31.0.9", "169.254.3.4"]:
		_check(not Wire.parse_address(good).is_empty(), "endereço local: " + good)
	for bad: String in ["", "8.8.8.8", "172.32.0.1", "192.168.1", "192.168.1.300", "192.168.1.5:0",
			"192.168.1.5:70000", "192.168.1.5:x", "casa.local", "::1", "10.0.0.1:1:2"]:
		_check(Wire.parse_address(bad).is_empty(), "endereço recusado: " + bad)
	var code := Wire.new_code()
	_check(Wire.clean_code(Wire.show_code(code).to_lower()) == code, "código digitado em minúsculas")
	_check(Wire.clean_code("ABC") == "" and Wire.clean_code("0".repeat(10)) == "", "código impossível")
	_check(not _tv.server.open("8.8.8.8") and not _tv.server.open("0.0.0.0"), "não escuta fora da rede local")
	var stray := Receiver.new()
	_check(not stray.pair("8.8.8.8", code) and stray.reason == "address", "a tela não sai da rede local")


func _open_room() -> bool:
	_check(_hub.open(ROOM_PORT, "quatro_em_linha", 2, 2), "sala aberta")
	for i in 2:
		var link := RoomLink.new()
		link.open("ws://127.0.0.1:%d" % _hub.port, {"op": "create" if i == 0 else "join", "name": "Segredo%d" % i})
		_players.append(link)
		if not await _until(func() -> bool: return link.online(), "jogador %d na sala" % (i + 1)):
			return false
	await _until(func() -> bool: return _players[0].playing() and _players[1].playing(), "partida começou")
	_check(not _players[0].tv_supported(), "sem TV ligada, a sala não a anuncia")
	_check(_tv.open(_hub, "127.0.0.1", TV_PORT), "TV aberta")
	_check(_tv.server.port != _hub.port, "porta separada")
	return await _until(func() -> bool:
		return _players[0].tv_supported() and _players[1].tv_supported(), "a sala anuncia a TV")


# ---------------------------------------------------------------- pareamento

func _check_pairing() -> void:
	var server := _tv.server
	_check(server.code() == "", "nenhum código sem pedir")
	await _expect_refusal("A".repeat(10), "code", "sem código emitido")

	server.code_ms = 50
	var late := server.issue_code()
	await _wait(80)
	await _expect_refusal(late, "code", "código vencido")
	server.code_ms = 120_000

	var old := server.issue_code()
	var code := server.issue_code()
	if old != code:
		await _expect_refusal(old, "code", "pedir outro invalida o anterior")

	# A mesa já existe e ainda assim nada vai para a tela não confirmada.
	_tv.publish(_after([]))
	var screen := _new_screen(code)
	await _until(func() -> bool: return screen.phase == Receiver.Phase.CONFIRMING, "tela à espera")
	_check(server.screens().size() == 1 and server.screens()[0]["check"] == screen.check, "mesmos números nos dois lados")
	await _expect_refusal(code, "code", "código reutilizado")
	_check(server.revoke(server.screens()[0]["id"]), "tela recusada")
	await _until(func() -> bool: return screen.phase == Receiver.Phase.ENDED, "aviso da recusa")
	_check(screen.reason == "denied" and server.screens().is_empty(), "recusa: " + screen.reason)

	server.confirm_ms = 100
	screen = _new_screen(server.issue_code())
	await _until(func() -> bool: return screen.phase == Receiver.Phase.ENDED, "confirmação vencida")
	_check(screen.reason == "expired" and server.screens().is_empty(), "vencida: " + screen.reason)
	server.confirm_ms = 60_000

	# Insistir em códigos errados derruba o certo.
	code = server.issue_code()
	var wrong := "2".repeat(10) if code != "2".repeat(10) else "3".repeat(10)
	for i in server.MAX_MISSES:
		await _expect_refusal(wrong, "code", "código errado")
	_check(server.code() == "", "cinco erros invalidam o código")

	await _check_bad_messages()
	_screens.clear()
	await _pair_screen()


func _check_bad_messages() -> void:
	for text: String in ["{}", "[1]", '{"op":"ack"}', '{"op":"pair","v":2}', '{"op":"pair","v":1,"nonce":1,"proof":[]}',
			"x".repeat(Wire.MAX_CONTROL + 1)]:
		var peer := WebSocketPeer.new()
		peer.connect_to_url("ws://" + _tv.shown_address())
		_raw.append(peer)
		await _until(func() -> bool: return peer.get_available_packet_count() > 0, "saudação")
		peer.send_text(text)
		await _until(func() -> bool: return peer.get_ready_state() == WebSocketPeer.STATE_CLOSED, "mensagem estranha recusada")
		_check(peer.get_close_code() == Wire.FINAL, "fechamento definitivo")
		_raw.erase(peer)


# --------------------------------------------------------------- autorização

func _check_consent() -> void:
	var screen := _screens[0]
	_check(screen.status == Wire.WAITING and screen.state().is_empty(), "pareada, sem mesa")
	_players[0].ask_tv(true, true)
	await _until(func() -> bool: return _hub.tv_agreed() == 1, "primeiro aceite")
	await _wait(200)
	_check(_hub.tv_grant == 0 and screen.state().is_empty(), "um aceite não basta")
	_players[1].ask_tv(true, false)
	await _until(func() -> bool: return screen.is_fresh(), "todos aceitaram")
	_check(screen.state() == _after([]) and screen.sequence() == 1, "a primeira posição é a base 1")


func _check_flow() -> void:
	var first := _screens[0]
	var plays: Array = []
	for col: int in [3, 3, 4]:
		plays.append(col)
		_tv.publish(_after(plays))
		_tv.publish(_after(plays))
	await _until(func() -> bool: return first.state() == _after(plays), "lances na tela")
	_check(first.sequence() == 4, "repetida não gasta sequência: %d" % first.sequence())
	var text: String = _tv.server._text
	var clean := Protocol.new(ConnectFour.new()).decode(text)
	var keys := clean.keys()
	keys.sort()
	_check(keys == ["board", "game", "generation", "result", "seq", "turn", "v"], "envelope exato")
	_check(not text.contains("Segredo") and not text.contains(str(_players[0].room["token"])), "sem dado da sala")

	# Entrada tardia começa pela posição atual, com o mesmo número.
	var second := await _pair_screen()
	await _until(func() -> bool: return second.is_fresh(), "segunda tela")
	_check(second.state() == _after(plays) and second.sequence() == 4, "entrada tardia pela base")

	# Um lance que não passou por aqui vira geração nova, sem posição inventada.
	var before := first.generation()
	_tv.publish(_after([3, 3, 4, 2, 5]))
	await _until(func() -> bool: return first.generation() > before and first.is_fresh(), "geração nova")
	_check(first.state() == _after([3, 3, 4, 2, 5]) and first.sequence() == 1, "recomeça em 1")


## Mensagens fora de ordem ou inválidas não chegam ao tabuleiro.
func _check_gap() -> void:
	var screen := _screens[0]
	var link: Object = _tv.server._screens[0].link
	var shown := screen.state()
	var writer := Protocol.new(ConnectFour.new())
	link.ws.send_text(writer.encode_state(screen.generation(), screen.sequence() + 5, _after([0])))
	await _until(func() -> bool: return screen._ask_at > 0, "o salto pede base")
	_check(screen.state() == shown, "o salto não é desenhado")
	screen._ask_at = 0
	link.ws.send_text('{"v":1,"game":"playtable/quatro_em_linha","name":"x"}')
	await _until(func() -> bool: return screen._ask_at > 0, "a inválida pede base")
	_check(screen.phase == Receiver.Phase.READY and screen.state() == shown, "a inválida não é desenhada")
	# O salto falso deixou a tela à espera de um número que não existe. Uma
	# geração nova a recupera.
	_tv.publish(_after([1]))
	await _until(func() -> bool: return screen.is_fresh() and screen.state() == _after([1]), "recuperada")


# --------------------------------------------------------------------- quedas

func _check_player_drop() -> void:
	var screen := _screens[0]
	var guest := _players[1]
	# O convidado cai e retira o aceite enquanto está sem ligação.
	_players.erase(guest)
	guest._ws.close(-1)
	await _until(func() -> bool: return screen.status == Wire.SUSPENDED, "anfitrião suspende")
	_check(not screen.is_fresh(), "a tela avisa que a mesa pode não ser a atual")
	var shown := screen.state()
	_tv.publish(_after([1, 1]))
	await _wait(700)
	_check(screen.state() == shown, "suspensa não envia lances")
	_players.append(guest)
	await _until(func() -> bool: return screen.is_fresh() and screen.state() == _after([1, 1]), "retomada sem perder lance")

	_players.erase(guest)
	guest._ws.close(-1)
	await _until(func() -> bool: return screen.status == Wire.SUSPENDED, "segunda queda")
	guest.ask_tv(false, false)
	_tv.publish(_after([1, 1, 2]))
	_players.append(guest)
	await _until(func() -> bool: return screen.status == Wire.WAITING, "retirada feita sem ligação")
	_check(screen.state().is_empty(), "a tela apagou a mesa")
	await _agree()
	await _until(func() -> bool: return screen.is_fresh(), "novo aceite de todos")
	_check(screen.state() == _after([1, 1, 2]) and screen.sequence() == 1, "outra geração, com a mesa atual")


func _check_screen_drop() -> void:
	var screen := _screens[0]
	var before := screen.sequence()
	screen._ws.close(-1)
	await _until(func() -> bool: return screen.phase == Receiver.Phase.LOST, "tela sem ligação")
	_check(not screen.is_fresh() and not screen.state().is_empty(), "mesa marcada como antiga")
	_tv.publish(_after([1, 1, 2, 2]))
	await _until(func() -> bool: return screen.is_fresh() and screen.state() == _after([1, 1, 2, 2]), "volta com a chave")
	_check(screen.sequence() == before + 1, "mesma geração")

	# Voltar do fundo apaga antes de revalidar.
	screen.refresh()
	_check(screen.state().is_empty(), "nada antigo ao voltar do fundo")
	await _until(func() -> bool: return screen.is_fresh(), "revalidada")

	# Sem ligação por muito tempo, a mesa some.
	_screens.erase(screen)
	screen._ws.close(-1)
	screen.erase_ms = 0
	screen.poll()
	screen.poll()
	_check(screen.phase == Receiver.Phase.LOST and screen.state().is_empty(), "a cópia vence")
	screen.erase_ms = 30_000
	_screens.push_front(screen)
	await _until(func() -> bool: return screen.is_fresh(), "e volta")


# ------------------------------------------------------------------ retiradas

func _check_revocation() -> void:
	var first := _screens[0]
	var second := _screens[1]
	# Só a segunda tela perde o acesso, inclusive para voltar com a chave antiga.
	var id := second._screen
	_check(_tv.server.revoke(id), "retirar uma tela")
	await _until(func() -> bool: return second.phase == Receiver.Phase.ENDED, "tela retirada")
	_check(second.reason == "revoked" and second.state().is_empty() and second._key.is_empty(), "sem mesa e sem chave")
	_check(first.is_fresh(), "a outra continua")

	# Retirada com a tela desligada: a volta é recusada e a cópia some.
	var third := await _pair_screen()
	await _until(func() -> bool: return third.is_fresh(), "terceira tela")
	_screens.erase(third)
	third._ws.close(-1)
	_tv.server.revoke(third._screen)
	_screens.append(third)
	await _until(func() -> bool: return third.phase == Receiver.Phase.ENDED, "volta recusada")
	_check(third.reason == "denied" and third.state().is_empty(), "acesso negado apaga a cópia: " + third.reason)

	# Qualquer pessoa encerra para todos, e nada publicado depois sai.
	_players[1].ask_tv(false, false)
	await _until(func() -> bool: return first.status == Wire.WAITING, "aceite retirado")
	_check(first.state().is_empty() and _hub.tv_agreed() == 0, "o não apaga o aceite de todos")
	_tv.publish(_after([1, 1, 2, 2, 3]))
	await _until(func() -> bool: return not _players[0].tv_wanted(), "o outro foi avisado")
	await _wait(300)
	_check(first.state().is_empty() and first.phase == Receiver.Phase.READY, "pareada, sem receber nada")


func _check_next_match() -> void:
	var screen := _screens[0]
	await _agree()
	var won := _after([0, 1, 0, 1, 0, 1, 0])
	_tv.publish(won)
	await _until(func() -> bool: return screen.is_fresh() and screen.state() == won, "resultado na tela")
	_check(won["result"] == "red" and won["turn"] == 0, "vitória vermelha")
	_tv.publish(_after([]))
	await _until(func() -> bool: return screen.status == Wire.WAITING, "a partida nova não herda o aceite")
	await _wait(300)
	_check(_hub.tv_grant != 0 and screen.state().is_empty(), "nem com a autorização antiga ainda na sala")
	_players[0].ask_tv(false, false)
	await _until(func() -> bool: return _hub.tv_grant == 0, "autorização antiga retirada")
	await _until(func() -> bool: return not _players[1].tv_wanted(), "aviso ao outro")
	await _agree()
	await _until(func() -> bool: return screen.is_fresh(), "aceite da partida nova")
	_check(screen.state() == _after([]), "mesa nova")


func _check_closing() -> void:
	var screen := _screens[0]
	for ws in _hub.close():
		_raw.append(ws)
	await _until(func() -> bool: return screen.phase == Receiver.Phase.ENDED, "fechar a sala fecha a TV")
	_check(screen.reason == "closed" and screen.state().is_empty(), "tela avisada: " + screen.reason)
	_check(not _tv.is_open() and not _tv.server.is_open(), "porta fechada")
	await _wait(200)
	for link in _players:
		link.leave()


# ----------------------------------------------------------------- auxiliares

func _new_screen(code: String) -> Receiver:
	var screen := Receiver.new()
	_screens.append(screen)
	_check(screen.pair(_tv.shown_address(), code), "endereço e código aceitos")
	return screen


func _pair_screen() -> Receiver:
	var screen := _new_screen(_tv.server.issue_code())
	await _until(func() -> bool: return screen.phase == Receiver.Phase.CONFIRMING, "tela pareada")
	for entry in _tv.server.screens():
		if not entry["allowed"]:
			_check(entry["check"] == screen.check and _tv.server.confirm(entry["id"]), "tela confirmada")
	await _until(func() -> bool: return screen.phase == Receiver.Phase.READY, "tela pronta")
	return screen


func _expect_refusal(code: String, why: String, what: String) -> void:
	var screen := _new_screen(code)
	await _until(func() -> bool: return screen.phase == Receiver.Phase.ENDED, what)
	_check(screen.reason == why, "%s: %s" % [what, screen.reason])
	_screens.erase(screen)


func _agree() -> void:
	for link in _players:
		link.ask_tv(true, false)
	await _until(func() -> bool: return _hub.tv_grant != 0, "todos aceitam")


## A posição depois de soltar fichas nestas colunas, com o vermelho primeiro.
func _after(plays: Array) -> Dictionary:
	var board: Array[int] = []
	board.resize(42)
	board.fill(0)
	for turn in plays.size():
		for row in range(5, -1, -1):
			var cell: int = row * 7 + int(plays[turn])
			if board[cell] == 0:
				board[cell] = 1 + turn % 2
				break
	return ConnectFour.describe(board)


func _pump() -> void:
	_hub.poll(1.0 / 60.0)
	for link in _players:
		link.poll(1.0 / 60.0)
	_tv.poll()
	for screen: Receiver in _screens.duplicate():
		screen.poll()
	for peer in _raw:
		peer.poll()


func _check(passed: bool, what: String) -> void:
	if not passed:
		_failures += 1
		printerr("FALHOU: ", what)


func _wait(ms: int) -> void:
	var limit := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < limit:
		_pump()
		await process_frame


func _until(ready: Callable, what: String) -> bool:
	var limit := Time.get_ticks_msec() + 15_000
	while not ready.call():
		if Time.get_ticks_msec() > limit:
			_check(false, "tempo esgotado: " + what)
			return false
		_pump()
		await process_frame
	return true
