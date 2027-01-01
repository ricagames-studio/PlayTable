class_name JogosSpectatorSession
extends RefCounted

## Ciclo de uma transmissão no lado do jogo: início, suspensão, retomada, fim e
## revogação. Uma sessão por partida; nasce desligada e só `start()` a ativa.
##
## A autorização é decidida fora daqui: `start()` só deve ser chamado com uma
## geração concedida pela autoridade da sala. Nenhuma falha desta classe pode
## impedir o lance; o jogo pode ignorar os retornos de `publish()`.

const SchemaScript := preload("res://addons/jogos_core/spectator/jogos_spectator_schema.gd")
const PublisherScript := preload("res://addons/jogos_core/spectator/jogos_spectator_publisher.gd")

enum Phase { OFF, ACTIVE, SUSPENDED, ENDED, REVOKED }

signal phase_changed(phase: Phase)
## A continuidade se perdeu. Pedir nova geração à autoridade e chamar `rebase()`.
signal base_required(generation: int)

var last_error: String = ""

var _publisher: PublisherScript
var _phase: Phase = Phase.OFF
var _closing: bool = false


func _init(schema: SchemaScript) -> void:
	_publisher = PublisherScript.new(schema)


## Liga a transmissão com o estado atual em seq=1. Repetir com a mesma geração
## não republica nada.
func start(generation: int, state: Dictionary) -> Error:
	if _is_live():
		return OK if generation == _publisher.generation() else ERR_ALREADY_IN_USE
	if _phase != Phase.OFF:
		return ERR_UNAVAILABLE
	var error: Error = _track(_publisher.open(generation, state))
	if error == OK:
		_set_phase(Phase.ACTIVE)
	return error


## Ver `JogosSpectatorPublisher.publish()`. Suspensa, a sessão segue enfileirando.
func publish(state: Dictionary) -> Error:
	if not _is_live():
		return ERR_UNCONFIGURED if _phase == Phase.OFF else ERR_UNAVAILABLE
	if _closing:
		return ERR_UNAVAILABLE
	var had_base: bool = not _publisher.needs_base()
	var error: Error = _track(_publisher.publish(state))
	if had_base and _publisher.needs_base():
		base_required.emit(_publisher.generation())
	return error


## O transporte chama a cada quadro e envia o texto, se houver.
func poll(now_msec: int) -> String:
	return _publisher.poll(now_msec) if _phase == Phase.ACTIVE else ""


func confirm(generation: int, sequence: int) -> Error:
	if not _is_live():
		return ERR_UNAVAILABLE
	var error: Error = _track(_publisher.confirm(generation, sequence))
	_end_if_drained()
	return error


## Conexão perdida: para de entregar e mantém a fila.
func suspend() -> void:
	if _phase == Phase.ACTIVE:
		_set_phase(Phase.SUSPENDED)


## Conexão de volta. Na mesma geração, reenvia o que veio depois de
## `last_confirmed`; em geração maior, começa nova base com o estado atual.
## `ERR_BUSY`: não há como continuar, é preciso `rebase()`.
func resume(generation: int, last_confirmed: int) -> Error:
	if not _is_live():
		return ERR_UNAVAILABLE
	if generation != _publisher.generation():
		return rebase(generation)
	var had_base: bool = not _publisher.needs_base()
	var error: Error = _track(_publisher.rewind(last_confirmed))
	if error == OK:
		_set_phase(Phase.ACTIVE)
		_end_if_drained()
	elif had_base and _publisher.needs_base():
		base_required.emit(generation)
	return error


## Nova base em geração maior. `state` só é necessário se o jogo deixou de
## publicar algum lance.
func rebase(generation: int, state: Dictionary = {}) -> Error:
	if not _is_live():
		return ERR_UNAVAILABLE
	var error: Error = _track(_publisher.rebase(generation, state))
	if error == OK:
		_set_phase(Phase.ACTIVE)
	return error


## Fim normal: recusa novos estados e encerra quando tudo for confirmado.
## Idempotente. Em abandono, o último estado continua `playing`: a sessão não
## inventa vencedor, e o transporte sinaliza a interrupção.
func finish() -> Error:
	if _phase == Phase.ENDED:
		return OK
	if not _is_live():
		return ERR_UNAVAILABLE
	_closing = true
	_end_if_drained()
	return OK


## Permissão retirada: descarta fila e histórico na hora. Terminal.
func revoke() -> void:
	_publisher.clear()
	_set_phase(Phase.REVOKED)


func phase() -> Phase:
	return _phase


func generation() -> int:
	return _publisher.generation()


func sequence() -> int:
	return _publisher.sequence()


func needs_base() -> bool:
	return _publisher.needs_base()


func pending_count() -> int:
	return _publisher.pending_count()


## Última mensagem numerada, para transporte local atender entrada tardia.
func base_text() -> String:
	return _publisher.base_text()


func _is_live() -> bool:
	return _phase == Phase.ACTIVE or _phase == Phase.SUSPENDED


func _track(error: Error) -> Error:
	last_error = _publisher.last_error
	return error


func _end_if_drained() -> void:
	if _closing and _is_live() and _publisher.is_drained():
		_set_phase(Phase.ENDED)


func _set_phase(next: Phase) -> void:
	if next == _phase:
		return
	_phase = next
	phase_changed.emit(next)
