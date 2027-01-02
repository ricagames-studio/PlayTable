extends GutTest

## A entrada por bilhete no `NetworkManager`, contra uma sala de mentira em
## loopback: o que o aparelho manda, o que aceita da sala e o que faz com cada
## recusa. O servidor de verdade é coberto por `tests/run_championship_table.py`.

const Wire := preload("res://core/net/RoomWire.gd")
const SERVICE := preload("res://core/services/ChampionshipService.gd")
const BASE := "http://127.0.0.1:9/api/v1/championships"
const HOME := "res://core/telas/ChampionshipScreen.tscn"
const GAME := "quatro_em_linha"
const TABLE := "01jpartida0000000000000001-1"
const NOW := 1900000000

var _room: Room
var _calls: Array = []
var _queue: Array = []
var _failures: Array = []
var _notices: Array = []
var _ends: Array = []
var _locale := ""


## Uma sala que só faz o que o teste manda e guarda o que cada ligação mandou.
class Room:
	var tcp := TCPServer.new()
	var port := 0
	var peers: Array[WebSocketPeer] = []
	## `[ligação, texto em JSON]` e `[ligação, para, n, carga]`.
	var texts: Array = []
	var frames: Array = []
	var gone: Dictionary = {}

	func open() -> bool:
		if tcp.listen(0, "127.0.0.1") != OK:
			return false
		port = tcp.get_local_port()
		return port > 0

	func poll() -> void:
		while tcp.is_connection_available():
			var ws := WebSocketPeer.new()
			if ws.accept_stream(tcp.take_connection()) == OK:
				peers.append(ws)
		for i in peers.size():
			var ws := peers[i]
			ws.poll()
			if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
				while ws.get_available_packet_count() > 0:
					var packet := ws.get_packet()
					if ws.was_string_packet():
						texts.append([i, JSON.parse_string(packet.get_string_from_utf8())])
					else:
						frames.append([i, packet[0], packet.decode_u32(1), bytes_to_var(packet.slice(Wire.HEADER))])
			elif ws.get_ready_state() == WebSocketPeer.STATE_CLOSED:
				gone[i] = true

	func say(i: int, message: Dictionary) -> void:
		peers[i].send_text(JSON.stringify(message))

	func move(i: int, from: int, seq: int, payload: Variant) -> void:
		peers[i].send(Wire.frame(from, seq, var_to_bytes(payload)))

	func notice(i: int, seq: int, message: Dictionary) -> void:
		peers[i].send(Wire.frame(Wire.ROOM, seq, JSON.stringify(message).to_utf8_buffer()))

	func end(i: int, reason: String) -> void:
		peers[i].close(Wire.FINAL, reason)

	func said(i: int) -> Array:
		return texts.filter(func(entry: Array) -> bool: return entry[0] == i).map(func(entry: Array) -> Variant: return entry[1])

	func close() -> void:
		for ws in peers:
			ws.close()
		tcp.stop()


## A cena da partida, sem jogo: guarda o que a rede entrega.
class Mesa extends BaseGame:
	var busy := false
	var received: Array = []

	func net_busy() -> bool:
		return busy

	func _on_net_move(payload: Dictionary) -> void:
		received.append([NetworkManager.move_sender, payload])


func before_each() -> void:
	_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("pt_BR")
	# Nenhuma chamada perdida pode chegar a um servidor de verdade.
	OS.set_environment("PLAYTABLE_CHAMPIONSHIPS_API", BASE)
	SceneManager.scene_swapper = func(scene: Node) -> void: scene.free()
	_room = Room.new()
	assert_true(_room.open(), "a sala de mentira abre")
	_calls = []
	_queue = []
	_failures = []
	_notices = []
	_ends = []
	SERVICE.pending_record = {}
	NetworkManager.failed.connect(_on_failed)
	NetworkManager.official_changed.connect(_on_notice)
	NetworkManager.peer_left.connect(_on_peer_left)


