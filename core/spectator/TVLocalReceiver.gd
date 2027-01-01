extends RefCounted

## O lado da tela: pareia com uma sala da rede local e guarda só a posição
## pública validada pelo addon. Não joga, não fala com a internet e não grava
## nada; a chave do pareamento some com o objeto.
##
## Queda não é o fim: a tela volta com a chave e só considera a mesa atual
## (`is_fresh()`) depois de o anfitrião revalidar o acesso e mandar a base.

signal changed

const Wire := preload("res://core/spectator/TVLocalWire.gd")
const Reader := preload("res://addons/jogos_core/spectator/jogos_spectator_reader.gd")
const ConnectFour := preload("res://addons/jogos_core/spectator/jogos_spectator_connect_four.gd")

enum Phase { IDLE, CONNECTING, CONFIRMING, READY, LOST, ENDED }

const CONNECT_MS := 8_000
const CONFIRM_MS := 90_000
const RETRIES_MS: Array[int] = [300, 1_000, 2_000, 4_000]
const GIVE_UP_MS := 600_000
const ASK_MS := 500
const PARTING_MS := 1_500
const HEARTBEAT := 5.0
const MAX_BAD_BASES := 3

var phase: int = Phase.IDLE
var status := Wire.WAITING
## Por que acabou: o motivo do anfitrião ou "address", "code", "unreachable",
## "host" (não provou quem é), "bad_state", "lost".
var reason := ""
## Os quatro números para comparar com o aparelho do anfitrião.
var check := ""
## Sem ligação, por quanto tempo a última mesa ainda aparece.
var erase_ms := 30_000

var _reader := Reader.new(ConnectFour.new())
var _url := ""
var _secret := PackedByteArray()
var _key := PackedByteArray()
var _screen := ""
var _paired := false
var _ws: WebSocketPeer = null
var _host_nonce := ""
var _nonce := ""
var _limit := 0
var _closing_by := 0
var _wake := 0
var _attempt := 0
var _lost_at := 0
var _ask_at := 0
var _base_next := false
var _wants_base := false
var _bad_bases := 0
var _fresh := false
var _parting: Array = []   # [WebSocketPeer, prazo]


func pair(address: String, code: String) -> bool:
	leave()
	var target := Wire.parse_address(address)
	var clean := Wire.clean_code(code)
	if target.is_empty() or clean == "":
		_end("address" if target.is_empty() else "code")
		return false
	reason = ""
	_url = "ws://%s:%d" % [target["ip"], target["port"]]
	_secret = clean.to_utf8_buffer()
	_connect(Phase.CONNECTING)
	return true


## Sai de propósito. O anfitrião esquece esta tela.
func leave() -> void:
	if _ws != null:
		if phase in [Phase.READY, Phase.CONFIRMING] and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			# Quem fecha é o outro lado, depois de ler.
			_send({"op": "bye"})
			_parting.append([_ws, Time.get_ticks_msec() + PARTING_MS])
		else:
			_ws.close()
		_ws = null
	_wipe()
	reason = ""
	_set_phase(Phase.IDLE)


## A tela voltou do fundo: nada do que estava nela vale antes de revalidar.
func refresh() -> void:
	if phase in [Phase.READY, Phase.LOST]:
		_reader.clear()
		_lose(Time.get_ticks_msec())
		_wake = 0
		changed.emit()


## Cópia da posição pública, ou {} quando não há o que mostrar.
func state() -> Dictionary:
	return _reader.state()


func generation() -> int:
	return _reader.generation()


func sequence() -> int:
	return _reader.sequence()


## A mesa mostrada é a de agora, com o acesso em dia.
func is_fresh() -> bool:
	return phase == Phase.READY and status == Wire.LIVE and _fresh and _reader.has_state()


func poll() -> void:
	var now := Time.get_ticks_msec()
	_poll_parting(now)
	if phase == Phase.LOST and _reader.has_state() and now - _lost_at >= erase_ms:
		_reader.clear()
		changed.emit()
	if _ws == null:
		if phase == Phase.LOST:
			if now - _lost_at >= GIVE_UP_MS:
				_end("lost")
			elif now >= _wake:
				_connect(Phase.LOST)
		return
	_ws.poll()
	match _ws.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			_read()
			if _ws == null:
				return
			if phase != Phase.READY and now >= _limit:
				_dropped(now)
			elif _wants_base and phase == Phase.READY and status == Wire.LIVE:
				_ask_base()
		WebSocketPeer.STATE_CLOSED:
			if _ws.get_close_code() == Wire.FINAL:
				_end(_ws.get_close_reason())
			else:
				_dropped(now)
		WebSocketPeer.STATE_CLOSING:
			# O motivo só vale depois do fechamento completo.
			if _closing_by == 0:
				_closing_by = now + PARTING_MS
			elif now >= _closing_by:
				_dropped(now)
		_:
			if now >= _limit:
				_dropped(now)


func _connect(next: int) -> void:
	var now := Time.get_ticks_msec()
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 64 * 1024
	_ws.outbound_buffer_size = 16 * 1024
	_ws.max_queued_packets = 128
	_ws.heartbeat_interval = HEARTBEAT
	_host_nonce = ""
	_base_next = false
	_wants_base = false
	_bad_bases = 0
	_ask_at = 0
	_limit = now + CONNECT_MS
	_closing_by = 0
	_set_phase(next)
	if _ws.connect_to_url(_url) != OK:
		_dropped(now)


