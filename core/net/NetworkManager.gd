extends Node

## Partidas em rede: de dois a oito aparelhos na mesma mesa.
##
## Há duas portas para a mesma sala:
##
##   - **Rede local** (`Transport.LAN`): um aparelho abre a sala nele mesmo
##     (`LanHub`) e os outros a encontram na lista ou digitam o endereço. Não
##     precisa de servidor nem de internet; serve o hotspot do celular.
##   - **Internet** (`Transport.RELAY`): o servidor `rust/rooms` guarda a sala.
##     Dá para entrar por código, pela lista de salas abertas ou pela partida
##     rápida. Sem servidor o estado vira `ONLINE_UNAVAILABLE` e o resto do
##     aplicativo segue inteiro (`docs/server/salas.md`).
##
## Na internet, `send_move()` pede um lance à sala e `move_received` entrega
## o evento validado. Cada cadeira recebe apenas sua visão em `server_view`.
##
## Lugares vão de 1 a N. O anfitrião (`host_seat`) é o 1 até sair; depois, o
## primeiro que ficou. Na LAN ele controla as máquinas e abre a próxima
## rodada. Na internet essas decisões pertencem ao servidor.
##
## A fila de entrada (`_inbox`) espera a cena estar pronta e parada
## (`BaseGame.net_busy()`): sem ela, a jogada que chega durante a troca de cena
## ou no meio de uma animação se perderia, e os aparelhos discordariam.

signal state_changed(state: int)
signal rooms_changed(rooms: Array)
signal public_rooms_changed(rooms: Array)
signal match_started(game_id: String)
signal room_ready(code: String)
signal players_changed
signal move_received(payload: Dictionary)
signal restart_received
## Alguém saiu, e a mesa continua sem essa pessoa.
signal player_left(seat: int)
## A partida acabou: não sobrou com quem jogar, ou a sala fechou.
signal peer_left
signal link_changed(online: bool)
signal failed(reason_key: String)
## Mudou o pedido, o estado (`tv_status`) ou o link da transmissão.
signal tv_changed
## Mesa de campeonato: a entrega do registro andou. `notice_key` é o aviso da
## vez, ou vazio; quem ouve relê o estado oficial.
signal official_changed(notice_key: String)

## `HOSTING` e `WAITING` são a sala antes do começo, para quem abriu e para
## quem entrou.
enum State { OFFLINE, HOSTING, JOINING, CONNECTED, ONLINE_UNAVAILABLE, WAITING }
enum Transport { LAN, RELAY }

const Wire := preload("res://core/net/RoomWire.gd")
const RoomLink := preload("res://core/net/RoomLink.gd")
const LanHub := preload("res://core/net/LanHub.gd")
const LanBeacon := preload("res://core/net/LanBeacon.gd")
const NetNotice := preload("res://core/net/NetNotice.gd")
const TVPublisher := preload("res://core/net/TVPublisher.gd")
const TVNetworkView := preload("res://core/spectator/TVNetworkView.gd")

const PROTOCOL := Wire.PROTOCOL
const PORT := 47474
const API_BASE := "https://games.ricasolucoes.com.br/api/v2"
const RETURN_FILE := "user://room-return.json"
const LIST_TIMEOUT := 10.0
## Tempo para o aviso de saída terminar de deixar o aparelho.
const PARTING := 1.5
const TV_BASE := "https://games.ricasolucoes.com.br"
## No fim, o tempo para o resultado chegar a quem assiste antes da retirada: o
## limite geral e a folga depois que o serviço confirmou a última posição.
const TV_LAST_MS := 8000
const TV_LINGER_MS := 2000
## Carregado só quando alguém entra por bilhete: fora de campeonato este
## arquivo não depende de nada de lá.
const CHAMPIONSHIP_TABLE := "res://core/net/ChampionshipTable.gd"
## Entrada a frio: tempo para a sala devolver as jogadas do próprio lugar.
const REPLAY_WAIT_MS := 5000

const REASONS := {
	"room_not_found": "NET_ROOM_NOT_FOUND",
	"room_full": "NET_ROOM_FULL",
	"room_started": "NET_ROOM_STARTED",
	"version": "NET_VERSION_MISMATCH",
	"idle": "NET_ROOM_EXPIRED",
	"lost": "NET_CONNECTION_LOST",
	"host_left": "NET_HOST_LEFT",
	"replaced": "CHAMP_TABLE_REPLACED",
	"closed": "CHAMP_TABLE_CLOSED",
}

var state: int = State.OFFLINE
var transport: int = Transport.LAN
var game_id: String = ""
var local_seat: int = 0
var host_seat: int = 1
var room_code: String = ""
## `{"name", "on", "gone"}` por lugar; o lugar 1 é o índice 0.
var players: Array = []
var room: Dictionary = {}

## A rodada atual. Só a LAN usa uma semente compartilhada para sortear.
var round_number: int = 0
var round_seed: int = 0
## Na internet só a sala pode alterar a posição ou encerrar a partida.
var server_view: Dictionary = {}
var _join_generation := 0
var server_revision := 0
var _pending := false


func authoritative() -> bool:
	return transport == Transport.RELAY and room.get("authority", false) == true

## Quem mandou a jogada que `move_received` está entregando.
var move_sender: int = 0

