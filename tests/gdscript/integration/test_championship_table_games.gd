extends GutTest

## A mesa oficial de campeonato nas cenas de verdade: Quatro em Linha e Jogo da
## Velha refazem a posição de quem reabriu o aplicativo, não oferecem revanche,
## perguntam antes do abandono e voltam à tela do campeonato. A tela do
## campeonato entra na mesa e espera o adversário.

const VelhaScene := preload("res://games/jogo_da_velha/TicTacToeGame.tscn")
const QuatroScene := preload("res://games/quatro_em_linha/ConnectFourGame.tscn")
const SCREEN_SCENE := "res://core/telas/ChampionshipScreen.tscn"
const SCREEN := preload("res://core/telas/ChampionshipScreen.gd")
const SERVICE := preload("res://core/services/ChampionshipService.gd")
const REHEARSAL := preload("res://core/telas/ChampionshipRehearsal.gd")
const BASE := "http://127.0.0.1:9/api/v1/championships"
const MENU := "res://core/telas/MenuTabuleiro.tscn"
const TABLE := "01jpartida0000000000000001-1"
const NOW := 1900000000

var _ms := 0
var _calls: Array = []
var _status := "proposed"
## `[cena, rota]` de cada troca de cena pedida.
var _destinations: Array = []
var _results: Array = []
var _locale := ""


## O gerente de rede visto pela tela do campeonato, sem sala nenhuma.
class FakeNet extends Node:
	signal state_changed(state: int)
	signal players_changed
	signal failed(reason_key: String)
	signal official_changed(notice_key: String)

	var official: Dictionary = {}
	var tickets: Array = []
	var leaves := 0

	func connect_ticket(context: Dictionary, ticket: String) -> void:
		tickets.append([context, ticket])
		official = context.duplicate(true)
		state_changed.emit(2)

	func leave() -> void:
		leaves += 1
		official = {}
		state_changed.emit(0)


func before_each() -> void:
	_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("pt_BR")
	OS.set_environment("PLAYTABLE_CHAMPIONSHIPS", "1")
	# Nenhuma chamada perdida pode chegar a um servidor de verdade.
	OS.set_environment("PLAYTABLE_CHAMPIONSHIPS_API", BASE)
	SceneManager.scene_swapper = func(scene: Node) -> void:
		_destinations.append([scene.scene_file_path, scene.get("route")])
		scene.free()
	_ms = 0
	_calls = []
	_status = "proposed"
	_destinations = []
	_results = []
	SCREEN.table = {}
	SCREEN.resume = []
	SERVICE.pending_record = {}
	GameEventBus.match_completed.connect(_on_result)


func after_each() -> void:
	GameEventBus.match_completed.disconnect(_on_result)
	NetworkManager.leave()
	for child in NetworkManager.get_children():
		if child.has_method("take_record"):
			child.free()
	SceneManager.scene_swapper = Callable()
	OS.set_environment("PLAYTABLE_CHAMPIONSHIPS", "")
	OS.set_environment("PLAYTABLE_CHAMPIONSHIPS_API", "")
	SCREEN.table = {}
	SCREEN.resume = []
	SERVICE.pending_record = {}
	TranslationServer.set_locale(_locale)


func _on_result(game: String, result: Dictionary) -> void:
	_results.append([game, result])


func _answer(method: int, url: String, _headers: PackedStringArray, body: String) -> Array:
	_calls.append({"method": method, "url": url.trim_prefix(BASE), "body": body})
	return [200, JSON.stringify({"status": "success", "server_time": NOW,
		"data": {"record": {"game_status": _status}, "match": {}}})]


## Põe o gerente numa partida oficial, com a mesa oficial de verdade.
func _official(game: String, seat := 1) -> Node:
	var desk: Node = NetworkManager._test_official({"slug": "copa", "division": "d1", "match_id": "m1",
		"game_id": "g1", "game": game, "table": TABLE}, seat)
	desk.service.transport = _answer
	desk.service.bearer_override = "t"
	desk.ticks = func() -> int: return _ms
	return desk


func _scene(packed: PackedScene) -> Node:
	var game: Node = add_child_autofree(packed.instantiate())
	await wait_process_frames(3)
	return game


## Uma jogada que chega da sala, pelo caminho de toda jogada.
func _arrives(seat: int, key: String, value: int) -> void:
	NetworkManager._on_message(seat, {"k": "m", "r": 1, "p": {key: value}})


