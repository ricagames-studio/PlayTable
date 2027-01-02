extends SceneTree

## Uma partida de Quatro em Linha transmitida e a vista dos outros 27 jogos em
## rede: o aplicativo inteiro deste lado, com a sala e o serviço de TV de mentira
## do outro, em sockets de verdade.
##
##   cargo build --locked --manifest-path rust/rooms/Cargo.toml
##   godot --headless --path . -s tests/net/tv_consent.gd
## A visão inicial vem do servidor local via Python 3 com websockets.
##
## Grava perfil como uma partida comum: rode com um HOME temporário. Sai com 0
## quando tudo passa.

const Fake := preload("res://tests/net/tv_fake.gd")
const Wire := preload("res://core/net/RoomWire.gd")

const IDS: Array[String] = ["11111111111111111111111111111111", "22222222222222222222222222222222",
	"33333333333333333333333333333333"]
const SECRET := "cafe"

var _net: Node
var _table: Node
var _room := Fake.new()
var _service := Fake.new()
var _failures := 0

var _supported := true
var _room_seq := 0
var _room_got := 0
var _asks: Array[Dictionary] = []      # controles `tv` que a sala recebeu
var _logins: Array[String] = []
var _shown: Array[Dictionary] = []     # posições que o serviço recebeu
var _changes := 0
var _initial: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Engine.max_fps = 60
	_net = root.get_node("NetworkManager")
	var catalog: GDScript = load("res://core/configs/GameCatalog.gd")
	var args := PackedStringArray(["-B", ProjectSettings.globalize_path("res://tests/spectator/room_views.py"), str(Wire.PROTOCOL)])
	for game: Resource in catalog.get_net_games():
		args.append(catalog.game_id_of(game))
	var output: Array = []
	var python := OS.get_environment("PYTHON")
	if python.is_empty():
		python = "python3"
	var status := OS.execute(python, args, output, true)
	if status != 0 or output.is_empty():
		printerr("Falha ao obter as posições do servidor local (%d) %s" % [status, str(output).right(500)])
		quit(1)
		return
	_initial = Wire.numbers(Wire.parse(output[0]))
	_check(_initial.size() == 28, "a sala forneceu o estado inicial de cada mesa")
	_net.tv_changed.connect(func() -> void: _changes += 1)
	_check(_room.open(48780) and _service.open(48820), "servidores de teste abertos")
	_room.text.connect(_on_room_text)
	_room.binary.connect(_on_room_binary)
	_service.text.connect(_on_service_text)
	OS.set_environment("PLAYTABLE_API", "http://127.0.0.1:%d/api/v2" % _room.port)
	OS.set_environment("PLAYTABLE_TV_BASE", "http://127.0.0.1:%d" % _service.port)

	if await _check_old_room() and await _check_match():
		await _check_rematch()
		await _leave()
		await _check_views()
	_net.leave()
	for i in 30:
		_pump()
		await process_frame
	_room.close()
	_service.close()
	# Assim como em tests/gdscript/release_audio.gd, libere os efeitos antes de sair.
	for player in root.get_node("AudioManager").sfx_players:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	await create_timer(0.25).timeout
	print("TV consent: ", "ok" if _failures == 0 else "%d falha(s)" % _failures)
	quit(0 if _failures == 0 else 1)


## Sala que não anuncia a capacidade nunca vê o controle novo.
func _check_old_room() -> bool:
	_supported = false
	_check(not _net.tv_supported(), "fora da sala não há TV")
	if not await _enter():
		return false
	_check(not _net.tv_supported(), "a sala antiga não transmite")
	_net.set_tv_consent(true, true)
	_net.set_tv_consent(false)
	await _wait(200)
	_check(_asks.is_empty(), "e não recebe o controle")
	_net.leave()
	await _until(func() -> bool: return _room.peers.is_empty(), "saída da sala antiga")
	_supported = true
	return true


