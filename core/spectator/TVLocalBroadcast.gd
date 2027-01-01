extends RefCounted

## A transmissão de uma sala local: junta o aceite de cada pessoa (`LanHub`), a
## posição pública (addon) e as telas pareadas (`TVLocalServer`).
##
## Parear uma tela não autoriza a partida, e autorizar a partida não pareia uma
## tela. Só com as duas coisas sai uma posição. Retirado um aceite, as telas
## apagam a mesa, mas continuam pareadas para a próxima partida da sala.
##
## Falha daqui nunca chega à mesa: a partida segue sem TV.

const Wire := preload("res://core/spectator/TVLocalWire.gd")
const Server := preload("res://core/spectator/TVLocalServer.gd")
const LanHub := preload("res://core/net/LanHub.gd")
const Session := preload("res://addons/jogos_core/spectator/jogos_spectator_session.gd")
const Schema := preload("res://addons/jogos_core/spectator/jogos_spectator_schema.gd")
const ConnectFour := preload("res://addons/jogos_core/spectator/jogos_spectator_connect_four.gd")

## Quem volta de uma queda pode ter retirado o aceite sem ligação. A folga deixa
## essa retirada chegar antes de a TV retomar.
const SETTLE_MS := 500
const ADDRESS_MS := 2_000

var server := Server.new()

var _hub: LanHub = null
var _schema: Schema = null
var _session: Session = null
var _state: Dictionary = {}
var _grant := 0
## Autorização de uma partida que já acabou: não serve para a seguinte.
var _spent := 0
var _generation := 0
var _confirmed := 0
var _steady_since := -1
var _address_ok := true
var _address_at := 0


## Cada jogo entra aqui com o próprio esquema. Sem esquema não há TV.
static func schema_for(game: String) -> Schema:
	return ConnectFour.new() if game == "quatro_em_linha" else null


## Abre a porta da TV em `address` e oferece a transmissão às pessoas da sala.
func open(hub: LanHub, address: String, first_port: int = Wire.PORT) -> bool:
	close()
	if hub == null or hub.port == 0:
		return false
	_schema = schema_for(hub.game)
	if _schema == null or not server.open(address, first_port):
		return false
	_hub = hub
	_address_ok = true
	_address_at = 0
	_steady_since = -1
	_grant = 0
	_spent = 0
	_hub.offer_tv(true)
	return true


func is_open() -> bool:
	return _hub != null


## Encerra tudo: aceites, telas, chaves e posições. Continue chamando `poll()`
## por um instante, para a despedida sair.
func close(reason: String = "closed") -> void:
	_stop()
	_state = {}
	if _hub != null:
		_hub.offer_tv(false)
		_hub = null
	if server.is_open():
		server.close(reason)


## O endereço que se digita na tela.
func shown_address() -> String:
	return "%s:%d" % [server.address, server.port] if server.is_open() else ""


## A rede deste endereço sumiu. Voltando, a escuta é refeita sozinha.
func network_lost() -> bool:
	return not _address_ok


## O aplicativo voltou do fundo.
func refresh() -> void:
	_steady_since = -1
	if server.is_open():
		server.relisten()


## A posição pública confirmada pela regra do jogo. Repetir não faz nada.
func publish(state: Dictionary) -> void:
	if _hub == null or state.is_empty() or state == _state:
		return
	if not _state.is_empty() and _schema.is_terminal(_state):
		# Outra partida: o aceite da anterior não vale para ela.
		new_match()
	_state = state.duplicate(true)
	if _session != null and _session.publish(_state) != OK:
		# Um lance não passou por aqui ou a fila encheu: nova base.
		_rebase()


## Outra rodada na mesma sala. Precisa de outro aceite de todos.
func new_match() -> void:
	_stop()
	_state = {}
	if _hub != null:
		_spent = _hub.tv_grant


## Chamar a cada quadro, depois de a sala ler as próprias mensagens.
func poll() -> void:
	if _hub != null:
		if _hub.tv_offered:
			_step(Time.get_ticks_msec())
		else:
			close()   # a sala fechou
	# Por último: a retirada lida agora impede o envio deste mesmo quadro.
	server.poll()


func _step(now: int) -> void:
	_watch_address(now)
	if not _hub.tv_steady() or not _address_ok:
		_steady_since = -1
	elif _steady_since < 0:
		_steady_since = now
	if _session != null and _hub.tv_grant != _grant:
		_stop()
	if _session == null and not _start():
		server.set_status(Wire.WAITING)
		return
	if _steady_since < 0 or now - _steady_since < SETTLE_MS:
		_session.suspend()
		server.set_status(Wire.SUSPENDED)
		return
	if _session.phase() == Session.Phase.SUSPENDED \
			and _session.resume(_session.generation(), _confirmed) != OK:
		_rebase()
	if _session == null:
		server.set_status(Wire.WAITING)
		return
	server.set_status(Wire.LIVE)
	var text := _session.poll(now)
	if text != "":
		# O servidor local é o destino: recebeu, está confirmado. Cada tela tem a
		# própria fila e a própria confirmação.
		_confirmed += 1
		_session.confirm(_session.generation(), _confirmed)
		server.send_state(text, _session.generation(), _confirmed)


func _start() -> bool:
	var grant := _hub.tv_grant
	if grant == 0 or grant == _spent or _state.is_empty():
		return false
	var fresh := Session.new(_schema)
	_generation += 1
	if fresh.start(_generation, _state) != OK:
		push_error("Posição inválida não vai para a TV local: " + fresh.last_error)
		_state = {}
		return false
	_session = fresh
	_grant = grant
	_confirmed = 0
	return true


func _rebase() -> void:
	_generation += 1
	_confirmed = 0
	if _session.rebase(_generation, _state) != OK:
		push_error("Posição inválida não vai para a TV local: " + _session.last_error)
		_stop()
		_state = {}


func _stop() -> void:
	if _session != null:
		_session.revoke()
		_session = null
	_grant = 0
	server.clear_state()
	server.set_status(Wire.WAITING)


func _watch_address(now: int) -> void:
	if server.address.begins_with("127.") or now < _address_at:
		return
	_address_at = now + ADDRESS_MS
	var present := Wire.local_addresses().has(server.address)
	if present and not _address_ok:
		present = server.relisten()
	_address_ok = present