func _settled(game: Node) -> void:
	assert_true(await wait_until(func() -> bool:
		return NetworkManager._inbox.is_empty() and not game.net_busy(), 15.0), "a mesa assentou")
	await wait_process_frames(2)


func _tap(button: Node) -> void:
	assert_not_null(button)
	if button != null:
		button.emit_signal("tapped" if button.has_signal("tapped") else "pressed")


func _sealed(body: Dictionary) -> String:
	var text := Marshalls.utf8_to_base64(JSON.stringify(body))
	return text.replace("+", "-").replace("/", "_").trim_suffix("=").trim_suffix("=") + ".selo"


# ---------------------------------------------------------------- Jogo da Velha

func test_velha_refaz_a_posicao_de_quem_reabriu_o_aplicativo() -> void:
	_official("jogo_da_velha", 1)
	var game := await _scene(VelhaScene)
	assert_true(game.em_rede)
	# A sala devolve a partida inteira, com as jogadas deste lugar no meio.
	_arrives(1, "idx", 4)
	_arrives(2, "idx", 0)
	_arrives(1, "idx", 8)
	await _settled(game)
	assert_eq([game.board.cells[4], game.board.cells[0], game.board.cells[8]], [1, 2, 1])
	assert_eq(NetworkManager.sent_moves, [], "refazer a posição não manda nada")
	game._on_cell_pressed(2)
	assert_eq(game.board.cells[2], 0, "a vez é do adversário")
	_arrives(2, "idx", 2)
	await _settled(game)
	game._on_cell_pressed(6)
	assert_eq(game.board.cells[6], 1, "posição refeita, a partida segue")
	assert_eq(NetworkManager.sent_moves, [{"idx": 6}])


func test_velha_no_lugar_2_refaz_as_proprias_jogadas_como_o() -> void:
	_official("jogo_da_velha", 2)
	var game := await _scene(VelhaScene)
	_arrives(1, "idx", 4)
	_arrives(2, "idx", 0)
	await _settled(game)
	assert_eq([game.board.cells[4], game.board.cells[0]], [1, 2])
	# Fora da vez de quem mandou, a jogada não entra.
	_arrives(2, "idx", 1)
	await _settled(game)
	assert_eq(game.board.cells[1], 0)


func test_velha_o_toque_espera_a_posicao_ficar_pronta() -> void:
	_official("jogo_da_velha", 1)
	var game := await _scene(VelhaScene)
	NetworkManager._replay = 1
	NetworkManager._replay_until = Time.get_ticks_msec() + 60000
	game._on_cell_pressed(4)
	assert_eq([game.board.cells[4], NetworkManager.sent_moves], [0, []], "a jogada daqui ainda vai voltar da sala")
	_arrives(1, "idx", 4)
	await _settled(game)
	assert_eq(game.board.cells[4], 1)
	assert_false(NetworkManager.catching_up())


func test_velha_em_sala_comum_so_aceita_jogada_do_outro_lado() -> void:
	NetworkManager._test_activate("jogo_da_velha", 1)
	var game := await _scene(VelhaScene)
	NetworkManager._on_message(1, {"k": "m", "r": 1, "p": {"idx": 4}})
	await _settled(game)
	assert_eq(game.board.cells[4], 0, "fora de campeonato a sala nunca devolve a jogada daqui")
	game._on_cell_pressed(4)
	NetworkManager._on_message(2, {"k": "m", "r": 1, "p": {"idx": 0}})
	await _settled(game)
	assert_eq([game.board.cells[4], game.board.cells[0]], [1, 2])