func _check_match() -> bool:
	if not await _enter():
		return false
	_check(_net.tv_supported(), "a sala transmite")
	_net.set_tv_consent(false)
	await _play(0)
	await _wait(200)
	_check(_asks.is_empty() and _logins.is_empty(), "desligada até alguém pedir")
	_check(_net.tv_link() == "", "sem link")

	_net.set_tv_consent(true)
	await _until(func() -> bool: return _asks.size() == 1, "aceite na sala")
	_check(_asks == [{"op": "tv", "allow": true, "listed": false}], "aceite sem listar: %s" % str(_asks))
	_tell({"status": "waiting"})
	await _until(func() -> bool: return _net.tv_status == "waiting", "à espera do outro")
	_check(_net.tv_link() == "" and _logins.is_empty(), "nada sai sem unanimidade")

	# Entra no meio: a primeira posição já é a mesa com uma ficha.
	_grant(0)
	await _until(func() -> bool: return _shown.size() == 1, "primeira posição")
	_check(_logins == [SECRET.repeat(16)], "credencial da concessão")
	_check(_net.tv_link() == "http://127.0.0.1:%d/tv/p/%s" % [_service.port, IDS[0]], "link: " + _net.tv_link())
	_same_table(1, 1)
	_grant(0)   # renovação da mesma concessão

	await _hear(1)
	await _until(func() -> bool: return _shown.size() == 2, "jogada remota publicada")
	_same_table(1, 2)
	# Clique durante a vez do outro ou jogada ilegal não publica nada.
	await _play(0)
	await _until(func() -> bool: return _shown.size() == 3, "jogada local publicada")
	_table._on_col_pressed(0)
	await _wait(300)
	_check(_shown.size() == 3 and _logins.size() == 1, "tentativa recusada e renovação não publicam")

	# O serviço cai no meio, e a partida não percebe.
	_service.drop()
	await _hear(1)
	await _until(func() -> bool: return _last_seq() == 4, "a TV volta sozinha")
	_same_table(1, 4)

	# Retirar corta na hora; um "live" atrasado não reabre.
	_net.set_tv_consent(false)
	_check(_net.tv_link() == "" and _net.tv_status == "off", "retirada imediata")
	_grant(0)
	await _until(func() -> bool: return _asks.size() == 2 and _service.peers.is_empty(), "sala e serviço avisados")
	_check(_asks[-1] == {"op": "tv", "allow": false, "listed": false}, "retirada")
	await _wait(200)
	_check(_net.tv_link() == "", "a concessão velha não volta")
	_tell({"status": "off"})
	_check(_net.is_active() and not _table.game_over, "a sala continua")

	# Novo aceite, outra geração: começa de novo em 1, já com a mesa atual.
	_shown.clear()
	_net.set_tv_consent(true, true)
	await _until(func() -> bool: return _asks.size() == 3, "segundo aceite")
	_check(_asks[-1]["listed"] == true, "agora listada")
	_grant(1)
	await _until(func() -> bool: return _shown.size() == 1, "base nova")
	_same_table(2, 1)

	await _play(0)
	await _hear(1)
	await _play(0)   # quatro vermelhas na coluna 0
	await _until(func() -> bool: return _last_seq() == 4, "posição final")
	_same_table(2, 4)
	_check(_shown[-1]["result"] == "red" and int(_shown[-1]["turn"]) == 0, "vitória vermelha")
	_net.set_tv_consent(true)
	await _until(func() -> bool: return _asks.size() == 4, "retirada no fim")
	_check(_asks[-1]["allow"] == false and _net.tv_link() == "", "a transmissão acaba com a partida")
	await _until(func() -> bool: return _table.game_over, "fim na mesa")
	return true


## Revanche: nada da mesa nova sai sem outro aceite.
func _check_rematch() -> void:
	var before := _shown.size()
	_table.restart_game()
	await _until(func() -> bool: return _net.round_number == 2 and not _table.game_over, "revanche")
	await _hear(3)   # as cores trocam de dono: agora o outro abre
	await _wait(300)
	_check(_shown.size() == before and _asks.size() == 4, "a revanche nasce sem transmissão")

	_shown.clear()
	_net.set_tv_consent(true)
	await _until(func() -> bool: return _asks.size() == 5, "aceite da revanche")
	_grant(2)
	await _until(func() -> bool: return _shown.size() == 1, "mesa da revanche")
	_same_table(3, 1)
	_check(_net.tv_link().ends_with(IDS[2]), "outro link")

	# A sala só aceita revanche depois do fim. Pedir antes mantém a mesa.
	_net.request_restart()
	await _wait(300)
	_check(_net.round_number == 2 and _asks.size() == 5, "não reinicia antes do resultado")
	for i in 3:
		await _play(0)
		await _hear(3)
	await _until(func() -> bool: return _table.game_over and _asks.size() == 6, "fim da revanche")
	var last := _shown.size()
	_net.request_restart()
	await _until(func() -> bool: return _net.round_number == 3 and _asks.size() == 6, "terceira rodada")
	_check(_asks[-1]["allow"] == false and _net.tv_link() == "", "retirada na revanche")
	await _wait(300)
	_check(_shown.size() == last, "a mesa nova não vaza no link antigo")
	_check(_changes > 0, "a tela foi avisada")


# ------------------------------------------------------------- os outros jogos