func after_each() -> void:
	NetworkManager.failed.disconnect(_on_failed)
	NetworkManager.official_changed.disconnect(_on_notice)
	NetworkManager.peer_left.disconnect(_on_peer_left)
	NetworkManager.leave()
	for child in NetworkManager.get_children():
		if child.has_method("take_record"):
			child.free()
	_room.close()
	_room = null
	SceneManager.scene_swapper = Callable()
	OS.set_environment("PLAYTABLE_CHAMPIONSHIPS_API", "")
	TranslationServer.set_locale(_locale)
	SERVICE.pending_record = {}


func _process(_delta: float) -> void:
	if _room != null:
		_room.poll()


func _on_failed(key: String) -> void:
	_failures.append(key)


func _on_notice(key: String) -> void:
	_notices.append(key)


func _on_peer_left() -> void:
	_ends.append(NetworkManager.end_reason_key)


static func _sealed(body: Dictionary) -> String:
	var text := Marshalls.utf8_to_base64(JSON.stringify(body))
	return text.replace("+", "-").replace("/", "_").trim_suffix("=").trim_suffix("=") + ".selo"


func _ticket(seat := 1, table := TABLE, game := GAME, mark := 0) -> String:
	return _sealed({"k": "seat", "v": 3, "table": table, "game": game, "seat": seat, "reg": "01jinscricao",
		"names": ["Lobo 1234", "Coruja 2718"], "opens": NOW - 600, "deadline": NOW + 600, "exp": NOW + 120 + mark})


func _context(extra: Dictionary = {}) -> Dictionary:
	var out := {"slug": "copa", "division": "d1", "match_id": "m1", "game_id": "g1", "game": GAME,
		"seat": 1, "deadline_at": NOW + 600, "rooms_url": "ws://127.0.0.1:%d/api/v2/rooms/play" % _room.port,
		"now": int(Time.get_unix_time_from_system())}
	out.merge(extra, true)
	return out


func _view(seat := 1, started := false, got := 0, rival_on := false, extra: Dictionary = {}) -> Dictionary:
	var players := [{"name": "Lobo 1234", "on": true, "gone": false}, {"name": "Coruja 2718", "on": true, "gone": false}]
	players[2 - seat]["on"] = rival_on
	var out := {"op": "room", "code": "QQQQQ", "game": GAME, "cap": 2, "min": 2, "public": false,
		"started": started, "seed": 7, "seat": seat, "token": "tok", "got": got, "host": 1, "wait": null,
		"players": players, "reserved": true}
	out.merge(extra, true)
	return out


## Liga o serviço da mesa oficial ao servidor de mentira.
func _wire(desk: Node) -> Node:
	desk.service.transport = _answer
	desk.service.bearer_override = "t"
	return desk


func _answer(method: int, url: String, _headers: PackedStringArray, body: String) -> Array:
	_calls.append({"method": method, "url": url.trim_prefix(BASE), "body": body})
	if not _queue.is_empty():
		return _queue.pop_front()
	return [200, JSON.stringify({"status": "success", "server_time": NOW,
		"data": {"record": {"game_status": "proposed"}, "match": {}}})]


func _record(events: Array = []) -> String:
	return _sealed({"k": "record", "v": 3, "table": TABLE, "game": GAME, "deadline": NOW + 600, "started": NOW + 5,
		"issued": NOW + 60, "frames": [[1, 1, NOW + 10, "AA"]], "events": events})


## Entra por bilhete e espera a ligação `peer` chegar à sala com o hello.
func _enter(peer := 0, seat := 1, extra: Dictionary = {}) -> Node:
	NetworkManager.connect_ticket(_context(extra), _ticket(seat))
	var desk := _wire(NetworkManager.official_desk())
	assert_true(await wait_until(func() -> bool: return _room.said(peer).size() >= 1, 5.0), "o hello chega à sala")
	return desk


## Entra e leva a mesa até a partida em andamento, com uma cena que só anota.
func _play(seat := 1, got := 0) -> Array:
	var desk := await _enter(0, seat)
	_room.say(0, _view(seat, true, got, true))
	assert_true(await wait_until(func() -> bool: return NetworkManager.is_active(), 5.0), "a partida começa")
	var mesa: Mesa = add_child_autofree(Mesa.new())
	NetworkManager.attach(mesa)
	await wait_process_frames(2)
	return [desk, mesa]