func test_velha_resultado_oficial_sem_revanche_e_volta_ao_campeonato() -> void:
	var desk := _official("jogo_da_velha", 1)
	var game := await _scene(VelhaScene)
	# X: 0, 1, 2 fecha a linha de cima; O: 3, 4.
	for step: Array in [[0, -1], [-1, 3], [1, -1], [-1, 4], [2, -1]]:
		if step[0] >= 0:
			game._on_cell_pressed(step[0])
		else:
			_arrives(2, "idx", step[1])
		await _settled(game)
	assert_true(game.game_over)
	assert_eq(_results.size(), 1)
	assert_eq([_results[0][0], _results[0][1]["win"], _results[0][1]["mode"], _results[0][1]["official"]],
		["jogo_da_velha", true, "online", true])
	for sent: Dictionary in NetworkManager.sent_moves:
		assert_true(desk.canonical("jogo_da_velha", {"k": "m", "r": 1, "p": sent}), str(sent))
	assert_eq(desk.ending, "finished")
	assert_true(await wait_until(func() -> bool: return game.result_panel.is_showing(), 5.0))
	await wait_process_frames(3)
	assert_false(game.btn_restart.visible, "sem jogar de novo")
	assert_false((game.result_panel.find_child("BtnPrimario", true, false) as Control).visible)
	var menu := game.result_panel.find_child("BtnMenu", true, false) as Button
	assert_eq(menu.text, "Voltar ao campeonato")
	game.restart_game()
	await wait_process_frames(2)
	assert_true(game.game_over, "e a partida não recomeça por nenhum caminho")
	assert_eq(game.board.cells[0], 1)
	_tap(menu)
	await wait_process_frames(3)
	assert_eq(_destinations, [], "a saída dá um tempo ao registro do fim, que vem pela sala")
	_ms += desk.EXIT_WAIT_MS
	assert_true(await wait_until(func() -> bool: return _destinations.size() == 1, 10.0))
	assert_eq(_destinations[0][0], SCREEN_SCENE, "a saída leva ao campeonato, não ao menu de tabuleiro")
	var route: Array = _destinations[0][1]
	assert_eq([route.back()["view"], route.back()["slug"], route.back()["division"]], ["match", "copa", "d1"])
	assert_eq(SCREEN.table.get("match_id"), "m1", "e a tela sabe de que confronto a pessoa voltou")


func test_velha_sair_no_meio_pergunta_antes_porque_e_abandono() -> void:
	_official("jogo_da_velha", 1)
	var game := await _scene(VelhaScene)
	game._on_cell_pressed(4)
	game.go_back_to_menu()
	await wait_process_frames(3)
	assert_not_null(game.find_child("SairDaMesa", true, false), "a pergunta aparece")
	assert_eq((game.find_child("TextoSairDaMesa", true, false) as Label).text, "Sair agora conta como abandono.")
	assert_true(NetworkManager.is_active(), "e a partida continua")
	assert_eq(_destinations, [])
	# O Voltar do aparelho com a pergunta aberta desiste de sair.
	assert_true(game.voltar_do_aparelho())
	await wait_process_frames(3)
	assert_null(game.find_child("SairDaMesa", true, false))
	assert_true(NetworkManager.is_active())
	assert_true(game.voltar_do_aparelho())
	await wait_process_frames(3)
	_tap(game.find_child("BtnSairDaMesa", true, false))
	assert_true(await wait_until(func() -> bool: return _destinations.size() == 1, 10.0))
	assert_eq(_destinations[0][0], SCREEN_SCENE)
	assert_eq(NetworkManager.state, NetworkManager.State.OFFLINE)
	assert_eq(_results, [], "abandono não publica resultado")


func test_velha_abandono_do_adversario_nao_tira_o_aparelho_da_sala() -> void:
	var desk := _official("jogo_da_velha", 1)
	var game := await _scene(VelhaScene)
	NetworkManager._on_seat_left(2, 1)
	await wait_process_frames(4)
	assert_true(game.game_over, "a partida para")
	assert_true(NetworkManager.is_active(), "mas o aparelho fica: o registro vem pela sala")
	assert_eq(desk.ending, "gone")
	assert_true(game.result_panel.is_showing())
	assert_false((game.result_panel.find_child("BtnPrimario", true, false) as Control).visible,
		"sem oferta de jogar contra a máquina")
	var proof := _sealed({"k": "record", "table": TABLE, "started": NOW, "issued": NOW + 50, "frames": [],
		"events": [["gone", 2, NOW + 40]]})
	desk.take_record(proof)
	assert_true(await wait_until(func() -> bool: return desk.delivery == "sent", 5.0))
	assert_eq(JSON.parse_string(_calls[0]["body"]), {"record": proof})
	# Sair agora não é abandono: não há pergunta.
	game.go_back_to_menu()
	assert_true(await wait_until(func() -> bool: return _destinations.size() == 1, 10.0))
	assert_eq(_destinations[0][0], SCREEN_SCENE)


