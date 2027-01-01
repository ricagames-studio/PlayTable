extends "res://tests/spectator/solo_tv_base.gd"

## Acompanhamento privado: contrato, consentimento, prazos e controles.
##
##   godot --headless --path . -s tests/spectator/tv_private.gd
##
## Sem backend: um socket falso com relógio controlado e, num caso só, um
## WebSocket de verdade neste aparelho. Nenhuma rodada é jogada. O total sai na
## linha `SOLO_TV`, que é a da base compartilhada.

const ENV := "PLAYTABLE_TV_BASE"
const ID := "0123456789abcdef0123456789abcdef"
const KENO := "res://games/keno/KenoGame.tscn"
## `UIKit.TOQUE_MIN`. Este script compila antes dos autoloads e não cita classes do jogo.
const TOUCH := 88.0

var protocol: GDScript
var session_script: GDScript
var panel_script: GDScript
var now := 1000
var sockets: Array[FakeSocket] = []
var copied: Array[String] = []


class FakeSocket extends RefCounted:
	var heartbeat_interval := 0.0
	var inbound_buffer_size := 0
	var url := ""
	var ready := WebSocketPeer.STATE_CONNECTING
	var sent: Array[String] = []
	## Quando cada mensagem saiu, no relógio de verdade.
	var sent_at: Array[int] = []
	var inbox: Array[String] = []
	var closes := 0

	func connect_to_url(to: String) -> int:
		url = to
		return OK

	func poll() -> void:
		pass

	func get_ready_state() -> int:
		return ready

	func send_text(text: String) -> int:
		sent.append(text)
		sent_at.append(Time.get_ticks_msec())
		return OK

	func get_available_packet_count() -> int:
		return inbox.size()

	func get_packet() -> PackedByteArray:
		return str(inbox.pop_front()).to_utf8_buffer()

	func was_string_packet() -> bool:
		return true

	func close(_code := 1000, _why := "") -> void:
		closes += 1
		ready = WebSocketPeer.STATE_CLOSED


## Uma mesa com os atributos de andamento e nada de carteira.
class Host extends Control:
	var phase := 1
	var locked := false
	var game_phase := "bet"
	var _next_submit_ms := 0


func cases() -> Array[Callable]:
	return [_texts, _messages, _visual_messages, _links, _scenes, _phases, _rounds, _consent,
		_visual_consent, _traffic, _visual_traffic, _visual_keepalive, _refusals, _deadlines, _loopback,
		_visual_loopback, _table_controls, _leaving, _poker_controls, _wallet]


# --------------------------------------------------------------------- apoio

func _load() -> void:
	protocol = load("res://core/spectator/TVPrivateProtocol.gd")
	session_script = load("res://core/spectator/TVPrivateSession.gd")
	panel_script = load("res://core/spectator/TVPrivatePanel.gd")


func _session() -> Variant:
	var out: Variant = session_script.new()
	out.clock = func() -> int: return now
	out.make_socket = func() -> RefCounted:
		var socket := FakeSocket.new()
		sockets.append(socket)
		return socket
	return out


## Uma sessão no ar, com o socket dela em `sockets.back()`.
func _live() -> Variant:
	var out: Variant = _session()
	out.start(true, 2)
	_answer(sockets.back())
	out.poll()
	same(out.state, session_script.State.LIVE, "sessão no ar")
	return out


func _answer(socket: FakeSocket) -> void:
	socket.ready = WebSocketPeer.STATE_OPEN
	socket.inbox.append(JSON.stringify({"id": ID}))


func _panel() -> Node:
	# O painel integrado ao autoload disputaria a mesma cena com este.
	for child in root.get_node("TVPanel").get_children():
		if child.get_script() == panel_script:
			child.free()
	sockets.clear()
	copied.clear()
	var out: Node = panel_script.new()
	out.make_session = _session
	out.copy_text = func(text: String) -> void: copied.append(text)
	# A mesa de mentira não tem o que `TVSimTable` lê. As cenas reais têm.
	out.project = func(_game_id: String, _table: Node, phase: int) -> Dictionary: return _view(phase)
	root.add_child(out)
	return out


## Uma vista mínima e válida, que só muda com `mark`.
func _view(mark: int) -> Dictionary:
	return format.make("grid", 1, 1, [0], 0, [mark], false)


func _view_text(mark: int) -> String:
	return "{\"view\":{\"family\":\"grid\",\"rows\":1,\"cols\":1,\"cells\":[0],\"turn\":0,\"scores\":[%d],\"finished\":false}}" % mark