func _dropped(now: int) -> void:
	if not _paired:
		# O código é de uso único: sem confirmação, só com outro.
		_end("lost" if phase == Phase.CONFIRMING else "unreachable")
		return
	_lose(now)
	changed.emit()


func _lose(now: int) -> void:
	if _ws != null:
		_ws.close(-1)
		_ws = null
	_fresh = false
	if phase != Phase.LOST:
		_lost_at = now
		_attempt = 0
		phase = Phase.LOST
	_wake = now + RETRIES_MS[mini(_attempt, RETRIES_MS.size() - 1)]
	_attempt += 1


func _end(why: String) -> void:
	if _ws != null:
		_ws.close()
		_ws = null
	_wipe()
	reason = why if why != "" else "closed"
	_set_phase(Phase.ENDED)


func _wipe() -> void:
	_reader.clear()
	_secret.clear()
	_key.clear()
	_screen = ""
	_paired = false
	_fresh = false
	check = ""
	status = Wire.WAITING


func _set_phase(next: int) -> void:
	phase = next
	changed.emit()


# ----------------------------------------------------------------- mensagens

func _read() -> void:
	# Uma mensagem pode encerrar a ligação no meio da fila.
	while _ws != null and _ws.get_available_packet_count() > 0:
		var packet := _ws.get_packet()
		if not _ws.was_string_packet() or packet.size() > Wire.MAX_TEXT:
			_end("bad_state")
			return
		var text := packet.get_string_from_utf8()
		var info := Wire.parse(text)
		if info.has("op"):
			_control(info)
		elif phase == Phase.READY and status == Wire.LIVE:
			_show(text)


func _control(info: Dictionary) -> void:
	match Wire.text_of(info, "op"):
		"hello":
			_greet(info)
		"pending":
			_on_pending(info)
		"ready":
			_on_ready(info)
		"status":
			if phase == Phase.READY:
				_set_status(Wire.text_of(info, "status"))
		"base":
			_base_next = true


func _greet(info: Dictionary) -> void:
	var given := Wire.text_of(info, "nonce")
	if _host_nonce != "" or not Wire.is_hex(given, 32):
		_end("host")
		return
	if Wire.number_of(info, "v") != Wire.VERSION:
		_end("version")
		return
	_host_nonce = given
	_nonce = Wire.nonce()
	if _paired:
		_send({"op": "resume", "v": Wire.VERSION, "nonce": _nonce, "screen": _screen,
			"proof": Wire.proof(_key, "resume", _host_nonce, _nonce)})
	else:
		_key = Wire.digest(_secret, "key", _host_nonce, _nonce)
		_send({"op": "pair", "v": Wire.VERSION, "nonce": _nonce,
			"proof": Wire.proof(_secret, "pair", _host_nonce, _nonce)})
		_secret.clear()


func _on_pending(info: Dictionary) -> void:
	_screen = Wire.text_of(info, "screen")
	if phase != Phase.CONNECTING or not Wire.is_hex(_screen, 32) or not _host_proved(info):
		_end("host")
		return
	check = Wire.check_number(_key)
	_limit = Time.get_ticks_msec() + CONFIRM_MS
	_set_phase(Phase.CONFIRMING)


func _on_ready(info: Dictionary) -> void:
	if phase not in [Phase.CONFIRMING, Phase.LOST] or not _host_proved(info):
		_end("host")
		return
	_paired = true
	phase = Phase.READY
	_set_status(Wire.text_of(info, "status"))


func _host_proved(info: Dictionary) -> bool:
	return _host_nonce != "" and not _key.is_empty() \
		and Wire.same(Wire.proof(_key, "host", _host_nonce, _nonce), Wire.text_of(info, "proof"))


func _set_status(next: String) -> void:
	if next not in Wire.STATUSES:
		_end("bad_state")
		return
	status = next
	if status == Wire.WAITING:
		# Sem autorização não fica cópia da mesa.
		_reader.clear()
		_fresh = false
	changed.emit()


func _show(text: String) -> void:
	var is_base := _base_next
	_base_next = false
	var outcome: int = _reader.apply_base(text) if is_base else _reader.receive(text)
	match outcome:
		Reader.Outcome.APPLIED, Reader.Outcome.DUPLICATE:
			_bad_bases = 0
			_wants_base = _wants_base and _reader.needs_base()
			_fresh = _fresh or is_base or outcome == Reader.Outcome.APPLIED
			_send({"op": "ack", "generation": _reader.generation(), "seq": _reader.sequence()})
			changed.emit()
		Reader.Outcome.STALE when not is_base:
			pass
		_:
			if is_base:
				_bad_bases += 1
				if _bad_bases >= MAX_BAD_BASES:
					_end("bad_state")
					return
			_ask_base()


## O pedido que cai no intervalo não se perde: `poll()` o repete na hora certa.
func _ask_base() -> void:
	_wants_base = true
	var now := Time.get_ticks_msec()
	if now >= _ask_at:
		_ask_at = now + ASK_MS
		_wants_base = false
		_send({"op": "base"})


func _send(info: Dictionary) -> void:
	_ws.send_text(JSON.stringify(info))


func _poll_parting(now: int) -> void:
	for i in range(_parting.size() - 1, -1, -1):
		var ws: WebSocketPeer = _parting[i][0]
		ws.poll()
		if ws.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			_parting.remove_at(i)
		elif now >= _parting[i][1]:
			ws.close(-1)
			_parting.remove_at(i)