func test_sala_comum_continua_saindo_para_o_menu_e_publicando_sem_marca() -> void:
	NetworkManager._test_activate("jogo_da_velha", 1)
	var game := await _scene(VelhaScene)
	for step: Array in [[0, -1], [-1, 3], [1, -1], [-1, 4], [2, -1]]:
		if step[0] >= 0:
			game._on_cell_pressed(step[0])
		else:
			NetworkManager._on_message(2, {"k": "m", "r": 1, "p": {"idx": step[1]}})
		await _settled(game)
	assert_eq(_results.size(), 1)
	assert_false(_results[0][1].has("official"), "partida comum não leva a marca de campeonato")
	assert_true(await wait_until(func() -> bool: return game.result_panel.is_showing(), 5.0))
	await wait_process_frames(3)
	assert_true((game.result_panel.find_child("BtnPrimario", true, false) as Control).visible, "a revanche continua lá")
	game.go_back_to_menu()
	assert_true(await wait_until(func() -> bool: return _destinations.size() == 1, 10.0))
	assert_eq(_destinations[0][0], MENU)
	assert_null(game.find_child("SairDaMesa", true, false), "sem pergunta fora de campeonato")


# -------------------------------------------------------------- Quatro em Linha

func test_quatro_refaz_a_posicao_de_quem_reabriu_o_aplicativo() -> void:
	_official("quatro_em_linha", 1)
	var game := await _scene(QuatroScene)
	assert_true(game.em_rede)
	_arrives(1, "col", 3)
	_arrives(2, "col", 0)
	_arrives(1, "col", 3)
	assert_true(NetworkManager.catching_up(), "com jogadas na fila a posição ainda não está pronta")
	game._on_col_pressed(5)
	await _settled(game)
	var bottom := ConnectFourRules.ROWS - 1
	assert_eq([int(game.board.get_cell(bottom, 3)), int(game.board.get_cell(bottom, 0)), int(game.board.get_cell(bottom - 1, 3))],
		[1, 2, 1], "as três jogadas, cada uma com a cor de quem jogou")
	assert_eq(int(game.board.get_cell(bottom, 5)), 0, "o toque no meio da reconstrução não virou jogada")
	assert_eq(NetworkManager.sent_moves, [])
	_arrives(2, "col", 1)
	await _settled(game)
	game._on_col_pressed(3)
	await _settled(game)
	assert_eq(int(game.board.get_cell(bottom - 2, 3)), 1, "posição refeita, a partida segue")
	assert_eq(NetworkManager.sent_moves, [{"col": 3}])


func test_quatro_em_sala_comum_so_aceita_jogada_do_outro_lado() -> void:
	NetworkManager._test_activate("quatro_em_linha", 1)
	var game := await _scene(QuatroScene)
	NetworkManager._on_message(1, {"k": "m", "r": 1, "p": {"col": 3}})
	await _settled(game)
	assert_eq(int(game.board.get_cell(ConnectFourRules.ROWS - 1, 3)), 0)
	assert_true(game.get_node("WinModal/Panel/Box/BtnPlayAgain").visible, "e a revanche continua no cartão")


func test_quatro_resultado_oficial_sem_revanche() -> void:
	var desk := _official("quatro_em_linha", 1)
	var game := await _scene(QuatroScene)
	assert_false(game.get_node("WinModal/Panel/Box/BtnPlayAgain").visible)
	for turn in 4:
		game._on_col_pressed(3)
		await _settled(game)
		if turn < 3:
			_arrives(2, "col", 0)
			await _settled(game)
	assert_true(game.game_over, "quatro na coluna 3")
	assert_eq([_results[0][1]["win"], _results[0][1]["official"], int(_results[0][1]["winner"])], [true, true, 1])
	assert_eq(NetworkManager.sent_moves.size(), 4)
	for sent: Dictionary in NetworkManager.sent_moves:
		assert_true(desk.canonical("quatro_em_linha", {"k": "m", "r": 1, "p": sent}), str(sent))
	assert_eq(desk.ending, "finished")
	game.restart_game()
	await wait_process_frames(3)
	assert_true(game.game_over)
	assert_eq(int(game.board.get_cell(ConnectFourRules.ROWS - 1, 3)), 1, "a mesa não foi limpa")
	await wait_process_frames(3)
	var strip := game.find_child("Faixa", true, false) as Control
	assert_true(strip.visible)
	var button := strip.find_child("BtnDaFaixa", true, false) as Button
	assert_eq(button.text, "Voltar ao campeonato")
	_tap(button)
	_ms += desk.EXIT_WAIT_MS
	assert_true(await wait_until(func() -> bool: return _destinations.size() == 1, 10.0))
	assert_eq(_destinations[0][0], SCREEN_SCENE)