func _hello_text(game_id: String) -> String:
	return "{\"v\":2,\"consent\":true,\"game\":\"playtable/%s\"}" % game_id


## Uma sessão visual no ar, só com o aceite enviado.
func _live_visual() -> Variant:
	var out: Variant = _session()
	check(out.start_visual(true, "keno"), "sessão visual aberta")
	_answer(sockets.back())
	out.poll()
	same(out.state, session_script.State.LIVE, "sessão visual no ar")
	return out


## Espera no relógio de verdade, sem passar do limite.
func _until(ready: Callable, limit_ms := 3000) -> bool:
	var limit := Time.get_ticks_msec() + limit_ms
	while not ready.call() and Time.get_ticks_msec() < limit:
		await process_frame
	return ready.call()


func _host(path: String) -> Host:
	var out := Host.new()
	out.scene_file_path = path
	out.set_anchors_preset(Control.PRESET_FULL_RECT)
	var gear := Button.new()
	gear.name = "Settings"
	out.add_child(gear)
	root.add_child(out)
	return out


func _frames(count := 3) -> void:
	for i in count:
		await process_frame


func _press(from: Node, id: String) -> void:
	var button := from.find_child(id, true, false) as Button
	check(button != null, "botão " + id)
	if button != null:
		check(button.custom_minimum_size.y >= TOUCH,"alvo de toque de " + id)
		button.pressed.emit()
	await _frames()


# --------------------------------------------------------------------- casos

func _texts() -> bool:
	_load()
	for table: Dictionary in [panel_script.EN, panel_script.ES]:
		same(table.keys(), panel_script.PT.keys(), "mesmos textos")
	for locale: Array in [["pt_BR", panel_script.PT], ["es", panel_script.ES],
			["en", panel_script.EN], ["fr", panel_script.EN]]:
		TranslationServer.set_locale(locale[0])
		same(panel_script.text("allow"), locale[1]["allow"], "idioma " + locale[0])
	TranslationServer.set_locale("pt_BR")
	return true


func _messages() -> bool:
	same(protocol.hello(4), "{\"v\":1,\"consent\":true,\"kind\":4}", "aceite")
	for bad: int in [-1, 0, 8]:
		same(protocol.hello(bad), "", "tipo %d recusado" % bad)
	for phase in 3:
		same(protocol.beat(phase), "{\"phase\":%d}" % phase, "fase")
	same(protocol.read_id("{\"id\":\"%s\"}" % ID), ID, "id aceito")
	for bad: String in ["", "[]", "{}", "{\"id\":1}", "{\"id\":\"%s\"}" % ID.left(31),
			"{\"id\":\"%s0\"}" % ID, "{\"id\":\"%s\"}" % ID.to_upper(), "{\"id\":\"%s\\n\"}" % ID,
			"{\"id\":\"../../../../../../../../../../ab\"}", "{\"id\":\"%s\",\"x\":1}" % ID]:
		same(protocol.read_id(bad), "", "resposta recusada: " + bad)
	return true


## Os 17 jogos e nenhum outro, com as listas de quem projeta.
func _visual_messages() -> bool:
	var sims: Array = protocol.KINDS.values().map(func(kind: int) -> String: return protocol.sim_of(kind))
	var table: GDScript = load("res://core/spectator/TVSimTable.gd")
	for pair: Array in [[sims, table.NEEDS.keys()], [protocol.SOLO.values(), solo.NEEDS.keys()]]:
		var ours: Array = pair[0].duplicate()
		var theirs: Array = pair[1].duplicate()
		ours.sort()
		theirs.sort()
		same(ours, theirs, "mesmos jogos de quem projeta")
	var all: Array = sims + protocol.SOLO.values()
	same(all.size(), 17, "dezessete jogos")
	for id: String in all:
		same(protocol.hello_visual(id), _hello_text(id), "aceite de " + id)
	for bad: String in ["", "quatro_em_linha", "poker", "blackjack", "playtable/keno", "KENO", "keno "]:
		same(protocol.hello_visual(bad), "", "jogo recusado: '%s'" % bad)
	for path: String in protocol.SOLO:
		# A cena anexa os controles e as peças criadas em _init apenas em _ready.
		var scene: Node = await open(path)
		same(protocol.solo_of(scene), protocol.SOLO[path], "cena de " + path)
		same(protocol.kind_of(scene), 0, "não é simulador: " + path)
		scene.free()

	same(protocol.beat_view(_view(1)), _view_text(1), "batimento")
	var big: Array = zeros(256)
	big.fill(-128)
	var most: String = protocol.beat_view(format.make("domino", 16, 16, big, 8,
		[-99999, -99999, -99999, -99999, -99999, -99999, -99999, -99999], false))
	check(most != "" and most.to_utf8_buffer().size() <= 4096, "a maior vista cabe no quadro")
	for change: Array in [["rows", 2], ["rows", 17], ["cells", [128]], ["cells", [0.0]], ["cells", ["A"]],
			["turn", 9], ["scores", []], ["scores", [100000]], ["finished", 0], ["family", "private"],
			["name", "Ana"], ["balance", 10]]:
		var bad := _view(0)
		bad[change[0]] = change[1]
		same(protocol.beat_view(bad), "", "vista recusada: %s" % [change])
	same(protocol.beat_view({}), "", "vista vazia")
	return true


