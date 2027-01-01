class_name JogosSpectatorReader
extends RefCounted

## Leitor da transmissão: mesma entrada, mesmo estado, sem cena nem relógio.
##
## Só guarda estado de apresentação. Não emite sinais e não toca no
## `GameEventBus`, para que assistir nunca conte como jogar (XP, conquistas).
## Quem consome decide pelo `Outcome` devolvido.

const SchemaScript := preload("res://addons/jogos_core/spectator/jogos_spectator_schema.gd")
const ProtocolScript := preload("res://addons/jogos_core/spectator/jogos_spectator_protocol.gd")

enum Outcome {
	APPLIED,     ## Estado mudou; redesenhar.
	DUPLICATE,   ## Já aplicado; ignorar.
	STALE,       ## Geração antiga ou base anterior ao que já foi visto.
	NEEDS_BASE,  ## Lacuna: pedir estado completo e entregar em `apply_base()`.
	INVALID,     ## Recusado; motivo em `last_error`. Conferir `needs_base()`.
}

var last_error: String = ""

var _schema: SchemaScript
var _protocol: ProtocolScript
var _state: Dictionary = {}
var _generation: int = 0
var _sequence: int = 0
## Posição mais avançada já vista, mesmo sem aplicar. Maior que a aplicada
## significa lacuna.
var _seen_generation: int = 0
var _seen_sequence: int = 0


func _init(schema: SchemaScript) -> void:
	_schema = schema
	_protocol = ProtocolScript.new(schema)


## Mensagem ao vivo. Uma geração começa em seq=1; o resto exige continuidade.
func receive(text: String) -> Outcome:
	var envelope: Dictionary = _decode(text)
	if envelope.is_empty():
		return Outcome.INVALID
	var generation_in: int = envelope["generation"]
	var sequence_in: int = envelope["seq"]
	if generation_in < _seen_generation:
		return Outcome.STALE
	if generation_in != _generation:
		_observe(generation_in, sequence_in)
		if sequence_in != 1:
			return Outcome.NEEDS_BASE
		_apply(envelope)
		return Outcome.APPLIED
	if sequence_in <= _sequence:
		return Outcome.DUPLICATE
	var had_gap: bool = needs_base()
	_observe(generation_in, sequence_in)
	if had_gap or sequence_in != _sequence + 1:
		return Outcome.NEEDS_BASE
	last_error = _schema.check_transition(_state, _protocol.state_of(envelope))
	if not last_error.is_empty():
		return Outcome.INVALID
	_apply(envelope)
	return Outcome.APPLIED


## Estado completo entregue pelo serviço, na entrada tardia ou após lacuna.
## Pode começar em qualquer seq, mas nunca antes do que este leitor já viu.
func apply_base(text: String) -> Outcome:
	var envelope: Dictionary = _decode(text)
	if envelope.is_empty():
		return Outcome.INVALID
	var generation_in: int = envelope["generation"]
	var sequence_in: int = envelope["seq"]
	if generation_in < _seen_generation \
			or (generation_in == _seen_generation and sequence_in < _seen_sequence):
		return Outcome.STALE
	if generation_in == _generation and sequence_in == _sequence:
		return Outcome.DUPLICATE
	_observe(generation_in, sequence_in)
	_apply(envelope)
	return Outcome.APPLIED


func has_state() -> bool:
	return not _state.is_empty()


## Há mensagem mais nova que o estado exibido.
func needs_base() -> bool:
	return _seen_generation > _generation or _seen_sequence > _sequence


func is_finished() -> bool:
	return has_state() and _schema.is_terminal(_state)


## Cópia do estado público; alterar não afeta o leitor.
func state() -> Dictionary:
	return _state.duplicate(true)


func generation() -> int:
	return _generation


func sequence() -> int:
	return _sequence


## Esquece tudo, para revogação ou troca de transmissão.
func clear() -> void:
	last_error = ""
	_state = {}
	_generation = 0
	_sequence = 0
	_seen_generation = 0
	_seen_sequence = 0


func _decode(text: String) -> Dictionary:
	var envelope: Dictionary = _protocol.decode(text)
	last_error = _protocol.last_error
	return envelope


func _observe(generation_in: int, sequence_in: int) -> void:
	if generation_in > _seen_generation:
		_seen_generation = generation_in
		_seen_sequence = sequence_in
	elif generation_in == _seen_generation:
		_seen_sequence = maxi(_seen_sequence, sequence_in)


func _apply(envelope: Dictionary) -> void:
	_generation = envelope["generation"]
	_sequence = envelope["seq"]
	_state = _protocol.state_of(envelope)