## O nome de quem está do outro lado, nas partidas de duas pessoas.
var opponent_name: String:
	get:
		for seat in range(1, players.size() + 1):
			if seat != local_seat:
				return player_name_of(seat)
		return ""

## Por que a partida terminou, quando não foi a saída de alguém.
var end_reason_key: String = ""

## A mesa oficial de campeonato em que este aparelho está: `{slug, division,
## match_id, game_id, game, table, seat, deadline_at, names, ...}`. Vazio fora
## de campeonato. Fica só na memória e some ao sair da sala.
var official: Dictionary = {}

## Jogadas enviadas sem ligação nenhuma -- só na suíte, com `_test_activate()`.
var sent_moves: Array[Dictionary] = []

var _link: RoomLink = null
var _hub: LanHub = null
var _beacon: LanBeacon = null
var _table: BaseGame = null
var _inbox: Array[Dictionary] = []
var _parting: Array = []   # [WebSocketPeer, tempo]
var _http: HTTPRequest = null
## Um convidado pediu outra partida.
var _again := false
## Quem cuida do registro e da volta de uma mesa oficial. Continua valendo
## depois da saída da sala, até a cena da partida fechar.
var _desk: Node = null
## Jogadas do próprio lugar que a sala ainda vai devolver a quem entrou a frio.
var _replay := 0
var _replay_until := 0

## "off", "waiting" (falta alguém aceitar) ou "live". Só a sala muda para live.
var tv_status := "off"
var _tv: TVPublisher = null
var _tv_id := ""
## A última posição pública da mesa, à espera de uma concessão.
var _tv_state: Dictionary = {}
var _tv_over := false
var _tv_deadline := 0
var _tv_sample_at := 0
var _last_poll_ms := 0
var _catch_up := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(NetNotice.new())
	_resume_on_launch.call_deferred()


func _resume_on_launch() -> void:
	var scene := get_tree().current_scene
	if scene != null and scene.scene_file_path == "res://core/telas/MainMenu.tscn":
		resume_saved_room()


func resume_saved_room() -> bool:
	if state != State.OFFLINE or not FileAccess.file_exists(RETURN_FILE):
		return false
	var saved := Wire.parse(FileAccess.get_file_as_string(RETURN_FILE))
	if saved.get("api") != api_base() or GameCatalog.net_game(str(saved.get("game", ""))) == null:
		return false
	if not saved.get("code") is String or saved.code.length() != 5:
		return false
	var token := str(saved.get("token", ""))
	if token.length() != 32 or not token.is_valid_hex_number():
		return false
	transport = Transport.RELAY
	game_id = str(saved.game)
	room_code = str(saved.code)
	_set_state(State.JOINING)
	_open_link(api_base().replace("http", "ws") + "/rooms/play",
		{"op": "reopen", "code": room_code, "token": token})
	return true


func _remember_room() -> void:
	if transport != Transport.RELAY or is_official() or not room.has("token"):
		return
	var file := FileAccess.open(RETURN_FILE + ".tmp", FileAccess.WRITE)
	if file == null:
		return
	if OS.get_name() in ["Linux", "macOS", "iOS", "Android"]:
		if FileAccess.set_unix_permissions(RETURN_FILE + ".tmp", 384) != OK: # 0600
			file.close()
			return
	file.store_string(JSON.stringify({"api": api_base(), "game": game_id,
		"code": room_code, "token": room.token}))
	file.close()
	DirAccess.rename_absolute(RETURN_FILE + ".tmp", RETURN_FILE)