func _links() -> bool:
	var before := OS.get_environment(ENV)
	OS.set_environment(ENV, "")
	check(protocol.socket_url().begins_with("wss://"), "produção cifrada")
	check(protocol.socket_url().ends_with("/api/tv/v1/private"), "caminho do contrato")
	OS.set_environment(ENV, "http://exemplo.com")
	check(protocol.socket_url().begins_with("wss://"), "sem cifra só neste aparelho")
	OS.set_environment(ENV, "http://127.0.0.1:8094")
	same(protocol.socket_url(), "ws://127.0.0.1:8094/api/tv/v1/private", "teste local")
	same(protocol.viewer_link(ID), "http://127.0.0.1:8094/tv/p/" + ID, "link de quem assiste")
	same(protocol.viewer_link(""), "", "sem id não há link")
	OS.set_environment(ENV, before)
	return true


## As cenas de verdade, sem entrar na árvore: nenhum `_ready()` roda.
func _scenes() -> bool:
	var kinds: Array = []
	for path: String in protocol.KINDS:
		var scene: Node = load(path).instantiate()
		var kind: int = protocol.kind_of(scene)
		kinds.append(kind)
		var needs: Array = ["locked", "_next_submit_ms"]
		if kind in [1, 6]:
			needs = ["phase"]
		elif kind == 7:
			needs = ["game_phase"]
		for property: String in needs:
			check(property in scene, "%s tem %s" % [path, property])
		scene.free()
	same(kinds, [1, 2, 3, 4, 5, 6, 7], "os sete tipos na ordem do contrato")
	var other := Node.new()
	same(protocol.kind_of(other), 0, "outra cena não serve")
	other.free()
	return true


func _phases() -> bool:
	var host := Host.new()
	for row: Array in [[1, [0, 0, 1, 1, 2]], [6, [0, 0, 1, 2]]]:
		var reader: Variant = protocol.PhaseReader.new(host, row[0])
		for step: int in row[1].size():
			host.phase = step
			same(reader.read(host, 0), row[1][step], "tipo %d, passo %d" % [row[0], step])
		host.phase = 99
		same(reader.read(host, 0), 0, "passo desconhecido é espera")
	var poker: Variant = protocol.PhaseReader.new(host, 7)
	for step: Array in [["bet", 0], ["deal", 1], ["hold", 1], ["draw", 1], ["result", 2], ["?", 0]]:
		host.game_phase = step[0]
		same(poker.read(host, 0), step[1], "Video Poker em " + step[0])
	host.free()
	return true


func _rounds() -> bool:
	var host := Host.new()
	host._next_submit_ms = 77
	var reader: Variant = protocol.PhaseReader.new(host, 2)
	same(reader.read(host, 0), 0, "a rodada anterior ao aceite não conta")
	host.locked = true
	same(reader.read(host, 100), 1, "em andamento")
	same(reader.read(host, 9000), 1, "até a mesa terminar de mostrar")
	host.locked = false
	same(reader.read(host, 9100), 2, "concluída")
	same(reader.read(host, 13099), 2, "por um instante")
	same(reader.read(host, 13100), 0, "e volta à espera")
	host._next_submit_ms = 78
	same([reader.read(host, 20000), reader.read(host, 20499), reader.read(host, 20500)], [1, 1, 2],
		"rodada que coube num quadro")
	host.free()
	return true