## Cada jogo em rede do catálogo, na cena de verdade: abre a sala, aceita,
## publica a vista e para ao sair.
func _check_views() -> void:
	# Por `load()`: este script compila antes dos autoloads.
	var catalog: GDScript = load("res://core/configs/GameCatalog.gd")
	var views: GDScript = load("res://core/spectator/TVNetworkView.gd")
	var ids: Array = catalog.get_net_games().map(func(def: Resource) -> String: return catalog.game_id_of(def))
	_check(ids.size() == 28, "28 jogos em rede: %d" % ids.size())
	for id: String in ids:
		_check(catalog.net_game(id).tv_game() == "playtable/" + id, "%s: nome na TV" % id)
		if id != "quatro_em_linha":
			await _check_view(id, views)
	var outside: GDScript = load("res://core/configs/GameDefinition.gd")
	_check(outside.TV_GAMES.size() == ids.size(), "nenhum jogo a mais na TV")
	_check(catalog.find_by_id("hanoi").tv_game() == "", "jogo sem rede fica fora")


func _check_view(id: String, views: GDScript) -> void:
	_asks.clear()
	_shown.clear()
	if not await _enter(id):
		return _check(false, id + ": a sala não abriu")
	_check(_net.tv_supported(), id + ": a sala transmite")
	_check(views.project("hanoi", _table) == {} and views.project("", _table) == {}, id + ": id fora da lista")
	_check(views.project("damas" if id != "damas" else "nim", _table) == {}, id + ": cena de outro jogo")
	await _wait(150)
	_check(_shown.is_empty(), id + ": nada sai antes do aceite")

	_net.set_tv_consent(true)
	await _until(func() -> bool: return _asks.size() == 1, id + ": aceite na sala")
	_grant(0)
	if await _until(func() -> bool: return not _shown.is_empty(), id + ": primeira vista"):
		_check_envelope(id)
		if id == "sinuca":
			await _check_pool_moving()
		elif id == "damas":
			_check_lan_credentials()
	await _leave()
	var before := _shown.size()
	await _wait(250)
	_check(_shown.size() == before and _net.tv_link() == "", id + ": nada sai depois da sala")


func _check_envelope(id: String) -> void:
	var info := _shown[-1]
	var keys := info.keys()
	keys.sort()
	_check(keys == ["game", "generation", "seq", "v", "view"], "%s: campos %s" % [id, keys])
	_check(info["game"] == "playtable/" + id and int(info["v"]) == 1, id + ": cabeçalho")
	var view: Dictionary = info.get("view", {})
	var inside := view.keys()
	inside.sort()
	_check(inside == ["cells", "cols", "family", "finished", "rows", "scores", "turn"], "%s: vista %s" % [id, inside])
	_check(view["cells"].size() == int(view["rows"]) * int(view["cols"]), id + ": casas")
	if id == "poker":
		_check(view["scores"].all(func(chips: float) -> bool: return chips == 0.0), "poker: sem fichas")


## A tacada aparece enquanto as bolas correm, e não só no repouso.
func _check_pool_moving() -> void:
	var before := _shown.size()
	_check(_table._strike(_table.shot_command()), "sinuca: tacada aceita")
	await _until(func() -> bool: return not _table.net_busy(), "sinuca: repouso")
	_check(_shown.size() - before >= 3, "sinuca: %d vistas com as bolas em movimento" % (_shown.size() - before))


## Uma sala da rede local não tem como mandar este aparelho publicar na internet.
func _check_lan_credentials() -> void:
	_net._tv_close()
	_net.transport = 0
	_net._on_tv({"status": "live", "id": IDS[1], "generation": 2, "publisher": SECRET.repeat(16)})
	_check(_net._tv == null and _net.tv_link() == "", "a rede local não entrega credencial")
	_net.transport = 1


func _leave() -> void:
	_net.leave()
	await _until(func() -> bool: return _room.peers.is_empty() and _service.peers.is_empty(), "saída da sala")


# ------------------------------------------------------------------ a partida

func _enter(id: String = "quatro_em_linha") -> bool:
	_room_seq = 0
	_room_got = 0
	# Uma troca de cena pedida durante outra seria ignorada.
	var scenes := root.get_node("SceneManager")
	await _until(func() -> bool: return not scenes.is_navigating(), "troca de cena")
	_net.connect_online(id)
	return await _until(func() -> bool:
		_table = _net._table
		return _net.is_active() and is_instance_valid(_table), "partida aberta")


## Joga daqui, pelo mesmo caminho do toque.
func _play(col: int) -> void:
	await _until(func() -> bool: return _table._my_side() != 0, "minha vez")
	_table._on_col_pressed(col)