func _move(col: int) -> Dictionary:
	return {"k": "m", "r": 1, "p": {"col": col}}


func _posts() -> Array:
	return _calls.filter(func(call: Dictionary) -> bool: return call["url"].ends_with("/record"))


# -------------------------------------------------------------------- entrada

func test_entrar_por_bilhete_manda_o_hello_da_mesa_reservada() -> void:
	var ticket := _ticket()
	var desk := await _enter()
	assert_eq(_room.said(0)[0], {"op": "seat", "v": 3.0, "ticket": ticket, "seen": 0.0},
		"sem nome: o nome na mesa é o do bilhete")
	assert_eq(NetworkManager.state, NetworkManager.State.JOINING)
	assert_true(NetworkManager.is_official())
	var official: Dictionary = NetworkManager.official
	assert_eq([official["slug"], official["match_id"], official["game_id"], official["table"], official["game"]],
		["copa", "m1", "g1", TABLE, GAME])
	assert_eq([int(official["seat"]), int(official["deadline_at"])], [1, NOW + 600])
	assert_eq(desk.get_parent(), NetworkManager, "a mesa oficial mora no gerente e sobrevive à troca de cena")
	assert_eq(desk.phase, desk.Phase.ENTERING)


func test_sem_prazo_no_acesso_vale_o_do_bilhete() -> void:
	NetworkManager.connect_ticket(_context({"deadline_at": null}), _ticket())
	assert_eq(int(NetworkManager.official["deadline_at"]), NOW + 600)


func test_bilhete_ilegivel_nao_abre_ligacao() -> void:
	for ticket: String in ["", "ensaio.ensaio", _ticket(1, "", GAME), _ticket(1, TABLE, "jogo_que_nao_existe")]:
		NetworkManager.connect_ticket(_context(), ticket)
		assert_eq(NetworkManager.state, NetworkManager.State.OFFLINE)
		assert_false(NetworkManager.is_official())
	await wait_seconds(0.3)
	assert_eq(_failures, ["CHAMP_TABLE_TICKET", "CHAMP_TABLE_TICKET", "CHAMP_TABLE_TICKET", "CHAMP_TABLE_TICKET"])
	assert_eq(_room.peers.size(), 0)


func test_segundo_toque_na_mesma_mesa_nao_faz_nada() -> void:
	var desk := await _enter()
	_room.say(0, _view())
	assert_true(await wait_until(func() -> bool: return NetworkManager.in_lobby(), 5.0))
	# O segundo toque traz um bilhete novo, para a mesma mesa e o mesmo lugar.
	NetworkManager.connect_ticket(_context(), _ticket(1, TABLE, GAME, 30))
	await wait_seconds(0.4)
	assert_eq(_room.peers.size(), 1, "nenhuma ligação nova")
	assert_eq(_room.said(0).size(), 1, "nem despedida na que existe")
	assert_eq(NetworkManager.official_desk(), desk)
	assert_true(NetworkManager.in_lobby())


func test_trocar_de_mesa_fecha_a_ligacao_sem_se_despedir() -> void:
	await _play()
	var other := "01jpartida0000000000000002-1"
	NetworkManager.connect_ticket(_context({"match_id": "m2", "game_id": "g2"}), _ticket(1, other))
	assert_true(await wait_until(func() -> bool: return _room.said(1).size() >= 1 and _room.gone.has(0), 5.0))
	assert_eq(_room.said(0).size(), 1, "da mesa antiga só saiu o hello: despedida depois do começo é abandono")
	assert_eq(_room.said(1)[0]["op"], "seat")
	assert_eq([NetworkManager.official["table"], NetworkManager.official["match_id"]], [other, "m2"])
	assert_eq(_ends, [], "e a cena da partida antiga não recebe fim de partida")


func test_sair_da_mesa_antes_do_comeco_avisa_a_sala() -> void:
	await _enter()
	_room.say(0, _view())
	assert_true(await wait_until(func() -> bool: return NetworkManager.in_lobby(), 5.0))
	NetworkManager.leave()
	assert_true(await wait_until(func() -> bool: return _room.said(0).size() >= 2, 5.0))
	assert_eq(_room.said(0)[1], {"op": "leave"})
	assert_eq(NetworkManager.official, {}, "a mesa oficial some ao sair")


