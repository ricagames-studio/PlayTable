extends RefCounted

## Uma sessão de acompanhamento privado, do aceite até a revogação.
##
## Serve uma vez só: encerrada, por qualquer motivo, não volta nem tenta de novo.
## Outra sessão pede outro objeto e outro aceite. Nada é aberto antes de `start()`,
## que só informa a fase, ou de `start_visual()`, que envia a vista pública.

signal changed

const Protocol := preload("res://core/spectator/TVPrivateProtocol.gd")

enum State { IDLE, CONNECTING, LIVE, ENDED }
enum Reason { NONE, STOPPED, FAILED, LOST, EXPIRED }

const CONNECT_MS := 10_000
const BEAT_MS := 3000
## O menor intervalo entre duas mensagens com a vista, contando o aceite.
const VIEW_GAP_MS := 150
## O serviço revoga depois deste silêncio. Quem ficou parado tanto tempo não retoma.
const SILENCE_MS := 10_000
const LIMIT_MS := 30 * 60 * 1000
## O relógio do serviço começa um pouco antes do nosso.
const LIMIT_SLACK_MS := 5000
const PART_MS := 1000
const PING := 5.0
const INBOUND_BYTES := 4096

## Trocáveis pela suíte.
var make_socket: Callable = func() -> RefCounted: return WebSocketPeer.new()
var clock: Callable = func() -> int: return Time.get_ticks_msec()

var state: State = State.IDLE
var reason: Reason = Reason.NONE

var _hello := ""
var _phase := 0
var _sent_phase := 0
## Só na v2: o batimento pronto com a última vista válida e o último enviado.
var _visual := false
var _view := ""
var _sent_view := ""
var _sent_at := 0
var _id := ""
var _ws: RefCounted = null
var _greeted := false
var _polled_at := 0
var _beat_at := 0
var _deadline := 0
## O socket já encerrado, só até o fechamento terminar.
var _parting: RefCounted = null
var _part_by := 0


## O aceite da pessoa para esta sessão. Falso quando nada foi aberto.
func start(consent: bool, kind: int) -> bool:
	return _open(consent, Protocol.hello(kind), false)


## O mesmo aceite, para enviar a vista de um dos 17 jogos só por convite.
## `game_id` é o id curto, sem prefixo.
func start_visual(consent: bool, game_id: String) -> bool:
	return _open(consent, Protocol.hello_visual(game_id), true)


func _open(consent: bool, hello: String, visual: bool) -> bool:
	if state != State.IDLE or not consent or hello == "":
		return false
	var now: int = clock.call()
	_hello = hello
	_visual = visual
	_polled_at = now
	_deadline = now + CONNECT_MS
	_ws = make_socket.call()
	_ws.heartbeat_interval = PING
	_ws.inbound_buffer_size = INBOUND_BYTES
	state = State.CONNECTING
	if _ws.connect_to_url(Protocol.socket_url()) != OK:
		_end(Reason.FAILED)
		return false
	changed.emit()
	return true


## Revoga. Pode ser chamado a qualquer momento, também durante a conexão.
func stop() -> void:
	if is_active():
		_end(Reason.STOPPED)


func is_active() -> bool:
	return state in [State.CONNECTING, State.LIVE]


## Nada mais para fazer: encerrada e com o socket fechado.
func is_settled() -> bool:
	return not is_active() and _parting == null


## O link de quem assiste. Só existe com a sessão no ar.
func link() -> String:
	return Protocol.viewer_link(_id) if state == State.LIVE else ""


## Sai no próximo `poll()`, se mudou.
func set_phase(phase: int) -> void:
	_phase = clampi(phase, Protocol.Phase.WAITING, Protocol.Phase.DONE)


## A vista inteira do momento. Guarda uma cópia já em texto, então mexer no
## dicionário depois não muda o envio. Fora do contrato é ignorada, e a última
## válida continua valendo. Sem nenhuma válida nada sai, e o serviço encerra.
func set_view(view: Dictionary) -> void:
	if not _visual or not is_active():
		return
	var text := Protocol.beat_view(view)
	if text != "":
		_view = text


func poll() -> void:
	var now: int = clock.call()
	_part(now)
	if not is_active():
		return
	# O aplicativo ficou congelado sem avisar: não se retoma sem outro aceite.
	if now - _polled_at >= SILENCE_MS:
		_end(Reason.LOST)
		return
	_polled_at = now
	if now >= _deadline:
		_end(Reason.EXPIRED if state == State.LIVE else Reason.FAILED)
		return
	_ws.poll()
	var ready: int = _ws.get_ready_state()
	if ready == WebSocketPeer.STATE_CLOSED:
		if state == State.CONNECTING:
			_end(Reason.FAILED)
		else:
			_end(Reason.EXPIRED if now >= _deadline - LIMIT_SLACK_MS else Reason.LOST)
	elif ready == WebSocketPeer.STATE_OPEN:
		if not _greeted:
			_greeted = true
			_sent_at = now
			if _ws.send_text(_hello) != OK:
				_end(Reason.FAILED)
				return
		_read(now)
		if state == State.LIVE:
			if _visual:
				_beat_view(now)
			else:
				_beat(now)


## A primeira resposta tem de ser o id. Depois dela só um erro interessa.
func _read(now: int) -> void:
	while is_active() and _ws.get_available_packet_count() > 0:
		var packet: PackedByteArray = _ws.get_packet()
		var text := packet.get_string_from_utf8() if _ws.was_string_packet() else ""
		if state == State.LIVE:
			var json := JSON.new()
			if json.parse(text) == OK and json.data is Dictionary and json.data.has("error"):
				_end(Reason.LOST)
			continue
		var id := Protocol.read_id(text)
		if Protocol.viewer_link(id) == "":
			_end(Reason.FAILED)
			return
		_id = id
		_deadline = now + LIMIT_MS
		# O serviço já publicou a fase 0 ao responder.
		_sent_phase = Protocol.Phase.WAITING
		_beat_at = now + BEAT_MS
		state = State.LIVE
		changed.emit()


func _beat(now: int) -> void:
	if _phase == _sent_phase and now < _beat_at:
		return
	if _ws.send_text(Protocol.beat(_phase)) != OK:
		_end(Reason.LOST)
		return
	_sent_phase = _phase
	_beat_at = now + BEAT_MS


## Só a vista mais nova interessa: as que mudaram dentro do intervalo se perdem.
func _beat_view(now: int) -> void:
	if _view == "" or now - _sent_at < VIEW_GAP_MS:
		return
	if _view == _sent_view and now < _beat_at:
		return
	if _ws.send_text(_view) != OK:
		_end(Reason.LOST)
		return
	_sent_view = _view
	# O processamento da conexão pode consumir parte do intervalo entre quadros.
	# Contar a partir do envio concluído garante a distância mínima mesmo sob carga.
	_sent_at = clock.call()
	_beat_at = _sent_at + BEAT_MS


func _end(why: Reason) -> void:
	state = State.ENDED
	reason = why
	_id = ""
	_view = ""
	_sent_view = ""
	_parting = _ws
	_ws = null
	_part_by = int(clock.call()) + PART_MS
	# O aviso de fechamento sai já: o aparelho pode suspender logo em seguida.
	_parting.close()
	if _parting.get_ready_state() == WebSocketPeer.STATE_CLOSED:
		_parting = null
	changed.emit()


func _part(now: int) -> void:
	if _parting == null:
		return
	_parting.poll()
	if _parting.get_ready_state() == WebSocketPeer.STATE_CLOSED:
		_parting = null
	elif now >= _part_by:
		_parting.close(-1)
		_parting = null