## O outro aparelho joga.
func _hear(col: int) -> void:
	await _until(func() -> bool: return not _table.is_animating \
		and _table._lado_da_vez() == _net.remote_side(), "vez do outro")
	var pieces: int = _table._pecas_no_tabuleiro()
	_move(2, {"col": col})
	await _until(func() -> bool: return _table._pecas_no_tabuleiro() == pieces + 1, "jogada do outro")


## O último envio repete a mesa daqui, e não traz mais nada.
func _same_table(generation: int, number: int) -> void:
	if _shown.is_empty():
		return _check(false, "nenhuma posição publicada")
	var info := _shown[-1]
	var keys := info.keys()
	keys.sort()
	_check(keys == ["board", "game", "generation", "result", "seq", "turn", "v"], "campos: %s" % str(keys))
	_check(int(info["v"]) == 1 and info["game"] == "playtable/quatro_em_linha", "cabeçalho")
	_check(int(info["generation"]) == generation and int(info["seq"]) == number,
		"geração %s, seq %s" % [info["generation"], info["seq"]])
	var board: Array = info["board"]
	var equal: bool = board.size() == _table.board.cells.size()
	for i in mini(board.size(), _table.board.cells.size()):
		equal = equal and int(board[i]) == int(_table.board.cells[i])
	_check(equal, "a grade é a da mesa")


# ----------------------------------------------------------------- servidores

func _on_room_text(peer: WebSocketPeer, info: Dictionary) -> void:
	match str(info.get("op", "")):
		"create":
			var view := {"op": "room", "code": "TESTE", "game": info["game"], "cap": 2, "min": 2,
				"public": false, "started": true, "authority": true, "state": _initial[info.game],
				"seat": 1, "token": "a".repeat(32), "got": 0, "host": 1,
				"players": [{"name": "Eu", "on": true, "gone": false}, {"name": "Outro", "on": true, "gone": false}]}
			if _supported:
				view["tv_supported"] = true
			peer.send_text(JSON.stringify(view))
		"tv":
			_asks.append(info)
		"leave":
			peer.close()


## A sala confirma a intenção no protocolo de partidas online.
func _on_room_binary(_peer: WebSocketPeer, packet: PackedByteArray) -> void:
	_room_got += 1
	_check(packet.decode_u32(1) == _room_got, "quadros em ordem")
	_check(packet[0] == Wire.EVERYONE, "destinatário da intenção")
	var action: Dictionary = Wire.numbers(Wire.parse(packet.slice(Wire.HEADER).get_string_from_utf8()))
	_check(action.r == _net.round_number and action.s == _net.server_revision, "rodada e revisão da intenção")
	_move(1, action.p)


func _move(seat: int, payload: Dictionary) -> void:
	var restart: bool = payload.get("restart", false)
	var revision: int = 0 if restart else _net.server_revision + 1
	var state := {"turn": revision % 2, "won": null}
	if revision == 7:
		state.won = seat == 1
	var event := {"op": "round" if restart else "play", "from": seat, "p": payload,
		"r": _net.round_number + int(restart), "s": revision, "state": state}
	_deliver(Wire.ROOM, JSON.stringify(event).to_utf8_buffer())


func _deliver(from: int, body: PackedByteArray) -> void:
	_room_seq += 1
	for peer in _room.peers:
		peer.send(Wire.frame(from, _room_seq, body))


func _tell(info: Dictionary) -> void:
	for peer in _room.peers:
		peer.send_text(JSON.stringify(info.merged({"op": "tv"})))


func _grant(index: int) -> void:
	_tell({"status": "live", "id": IDS[index], "generation": index + 1, "publisher": SECRET.repeat(16)})


func _on_service_text(peer: WebSocketPeer, info: Dictionary) -> void:
	if info.has("publisher"):
		_logins.append(str(info["publisher"]))
		return
	# Repetição depois de uma queda é confirmada, mas não conta de novo.
	if _shown.is_empty() or int(info["seq"]) > _last_seq():
		_shown.append(info)
	peer.send_text(JSON.stringify({"ack": int(info["seq"])}))


func _last_seq() -> int:
	return int(_shown[-1]["seq"]) if not _shown.is_empty() else 0


# ----------------------------------------------------------------- auxiliares

func _pump() -> void:
	_room.poll()
	_service.poll()


func _check(passed: bool, what: String) -> void:
	if not passed:
		_failures += 1
		printerr("FALHOU: ", what)


func _wait(ms: int) -> void:
	var limit := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < limit:
		_pump()
		await process_frame


func _until(ready: Callable, what: String) -> bool:
	var limit := Time.get_ticks_msec() + 20_000
	while not ready.call():
		if Time.get_ticks_msec() > limit:
			_check(false, "tempo esgotado: " + what)
			return false
		_pump()
		await process_frame
	return true