func _forget_room() -> void:
	for path: String in [RETURN_FILE, RETURN_FILE + ".tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func _process(delta: float) -> void:
	# Cópias locais: um aviso no meio da leitura pode fechar a sala e soltar
	# o objeto que ainda está rodando.
	var hub := _hub
	var link := _link
	var beacon := _beacon
	# Os prazos da sala usam o relógio real, mesmo em cenas aceleradas ou pausadas.
	var now := Time.get_ticks_msec()
	if hub != null:
		hub.poll(delta)
	if link != null:
		link.poll((now - _last_poll_ms) / 1000.0 if _last_poll_ms else 0.0)
	_last_poll_ms = now
	if beacon != null:
		beacon.poll(delta)
	_deliver()
	_tv_step()
	for i in range(_parting.size() - 1, -1, -1):
		var ws: WebSocketPeer = _parting[i][0]
		ws.poll()
		_parting[i][1] -= delta
		if ws.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			_parting.remove_at(i)
		elif _parting[i][1] <= 0.0:
			ws.close(-1)
			_parting.remove_at(i)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED:
		if _hub != null and OS.get_name() == "iOS":
			_hub.relisten()
			# A escuta por UDP cai junto, e a sala sumiria da lista dos outros.
			if _beacon != null:
				_beacon.announce(_announcement)
		if _link != null:
			_link.refresh()


# ----------------------------------------------------------------- consultas

## Verdadeiro durante uma partida em rede: é o que o jogo consulta no `_ready`.
func is_active() -> bool:
	return state == State.CONNECTED and game_id != ""


## Dentro de uma sala que ainda não começou.
func in_lobby() -> bool:
	return state == State.HOSTING or state == State.WAITING


func is_host() -> bool:
	return local_seat != 0 and local_seat == host_seat


func can_start() -> bool:
	# A mesa oficial começa sozinha, com os dois presentes.
	return official.is_empty() and state == State.HOSTING and players.size() >= int(room.get("min", 2))


## Lugares com gente, inclusive quem está reconectando.
func humans() -> int:
	return players.filter(func(p: Dictionary) -> bool: return not p.get("gone", false)).size()


func has_human(seat: int) -> bool:
	return seat >= 1 and seat <= players.size() and not players[seat - 1].get("gone", false)


func is_online(seat: int) -> bool:
	return has_human(seat) and bool(players[seat - 1].get("on", true))


## O lado deste aparelho numa partida de duas pessoas: o 1 abre. Alterna a cada
## rodada, para a revanche não ser sempre de quem abriu a sala.
func local_side() -> int:
	return local_seat if round_number < 1 or round_number % 2 == 1 else 3 - local_seat


## O outro lado de uma partida de duas pessoas.
func remote_side() -> int:
	return 3 - local_side()


## De quem é a vez, na convenção de lados: `player` é 1 ou 2.
func is_my_turn(player: int) -> bool:
	return player == local_side()


func player_name() -> String:
	if PlayGamesManager != null and PlayGamesManager.is_logged_in():
		var nome: String = Wire.clean_name(PlayGamesManager.player_name())
		if nome != "":
			return nome
	return tr("NET_PLAYER_DEFAULT")


## O nome na mesa. Sem Play Games todos se chamam "Jogador", e quatro iguais
## não dizem de quem é a vez: nome repetido ou vazio ganha o número do lugar.
func player_name_of(seat: int) -> String:
	if seat < 1 or seat > players.size():
		return tr("NET_OPPONENT")
	var nome: String = str(players[seat - 1].get("name", ""))
	var iguais := players.filter(func(p: Dictionary) -> bool: return str(p.get("name", "")) == nome).size()
	if nome == "":
		return "%s %d" % [tr("NET_PLAYER_DEFAULT"), seat]
	return "%s %d" % [nome, seat] if iguais > 1 else nome


## O endereço deste aparelho na rede local, ou "" fora de uma.
func local_address() -> String:
	var all := LanBeacon.local_addresses()
	return all[0] if not all.is_empty() else ""


func rooms() -> Array:
	return _beacon.rooms() if _beacon != null else []


# ---------------------------------------------------------------- rede local

## Abre uma sala neste aparelho e passa a responder a quem procura.
## `seats` é o tamanho da mesa; zero usa o máximo do jogo.
func host(p_game_id: String, seats: int = 0) -> bool:
	var def := GameCatalog.net_game(p_game_id)
	if def == null:
		failed.emit("NET_ERROR_HOST")
		return false
	leave()
	var hub := LanHub.new()
	if not hub.open(PORT, p_game_id, _seats(def, seats), def.net_min):
		_fail("NET_ERROR_HOST")
		return false
	_hub = hub
	transport = Transport.LAN
	game_id = p_game_id
	room_code = _shown_address()
	_beacon = LanBeacon.new()
	_beacon.announce(_announcement)
	_set_state(State.JOINING)
	_open_link("ws://127.0.0.1:%d" % hub.port, {"op": "create", "name": player_name()})
	return true


## Entra na sala de `address`: "192.168.1.5" ou "192.168.1.5:47475".
func join(address: String) -> bool:
	leave()
	transport = Transport.LAN
	var parts := address.strip_edges().split(":")
	var port := int(parts[1]) if parts.size() == 2 else PORT
	if parts.size() > 2 or not parts[0].is_valid_ip_address() or port < 1 or port > 65535:
		_fail("NET_ERROR_ADDRESS")
		return false
	room_code = parts[0]
	_set_state(State.JOINING)
	_open_link("ws://%s:%d" % [parts[0], port], {"op": "join", "name": player_name()})
	return true


## Procura salas na rede; o que achar sai em `rooms_changed`.
func start_scan() -> void:
	if state != State.OFFLINE and state != State.ONLINE_UNAVAILABLE:
		return
	_beacon = LanBeacon.new()
	_beacon.changed.connect(func(found: Array) -> void: rooms_changed.emit(found))
	_beacon.scan()


func stop_scan() -> void:
	if _hub == null and _beacon != null:
		_beacon.close()
		_beacon = null


func _announcement() -> String:
	if _hub == null or not _hub.joinable():
		return ""
	return LanBeacon.build(player_name(), _hub.game, _hub.port, _hub.players(), _hub.cap)


## O endereço que o amigo digita. A porta só aparece quando não é a de sempre.
func _shown_address() -> String:
	var ip := local_address()
	if ip == "" or _hub == null or _hub.port == PORT:
		return ip
	return "%s:%d" % [ip, _hub.port]


# ------------------------------------------------------------------ internet

## O endereço da API. A variável de ambiente existe para a suíte e para testes
## com um servidor local; no aparelho ela nunca está definida.
static func api_base() -> String:
	var chosen := OS.get_environment("PLAYTABLE_API")
	return chosen if chosen != "" else API_BASE


## Sem código, abre uma sala; com código, entra na de um amigo. `public` põe a
## sala na lista que qualquer jogador vê.
func connect_online(p_game_id: String, code: String = "", seats: int = 0, public: bool = false) -> void:
	var clean := code.strip_edges().to_upper()
	if clean != "":
		_go_online("", {"op": "join", "code": clean})
		return
	var def := GameCatalog.net_game(p_game_id)
	if def == null:
		failed.emit("NET_ERROR_JOIN")
		return
	_go_online(p_game_id, {"op": "create", "game": p_game_id, "seats": _seats(def, seats),
		"min": def.net_min, "public": public})


## Partida rápida: senta na primeira mesa aberta do jogo ou abre uma e espera.
func quick_match(p_game_id: String, seats: int = 0) -> void:
	var def := GameCatalog.net_game(p_game_id)
	if def == null:
		failed.emit("NET_ERROR_JOIN")
		return
	_go_online(p_game_id, {"op": "quick", "game": p_game_id, "seats": _seats(def, seats), "min": def.net_min})


func _go_online(p_game_id: String, hello: Dictionary) -> void:
	leave()
	transport = Transport.RELAY
	game_id = p_game_id
	room_code = str(hello.get("code", ""))
	hello["name"] = player_name()
	_set_state(State.JOINING)
	if PlayerProfile.server_owned:
		var generation := _join_generation
		if WalletService.network == null:
			_fail("NET_ERROR_JOIN")
			return
		var credential := await WalletService.network.seat_pass()
		if generation != _join_generation or state != State.JOINING:
			return
		if credential.is_empty():
			_fail("NET_ERROR_JOIN")
			return
		hello["profile"] = credential
	_open_link(api_base().replace("http", "ws") + "/rooms/play", hello)


# --------------------------------------------------------------- mesa oficial

## Entra na mesa reservada de uma partida de campeonato. `ticket` é o bilhete
## que o RicaGames assinou para esta conta: diz a mesa, o jogo e o lugar, e o
## nome na mesa sai dele. `context` é a resposta de `POST /matches/{id}/access`
## com `slug`, `division` e `match_id`.
##
## Na mesa em que o aparelho já está, não faz nada: um segundo toque não pode
## derrubar a partida.
func connect_ticket(context: Dictionary, ticket: String) -> void:
	var script: GDScript = load(CHAMPIONSHIP_TABLE)
	var seat: Dictionary = script.read_sealed(ticket)
	var table := str(seat.get("table", ""))
	if table == "" or GameCatalog.net_game(str(seat.get("game", ""))) == null:
		failed.emit("CHAMP_TABLE_TICKET")
		return
	if official.get("table", "") == table and _link != null and _link.phase != RoomLink.Phase.ENDED:
		return
	if not official.is_empty() and _link != null:
		# Despedir-se de uma mesa oficial depois do começo é abandonar a partida.
		# Daqui ela só vê uma queda.
		_link.drop()
		_link = null
	leave()
	transport = Transport.RELAY
	official = context.duplicate(true)
	official.merge({"table": table, "game": str(seat["game"]), "seat": int(seat.get("seat", 0)),
		"names": seat.get("names", [])}, true)
	# O acesso pode vir sem prazo; o do bilhete é o que a sala confere.
	var deadline: Variant = official.get("deadline_at")
	official["deadline_at"] = int(deadline) if deadline is int or deadline is float else int(seat.get("deadline", 0))
	_desk = script.new()
	_desk.name = "ChampionshipTable"
	_desk.open(self, official)
	add_child(_desk, true)
	_set_state(State.JOINING)
	var url := str(context.get("rooms_url", ""))
	if not (url.begins_with("wss://") or url.begins_with("ws://")):
		url = api_base().replace("http", "ws") + "/rooms/play"
	_open_link(url, {"op": "seat", "ticket": ticket, "seen": 0})


func is_official() -> bool:
	return not official.is_empty()


## Quem cuida da mesa oficial de agora ou da que acabou de terminar, ou `null`.
func official_desk() -> Node:
	return _desk if is_instance_valid(_desk) else null


## A cena `table` é de uma partida de campeonato, mesmo já fora da sala?
func official_table(table: Node) -> bool:
	return is_instance_valid(_desk) and _desk.owns(table)


## A cena de uma partida de campeonato pediu para sair. `true` quando a mesa
## oficial assumiu a saída: ela confirma o abandono e volta ao campeonato.
func official_exit(table: Node) -> bool:
	return is_instance_valid(_desk) and _desk.exit_from(table)


## Pede à sala o registro assinado da mesa oficial.
func ask_record() -> bool:
	return is_official() and _link != null and _link.ask_record()


## A mesa oficial ainda está refazendo a posição de quem entrou a frio: até
## acabar, o toque daqui não pode virar jogada.
func catching_up() -> bool:
	if not is_official():
		return false
	if _replay > 0 and Time.get_ticks_msec() >= _replay_until:
		_replay = 0
	return _replay > 0 or _inbox.any(func(item: Dictionary) -> bool: return item.has("p"))


## A partida oficial parou, e o aparelho continua na sala: é por ela que o
## registro assinado chega.
func official_stop(reason_key: String = "") -> void:
	end_reason_key = reason_key
	peer_left.emit()
	end_reason_key = ""


## Pede a lista de salas públicas, de todos os jogos ou de um só; sai em
## `public_rooms_changed`. Sem servidor a lista vem vazia e nada mais acontece.
func fetch_public_rooms(p_game_id := "") -> void:
	if _http == null:
		_http = HTTPRequest.new()
		_http.timeout = LIST_TIMEOUT
		add_child(_http)
		_http.request_completed.connect(_on_list)
	_http.cancel_request()
	_http.request(api_base() + "/rooms?v=%d" % PROTOCOL + ("" if p_game_id == "" else "&game=" + p_game_id.uri_encode()))


func _on_list(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var found: Array = []
	if result == HTTPRequest.RESULT_SUCCESS and code == 200:
		var raw: Variant = Wire.parse(body.get_string_from_utf8()).get("rooms", [])
		for entry in (raw if raw is Array else []):
			if entry is Dictionary and GameCatalog.net_game(str(entry.get("game", ""))) != null:
				found.append({"code": str(entry.get("code", "")), "game_id": str(entry["game"]),
					"name": Wire.clean_name(str(entry.get("host", ""))),
					"players": int(entry.get("players", 0)), "cap": int(entry.get("cap", 0))})
	public_rooms_changed.emit(found)


# ---------------------------------------------------------------------- sala

static func _seats(def: GameDefinition, wanted: int) -> int:
	return clampi(wanted if wanted > 0 else def.net_max, def.net_min, def.net_max)


func _open_link(url: String, hello: Dictionary) -> void:
	_link = RoomLink.new()
	_link.room_updated.connect(_on_room)
	_link.message.connect(_on_message)
	_link.seat_presence.connect(_on_presence)
	_link.seat_left.connect(_on_seat_left)
	_link.link_changed.connect(func(online: bool) -> void: link_changed.emit(online))
	_link.ended.connect(_on_ended)
	_link.tv_updated.connect(_on_tv)
	_link.record_received.connect(_on_record)
	_link.open(url, hello)


func _on_record(record: String) -> void:
	if is_instance_valid(_desk) and is_official():
		_desk.take_record(record)


## Quem abriu a sala começa sem esperar a mesa encher.
func start_match() -> void:
	if can_start() and _link != null:
		_link.start()


func _on_room(info: Dictionary) -> void:
	if transport == Transport.RELAY and not info.get("reserved", false) and (info.get("authority") != true or (PlayerProfile.server_owned and info.get("ranked") != true)):
		_fail("NET_VERSION_MISMATCH")
		return
	var fresh := room.is_empty()
	room = info
	var listed: Array = info["players"] if info.get("players") is Array else []
	if state == State.CONNECTED:
		# A volta de uma queda no meio da partida. Quem saiu nesse meio-tempo
		# chega pela ordem das jogadas; daqui só interessa a presença.
		for i in mini(listed.size(), players.size()):
			players[i]["on"] = bool(listed[i].get("on", false))
		if tv_status != "off" and not tv_supported():
			_tv_close()
			tv_changed.emit()
		players_changed.emit()
		return
	var def := GameCatalog.net_game(str(info.get("game", "")))
	var seat: int = info["seat"]
	if def == null or seat < 1 or seat > listed.size() or listed.size() > def.net_max:
		_fail("NET_ERROR_JOIN")
		return
	if is_official():
		# A sala tem de ser a do bilhete: reservada, com o jogo e o lugar dele.
		if not bool(info.get("reserved", false)) or seat != int(official["seat"]) \
				or str(info["game"]) != str(official["game"]):
			_fail("NET_ERROR_JOIN")
			return
		_replay = int(info.get("got", 0)) if bool(info.get("started", false)) else 0
		_replay_until = Time.get_ticks_msec() + REPLAY_WAIT_MS
	game_id = str(info["game"])
	local_seat = seat
	host_seat = info["host"]
	players = listed
	for p in players:
		p["name"] = Wire.clean_name(str(p.get("name", "")))
	if str(info.get("code", "")) != "":
		room_code = str(info["code"])
	if bool(info.get("started", false)):
		_remember_room()
		_adopt_server_view(info.get("state", {}))
		server_revision = int(info.get("s", 0))
		_catch_up = int(info.get("through", 0))
		_pending = false
		_begin(info["seed"])
		return
	_set_state(State.HOSTING if is_host() else State.WAITING)
	if fresh:
		room_ready.emit(room_code)
	players_changed.emit()


func _begin(seed_value: int) -> void:
	round_number = maxi(1, int(room.get("r", 1)))
	round_seed = seed_value
	_inbox.clear()
	_table = null
	if _beacon != null:
		_beacon.close()
		_beacon = null
	_set_state(State.CONNECTED)
	players_changed.emit()
	match_started.emit(game_id)
	if SceneManager != null:
		SceneManager.goto_scene(GameCatalog.net_game(game_id).scene_path)


func _on_presence(seat: int, on: bool) -> void:
	if seat >= 1 and seat <= players.size():
		players[seat - 1]["on"] = on
		players_changed.emit()


func _on_ended(reason: String) -> void:
	if is_official() and not is_active() and is_instance_valid(_desk):
		# Antes do começo quem responde é a mesa oficial: pede outro bilhete,
		# entrega o registro de uma mesa encerrada ou diz o motivo.
		var desk := _desk
		leave()
		desk.refused(reason)
		return
	if is_active():
		var why: String = REASONS.get(reason, "NET_CONNECTION_LOST")
		if not _inbox.is_empty():
			# Atrás das jogadas que já chegaram: a que decide a partida pode ainda
			# estar esperando a animação da anterior.
			_inbox.append({"ended": why})
			return
		end_reason_key = why
		_table_over()
	elif transport == Transport.RELAY and reason in ["unavailable", "busy", "rate"]:
		_close_all()
		_set_state(State.ONLINE_UNAVAILABLE)
	else:
		_fail(REASONS.get(reason, "NET_ERROR_JOIN"))


## Sai da sala, seja qual for o estado. Os outros são avisados.
func leave() -> void:
	if state != State.OFFLINE and transport == Transport.RELAY and not is_official():
		_forget_room()
	_join_generation += 1
	var before := state
	_close_all()
	state = State.OFFLINE
	game_id = ""
	local_seat = 0
	host_seat = 1
	players = []
	room_code = ""
	round_number = 0
	round_seed = 0
	_again = false
	_replay = 0
	if not official.is_empty():
		official = {}
		if is_instance_valid(_desk):
			_desk.released()
	if before != State.OFFLINE:
		state_changed.emit(state)


func _close_all() -> void:
	_catch_up = 0
	server_view = {}
	server_revision = 0
	_pending = false
	_tv_reset()
	if _link != null:
		_part(_link.leave())
		_link = null
	if _hub != null:
		for ws in _hub.close():
			_part(ws)
		_hub = null
	if _beacon != null:
		_beacon.close()
		_beacon = null
	_inbox.clear()
	room = {}


func _part(ws: WebSocketPeer) -> void:
	if ws != null:
		_parting.append([ws, PARTING])


# ------------------------------------------------------------------- partida

## A cena da partida se apresenta: só depois disso as jogadas começam a sair
## da fila.
func attach(table: BaseGame) -> void:
	_table = table


func detach(table: BaseGame) -> void:
	if _table == table:
		_table = null


## Uma intenção por vez até a confirmação ou recusa da sala.
func awaiting_reply() -> bool:
	if _catch_up > 0 and _link != null:
		if not _link.received_through(_catch_up) or not _inbox.is_empty():
			return true
		_catch_up = 0
	return authoritative() and _pending


## Na internet só a sala escolhe os destinatários da resposta.
func send_move(payload: Dictionary, to: int = Wire.OTHERS) -> void:
	if not is_active():
		return
	if _link == null:
		sent_moves.append(payload.duplicate(true))
		return
	if authoritative():
		if not awaiting_reply():
			_pending = true
			_link.send({"r": round_number, "s": server_revision, "p": payload}, Wire.EVERYONE)
		return
	_link.send({"k": "m", "r": round_number, "p": payload}, to)


## Manda uma ação que este aparelho também só aplica quando ela voltar, na
## mesma ordem para todos. É o caminho dos jogos em que várias pessoas agem ao
## mesmo tempo.
func send_ordered(payload: Dictionary) -> void:
	if is_active() and _link == null:
		sent_moves.append(payload.duplicate(true))
		_inbox.append({"from": local_seat, "r": round_number, "p": payload.duplicate(true)})
		return
	send_move(payload, Wire.EVERYONE)


## Pede uma rodada nova. Quem abre é sempre o anfitrião: dois toques ao mesmo
## tempo em aparelhos diferentes viram uma rodada só.
func request_restart() -> void:
	# Partida de campeonato não tem revanche: cada partida da série é outra mesa.
	if not is_active() or is_official():
		return
	if authoritative():
		if server_view.get("won") is bool:
			send_move({"restart": true})
		return
	if is_host():
		var seed_value := maxi(1, randi())
		# Volta pela ordem da sala, também para cá: se alguém sai neste instante,
		# a saída cai do mesmo lado da rodada em todos os aparelhos.
		if _link != null:
			_link.send({"k": "round", "r": round_number + 1, "s": seed_value}, Wire.EVERYONE)
		else:
			_open_round(round_number + 1, seed_value)
	elif _link != null:
		# Se o anfitrião sair sem abrir, o pedido vale para quem o substituir,
		# que pode ser este aparelho.
		_again = true
		_link.send({"k": "again", "r": round_number}, host_seat)


func _open_round(number: int, seed_value: int) -> void:
	round_number = number
	round_seed = seed_value
	_again = false
	_tv_reset()
	restart_received.emit()


func _on_message(from: int, payload: Dictionary) -> void:
	if not is_active():
		return
	if authoritative():
		if from == Wire.ROOM:
			_inbox.append({"server": payload})
		return
	if is_official():
		if not is_instance_valid(_desk):
			return
		if not _desk.canonical(game_id, payload):
			# Rodada nova, revanche ou jogada fora da forma: nada disso existe
			# numa partida de campeonato, e nada disso chega ao tabuleiro.
			_desk.irregular(from)
			return
		if from == local_seat:
			_replay = maxi(0, _replay - 1)
	var number := int(payload.get("r", 0))
	match str(payload.get("k", "")):
		"m":
			var move: Variant = payload.get("p")
			if move is Dictionary:
				_inbox.append({"from": from, "r": number, "p": move})
		"round":
			# Na fila, como as jogadas: um aparelho atrasado termina de ver a
			# rodada anterior, e conta o resultado dela, antes de abrir a nova.
			_inbox.append({"from": from, "round": number, "seed": int(payload.get("s", 1))})
			# A autorização não espera a fila: a do outro aparelho já pode ser da
			# partida nova, e esta ainda é da antiga.
			if from == host_seat and number == round_number + 1:
				_tv_end()
		"again":
			# Pedido repetido ou de outra rodada não vale. O certo espera a
			# partida acabar também na mesa daqui (`_deliver`).
			_again = _again or (is_host() and number == round_number)


func _on_seat_left(seat: int, new_host: int) -> void:
	_inbox.append({"left": seat, "host": new_host})


func _deliver() -> void:
	if _again and is_host() and _inbox.is_empty() and is_instance_valid(_table) and _table.game_over:
		_again = false
		request_restart()
		return
	while not _inbox.is_empty() and is_active():
		if not is_instance_valid(_table) or _table.net_busy():
			return
		var item: Dictionary = _inbox.pop_front()
		if item.has("server"):
			_server_event(item.server)
		elif item.has("ended"):
			end_reason_key = item["ended"]
			_table_over()
		elif item.has("left"):
			_drop_player(item["left"], item["host"])
		elif item.has("round"):
			if item["from"] == host_seat and item["round"] == round_number + 1:
				_open_round(item["round"], item["seed"])
		elif item["r"] == round_number:
			move_sender = item["from"]
			move_received.emit(item["p"])
			move_sender = 0


func _adopt_server_view(view: Dictionary) -> void:
	server_view = view
	if view.get("won") is bool and transport == Transport.RELAY and not is_official():
		_forget_room()
	if view.get("won") is bool and WalletService.network != null:
		WalletService.network.refresh_profile(true)


func _server_event(event: Dictionary) -> void:
	if event.op == "denied":
		_pending = false
		_table.net_denied()
		return
	_adopt_server_view(event.state)
	server_revision = event.s
	if event.op == "round":
		_remember_room()
		_pending = false
		_open_round(event.r, 0)
		return
	if event.op == "departed":
		_table.net_departed(event.from)
		return
	move_sender = event.from
	if move_sender == local_seat:
		_pending = false
	move_received.emit(event.p)
	move_sender = 0


func _drop_player(seat: int, new_host: int) -> void:
	if not has_human(seat):
		return
	players[seat - 1]["gone"] = true
	players[seat - 1]["on"] = false
	var old_host := host_seat
	host_seat = new_host
	if _again and new_host != old_host and not is_host() and _link != null:
		_link.send({"k": "again", "r": round_number}, host_seat)
	if is_official() and is_instance_valid(_desk):
		# O aparelho não sai junto: a sala manda o registro assinado logo depois
		# deste aviso, e sair agora fecharia a ligação por onde ele vem.
		players_changed.emit()
		official_stop()
		_desk.gone(seat)
		return
	var def := GameCatalog.net_game(game_id)
	if def != null and (def.net_bots or (def.net_knockout and players.size() > 2)):
		players_changed.emit()
		player_left.emit(seat)
	else:
		_table_over()


## A mesa espera por este aparelho? É o que o aviso de demora pergunta.
func table_waits_for_me() -> bool:
	return is_active() and is_instance_valid(_table) and not _table.game_over and _table.net_waiting_me()


## Quem parou de jogar na própria vez devolve o lugar, e a mesa segue.
func leave_idle() -> void:
	end_reason_key = "NET_IDLE_LEFT"
	_table_over()


func _table_over() -> void:
	var names := players
	var seat := local_seat
	leave()
	# O aviso na mesa ainda precisa do nome de quem saiu.
	players = names
	local_seat = seat
	peer_left.emit()
	players = []
	local_seat = 0
	end_reason_key = ""


func _fail(reason_key: String) -> void:
	leave()
	failed.emit(reason_key)


func _set_state(next: int) -> void:
	if state != next:
		state = next
		state_changed.emit(state)


# ------------------------------------------------------------------------- TV

## A transmissão é da sala, por aceite de cada pessoa, e vale por uma partida.
## A sala entrega a concessão a quem publica; as posições viajam por outra
## ligação (`TVPublisher`), e nada do que acontece nela chega à mesa.

static func tv_base() -> String:
	var chosen := OS.get_environment("PLAYTABLE_TV_BASE")
	return (chosen if chosen != "" else TV_BASE).trim_suffix("/")


## Dá para oferecer a transmissão agora: partida em andamento, numa sala que
## sabe transmitir e num jogo com projeção pública.
func tv_supported() -> bool:
	return is_active() and _link != null and _link.tv_supported() and _tv_game() != ""


## O endereço para assistir, ou "" enquanto a transmissão não está no ar.
func tv_link() -> String:
	return "%s/tv/p/%s" % [tv_base(), _tv_id] if _tv_id != "" else ""


## A escolha da pessoa daqui, só para esta partida. `listed` permite também
## aparecer na lista pública.
func set_tv_consent(allow: bool, listed: bool = false) -> void:
	if not allow:
		_tv_end()
	elif tv_supported() and not _tv_over:
		_link.ask_tv(true, listed)
		tv_changed.emit()


## O jogo entrega aqui cada posição pública confirmada. Sem concessão ela só
## fica guardada, para a transmissão começar pela mesa de agora.
func publish_tv(public_state: Dictionary, finished: bool = false) -> void:
	if not is_active():
		return
	_tv_state = public_state.duplicate(true)
	_tv_over = finished
	if finished:
		_tv_deadline = Time.get_ticks_msec() + TV_LAST_MS
	if _tv != null:
		_tv.publish(_tv_state)


func _tv_game() -> String:
	var def := GameCatalog.net_game(game_id)
	return def.tv_game() if def != null else ""


func tv_lan() -> bool:
	return transport == Transport.LAN and is_active() and game_id == "quatro_em_linha"


func _on_tv(info: Dictionary) -> void:
	if transport == Transport.LAN:
		# A LAN nunca recebe credenciais ou um URL da internet, seja qual for o jogo.
		if info.get("scope") == "lan":
			tv_status = str(info.status) if info.get("status") in ["waiting", "live"] else "off"
			tv_changed.emit()
		return
	var id := str(info.get("id", ""))
	var secret := str(info.get("publisher", "")) if info.get("publisher") is String else ""
	var raw: Variant = info.get("generation")
	var generation := int(raw) if raw is float or raw is int else 0
	var live: bool = str(info.get("status", "")) == "live" and tv_supported() and _is_hex(id, 32) \
		and generation >= 1 and generation <= TVPublisher.MAX_NUMBER
	if not live or (_tv != null and not _tv.serves(id, generation, secret)):
		_tv_close()
	if live:
		tv_status = "live"
		_tv_id = id
		# A credencial só vem para quem publica.
		if _tv == null and _is_hex(secret, 64):
			_tv = TVPublisher.new(tv_base(), _tv_game(), id, generation, secret)
			if game_id != "quatro_em_linha" and not _tv_over:
				# A última amostra pode ser de uma concessão antiga. A de agora sai já.
				_tv_state = {}
				_tv_sample_at = 0
			if not _tv_state.is_empty():
				_tv.publish(_tv_state)
	elif str(info.get("status", "")) != "off":
		tv_status = "waiting"
	tv_changed.emit()


## Lê a mesa a cada intervalo e publica só quando a projeção muda, também com
## peça, bola ou carta em movimento: cada projetor esconde o que ainda não parou.
## Vale para qualquer cena que tenha passado por `attach()`. Quatro em Linha usa o
## callback de jogada confirmada, inclusive no modo LAN.
func _tv_sample() -> void:
	if _tv == null or _tv_over or game_id == "quatro_em_linha" or not is_instance_valid(_table):
		return
	var now := Time.get_ticks_msec()
	if now < _tv_sample_at:
		return
	_tv_sample_at = now + TVPublisher.INTERVAL_MS
	var view := TVNetworkView.project(game_id, _table)
	if view.is_empty():
		return
	if view.finished and _table.net_busy():
		# A regra já acabou e a mesa ainda não parou. O fim encerra a transmissão,
		# então ele espera a última posição.
		view.finished = false
	if _tv_state.get("view") != view:
		publish_tv({"view": view}, view.finished)


func _tv_step() -> void:
	_tv_sample()
	if _tv != null:
		_tv.poll()
	if not _tv_over or _link == null or not _link.tv_wanted():
		return
	var now := Time.get_ticks_msec()
	if _tv != null and _tv.drained():
		_tv_deadline = mini(_tv_deadline, now + TV_LINGER_MS)
	if tv_status != "live" or now >= _tv_deadline:
		_tv_end()


## Retira a autorização daqui e para de publicar na hora.
func _tv_end() -> void:
	var wanted := _link != null and _link.tv_wanted()
	if wanted:
		_link.ask_tv(false, false)
	if wanted or tv_status != "off":
		_tv_close()
		tv_changed.emit()


func _tv_close() -> void:
	if _tv != null:
		_part(_tv.stop())
		_tv = null
	_tv_id = ""
	tv_status = "off"


## Outra partida, ou nenhuma: nem a posição guardada serve mais.
func _tv_reset() -> void:
	_tv_end()
	_tv_state = {}
	_tv_sample_at = 0
	_tv_over = false


static func _is_hex(text: String, length: int) -> bool:
	if text.length() != length:
		return false
	for c in text:
		if not c in "0123456789abcdef":
			return false
	return true


# ---------------------------------------------------------------- para a suíte

## Põe o gerente em partida sem ligação nenhuma: `send_move()` guarda em
## `sent_moves`, e a suíte entrega jogadas remotas emitindo `move_received`.
func _test_activate(p_game_id: String, seat: int, seats: int = 2) -> void:
	leave()
	game_id = p_game_id
	local_seat = seat
	for i in seats:
		players.append({"name": "Teste" if i != seat - 1 else "Eu", "on": true, "gone": false})
	round_number = 1
	round_seed = 12345
	sent_moves.clear()
	_set_state(State.CONNECTED)


## Põe o gerente numa partida de campeonato sem ligação nenhuma, com a mesa
## oficial de verdade por cima. Devolve a mesa.
func _test_official(context: Dictionary, seat: int = 1) -> Node:
	_test_activate(str(context.get("game", "")), seat)
	official = context.duplicate(true)
	official["seat"] = seat
	room = {"reserved": true}
	_desk = load(CHAMPIONSHIP_TABLE).new()
	_desk.open(self, official)
	add_child(_desk, true)
	return _desk


## Entrega uma jogada como se viesse do lugar `from`, sem passar pela fila.
func _test_receive(payload: Dictionary, from: int) -> void:
	move_sender = from
	move_received.emit(payload)
	move_sender = 0
