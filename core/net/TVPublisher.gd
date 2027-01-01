extends RefCounted

## A publicação de uma partida na RicaGames TV, por uma ligação só dela.
##
## Vale por uma concessão (`id` + geração) e é descartada com ela. Cada envio é
## a posição pública inteira, então perder a ligação nunca estraga a transmissão:
## na volta, o que não foi confirmado sai de novo com o mesmo número.
##
## Nada aqui bloqueia nem avisa a mesa: com o serviço fora do ar a partida segue.
## Os prazos usam o relógio do aparelho, e não o `delta`, para o limite de envios
## valer também com `Engine.time_scale` alterado.

const Wire := preload("res://core/net/RoomWire.gd")

const VERSION := 1
const CONNECT_FOUR := "playtable/quatro_em_linha"
const MAX_BYTES := 4096
const MAX_QUEUE := 32
const MAX_NUMBER := 2147483647
const INTERVAL_MS := 100
const CONNECT_MS := 5000
const ACK_MS := 5000
const RETRIES_MS: Array[int] = [200, 500, 1000, 2000, 3000]
const HEARTBEAT := 5.0
## Trechos dos erros em que o serviço pede uma base nova (`seq` 1).
const BASE_ERRORS: Array[String] = ["base", "seq", "gap"]
## Recusas seguidas, sem confirmação nenhuma, até supor que ele perdeu a base.
const DENIALS := 4

## Nas vistas uma mesa em movimento muda a cada envio. Com a ligação atrasada a
## fila curta pula posições do meio, e quem assiste volta logo ao presente.
const VIEW_QUEUE := 4

const BoardView := preload("res://core/spectator/TVBoardView.gd")

var _url := ""
var _game := ""
var _id := ""
var _generation := 0
var _secret := ""

var _ws: WebSocketPeer = null
var _greeted := false
var _heard := false
var _limit := 0
var _wake := 0
var _next := 0
var _ack_by := 0
var _attempt := 0
var _denied := 0

var _seq := 0
var _latest: Dictionary = {}
var _last: Array = []                  # [seq, texto] do envio mais novo
var _pending: Array[Dictionary] = []   # posições ainda sem número
var _unacked: Array = []               # [seq, texto]
var _cursor := 0                       # quantos de `_unacked` já foram nesta ligação


func _init(base: String, game: String, id: String, generation: int, secret: String) -> void:
	_url = "ws" + base.trim_prefix("http") + "/api/tv/v1/broadcasts/%s/publish" % id
	_game = game
	_id = id
	_generation = generation
	_secret = secret


## É esta mesma concessão? Uma mensagem sem credencial só repete o estado.
func serves(id: String, generation: int, secret: String) -> bool:
	return id == _id and generation == _generation and secret in ["", _secret]


## Põe uma posição na fila. Repetida não conta como mudança.
func publish(state: Dictionary) -> bool:
	if state == _latest:
		return true
	if not valid(_game, state) or _envelope(MAX_NUMBER, state).length() > MAX_BYTES:
		push_error("Posição inválida não vai para a TV")
		return false
	_latest = state.duplicate(true)
	_pending.append(_latest)
	# Só sai quem ainda não tem número: a sequência continua sem buracos.
	var room := MAX_QUEUE - _unacked.size()
	if _game != CONNECT_FOUR:
		room = mini(room, VIEW_QUEUE)
	while _pending.size() > maxi(1, room):
		_pending.pop_front()
	return true


## Tudo o que havia para mostrar foi confirmado.
func drained() -> bool:
	return _seq > 0 and _pending.is_empty() and _unacked.is_empty()


## Encerra e devolve o socket, para quem chamou ler até o fim do fechamento.
func stop() -> WebSocketPeer:
	var ws := _ws
	_ws = null
	if ws != null:
		ws.close()
	return ws


func poll() -> void:
	var now := Time.get_ticks_msec()
	if _ws == null:
		if now >= _wake:
			_connect(now)
		return
	_ws.poll()
	match _ws.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not _greeted:
				_greeted = true
				_ws.send_text(JSON.stringify({"publisher": _secret}))
			if not _read(now):
				return
			if _ack_by > 0 and now >= _ack_by:
				_retry(now)
			else:
				_send_next(now)
		WebSocketPeer.STATE_CLOSED:
			if _asks_base(_ws.get_close_reason()):
				_rebase()
			_retry(now)
		_:
			if now >= _limit:
				_retry(now)