func test_a_espera_nao_depende_de_o_adversario_estar_na_lista() -> void:
	var desk := await _enter()
	_room.say(0, _view(1, false, 0, false))
	assert_true(await wait_until(func() -> bool: return NetworkManager.in_lobby(), 5.0))
	assert_eq(NetworkManager.players.size(), 2, "os dois lugares vêm na lista desde o começo")
	assert_eq([NetworkManager.is_online(1), NetworkManager.is_online(2)], [true, false])
	assert_eq(NetworkManager.player_name_of(2), "Coruja 2718")
	assert_false(NetworkManager.can_start(), "a mesa oficial começa sozinha")
	NetworkManager.start_match()
	await wait_seconds(0.3)
	assert_eq(_room.said(0).size(), 1, "nenhum pedido de começo")
	assert_eq(desk.phase, desk.Phase.WAITING)
	_room.say(0, {"op": "seat", "seat": 2, "on": true})
	assert_true(await wait_until(func() -> bool: return NetworkManager.is_online(2), 5.0))
	_room.say(0, _view(1, true, 0, true))
	assert_true(await wait_until(func() -> bool: return NetworkManager.is_active(), 5.0))
	assert_eq(NetworkManager.game_id, GAME)
	await wait_process_frames(2)
	assert_eq(desk.phase, desk.Phase.PLAYING)


func test_sala_que_nao_e_a_do_bilhete_e_recusada() -> void:
	# Uma sala comum, o lugar do adversário e outro jogo.
	var wrong := [_view(1, false, 0, false, {"reserved": false, "authority": true}), _view(2),
		_view(1, false, 0, false, {"game": "jogo_da_velha"})]
	for i in wrong.size():
		await _enter(i)
		_room.say(i, wrong[i])
		assert_true(await wait_until(func() -> bool: return _failures.size() == i + 1, 5.0))
		assert_eq(NetworkManager.state, NetworkManager.State.OFFLINE)
		assert_false(NetworkManager.is_official())
	assert_eq(_failures, ["NET_ERROR_JOIN", "NET_ERROR_JOIN", "NET_ERROR_JOIN"])


# -------------------------------------------------------------------- recusas

func test_cada_recusa_da_sala_diz_o_motivo() -> void:
	var expected := [["late", "CHAMP_TABLE_LATE"], ["version", "CHAMP_ERR_VERSION"], ["replaced", "CHAMP_TABLE_REPLACED"],
		["bad_request", "CHAMP_ERR_OFF"], ["room_not_found", "CHAMP_ERR_TABLE"], ["busy", "CHAMP_TABLE_UNAVAILABLE"]]
	for i in expected.size():
		await _enter(i)
		_room.end(i, expected[i][0])
		assert_true(await wait_until(func() -> bool: return _failures.size() == i + 1, 5.0), expected[i][0])
		assert_eq(_failures[i], expected[i][1])
		assert_eq(NetworkManager.state, NetworkManager.State.OFFLINE)
		assert_eq(NetworkManager.official, {})
	await wait_seconds(0.5)
	assert_eq(_room.peers.size(), expected.size(), "nenhuma tentativa de volta")
	assert_eq(_calls, [], "e nenhuma chamada ao RicaGames")


func test_bilhete_recusado_pede_outro_uma_vez() -> void:
	await _enter()
	var fresh := _ticket(1, TABLE, GAME, 60)
	_queue = [[200, JSON.stringify({"status": "success", "server_time": NOW, "data": {"game_id": "g1", "game": GAME,
		"seat": 1, "ticket": fresh, "deadline_at": NOW + 600, "rooms_url": "ws://127.0.0.1:%d/x" % _room.port}})]]
	_room.end(0, "ticket")
	assert_true(await wait_until(func() -> bool: return _room.said(1).size() >= 1, 5.0), "entra de novo com o bilhete novo")
	assert_eq(_calls.map(func(call: Dictionary) -> String: return call["url"]), ["/matches/m1/access"])
	assert_eq(_room.said(1)[0], {"op": "seat", "v": 3.0, "ticket": fresh, "seen": 0.0})
	assert_eq(_failures, [])
	_wire(NetworkManager.official_desk())
	_room.end(1, "ticket")
	assert_true(await wait_until(func() -> bool: return _failures.size() == 1, 5.0))
	assert_eq(_failures, ["CHAMP_TABLE_TICKET"])
	await wait_seconds(0.5)
	assert_eq([_room.peers.size(), _calls.size()], [2, 1], "a segunda recusa não pede outro bilhete")


