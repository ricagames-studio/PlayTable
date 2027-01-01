extends RefCounted

## A porta da TV na rede local: pareia telas e entrega a elas as posições que
## `TVLocalBroadcast` liberou. Não conhece jogo nem sala de jogadores.
##
## Uma tela só recebe algo depois de três passos: o código de uso único, que
## vence sozinho; a prova de que o conhece; e a confirmação de quem abriu a sala,
## que compara os quatro números. Retirada a tela, a chave dela deixa de existir.

signal screens_changed

const Wire := preload("res://core/spectator/TVLocalWire.gd")

const MAX_LINKS := 8
const MAX_SCREENS := 4
const MAX_MISSES := 5
const MAX_QUEUE := 32
const INTERVAL_MS := 100
const HELLO_MS := 10_000
const ACK_MS := 5_000
const PARTING_MS := 1_500
const HEARTBEAT := 5.0


class Screen:
	var id := ""
	var key := PackedByteArray()
	var allowed := false
	var link: Link = null


class Link:
	var ws := WebSocketPeer.new()
	var nonce := ""
	var peer_nonce := ""
	var screen: Screen = null
	var limit := 0
	var out := false
	## Posições à espera de envio: [seq, texto].
	var queue: Array = []
	var base := false
	var sent := 0
	var acked := 0
	var ack_by := 0
	var next_at := 0


var address := ""
var port := 0
var status := Wire.WAITING
## Prazos ajustáveis pela suíte.
var code_ms := 120_000
var confirm_ms := 60_000

var _tcp := TCPServer.new()
var _links: Array[Link] = []
var _screens: Array[Screen] = []
var _parting: Array = []   # [WebSocketPeer, prazo]
var _code := ""
var _code_limit := 0
var _misses := 0
var _text := ""
var _generation := 0
var _sequence := 0


## Escuta só no endereço escolhido, nunca em todas as interfaces.
func open(p_address: String, first_port: int = Wire.PORT) -> bool:
	close()
	if not Wire.is_local(p_address):
		return false
	for candidate in range(first_port, first_port + Wire.PORT_TRIES):
		if _tcp.listen(candidate, p_address) == OK:
			address = p_address
			port = candidate
			return true
	return false


func is_open() -> bool:
	return port != 0


## O sistema recolhe a escuta com o aplicativo no fundo ou com a troca de rede.
func relisten() -> bool:
	if not is_open():
		return false
	_tcp.stop()
	return _tcp.listen(port, address) == OK


## Fecha a porta e esquece telas, chaves e posições.
func close(reason: String = "closed") -> void:
	_tcp.stop()
	for link: Link in _links.duplicate():
		_refuse(link, reason)
	_screens.clear()
	_drop_code()
	clear_state()
	status = Wire.WAITING
	_generation = 0
	address = ""
	port = 0


# ---------------------------------------------------------------- pareamento

## Um código por vez: pedir outro invalida o anterior.
func issue_code() -> String:
	if not is_open():
		return ""
	_code = Wire.new_code()
	_code_limit = Time.get_ticks_msec() + code_ms
	_misses = 0
	return _code


func code() -> String:
	return _code if code_left_ms() > 0 else ""


func code_left_ms() -> int:
	return maxi(0, _code_limit - Time.get_ticks_msec()) if _code != "" else 0


## `{"id", "check", "allowed", "on"}` por tela.
func screens() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for screen in _screens:
		list.append({"id": screen.id, "check": Wire.check_number(screen.key),
			"allowed": screen.allowed, "on": screen.link != null})
	return list


## Quem abriu a sala reconheceu a tela.
func confirm(id: String) -> bool:
	var screen := _find(id)
	if screen == null or screen.allowed or screen.link == null:
		return false
	screen.allowed = true
	_welcome(screen.link)
	screens_changed.emit()
	return true


## Vale também para recusar uma tela que ainda espera a confirmação.
func revoke(id: String) -> bool:
	var screen := _find(id)
	if screen == null:
		return false
	_screens.erase(screen)
	if screen.link != null:
		_refuse(screen.link, "revoked" if screen.allowed else "denied")
	screens_changed.emit()
	return true


# ------------------------------------------------------------------ posições