func test_quatro_pedir_vitoria_por_tempo_nao_sai_da_mesa() -> void:
	var desk := _official("quatro_em_linha", 2)
	var game := await _scene(QuatroScene)
	# O lugar 1 abre e não joga.
	await wait_process_frames(2)
	_ms += 242000
	await wait_process_frames(2)
	var strip := game.find_child("Faixa", true, false) as Control
	assert_false(strip.visible, "antes do limite a faixa não aparece")
	_ms += 1000
	await wait_process_frames(2)
	assert_true(strip.visible)
	assert_eq((strip.find_child("TextoDaFaixa", true, false) as Label).text, "Teste está há 4 min sem jogar.")
	var button := strip.find_child("BtnDaFaixa", true, false) as Button
	assert_eq(button.text, "Pedir vitória por tempo")
	_tap(button)
	await wait_process_frames(2)
	var proof := _sealed({"k": "record", "table": TABLE, "started": NOW, "issued": NOW + 240, "frames": [], "events": []})
	desk.take_record(proof)
	assert_true(await wait_until(func() -> bool: return desk.delivery == "sent", 5.0))
	await wait_process_frames(3)
	assert_eq(JSON.parse_string(_calls[0]["body"]), {"record": proof})
	assert_true(game.game_over, "a partida para na mesa")
	assert_true(NetworkManager.is_active(), "e o aparelho não sai")
	assert_eq(desk.ending, "time")
	assert_eq(_results, [], "quem diz o resultado é o campeonato")


# --------------------------------------------------------- tela do campeonato

func _screen(state: String, args: Dictionary = {}) -> Array:
	var server := REHEARSAL.new(state, "match")
	var view := SubViewport.new()
	view.size = Vector2i(720, 1280)
	add_child_autofree(view)
	var screen: Control = (load(SCREEN_SCENE) as PackedScene).instantiate()
	screen.on_scene_args(args if not args.is_empty() else {"slug": REHEARSAL.CUP, "division": "principal", "view": "match"})
	view.add_child(screen)
	screen.service.transport = func(method: int, url: String, headers: PackedStringArray, body: String) -> Array:
		_calls.append({"method": method, "url": url.trim_prefix(BASE), "body": body})
		return server.answer(method, url, headers, body)
	screen.service.clock = server.clock
	screen.service.bearer_override = "t"
	screen.text.bias_override = 0
	var net: FakeNet = add_child_autofree(FakeNet.new())
	screen.attach_net(net)
	await wait_process_frames(6)
	return [screen, net]


func _text_of(host: Node, id: String) -> String:
	var node := host.find_child(id, true, false)
	assert_not_null(node, id)
	return str(node.text) if node != null else ""


func test_entrar_na_mesa_liga_o_bilhete_a_sala() -> void:
	var parts := await _screen("table_ready")
	var screen: Control = parts[0]
	var net: FakeNet = parts[1]
	(screen.find_child("BtnPrincipal", true, false) as Button).pressed.emit()
	await wait_process_frames(6)
	assert_eq(net.tickets.size(), 1)
	var context: Dictionary = net.tickets[0][0]
	assert_eq(net.tickets[0][1], "ensaio.ensaio", "o bilhete do acesso, inteiro")
	assert_eq([context["slug"], context["division"], context["match_id"], context["game_id"]],
		[REHEARSAL.CUP, "principal", REHEARSAL.MATCH, "01jensaio0partida000000002"])
	assert_eq(int(context["now"]), REHEARSAL.NOW, "com a hora do servidor, para o prazo do adversário")
	assert_eq(SCREEN.table["match_id"], REHEARSAL.MATCH)


func test_na_mesa_a_tela_espera_o_adversario_com_o_prazo_a_vista() -> void:
	var parts := await _screen("table_ready")
	var screen: Control = parts[0]
	var net: FakeNet = parts[1]
	(screen.find_child("BtnPrincipal", true, false) as Button).pressed.emit()
	await wait_process_frames(6)
	assert_not_null(screen.find_child("EsperaNaMesa", true, false))
	assert_null(screen.find_child("BtnPrincipal", true, false), "o botão de entrar sai: um toque basta")
	assert_eq(_text_of(screen, "LinhaDaMesa"), "Aguardando Coruja 2718 entrar na mesa.")
	assert_eq(_text_of(screen, "PrazoDaMesa"), "Prazo do adversário: 00:08:00")
	assert_false(screen._page._nav_visible, "sair pela navegação deixaria a mesa sem ninguém olhando")
	screen.service.clock = func() -> float: return float(REHEARSAL.NOW + 90)
	screen._on_tick()
	assert_eq(_text_of(screen, "PrazoDaMesa"), "Prazo do adversário: 00:06:30")
	screen.service.clock = func() -> float: return float(REHEARSAL.NOW + 481)
	screen._on_tick()
	assert_eq(_text_of(screen, "PrazoDaMesa"), "O prazo do adversário terminou. Conferindo o registro da mesa.")
	assert_eq(net.leaves, 0, "a tela não sai sozinha no prazo")