func test_mesa_encerrada_entrega_o_registro_que_a_sala_manda() -> void:
	await _enter()
	var proof := _record([["gone", 2, NOW + 40]])
	_room.say(0, {"op": "record", "record": proof})
	await wait_seconds(0.2)
	_room.end(0, "closed")
	assert_true(await wait_until(func() -> bool: return _posts().size() == 1 and "CHAMP_TABLE_CLOSED" in _notices, 5.0))
	assert_eq(_posts()[0]["url"], "/games/g1/record")
	assert_eq(JSON.parse_string(_posts()[0]["body"]), {"record": proof})
	assert_has(_notices, "CHAMP_TABLE_CLOSED")
	assert_eq(_failures, [], "mesa encerrada com registro não é erro")
	assert_eq(NetworkManager.state, NetworkManager.State.OFFLINE)


# --------------------------------------------------------------- em andamento

func test_entrada_a_frio_recebe_a_partida_inteira_e_acerta_o_contador() -> void:
	await _enter()
	# O aplicativo foi reaberto: este lugar já tinha mandado duas jogadas.
	_room.say(0, _view(1, true, 2, true))
	assert_true(await wait_until(func() -> bool: return NetworkManager.is_active(), 5.0))
	assert_true(NetworkManager.catching_up(), "ainda faltam as jogadas daqui")
	var mesa: Mesa = add_child_autofree(Mesa.new())
	mesa.busy = true
	NetworkManager.attach(mesa)
	var history := [[1, 3], [2, 0], [1, 3], [2, 1]]
	for i in history.size():
		_room.move(0, history[i][0], i + 1, _move(history[i][1]))
	assert_true(await wait_until(func() -> bool: return NetworkManager._inbox.size() == 4, 5.0))
	assert_true(NetworkManager.catching_up(), "a posição ainda não foi refeita na mesa")
	mesa.busy = false
	assert_true(await wait_until(func() -> bool: return mesa.received.size() == 4, 5.0))
	assert_eq(mesa.received, [[1, {"col": 3}], [2, {"col": 0}], [1, {"col": 3}], [2, {"col": 1}]],
		"as jogadas dos dois lugares, na ordem da sala, cada uma com quem jogou")
	assert_false(NetworkManager.catching_up())
	# A sala recusa o quadro cujo número não continua o último que ela aceitou.
	NetworkManager.send_move({"col": 2})
	assert_true(await wait_until(func() -> bool: return _room.frames.size() == 1, 5.0))
	assert_eq(_room.frames[0], [0, Wire.OTHERS, 3, _move(2)])
	assert_true(NetworkManager.official_desk().canonical(GAME, _room.frames[0][3]), "e o que sai tem a forma oficial")


func test_jogadas_daqui_que_nunca_voltam_nao_travam_a_mesa() -> void:
	await _enter()
	_room.say(0, _view(1, true, 3, true))
	assert_true(await wait_until(func() -> bool: return NetworkManager.is_active(), 5.0))
	assert_true(NetworkManager.catching_up())
	NetworkManager._replay_until = Time.get_ticks_msec() - 1
	assert_false(NetworkManager.catching_up(), "passado o tempo de espera a mesa aceita o toque")