func set_status(next: String) -> void:
	if status == next:
		return
	status = next
	for link in _watching():
		_send(link, {"op": "status", "status": status})


## Uma mensagem já validada e numerada pelo addon.
func send_state(text: String, generation: int, sequence: int) -> void:
	var fresh := generation != _generation
	_text = text
	_generation = generation
	_sequence = sequence
	for link in _watching():
		if fresh:
			_forget(link)
			# Uma geração se apresenta em 1; fora disso a tela precisa de base.
			link.base = sequence != 1
		if link.base:
			continue
		link.queue.append([sequence, text])
		if link.queue.size() > MAX_QUEUE:
			link.queue.clear()
			link.base = true


## Autorização retirada: nem a posição da vez nem a fila sobrevivem.
func clear_state() -> void:
	_text = ""
	for link in _links:
		_forget(link)


func poll() -> void:
	var now := Time.get_ticks_msec()
	while _tcp.is_listening() and _tcp.is_connection_available():
		_accept(_tcp.take_connection(), now)
	for link: Link in _links.duplicate():
		if link.out:
			continue
		link.ws.poll()
		match link.ws.get_ready_state():
			WebSocketPeer.STATE_OPEN:
				_serve(link, now)
			WebSocketPeer.STATE_CLOSED:
				_drop(link)
			WebSocketPeer.STATE_CLOSING:
				_parting.append([link.ws, now + PARTING_MS])
				_drop(link)
			WebSocketPeer.STATE_CONNECTING:
				if now >= link.limit:
					link.ws.close(-1)
					_drop(link)
	if _code != "" and now >= _code_limit:
		_drop_code()
	for i in range(_parting.size() - 1, -1, -1):
		var ws: WebSocketPeer = _parting[i][0]
		ws.poll()
		if ws.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			_parting.remove_at(i)
		elif now >= _parting[i][1]:
			ws.close(-1)
			_parting.remove_at(i)


# ------------------------------------------------------------------ ligações

func _accept(tcp: StreamPeerTCP, now: int) -> void:
	if tcp == null:
		return
	if _links.size() >= MAX_LINKS or not Wire.is_local(tcp.get_connected_host().trim_prefix("::ffff:")):
		tcp.disconnect_from_host()
		return
	var link := Link.new()
	link.ws.inbound_buffer_size = 16 * 1024
	link.ws.outbound_buffer_size = 64 * 1024
	link.ws.max_queued_packets = 128
	link.ws.heartbeat_interval = HEARTBEAT
	link.limit = now + HELLO_MS
	if link.ws.accept_stream(tcp) == OK:
		_links.append(link)


func _serve(link: Link, now: int) -> void:
	if link.nonce == "":
		link.nonce = Wire.nonce()
		link.ws.set_no_delay(true)
		_send(link, {"op": "hello", "v": Wire.VERSION, "nonce": link.nonce})
	while not link.out and link.ws.get_available_packet_count() > 0:
		var packet := link.ws.get_packet()
		if not link.ws.was_string_packet() or packet.size() > Wire.MAX_CONTROL:
			_refuse(link, "bad_request")
			return
		_control(link, Wire.parse(packet.get_string_from_utf8()), now)
	if link.out:
		return
	if link.screen != null and link.screen.allowed:
		_feed(link, now)
	elif now >= link.limit:
		_refuse(link, "expired" if link.screen != null else "timeout")


func _control(link: Link, info: Dictionary, now: int) -> void:
	var op := Wire.text_of(info, "op")
	if link.screen == null:
		link.peer_nonce = Wire.text_of(info, "nonce")
		var given := Wire.text_of(info, "proof")
		if op not in ["pair", "resume"]:
			_refuse(link, "bad_request")
		elif Wire.number_of(info, "v") != Wire.VERSION:
			_refuse(link, "version")
		elif not Wire.is_hex(link.peer_nonce, 32) or not Wire.is_hex(given, 64):
			_refuse(link, "bad_request")
		elif op == "pair":
			_pair(link, given, now)
		else:
			_resume(link, Wire.text_of(info, "screen"), given)
		return
	match op:
		"ack":
			if Wire.number_of(info, "generation") == _generation:
				link.acked = maxi(link.acked, mini(Wire.number_of(info, "seq"), link.sent))
				link.ack_by = now + ACK_MS
		"base":
			link.queue.clear()
			link.base = true
		"bye":
			_screens.erase(link.screen)
			_refuse(link, "bye")
		_:
			_refuse(link, "bad_request")


