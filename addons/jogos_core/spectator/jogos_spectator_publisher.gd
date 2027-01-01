class_name JogosSpectatorPublisher
extends RefCounted

## Numera estados confirmados e os guarda até o serviço confirmar.
##
## Não abre conexão: o transporte puxa textos com `poll()` e devolve
## confirmações com `confirm()`. A fila é limitada; se estourar, a sequência
## para e uma geração nova recomeça do estado atual. O jogo nunca espera.

const SchemaScript := preload("res://addons/jogos_core/spectator/jogos_spectator_schema.gd")
const ProtocolScript := preload("res://addons/jogos_core/spectator/jogos_spectator_protocol.gd")


class Entry:
	extends RefCounted

	var sequence: int
	var text: String

	func _init(entry_sequence: int, entry_text: String) -> void:
		sequence = entry_sequence
		text = entry_text


var last_error: String = ""

var _schema: SchemaScript
var _protocol: ProtocolScript
var _generation: int = 0
var _sequence: int = 0
var _latest: Dictionary = {}
var _history: Array[Entry] = []
## Ainda não confirmados; os primeiros `_in_flight` já foram entregues.
var _pending: Array[Entry] = []
var _in_flight: int = 0
var _sent_sequence: int = 0
var _last_sent_msec: int = -1
var _base_required: bool = false


func _init(schema: SchemaScript) -> void:
	_schema = schema
	_protocol = ProtocolScript.new(schema)


## Abre uma geração maior que a anterior, com `state` em seq=1.
func open(new_generation: int, state: Dictionary) -> Error:
	last_error = ""
	if new_generation <= _generation or new_generation > ProtocolScript.MAX_COUNTER:
		return _fail("generation", ERR_INVALID_PARAMETER)
	var clean: Dictionary = _protocol.normalize_state(state)
	var text: String = "" if clean.is_empty() \
			else _protocol.encode_state(new_generation, 1, clean)
	if text.is_empty():
		return _fail(_protocol.last_error, ERR_INVALID_DATA)
	clear()
	_generation = new_generation
	_latest = clean
	_append(text)
	return OK


## Recomeça em geração nova. Sem `state`, usa o último estado aceito, inclusive
## o que chegou depois de a fila estourar.
func rebase(new_generation: int, state: Dictionary = {}) -> Error:
	return open(new_generation, _latest if state.is_empty() else state)


## Publica o estado completo após um lance já confirmado pela regra.
## - `OK`: numerado e na fila, ou repetição exata do atual (não gasta seq).
## - `ERR_INVALID_DATA`: recusado; nada mudou e a sequência não avançou.
## - `ERR_BUSY`: guardado como último estado, mas falta `rebase()`.
func publish(state: Dictionary) -> Error:
	last_error = ""
	if _latest.is_empty():
		return _fail("closed", ERR_UNCONFIGURED)
	var clean: Dictionary = _protocol.normalize_state(state)
	if clean.is_empty():
		return _fail(_protocol.last_error, ERR_INVALID_DATA)
	if clean != _latest:
		var problem: String = _schema.check_transition(_latest, clean)
		if not problem.is_empty():
			return _fail(problem, ERR_INVALID_DATA)
		if not _base_required and (_pending.size() >= ProtocolScript.MAX_PENDING
				or _sequence >= ProtocolScript.MAX_COUNTER):
			_require_base()
		if not _base_required:
			var text: String = _protocol.encode_state(_generation, _sequence + 1, clean)
			if text.is_empty():
				return _fail(_protocol.last_error, ERR_INVALID_DATA)
			_append(text)
		_latest = clean
	return _fail("base", ERR_BUSY) if _base_required else OK


## Próxima mensagem a enviar, ou vazio. `now_msec` vem de relógio monotônico
## (`Time.get_ticks_msec()`), injetado para o teste ser determinístico.
func poll(now_msec: int) -> String:
	if _in_flight >= _pending.size():
		return ""
	if _last_sent_msec >= 0 and now_msec - _last_sent_msec < ProtocolScript.MIN_INTERVAL_MSEC:
		return ""
	var entry: Entry = _pending[_in_flight]
	_in_flight += 1
	_sent_sequence = maxi(_sent_sequence, entry.sequence)
	_last_sent_msec = now_msec
	return entry.text


## Confirmação cumulativa do serviço. Repetir a mesma é inofensivo.
func confirm(confirmed_generation: int, confirmed_sequence: int) -> Error:
	last_error = ""
	if confirmed_generation != _generation:
		return _fail("generation", ERR_INVALID_PARAMETER)
	if confirmed_sequence < 1 or confirmed_sequence > _sent_sequence:
		return _fail("seq", ERR_INVALID_PARAMETER)
	while not _pending.is_empty() and _pending[0].sequence <= confirmed_sequence:
		_pending.pop_front()
		_in_flight = maxi(_in_flight - 1, 0)
	return OK


## Após reconectar na mesma geração, volta a enviar o que veio depois da última
## sequência aceita (0 = nenhuma), com a mesma identidade.
func rewind(last_confirmed: int) -> Error:
	last_error = ""
	if _latest.is_empty():
		return _fail("closed", ERR_UNCONFIGURED)
	if _base_required:
		return _fail("base", ERR_BUSY)
	if last_confirmed < 0 or last_confirmed > _sent_sequence:
		return _fail("seq", ERR_INVALID_PARAMETER)
	var missing: int = _sequence - last_confirmed
	if missing > ProtocolScript.MAX_PENDING or missing > _history.size():
		_require_base()
		return _fail("base", ERR_BUSY)
	_pending = _history.slice(_history.size() - missing)
	_in_flight = 0
	return OK


## Última mensagem numerada, para atender entrada tardia. Vazio se fechado.
func base_text() -> String:
	return "" if _history.is_empty() else _history[-1].text


## Descarta estado, fila e histórico. A geração fica, para nunca ser reusada.
func clear() -> void:
	_latest = {}
	_history.clear()
	_pending.clear()
	_in_flight = 0
	_sequence = 0
	_sent_sequence = 0
	_base_required = false


func generation() -> int:
	return _generation


func sequence() -> int:
	return _sequence


func needs_base() -> bool:
	return _base_required


## Tudo que foi publicado já foi confirmado.
func is_drained() -> bool:
	return _pending.is_empty() and not _base_required


func pending_count() -> int:
	return _pending.size()


func history_size() -> int:
	return _history.size()


func latest_state() -> Dictionary:
	return _latest.duplicate(true)


func _append(text: String) -> void:
	_sequence += 1
	var entry: Entry = Entry.new(_sequence, text)
	_pending.append(entry)
	_history.append(entry)
	if _history.size() > ProtocolScript.MAX_HISTORY:
		_history.pop_front()


func _require_base() -> void:
	_base_required = true
	_pending.clear()
	_in_flight = 0


func _fail(reason: String, error: Error) -> Error:
	last_error = reason
	return error