func test_quadro_fora_da_forma_oficial_nao_chega_a_mesa() -> void:
	var parts := await _play()
	var desk: Node = parts[0]
	var mesa: Mesa = parts[1]
	watch_signals(NetworkManager)
	_room.move(0, 2, 1, {"k": "round", "r": 2, "s": 5})
	assert_true(await wait_until(func() -> bool: return desk.ending == "irregular", 5.0))
	assert_eq(_ends, ["CHAMP_TABLE_IRREGULAR"], "a partida para com o motivo na tela")
	assert_signal_not_emitted(NetworkManager, "restart_received")
	assert_eq(NetworkManager.round_number, 1, "nenhuma rodada nova")
	assert_true(NetworkManager.is_active(), "e o aparelho continua na sala, para receber o registro")
	assert_true(await wait_until(func() -> bool: return _room.said(0).size() >= 2, 5.0))
	assert_eq(_room.said(0)[1], {"op": "record"})
	var proof := _record()
	_room.say(0, {"op": "record", "record": proof})
	assert_true(await wait_until(func() -> bool: return _posts().size() == 1, 5.0))
	assert_eq(JSON.parse_string(_posts()[0]["body"]), {"record": proof})
	assert_eq(mesa.received, [])


func test_cada_forma_errada_e_barrada() -> void:
	var wrong := [{"k": "again", "r": 1}, {"k": "m", "r": 2, "p": {"col": 3}}, {"k": "m", "r": 1, "p": {"col": 3}, "x": 1},
		{"k": "m", "r": 1, "p": {"col": 3.0}}, {"k": "m", "r": 1, "p": {"col": 7}}, {"k": "m", "r": 1, "p": {"idx": 3}},
		{"k": "m", "r": 1, "p": {&"col": 3}}, [1, 2, 3], "texto"]
	for i in wrong.size():
		NetworkManager.leave()
		var desk: Node = NetworkManager._test_official({"game": GAME, "table": TABLE}, 1)
		var mesa: Mesa = add_child_autofree(Mesa.new())
		NetworkManager.attach(mesa)
		# Pelo mesmo caminho da sala: o que não é dicionário chega vazio.
		NetworkManager._on_message(2, Wire.unpack(var_to_bytes(wrong[i])))
		await wait_process_frames(2)
		assert_eq([desk.ending, mesa.received], ["irregular", []], str(wrong[i]))
		assert_false(NetworkManager._again)
		desk.free()


func test_mesa_oficial_nao_pede_revanche() -> void:
	await _play()
	NetworkManager.request_restart()
	NetworkManager.send_move({"col": 3})
	assert_true(await wait_until(func() -> bool: return _room.frames.size() >= 1, 5.0))
	await wait_seconds(0.2)
	assert_eq(_room.frames.size(), 1, "só a jogada saiu")
	assert_eq(_room.frames[0][3], _move(3))
	assert_eq(NetworkManager.round_number, 1)


func test_abandono_do_adversario_fica_na_sala_e_entrega_o_registro() -> void:
	var parts := await _play()
	var desk: Node = parts[0]
	var mesa: Mesa = parts[1]
	var proof := _record([["gone", 2, NOW + 90]])
	# A ordem da sala: o aviso de saída e, logo depois, o registro.
	_room.notice(0, 5, {"op": "left", "seat": 2, "host": 1})
	_room.say(0, {"op": "record", "record": proof})
	assert_true(await wait_until(func() -> bool: return _posts().size() == 1, 5.0))
	assert_eq(JSON.parse_string(_posts()[0]["body"]), {"record": proof})
	assert_eq(_ends, [""], "a cena soube que o adversário saiu")
	assert_false(NetworkManager.has_human(2))
	assert_true(NetworkManager.is_active(), "o aparelho não sai sozinho")
	assert_eq(_room.said(0).size(), 1, "nem se despede, nem precisa pedir o registro que já veio")
	assert_eq(desk.ending, "gone")
	assert_true(await wait_until(func() -> bool: return desk.delivery == "sent", 5.0))
	# A saída é da pessoa: volta ao campeonato, sem perguntar.
	mesa.game_over = true
	assert_true(NetworkManager.official_exit(mesa))
	assert_true(await wait_until(func() -> bool: return SceneManager.current_path == HOME, 10.0), "volta à tela do campeonato")
	assert_eq(NetworkManager.state, NetworkManager.State.OFFLINE)
	assert_true(await wait_until(func() -> bool: return _room.said(0).size() >= 2, 5.0))
	assert_eq(_room.said(0)[1], {"op": "leave"})