func _consent() -> bool:
	sockets.clear()
	var session: Variant = _session()
	session.poll()
	check(not session.start(false, 2), "sem aceite")
	check(not session.start(true, 0) and not session.start(true, 8), "tipo inválido")
	same([sockets.size(), session.state], [0, session_script.State.IDLE], "nenhum socket criado")
	check(session.start(true, 2), "com aceite")
	session.poll()
	same(sockets[0].sent, [], "nada sai antes de conectar")
	same(session.link(), "", "sem link antes do id")
	session.stop()
	check(not session.start(true, 2), "encerrada não reabre")
	same(sockets.size(), 1, "um socket por sessão")
	return true


func _visual_consent() -> bool:
	sockets.clear()
	var session: Variant = _session()
	check(not session.start_visual(false, "keno"), "sem aceite")
	for bad: String in ["", "quatro_em_linha", "playtable/keno"]:
		check(not session.start_visual(true, bad), "fora da lista: '%s'" % bad)
	same([sockets.size(), session.state], [0, session_script.State.IDLE], "nenhum socket criado")
	check(session.start_visual(true, "sudoku"), "com aceite")
	session.set_view(_view(0))
	session.poll()
	same([sockets[0].sent, session.link()], [[], ""], "nada sai antes de conectar")
	# Aberta, mas sem o id: só o aceite, por mais que a mesa mude.
	sockets[0].ready = WebSocketPeer.STATE_OPEN
	for i in 5:
		session.set_view(_view(i))
		session.poll()
		now += 1000
	same(sockets[0].sent, [_hello_text("sudoku")], "a vista espera o id")
	session.stop()
	check(not session.start_visual(true, "sudoku") and not session.start(true, 2), "encerrada não reabre")
	return true


func _traffic() -> bool:
	var session: Variant = _live()
	var socket: FakeSocket = sockets.back()
	same(socket.sent, ["{\"v\":1,\"consent\":true,\"kind\":2}"], "só o aceite")
	check(session.link().ends_with("/tv/p/" + ID), "link no ar")
	socket.sent.clear()
	now += 2999
	session.poll()
	same(socket.sent, [], "sem mudança espera 3 s")
	now += 1
	session.poll()
	same(socket.sent, ["{\"phase\":0}"], "batimento")
	session.set_phase(1)
	session.poll()
	session.poll()
	same(socket.sent, ["{\"phase\":0}", "{\"phase\":1}"], "mudança sai na hora, uma vez")
	now += 3000
	session.poll()
	same(socket.sent.back(), "{\"phase\":1}", "batimento repete a fase")
	var count := socket.sent.size()
	session.stop()
	session.set_phase(2)
	now += 5000
	session.poll()
	same([socket.sent.size(), socket.closes, session.link()], [count, 1, ""], "parou: fecha e cala")
	check(session.is_settled(), "nada pendente")
	return true


func _visual_traffic() -> bool:
	var session: Variant = _live_visual()
	var socket: FakeSocket = sockets.back()
	check(session.link().ends_with("/tv/p/" + ID), "link no ar")
	now += 1000
	session.poll()
	same(socket.sent, [_hello_text("keno")], "sem vista nada é inventado")
	session.set_view(_view(0))
	session.poll()
	same(socket.sent, [_hello_text("keno"), _view_text(0)], "primeira vista inteira")
	# Três mudanças dentro do intervalo: sai uma mensagem, com a mais nova.
	for mark: int in [1, 2, 3]:
		session.set_view(_view(mark))
		now += 49
		session.poll()
	same(socket.sent.size(), 2, "147 ms ainda é cedo")
	now += 3
	session.poll()
	same(socket.sent.slice(2), [_view_text(3)], "só a mais nova")
	# Mexer no dicionário entregue ou mandar coisa inválida não muda nada.
	var given := _view(4)
	session.set_view(given)
	given.scores[0] = 77
	given["name"] = "Ana"
	now += 150
	session.poll()
	same(socket.sent.back(), _view_text(4), "a sessão guarda a própria cópia")
	var count := socket.sent.size()
	session.set_view({})
	session.set_view(given)
	session.set_phase(2)
	now += 150
	session.poll()
	same(socket.sent.size(), count, "vista inválida e fase solta não saem")
	session.set_view(_view(5))
	session.stop()
	session.set_view(_view(6))
	now += 5000
	session.poll()
	same([socket.sent.size(), socket.closes, session.link()], [count, 1, ""], "parou: fecha e cala")

	var old: Variant = _live()
	old.set_view(_view(1))
	now += 3000
	old.poll()
	same(sockets.back().sent.back(), "{\"phase\":0}", "a v1 continua só com a fase")
	old.stop()
	return true