func _pair(link: Link, given: String, now: int) -> void:
	# Código errado, vencido ou já usado recebem a mesma resposta.
	if code() == "":
		_refuse(link, "code")
		return
	var secret := _code.to_utf8_buffer()
	if not Wire.same(Wire.proof(secret, "pair", link.nonce, link.peer_nonce), given):
		_misses += 1
		if _misses >= MAX_MISSES:
			_drop_code()
		_refuse(link, "code")
		return
	_drop_code()
	if _screens.size() >= MAX_SCREENS:
		_refuse(link, "full")
		return
	var screen := Screen.new()
	screen.id = Wire.nonce()
	screen.key = Wire.digest(secret, "key", link.nonce, link.peer_nonce)
	screen.link = link
	link.screen = screen
	link.limit = now + confirm_ms
	_screens.append(screen)
	_send(link, {"op": "pending", "screen": screen.id, "proof": _own_proof(link)})
	screens_changed.emit()


func _resume(link: Link, id: String, given: String) -> void:
	var screen := _find(id)
	if screen == null or not screen.allowed \
			or not Wire.same(Wire.proof(screen.key, "resume", link.nonce, link.peer_nonce), given):
		_refuse(link, "denied")
		return
	if screen.link != null:
		_refuse(screen.link, "replaced")
	screen.link = link
	link.screen = screen
	_welcome(link)
	screens_changed.emit()


func _welcome(link: Link) -> void:
	_forget(link)
	link.base = _text != ""
	_send(link, {"op": "ready", "status": status, "proof": _own_proof(link)})


## Prova para a tela que deste lado também está quem mostrou o código.
func _own_proof(link: Link) -> String:
	return Wire.proof(link.screen.key, "host", link.nonce, link.peer_nonce)


## Uma posição por vez, no ritmo do contrato. Tela que não confirma é derrubada
## e volta pedindo base; as outras não esperam por ela.
func _feed(link: Link, now: int) -> void:
	if status != Wire.LIVE or _text == "" or now < link.next_at:
		return
	var idle := link.sent <= link.acked
	if not idle and now >= link.ack_by:
		link.ws.close(-1)
		_drop(link)
		return
	if link.base:
		link.base = false
		link.queue.clear()
		_send(link, {"op": "base"})
		link.ws.send_text(_text)
		link.sent = _sequence
	elif not link.queue.is_empty() and link.sent - link.acked < MAX_QUEUE:
		var entry: Array = link.queue.pop_front()
		link.ws.send_text(entry[1])
		link.sent = entry[0]
	else:
		return
	link.next_at = now + INTERVAL_MS
	if idle:
		link.ack_by = now + ACK_MS


func _forget(link: Link) -> void:
	link.queue.clear()
	link.base = false
	link.sent = 0
	link.acked = 0


func _watching() -> Array[Link]:
	var list: Array[Link] = []
	for link in _links:
		if not link.out and link.screen != null and link.screen.allowed:
			list.append(link)
	return list


func _find(id: String) -> Screen:
	for screen in _screens:
		if screen.id == id:
			return screen
	return null


func _send(link: Link, info: Dictionary) -> void:
	if link.ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		link.ws.send_text(JSON.stringify(info))


func _refuse(link: Link, reason: String) -> void:
	link.ws.close(Wire.FINAL, reason)
	_parting.append([link.ws, Time.get_ticks_msec() + PARTING_MS])
	_drop(link)


## Tela confirmada guarda o lugar para voltar; a que não foi, não.
func _drop(link: Link) -> void:
	link.out = true
	_links.erase(link)
	var screen := link.screen
	link.screen = null
	if screen == null:
		return
	if screen.link == link:
		screen.link = null
	if not screen.allowed:
		_screens.erase(screen)
	screens_changed.emit()


func _drop_code() -> void:
	_code = ""
	_code_limit = 0
	_misses = 0