func _connect(now: int) -> void:
	_ws = WebSocketPeer.new()
	_ws.heartbeat_interval = HEARTBEAT
	_greeted = false
	_heard = false
	_cursor = 0
	_ack_by = 0
	_limit = now + CONNECT_MS
	# Repetir a última posição é inofensivo e revela se o serviço a perdeu.
	if _unacked.is_empty() and not _last.is_empty():
		_unacked.append(_last)
	if _ws.connect_to_url(_url) != OK:
		_retry(now)


func _retry(now: int) -> void:
	if _greeted and not _heard:
		# A concessão pode ainda estar a caminho do serviço. Só a recusa
		# insistente indica que a sequência antiga não vale mais.
		_denied += 1
		if _denied >= DENIALS:
			_rebase()
	if _ws.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		_ws.close(-1)
	_ws = null
	_wake = now + RETRIES_MS[mini(_attempt, RETRIES_MS.size() - 1)]
	_attempt += 1


## Recomeça a numeração pela posição de agora.
func _rebase() -> void:
	_denied = 0
	_seq = 0
	_requeue_latest()


func _requeue_latest() -> void:
	_last = []
	_unacked.clear()
	_cursor = 0
	_pending.clear()
	if not _latest.is_empty():
		_pending.append(_latest)


## Falso quando a resposta derrubou a ligação.
func _read(now: int) -> bool:
	while _ws.get_available_packet_count() > 0:
		var reply := Wire.parse(_ws.get_packet().get_string_from_utf8())
		if reply.has("error"):
			if _asks_base(str(reply["error"])):
				_rebase()
			_retry(now)
			return false
		var number: Variant = reply.get("ack")
		if (number is float or number is int) and number >= 1 and number <= MAX_NUMBER:
			_confirm(int(number), now)
	return true


func _confirm(number: int, now: int) -> void:
	_heard = true
	_attempt = 0
	_denied = 0
	while not _unacked.is_empty() and _unacked[0][0] <= number:
		_unacked.pop_front()
		_cursor = maxi(0, _cursor - 1)
	_ack_by = 0 if _unacked.is_empty() else now + ACK_MS
	if number > _seq:
		# O serviço guardou uma sequência mais adiantada: segue dali.
		_seq = number
		_requeue_latest()


func _send_next(now: int) -> void:
	if now < _next:
		return
	if _cursor == _unacked.size():
		if _pending.is_empty() or _unacked.size() >= MAX_QUEUE or _seq >= MAX_NUMBER:
			return
		_seq += 1
		_last = [_seq, _envelope(_seq, _pending.pop_front())]
		_unacked.append(_last)
		# Só o envio inédito cobra resposta: repetição pode ser ignorada.
		_ack_by = now + ACK_MS
	_next = now + INTERVAL_MS
	if _ws.send_text(_unacked[_cursor][1]) != OK:
		_retry(now)
		return
	_cursor += 1


func _envelope(number: int, state: Dictionary) -> String:
	return JSON.stringify({"v": VERSION, "game": _game, "generation": _generation,
		"seq": number}.merged(state), "", false)


static func _asks_base(why: String) -> bool:
	var text := why.to_lower()
	return BASE_ERRORS.any(func(part: String) -> bool: return text.contains(part))


# ------------------------------------------------------------ esquemas públicos

## Quatro em Linha tem esquema próprio; os outros de `GameDefinition.TV_GAMES`
## mandam só `{"view": ...}`. Jogo ou campo desconhecido não sai daqui.
const Protocol := preload("res://addons/jogos_core/spectator/jogos_spectator_protocol.gd")
const Four := preload("res://addons/jogos_core/spectator/jogos_spectator_connect_four.gd")


static func valid(game: String, state: Dictionary) -> bool:
	if game != CONNECT_FOUR:
		return GameDefinition.TV_GAMES.values().has(game) and state.size() == 1 \
			and state.get("view") is Dictionary and BoardView.is_valid(state.view)
	if not state.get("board") is Array or not state.get("turn") is int:
		return false
	# O produtor local deve usar inteiros. O leitor também aceita números JSON integrais.
	for cell: Variant in state["board"]:
		if not cell is int:
			return false
	return not Protocol.new(Four.new()).normalize_state(state).is_empty()