func _visual_keepalive() -> bool:
	var session: Variant = _live_visual()
	var socket: FakeSocket = sockets.back()
	session.set_view(_view(0))
	now += 150
	session.poll()
	for i in 2:
		now += 2999
		session.set_view(_view(0))
		session.poll()
		same(socket.sent.size(), 2 + i, "igual, espera 3 s")
		now += 1
		session.poll()
		same([socket.sent.size(), socket.sent.back()], [3 + i, _view_text(0)], "igual, mantém viva")
	var count := socket.sent.size()
	now += 10000
	session.poll()
	same([session.reason, socket.sent.size()], [session_script.Reason.LOST, count], "congelada não retoma")
	return true


func _refusals() -> bool:
	for reply: String in ["{\"id\":\"curto\"}", "{\"error\":\"x\"}", "texto"]:
		var session: Variant = _session()
		session.start(true, 3)
		var socket: FakeSocket = sockets.back()
		socket.ready = WebSocketPeer.STATE_OPEN
		socket.inbox.append(reply)
		session.poll()
		same([session.state, session.reason, session.link()],
			[session_script.State.ENDED, session_script.Reason.FAILED, ""], "recusa " + reply)
	var dropped: Variant = _live()
	sockets.back().ready = WebSocketPeer.STATE_CLOSED
	var before := sockets.size()
	dropped.poll()
	now += 60000
	dropped.poll()
	same([dropped.reason, sockets.size()], [session_script.Reason.LOST, before], "queda encerra sem religar")
	return true


func _deadlines() -> bool:
	var slow: Variant = _session()
	slow.start(true, 1)
	for i in 11:
		now += 1000
		slow.poll()
	same(slow.reason, session_script.Reason.FAILED, "10 s sem resposta")

	var frozen: Variant = _live()
	var count: int = sockets.back().sent.size()
	now += 10000
	frozen.poll()
	same([frozen.reason, sockets.back().sent.size()], [session_script.Reason.LOST, count], "congelada não retoma")

	var long: Variant = _live()
	for i in 599:
		now += 3000
		long.poll()
	check(long.is_active(), "no ar até perto do limite")
	now += 3000
	long.poll()
	same(long.reason, session_script.Reason.EXPIRED, "30 minutos")
	return true


## O mesmo caminho com sockets de verdade, neste aparelho.
func _loopback() -> bool:
	return await _exchange(func(session: Variant) -> bool: return session.start(true, 5),
		func(session: Variant) -> void: session.set_phase(1),
		["{\"v\":1,\"consent\":true,\"kind\":5}", "{\"phase\":1}"])


func _visual_loopback() -> bool:
	return await _exchange(func(session: Variant) -> bool: return session.start_visual(true, "hanoi"),
		func(session: Variant) -> void: session.set_view(_view(1)),
		[_hello_text("hanoi"), _view_text(1)])


func _exchange(begin: Callable, change: Callable, expected: Array) -> bool:
	var before := OS.get_environment(ENV)
	var tcp := TCPServer.new()
	same(tcp.listen(0, "127.0.0.1"), OK, "porta local")
	OS.set_environment(ENV, "http://127.0.0.1:%d" % tcp.get_local_port())
	var session: Variant = session_script.new()
	check(begin.call(session), "conexão iniciada")
	var server: WebSocketPeer = null
	var heard: Array[String] = []
	var limit := Time.get_ticks_msec() + 8000
	while heard.size() < 2 and Time.get_ticks_msec() < limit:
		await process_frame
		session.poll()
		if server == null:
			if tcp.is_connection_available():
				server = WebSocketPeer.new()
				server.accept_stream(tcp.take_connection())
			continue
		server.poll()
		while server.get_available_packet_count() > 0:
			heard.append(server.get_packet().get_string_from_utf8())
			if heard.size() == 1:
				server.send_text(JSON.stringify({"id": ID}))
				change.call(session)
	same(heard, expected, "mensagens na rede")
	if server != null:
		check(server.get_requested_url().ends_with("/api/tv/v1/private"), "caminho pedido")
	session.stop()
	while server != null and server.get_ready_state() != WebSocketPeer.STATE_CLOSED \
			and Time.get_ticks_msec() < limit:
		await process_frame
		session.poll()
		server.poll()
	check(server != null and server.get_ready_state() == WebSocketPeer.STATE_CLOSED, "o serviço vê a revogação")
	tcp.stop()
	OS.set_environment(ENV, before)
	return true