func test_voltar_na_espera_pergunta_antes_de_sair_da_mesa() -> void:
	var parts := await _screen("table_ready")
	var screen: Control = parts[0]
	var net: FakeNet = parts[1]
	(screen.find_child("BtnPrincipal", true, false) as Button).pressed.emit()
	await wait_process_frames(6)
	var depth: int = screen.route.size()
	assert_true(screen.voltar_do_aparelho())
	await wait_process_frames(3)
	assert_not_null(screen.find_child("FolhaSairDaMesa", true, false))
	assert_eq([screen.route.size(), net.leaves], [depth, 0], "nada acontece antes da resposta")
	# O Voltar de novo fecha a folha, e a pessoa continua na mesa.
	assert_true(screen.voltar_do_aparelho())
	await wait_process_frames(3)
	assert_eq([screen.route.size(), net.leaves], [depth, 0])
	(screen.find_child("BtnSairDaMesa", true, false) as Button).pressed.emit()
	await wait_process_frames(3)
	(screen.find_child("BtnConfirmarSaidaDaMesa", true, false) as Button).pressed.emit()
	await wait_process_frames(6)
	assert_eq(net.leaves, 1)
	assert_true(screen._page._nav_visible)
	assert_eq(_text_of(screen, "BtnPrincipal"), "Entrar na mesa", "e dá para entrar de novo")


func test_recusa_da_sala_aparece_na_tela_e_rele_o_estado() -> void:
	var parts := await _screen("table_ready")
	var screen: Control = parts[0]
	var net: FakeNet = parts[1]
	(screen.find_child("BtnPrincipal", true, false) as Button).pressed.emit()
	await wait_process_frames(6)
	_calls.clear()
	net.official = {}
	net.failed.emit("CHAMP_TABLE_LATE")
	await wait_process_frames(6)
	assert_eq(_text_of(screen, "AvisoCampeonato"), "O prazo para entrar na mesa terminou.")
	assert_null(screen.find_child("EsperaNaMesa", true, false))
	assert_eq(_calls.map(func(call: Dictionary) -> String: return call["url"]), ["/me", "/" + REHEARSAL.CUP])


func test_registro_entregue_pela_mesa_atualiza_a_tela() -> void:
	var parts := await _screen("under_review")
	var screen: Control = parts[0]
	var net: FakeNet = parts[1]
	_calls.clear()
	net.official_changed.emit("CHAMP_TABLE_NO_SHOW")
	await wait_process_frames(6)
	assert_eq(_text_of(screen, "AvisoCampeonato"), "O adversário não entrou no prazo. O registro da mesa foi enviado.")
	assert_eq(_calls.map(func(call: Dictionary) -> String: return call["url"]), ["/me", "/" + REHEARSAL.CUP])
	assert_eq(_text_of(screen, "BtnPrincipal"), "Em análise")


func test_a_volta_da_mesa_abre_a_partida_do_confronto() -> void:
	var parts := await _screen("under_review", {"slug": REHEARSAL.CUP, "division": "principal", "match": "m9", "view": "match"})
	var screen: Control = parts[0]
	assert_eq(screen.route.map(func(at: Dictionary) -> String: return at["view"]), ["list", "detail", "match"])
	assert_eq([SCREEN.table["match_id"], SCREEN.table["slug"], SCREEN.table["division"]], ["m9", REHEARSAL.CUP, "principal"])
	assert_eq(_text_of(screen, "BtnPrincipal"), "Em análise")
	assert_not_null(screen.find_child("BtnContestar", true, false), "o confronto que acabei de jogar dá para contestar")
	assert_eq(_calls.filter(func(call: Dictionary) -> bool: return call["method"] != HTTPClient.METHOD_GET), [],
		"sem registro por entregar, a volta só lê")


func test_sob_a_suite_a_tela_nao_entra_em_sala_sozinha() -> void:
	var view := SubViewport.new()
	add_child_autofree(view)
	var screen: Control = (load(SCREEN_SCENE) as PackedScene).instantiate()
	view.add_child(screen)
	await wait_process_frames(4)
	assert_null(screen.net, "só a cena corrente se liga ao gerente de rede")
	assert_false(screen.at_table())