func test_aviso_de_abandono_sem_registro_faz_a_mesa_pedir() -> void:
	await _play()
	_room.notice(0, 5, {"op": "left", "seat": 2, "host": 1})
	assert_true(await wait_until(func() -> bool: return _room.said(0).size() >= 2, 5.0))
	assert_eq(_room.said(0)[1], {"op": "record"})
	assert_eq(_posts(), [])


func test_lugar_tomado_por_outro_aparelho_nao_tenta_voltar() -> void:
	var parts := await _play()
	var desk: Node = parts[0]
	_room.end(0, "replaced")
	assert_true(await wait_until(func() -> bool: return NetworkManager.state == NetworkManager.State.OFFLINE, 5.0))
	assert_eq(_ends, ["CHAMP_TABLE_REPLACED"])
	assert_eq(desk.ending, "left")
	await wait_seconds(1.5)
	assert_eq(_room.peers.size(), 1, "nenhuma ligação nova")
	assert_eq(_failures, [])


func test_queda_no_meio_volta_pela_credencial_do_lugar() -> void:
	await _play()
	_room.move(0, 2, 1, _move(4))
	assert_true(await wait_until(func() -> bool: return NetworkManager._link._seen == 1, 5.0))
	# A ligação some sem aviso, como um celular que perde o sinal.
	_room.peers[0].close(-1)
	assert_true(await wait_until(func() -> bool: return _room.said(1).size() >= 1, 8.0), "o aparelho volta sozinho")
	assert_eq(_room.said(1)[0], {"op": "resume", "v": 3.0, "code": "QQQQQ", "token": "tok", "seen": 1.0},
		"a volta de queda não gasta bilhete")
	assert_true(NetworkManager.is_official())


func test_fim_da_partida_pede_o_registro_pela_ligacao() -> void:
	var parts := await _play()
	var desk: Node = parts[0]
	GameEventBus.match_completed.emit(GAME, {"win": true, "mode": "online", "official": true})
	assert_true(await wait_until(func() -> bool: return _room.said(0).size() >= 2, 5.0))
	assert_eq(_room.said(0)[1], {"op": "record"})
	var proof := _record()
	_room.say(0, {"op": "record", "record": proof})
	assert_true(await wait_until(func() -> bool: return desk.delivery == "sent", 5.0))
	assert_eq(JSON.parse_string(_posts()[0]["body"]), {"record": proof})
	assert_true(NetworkManager.is_active())
	await wait_seconds(0.5)
	assert_eq(_room.said(0).size(), 2, "um pedido só")


# ------------------------------------------------------------- partida comum

func test_sala_comum_nao_pede_registro_nem_vira_oficial() -> void:
	NetworkManager._test_activate("quatro_em_linha", 1)
	assert_false(NetworkManager.is_official())
	assert_false(NetworkManager.ask_record())
	assert_false(NetworkManager.catching_up())
	assert_null(NetworkManager.official_desk())
	var mesa: Mesa = add_child_autofree(Mesa.new())
	assert_false(NetworkManager.official_table(mesa))
	assert_false(NetworkManager.official_exit(mesa))


func test_sala_comum_continua_aceitando_rodada_nova_e_qualquer_jogada() -> void:
	NetworkManager._test_activate("quatro_em_linha", 2)
	var mesa: Mesa = add_child_autofree(Mesa.new())
	NetworkManager.attach(mesa)
	watch_signals(NetworkManager)
	# Fora de campeonato a forma da jogada é do jogo, e a revanche existe.
	NetworkManager._on_message(1, {"k": "m", "r": 1, "p": {"from": Vector2i(1, 2), "to": Vector2i(2, 3)}})
	NetworkManager._on_message(1, {"k": "round", "r": 2, "s": 9})
	await wait_process_frames(3)
	assert_eq(mesa.received.size(), 1)
	assert_signal_emitted(NetworkManager, "restart_received")
	assert_eq(NetworkManager.round_number, 2)
	assert_eq(_ends, [])