## A folha de ajustes de verdade, sobre uma mesa sem carteira.
func _table_controls() -> bool:
	var panel := _panel()
	var host := _host(KENO)
	await _frames()
	same(panel.kind(), 2, "cena reconhecida")
	check(host.find_child("TVPrivate", true, false) == null, "nada solto sobre a mesa")
	var wallet := root.get_node("WalletService")
	wallet._panel(host, "rounds" if wallet.can_play() else "tables")
	await _frames()
	check(host.find_child("TVPrivate", true, false) == null, "fora das outras páginas")
	host.get_node("CasinoPanel").dismiss()
	await _frames()
	wallet._panel(host, "settings")
	await _frames()
	same(sockets.size(), 0, "abrir os ajustes não conecta")
	await _press(host, "BtnTVPrivateAllow")
	same(sockets.size(), 1, "o toque conecta")
	check(not panel.allow(), "um aceite por vez")
	_answer(sockets[0])
	await _frames()
	same(panel.state(), session_script.State.LIVE, "ativo")
	await _press(host, "BtnTVPrivateCopy")
	same(copied, [panel.viewer_link()], "link copiado")
	now += 150
	await _frames()
	same(sockets[0].sent, [_hello_text("keno"), _view_text(0)], "sempre a v2, com a primeira vista")
	host.locked = true
	now += 150
	await _until(func() -> bool: return sockets[0].sent.size() > 2)
	same(sockets[0].sent.slice(2), [_view_text(1)], "a vista acompanha a mesa")
	await _press(host, "BtnTVPrivateStop")
	same([sockets[0].closes, panel.viewer_link()], [1, ""], "parar revoga")
	check(host.find_child("BtnTVPrivateAllow", true, false) != null, "outra sessão pede outro toque")
	same(sockets.size(), 1, "sem reabrir sozinho")
	host.free()
	panel.free()
	return true


func _leaving() -> bool:
	var panel := _panel()
	for how: String in ["cena", "navegação", "suspensão", "painel"]:
		var host := _host(KENO)
		await _frames()
		check(panel.allow(), "aceite antes de " + how)
		var socket: FakeSocket = sockets.back()
		_answer(socket)
		await _frames()
		same(socket.closes, 0, "no ar antes de " + how)
		var count := sockets.size()
		match how:
			"cena": host.free()
			"navegação": root.get_node("SceneManager").scene_changing.emit("res://")
			"suspensão":
				panel.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
				panel.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
			"painel": panel.free()
		same(socket.closes, 1, "revoga: " + how)
		await _frames()
		same(sockets.size(), count, "não reabre: " + how)
		if is_instance_valid(host):
			host.free()
		await _frames()
	return true


## A cena de verdade, parada na fase inicial.
func _poker_controls() -> bool:
	var panel := _panel()
	var scene: Node = await open("res://games/video_poker/VideoPokerGame.tscn")
	same(panel.kind(), 7, "Video Poker reconhecido")
	var button := scene.find_child("BtnTVPrivate", true, false) as Button
	check(button != null, "botão na barra")
	if button != null:
		var line := button.get_parent() as Control
		check(button.size.x >= TOUCH and button.size.y >= TOUCH, "alvo de toque")
		for other: Control in line.get_children():
			if other != button and other.visible:
				check(not other.get_rect().intersects(button.get_rect()), "não cobre " + str(other.name))
		check(line.get_combined_minimum_size().x <= line.size.x, "a barra ainda cabe")
	check(not panel.is_open(), "fechado até o toque")
	panel.open()
	await _frames()
	check(panel.is_open() and sockets.is_empty(), "abrir não conecta")
	check(panel.handle_back() and not panel.is_open(), "Voltar fecha a folha")
	check(not panel.handle_back(), "e depois é da cena")
	scene.free()
	panel.free()
	return true


func _wallet() -> bool:
	var wallet := root.get_node("WalletService")
	same([wallet.balance(), wallet.revision()], _wallet_before, "carteira intacta")
	return true


var _wallet_before: Array = []


func _run() -> void:
	await process_frame
	var wallet := root.get_node("WalletService")
	_wallet_before = [wallet.balance(), wallet.revision()]
	await super._run()
