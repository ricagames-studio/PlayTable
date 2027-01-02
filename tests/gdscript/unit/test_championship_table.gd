extends GutTest

## A mesa oficial de campeonato (`ChampionshipTable`) contra uma rede, uma
## navegação e um servidor de mentira: quando pede o registro, como entrega,
## quando oferece a vitória por tempo e como sai.

const DESK := preload("res://core/net/ChampionshipTable.gd")
const SERVICE := preload("res://core/services/ChampionshipService.gd")
const BASE := "https://games.ricasolucoes.com.br/api/v1/championships"
const HOME := "res://core/telas/ChampionshipScreen.tscn"
const GAME := "res://games/quatro_em_linha/ConnectFourGame.tscn"
const TABLE := "01jpartida0000000000000001-1"
const NOW := 1900000000

var _net: FakeNet
var _nav: FakeNav
var _ms := 0
var _unix := NOW
var _calls: Array = []
var _queue: Array = []
## O `game_status` que o RicaGames devolve quando a fila está vazia.
var _status := "proposed"
var _locale := ""


class FakeNet extends Node:
	signal failed(reason_key: String)
	signal official_changed(notice_key: String)
	signal link_changed(online: bool)

	var state := 2
	var active := false
	var lobby := false
	var line_up := true
	var rival_on := true
	var catching := false
	var asks := 0
	var leaves := 0
	var stops: Array = []
	var tickets: Array = []
	var desk: Node = null
	var _table: Node = null

	func is_active() -> bool:
		return active

	func in_lobby() -> bool:
		return lobby

	func ask_record() -> bool:
		if line_up:
			asks += 1
		return line_up

	func leave() -> void:
		leaves += 1
		active = false
		lobby = false
		state = 0
		if is_instance_valid(desk):
			desk.released()

	func official_stop(reason_key: String = "") -> void:
		stops.append(reason_key)

	func connect_ticket(context: Dictionary, ticket: String) -> void:
		tickets.append([context, ticket])
		state = 2

	func is_online(_seat: int) -> bool:
		return rival_on

	func player_name_of(_seat: int) -> String:
		return "Coruja 2718"

	func catching_up() -> bool:
		return catching


class FakeNav extends Node:
	var navigating := false
	var current_path := ""
	var calls: Array = []
	## Chega na hora, como a troca de cena sem transição.
	var arrives := true

	func is_navigating() -> bool:
		return navigating

	func goto_scene(path: String, opts: Dictionary = {}) -> void:
		calls.append([path, opts])
		if arrives:
			current_path = path


class FakeTable extends Node:
	var game_over := false
	var waiting_me := false
	var btn_restart: Button = null
	var result_panel: Node = null

	func net_waiting_me() -> bool:
		return waiting_me


func before_each() -> void:
	_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("pt_BR")
	OS.set_environment("PLAYTABLE_CHAMPIONSHIPS_API", "")
	_net = add_child_autofree(FakeNet.new())
	_nav = add_child_autofree(FakeNav.new())
	_ms = 0
	_unix = NOW
	_calls = []
	_queue = []
	_status = "proposed"
	SERVICE.pending_record = {}


func after_each() -> void:
	TranslationServer.set_locale(_locale)
	SERVICE.pending_record = {}


func _context(extra: Dictionary = {}) -> Dictionary:
	var out := {"slug": "copa", "division": "d1", "match_id": "m1", "game_id": "g1", "game": "quatro_em_linha",
		"table": TABLE, "seat": 1, "deadline_at": NOW + 600, "now": NOW}
	out.merge(extra, true)
	return out


func _desk(extra: Dictionary = {}) -> Node:
	var desk: Node = DESK.new()
	desk.nav = _nav
	desk.ticks = func() -> int: return _ms
	desk.unix = func() -> float: return float(_unix)
	var service: Node = SERVICE.new()
	service.transport = _answer
	service.bearer_override = "t"
	service.clock = func() -> float: return float(_unix)
	desk.service = service
	desk.add_child(service)
	desk.open(_net, _context(extra))
	_net.desk = desk
	add_child_autofree(desk)
	return desk


func _answer(method: int, url: String, _headers: PackedStringArray, body: String) -> Array:
	_calls.append({"method": method, "url": url.trim_prefix(BASE), "body": body})
	if not _queue.is_empty():
		return _queue.pop_front()
	if url.ends_with("/access"):
		return _ok({"game_id": "g1", "game": "quatro_em_linha", "seat": 1, "ticket": "novo.bilhete", "deadline_at": NOW + 600})
	return _ok({"record": {"game_status": _status}, "match": {}})


func _ok(data: Dictionary) -> Array:
	return [200, JSON.stringify({"status": "success", "server_time": _unix, "data": data})]


static func _sealed(body: Dictionary) -> String:
	var text := Marshalls.utf8_to_base64(JSON.stringify(body))
	return text.replace("+", "-").replace("/", "_").trim_suffix("=").trim_suffix("=") + ".selo"


## Um registro da mesa com os campos que o aplicativo lê.
func _record(extra: Dictionary = {}) -> String:
	var body := {"k": "record", "v": 3, "table": TABLE, "game": "quatro_em_linha", "deadline": NOW + 600,
		"started": NOW + 5, "issued": NOW + 60, "frames": [[1, 1, NOW + 10, "AA"], [2, 2, NOW + 20, "AA"]], "events": []}
	body.merge(extra, true)
	return _sealed(body)


func _playing(desk: Node) -> FakeTable:
	var table: FakeTable = add_child_autofree(FakeTable.new())
	_net.active = true
	_net.state = 3
	_net._table = table
	_nav.current_path = GAME
	await wait_process_frames(2)
	assert_eq(desk.phase, DESK.Phase.PLAYING)
	return table


## Os botões da casa respondem a `tapped`; o clique nativo fica desligado.
func _tap(button: Node) -> void:
	assert_not_null(button)
	if button != null:
		button.emit_signal("tapped" if button.has_signal("tapped") else "pressed")


func _posts() -> Array:
	return _calls.filter(func(call: Dictionary) -> bool: return call["url"].ends_with("/record"))


# -------------------------------------------------------------------- formato

func test_le_o_corpo_do_bilhete_e_do_registro() -> void:
	var ticket := _sealed({"k": "seat", "v": 3, "table": TABLE, "game": "quatro_em_linha", "seat": 2,
		"names": ["Lobo 1234", "Raposa ção"], "deadline": NOW})
	var body: Dictionary = DESK.read_sealed(ticket)
	assert_eq([body["table"], body["game"], int(body["seat"]), body["names"][1]], [TABLE, "quatro_em_linha", 2, "Raposa ção"])
	# O bilhete de exemplo do contrato, assinado pelo RicaGames.
	var fixture := "eyJrIjoic2VhdCIsInYiOjMsInRhYmxlIjoiMDFqZml4dHVyZWdhbWUwMDAwMDAwMDAwMDAxLTEiLCJnYW1lIjoicXVhdHJvX2VtX2xpbmhhIiwic2VhdCI6MSwicmVnIjoiMDFqZml4dHVyZXJlZzAwMDAwMDAwMDAwMDBhIiwibmFtZXMiOlsiTG9ibyAxMjM0IiwiUmFwb3NhIDU2NzgiXSwib3BlbnMiOjE4OTk5OTg0MDAsImRlYWRsaW5lIjoxODk5OTk5NjAwLCJleHAiOjE5MDAwMDAwMDB9.9denoT3iqGxsIkmlujvPX10nEOsDGCG4WnEtAoIa6Sk"
	body = DESK.read_sealed(fixture)
	assert_eq([body["table"], int(body["seat"]), int(body["deadline"])], ["01jfixturegame0000000000001-1", 1, 1899999600])


func test_texto_que_nao_e_bilhete_vira_vazio_sem_erro() -> void:
	for junk: String in ["", "a", "ensaio.ensaio", "a.b.c", ".selo", "!!!!.selo", "eyJ.selo",
			Marshalls.utf8_to_base64("[1,2]") + ".selo", Marshalls.utf8_to_base64("\"texto\"") + ".selo"]:
		assert_eq(DESK.read_sealed(junk), {}, junk)


func test_a_forma_oficial_da_jogada() -> void:
	assert_true(DESK.canonical("quatro_em_linha", {"k": "m", "r": 1, "p": {"col": 0}}))
	assert_true(DESK.canonical("quatro_em_linha", {"k": "m", "r": 1, "p": {"col": 6}}))
	assert_true(DESK.canonical("jogo_da_velha", {"k": "m", "r": 1, "p": {"idx": 8}}))
	# Como viaja: o que sai de `var_to_bytes` volta igual.
	assert_true(DESK.canonical("jogo_da_velha", bytes_to_var(var_to_bytes({"k": "m", "r": 1, "p": {"idx": 4}}))))
	var wrong := {
		"rodada nova": {"k": "round", "r": 2, "s": 7},
		"revanche": {"k": "again", "r": 1},
		"rodada 2": {"k": "m", "r": 2, "p": {"col": 3}},
		"rodada em texto": {"k": "m", "r": "1", "p": {"col": 3}},
		"rodada fracionária": {"k": "m", "r": 1.0, "p": {"col": 3}},
		"chave a mais": {"k": "m", "r": 1, "p": {"col": 3}, "x": 1},
		"chave a menos": {"k": "m", "p": {"col": 3}},
		"duas chaves na jogada": {"k": "m", "r": 1, "p": {"col": 3, "idx": 1}},
		"jogada vazia": {"k": "m", "r": 1, "p": {}},
		"jogada que não é dicionário": {"k": "m", "r": 1, "p": [3]},
		"coluna fracionária": {"k": "m", "r": 1, "p": {"col": 3.0}},
		"coluna em texto": {"k": "m", "r": 1, "p": {"col": "3"}},
		"coluna 7": {"k": "m", "r": 1, "p": {"col": 7}},
		"coluna negativa": {"k": "m", "r": 1, "p": {"col": -1}},
		"chave do outro jogo": {"k": "m", "r": 1, "p": {"idx": 3}},
		"chave que não é texto": {"k": "m", "r": 1, "p": {&"col": 3}},
		"tipo que não é texto": {"k": &"m", "r": 1, "p": {"col": 3}},
		"vazio": {},
	}
	for name: String in wrong:
		assert_false(DESK.canonical("quatro_em_linha", wrong[name]), name)
	assert_false(DESK.canonical("jogo_da_velha", {"k": "m", "r": 1, "p": {"idx": 9}}), "casa 9")
	assert_false(DESK.canonical("damas", {"k": "m", "r": 1, "p": {"col": 3}}), "jogo sem partida oficial")


# ---------------------------------------------------------------------- fases

func test_a_fase_segue_a_sala() -> void:
	var desk := _desk()
	await wait_process_frames(2)
	assert_eq(desk.phase, DESK.Phase.ENTERING)
	_net.lobby = true
	await wait_process_frames(2)
	assert_eq(desk.phase, DESK.Phase.WAITING)
	_net.lobby = false
	await _playing(desk)
	assert_eq(_net.asks, 0, "em jogo ninguém pede registro à toa")


func test_a_cena_do_jogo_que_a_troca_descartou_e_aberta_de_novo() -> void:
	var desk := _desk()
	_nav.current_path = HOME
	_nav.navigating = true
	_nav.arrives = false
	_net.active = true
	await wait_process_frames(3)
	assert_eq(desk.phase, DESK.Phase.PLAYING)
	assert_eq(_nav.calls, [], "com outra troca em curso o pedido seria descartado")
	_nav.navigating = false
	await wait_process_frames(2)
	assert_gt(_nav.calls.size(), 0)
	assert_eq(_nav.calls[0][0], GAME)
	# A cena abriu e se apresentou ao gerente: não há mais o que pedir.
	_nav.current_path = GAME
	_net._table = add_child_autofree(FakeTable.new())
	await wait_process_frames(2)
	var before := _nav.calls.size()
	await wait_process_frames(3)
	assert_eq(_nav.calls.size(), before)


# ---------------------------------------------------------------------- prazo

func test_no_prazo_sem_adversario_pede_e_envia_o_registro() -> void:
	_status = "official"
	var desk := _desk()
	watch_signals(_net)
	_net.lobby = true
	_unix = NOW + 601
	await wait_process_frames(3)
	assert_eq(_net.asks, 0, "o relógio da mesa pode estar um segundo atrás: espera a folga")
	_unix = NOW + 602
	await wait_process_frames(3)
	assert_eq(_net.asks, 1)
	# O relógio da sala ainda não chegou ao prazo: esse registro não prova nada.
	desk.take_record(_record({"started": null, "issued": NOW + 599, "frames": []}))
	await wait_process_frames(3)
	assert_eq(_posts(), [])
	_ms += DESK.RECORD_GAP_MS
	await wait_process_frames(3)
	assert_eq(_net.asks, 2, "pede de novo, respeitando o intervalo da sala")
	var proof := _record({"started": null, "issued": NOW + 603, "frames": []})
	desk.take_record(proof)
	await wait_process_frames(4)
	assert_eq(_posts().size(), 1)
	assert_eq(_posts()[0]["url"], "/games/g1/record")
	assert_eq(JSON.parse_string(_posts()[0]["body"]), {"record": proof})
	assert_eq(_net.leaves, 1, "W.O. aceito: a mesa não tem mais o que esperar")
	assert_signal_emitted_with_parameters(_net, "official_changed", ["CHAMP_TABLE_NO_SHOW"])


func test_o_prazo_usa_o_relogio_do_servidor() -> void:
	# O aparelho está uma hora adiantado. O servidor disse que horas eram na entrada.
	_unix = NOW + 3600
	var desk := _desk({"now": NOW})
	_net.lobby = true
	await wait_process_frames(3)
	assert_eq(desk.now(), NOW)
	assert_eq(_net.asks, 0, "pelo relógio do aparelho o prazo já teria passado")
	_unix += 602
	await wait_process_frames(3)
	assert_eq(_net.asks, 1)


func test_prazo_sem_veredito_mantem_o_aparelho_na_mesa() -> void:
	_status = "open"
	var desk := _desk()
	_net.lobby = true
	_unix = NOW + 700
	await wait_process_frames(3)
	desk.take_record(_record({"started": null, "issued": NOW + 700, "frames": []}))
	await wait_process_frames(4)
	assert_eq(_posts().size(), 1)
	assert_eq(_net.leaves, 0, "o RicaGames não decidiu: o lugar continua ocupado")
	_ms += 60000
	await wait_process_frames(3)
	assert_eq(_net.asks, 1, "e o mesmo pedido não se repete")


func test_partida_que_comecou_no_prazo_nao_vira_ausencia() -> void:
	var desk := _desk()
	_net.lobby = true
	_unix = NOW + 700
	await wait_process_frames(3)
	desk.take_record(_record({"started": NOW + 599, "issued": NOW + 700}))
	await wait_process_frames(4)
	assert_eq(_posts(), [])


# ------------------------------------------------------------- fim de partida

func test_fim_da_partida_pede_o_registro_e_entrega() -> void:
	var desk := _desk()
	await _playing(desk)
	GameEventBus.match_completed.emit("quatro_em_linha", {"win": true, "mode": "online", "official": true})
	await wait_process_frames(3)
	assert_eq([desk.phase, desk.ending], [DESK.Phase.OVER, "finished"])
	assert_eq(_net.asks, 1)
	var proof := _record()
	desk.take_record(proof)
	await wait_process_frames(4)
	assert_eq(_posts().map(func(call: Dictionary) -> String: return call["url"]), ["/games/g1/record"])
	assert_eq(JSON.parse_string(_posts()[0]["body"]), {"record": proof})
	assert_eq(desk.delivery, "sent")
	assert_eq(desk.strip_state()[0], "Resultado enviado ao campeonato.")
	assert_eq(_net.leaves, 0, "a saída é da pessoa")
	assert_eq(SERVICE.pending_record, {})


func test_resultado_de_outra_partida_nao_e_o_desta_mesa() -> void:
	var desk := _desk()
	await _playing(desk)
	GameEventBus.match_completed.emit("quatro_em_linha", {"win": true, "mode": "online"})
	GameEventBus.match_completed.emit("jogo_da_velha", {"win": true, "mode": "online", "official": true})
	await wait_process_frames(3)
	assert_eq([desk.phase, desk.ending, _net.asks], [DESK.Phase.PLAYING, "", 0])


func test_o_pedido_de_registro_respeita_o_intervalo_da_sala() -> void:
	var desk := _desk()
	await _playing(desk)
	_net.line_up = false
	GameEventBus.match_completed.emit("quatro_em_linha", {"official": true})
	await wait_process_frames(5)
	assert_eq(_net.asks, 0, "sem ligação o pedido espera")
	_net.line_up = true
	await wait_process_frames(5)
	assert_eq(_net.asks, 1, "um pedido, e não um por quadro")
	_ms += DESK.RECORD_GAP_MS - 1
	await wait_process_frames(3)
	assert_eq(_net.asks, 1)
	_ms += 1
	await wait_process_frames(3)
	assert_eq(_net.asks, 2, "sem resposta, repete")
	desk.take_record(_record())
	_ms += 10000
	await wait_process_frames(3)
	assert_eq(_net.asks, 2, "com o registro na mão, para")


func test_registro_de_outra_mesa_e_ignorado() -> void:
	var desk := _desk()
	await _playing(desk)
	GameEventBus.match_completed.emit("quatro_em_linha", {"official": true})
	await wait_process_frames(2)
	desk.take_record(_record({"table": "outra-1"}))
	desk.take_record(_sealed({"k": "seat", "table": TABLE}))
	desk.take_record("lixo")
	await wait_process_frames(4)
	assert_eq([_posts(), desk.record], [[], ""])


func test_a_entrega_se_repete_ate_o_servidor_responder() -> void:
	var desk := _desk()
	await _playing(desk)
	GameEventBus.match_completed.emit("quatro_em_linha", {"official": true})
	await wait_process_frames(2)
	_queue = [[0, ""], [503, "<html>"], [429, ""]]
	var proof := _record()
	desk.take_record(proof)
	await wait_process_frames(4)
	assert_eq([_posts().size(), desk.delivery], [1, "retrying"])
	assert_eq(desk.strip_state()[0], "Sem conexão com o campeonato. O envio se repete sozinho.")
	assert_eq(SERVICE.pending_record.get("record"), proof, "o registro fica guardado na memória")
	_ms += 1999
	await wait_process_frames(4)
	assert_eq(_posts().size(), 1, "espera antes de tentar de novo")
	_ms += 1
	await wait_process_frames(4)
	assert_eq(_posts().size(), 2)
	_ms += 4000
	await wait_process_frames(4)
	assert_eq([_posts().size(), desk.delivery], [3, "retrying"], "429 é pressa, não recusa")
	_ms += 8000
	await wait_process_frames(4)
	assert_eq([_posts().size(), desk.delivery], [4, "sent"])
	assert_eq(SERVICE.pending_record, {})
	_ms += 120000
	await wait_process_frames(4)
	assert_eq(_posts().size(), 4, "entregue uma vez, não repete")


func test_registro_recusado_nao_se_repete() -> void:
	var desk := _desk()
	await _playing(desk)
	GameEventBus.match_completed.emit("quatro_em_linha", {"official": true})
	await wait_process_frames(2)
	_queue = [[422, JSON.stringify({"erro": {"codigo": "registro_invalido", "mensagem": "x"}})]]
	desk.take_record(_record())
	await wait_process_frames(4)
	assert_eq(desk.delivery, "refused")
	_ms += 120000
	await wait_process_frames(4)
	assert_eq(_posts().size(), 1)
	assert_eq(desk.strip_state()[0], "O campeonato recusou o registro desta partida.")


# ------------------------------------------------------------------- abandono

func test_abandono_do_adversario_espera_o_registro_com_a_saida() -> void:
	var desk := _desk()
	await _playing(desk)
	desk.gone(2)
	await wait_process_frames(3)
	assert_eq([desk.phase, desk.ending, _net.asks], [DESK.Phase.OVER, "gone", 1])
	# Um registro de antes do abandono ainda não prova a saída.
	desk.take_record(_record())
	await wait_process_frames(4)
	assert_eq(_posts(), [])
	var proof := _record({"events": [["left", 2, NOW + 30], ["gone", 2, NOW + 120]]})
	desk.take_record(proof)
	await wait_process_frames(4)
	assert_eq(JSON.parse_string(_posts()[0]["body"]), {"record": proof})
	assert_eq(_net.leaves, 0, "o aparelho não sai sozinho")


func test_registro_que_a_sala_manda_no_abandono_e_entregue_uma_vez() -> void:
	var desk := _desk()
	await _playing(desk)
	# A sala manda o registro logo depois do aviso; aqui ele chega antes.
	var proof := _record({"events": [["gone", 2, NOW + 120]]})
	desk.take_record(proof)
	desk.gone(2)
	desk.take_record(proof)
	await wait_process_frames(5)
	assert_eq(_posts().size(), 1)
	assert_eq(_net.asks, 0, "com o registro na mão não há o que pedir")


func test_registro_sem_pedido_e_sem_abandono_nao_e_enviado() -> void:
	var desk := _desk()
	await _playing(desk)
	# O serviço avisou que vai parar: a partida recomeça depois, sem resultado.
	desk.take_record(_record())
	await wait_process_frames(4)
	assert_eq(_posts(), [])
	assert_ne(desk.record, "")


func test_quadro_irregular_para_a_mesa_e_manda_o_registro() -> void:
	var desk := _desk()
	await _playing(desk)
	desk.irregular(2)
	desk.irregular(2)
	await wait_process_frames(3)
	assert_eq(_net.stops, ["CHAMP_TABLE_IRREGULAR"], "a partida para uma vez só")
	assert_eq([desk.phase, desk.ending, _net.asks], [DESK.Phase.OVER, "irregular", 1])
	desk.take_record(_record())
	await wait_process_frames(4)
	assert_eq(_posts().size(), 1)
	assert_string_contains(desk.strip_state()[0], "Chegou uma jogada fora das regras.")


# ----------------------------------------------------------- vitória por tempo

func test_vitoria_por_tempo_so_depois_do_limite_da_vez() -> void:
	var desk := _desk()
	var table := await _playing(desk)
	_ms += 242999
	await wait_process_frames(2)
	assert_false(desk.can_claim(), "240 s da regra mais a folga do relógio da sala")
	assert_eq(desk.strip_state(), ["", "", Callable()])
	_ms += 1
	await wait_process_frames(2)
	assert_true(desk.can_claim())
	assert_eq(desk.strip_state().slice(0, 2), ["Coruja 2718 está há 4 min sem jogar.", "Pedir vitória por tempo"])
	_net.rival_on = false
	assert_false(desk.can_claim(), "adversário fora da mesa é caso de abandono, que a sala resolve")
	_net.rival_on = true
	table.waiting_me = true
	await wait_process_frames(2)
	assert_false(desk.can_claim(), "na minha vez não há o que pedir")
	table.waiting_me = false
	await wait_process_frames(2)
	assert_eq(desk.their_turn_seconds(), 0, "a vez dele começa a contar de novo")


func test_refazer_a_posicao_ou_partida_acabada_nao_conta_tempo() -> void:
	var desk := _desk()
	var table := await _playing(desk)
	_net.catching = true
	_ms += 400000
	await wait_process_frames(2)
	assert_false(desk.can_claim())
	_net.catching = false
	table.game_over = true
	_ms += 400000
	await wait_process_frames(2)
	assert_false(desk.can_claim())


func test_pedir_vitoria_por_tempo_envia_o_registro_sem_sair() -> void:
	var desk := _desk()
	await _playing(desk)
	_ms += 243000
	await wait_process_frames(2)
	desk.claim()
	await wait_process_frames(3)
	assert_eq(_net.asks, 1)
	assert_eq(desk.strip_state()[0], "Pedindo o registro da partida…")
	# Pela sala a última jogada foi há 239 s: ainda não vale.
	desk.take_record(_record({"issued": NOW + 20 + 239}))
	await wait_process_frames(4)
	assert_eq(_posts(), [])
	_ms += DESK.RECORD_GAP_MS
	await wait_process_frames(3)
	assert_eq(_net.asks, 2)
	var proof := _record({"issued": NOW + 20 + 240})
	desk.take_record(proof)
	await wait_process_frames(4)
	assert_eq(JSON.parse_string(_posts()[0]["body"]), {"record": proof})
	assert_eq([desk.phase, desk.ending], [DESK.Phase.OVER, "time"])
	assert_eq(_net.stops, ["CHAMP_TABLE_TIME_WIN"], "a partida para na mesa")
	assert_eq(_net.leaves, 0, "e o aparelho não sai")


func test_pedido_por_tempo_sem_veredito_deixa_a_partida_seguir() -> void:
	_status = "open"
	var desk := _desk()
	await _playing(desk)
	_ms += 243000
	await wait_process_frames(2)
	desk.claim()
	await wait_process_frames(2)
	desk.take_record(_record({"issued": NOW + 20 + 300}))
	await wait_process_frames(4)
	assert_eq(_posts().size(), 1)
	assert_eq([desk.phase, desk.ending, _net.stops], [DESK.Phase.PLAYING, "", []])
	assert_true(desk.can_claim(), "e o pedido continua à mão")


func test_o_adversario_jogou_enquanto_o_pedido_ia() -> void:
	var desk := _desk()
	var table := await _playing(desk)
	_ms += 243000
	await wait_process_frames(2)
	desk.claim()
	await wait_process_frames(2)
	table.waiting_me = true
	await wait_process_frames(2)
	desk.take_record(_record({"issued": NOW + 20 + 300}))
	await wait_process_frames(4)
	assert_eq(_posts(), [], "a vez voltou para cá: não há vitória por tempo")


func test_registro_com_abandono_nao_e_vez_parada() -> void:
	assert_true(DESK._stalled({"started": NOW, "issued": NOW + 240, "frames": [], "events": []}))
	assert_false(DESK._stalled({"started": NOW, "issued": NOW + 239, "frames": [], "events": []}))
	assert_false(DESK._stalled({"started": null, "issued": NOW + 999, "frames": [], "events": []}))
	assert_false(DESK._stalled({"started": NOW, "issued": NOW + 999, "frames": [], "events": [["gone", 2, NOW + 5]]}))
	assert_false(DESK._stalled({"started": NOW, "issued": NOW + 300, "frames": [[1, 1, NOW + 100, "AA"]], "events": []}))


# ---------------------------------------------------------------------- saída

func test_sair_no_meio_da_partida_pede_confirmacao() -> void:
	var desk := _desk()
	var table := await _playing(desk)
	assert_false(desk.exit_from(add_child_autofree(Node.new())), "cena que não é desta mesa")
	assert_true(desk.exit_from(table))
	await wait_process_frames(2)
	var question := table.find_child("SairDaMesa", true, false)
	assert_not_null(question, "a pergunta aparece")
	assert_eq((table.find_child("TextoSairDaMesa", true, false) as Label).text, "Sair agora conta como abandono.")
	assert_eq([_net.leaves, _nav.calls.size()], [0, 0], "e nada acontece antes da resposta")
	# O Voltar de novo, com a pergunta aberta, é desistir de sair.
	assert_true(desk.exit_from(table))
	await wait_process_frames(2)
	assert_null(table.find_child("SairDaMesa", true, false))
	assert_eq(_net.leaves, 0)
	desk.exit_from(table)
	await wait_process_frames(2)
	_tap(table.find_child("BtnFicarNaMesa", true, false))
	await wait_process_frames(2)
	assert_null(table.find_child("SairDaMesa", true, false))
	assert_eq(_net.leaves, 0)


func test_confirmar_a_saida_deixa_a_mesa_e_volta_ao_campeonato() -> void:
	var desk := _desk()
	var table := await _playing(desk)
	desk.exit_from(table)
	await wait_process_frames(2)
	_tap(table.find_child("BtnSairDaMesa", true, false))
	await wait_process_frames(3)
	assert_eq(_net.leaves, 1)
	assert_eq(_nav.calls.size(), 1)
	assert_eq(_nav.calls[0][0], HOME)
	assert_eq(_nav.calls[0][1], {"args": {"slug": "copa", "division": "d1", "match": "m1", "view": "match"}})
	assert_eq(desk.ending, "left")


func test_depois_do_fim_a_saida_nao_pergunta_e_espera_o_registro() -> void:
	var desk := _desk()
	var table := await _playing(desk)
	GameEventBus.match_completed.emit("quatro_em_linha", {"official": true})
	await wait_process_frames(2)
	assert_true(desk.exit_from(table))
	await wait_process_frames(3)
	assert_null(table.find_child("SairDaMesa", true, false), "a partida acabou: sair não é abandono")
	assert_eq([_net.leaves, _nav.calls.size()], [0, 0], "o registro vem pela ligação que a saída fecha")
	assert_eq(desk.strip_state()[0], "Enviando o resultado…")
	var proof := _record()
	desk.take_record(proof)
	await wait_process_frames(4)
	assert_eq(_net.leaves, 1)
	assert_eq(_nav.calls[0][0], HOME)
	assert_eq(JSON.parse_string(_posts()[0]["body"]), {"record": proof}, "e a entrega continua depois da saída")


func test_a_saida_nao_espera_para_sempre_um_registro_que_nao_vem() -> void:
	var desk := _desk()
	var table := await _playing(desk)
	GameEventBus.match_completed.emit("quatro_em_linha", {"official": true})
	await wait_process_frames(2)
	desk.exit_from(table)
	_ms += DESK.EXIT_WAIT_MS - 1
	await wait_process_frames(3)
	assert_eq(_net.leaves, 0)
	_ms += 1
	await wait_process_frames(3)
	assert_eq([_net.leaves, _nav.calls.size()], [1, 1])


func test_a_volta_se_repete_enquanto_ha_outra_troca_de_cena() -> void:
	var desk := _desk()
	var table := await _playing(desk)
	table.game_over = true
	desk.take_record(_record({"events": [["gone", 2, NOW + 90]]}))
	desk.gone(2)
	_nav.arrives = false
	_nav.navigating = true
	desk.go_home()
	await wait_process_frames(4)
	assert_eq(_nav.calls, [], "pedido feito durante outra troca seria descartado")
	assert_eq(_net.leaves, 1)
	_nav.navigating = false
	await wait_process_frames(2)
	assert_gt(_nav.calls.size(), 0)
	assert_eq(_nav.calls[0][0], HOME)
	_nav.navigating = true
	var asked := _nav.calls.size()
	await wait_process_frames(3)
	assert_eq(_nav.calls.size(), asked, "com a troca em curso, espera")
	_nav.current_path = HOME
	_nav.navigating = false
	await wait_process_frames(3)
	assert_eq(_nav.calls.size(), asked, "chegou: para de pedir")


func test_a_volta_nao_confia_numa_tela_do_campeonato_que_ja_passou() -> void:
	var desk := _desk()
	var table := await _playing(desk)
	# A navegação ainda diz que a última cena trocada foi a do campeonato.
	_nav.current_path = HOME
	_nav.arrives = false
	desk.exit_from(table)
	await wait_process_frames(2)
	_tap(table.find_child("BtnSairDaMesa", true, false))
	await wait_process_frames(3)
	assert_eq(_nav.calls.size(), 1, "a cena da partida continua aberta: a volta tem de ser pedida")
	assert_eq(_nav.calls[0][0], HOME)


func test_tela_do_campeonato_que_nao_abre_nao_vira_laco() -> void:
	var desk := _desk()
	var table := await _playing(desk)
	_nav.arrives = false
	desk.exit_from(table)
	await wait_process_frames(2)
	_tap(table.find_child("BtnSairDaMesa", true, false))
	await wait_process_frames(15)
	assert_eq(_nav.calls.size(), desk.HOME_TRIES)


# ------------------------------------------------------------------- recusas

func test_cada_recusa_da_sala_vira_um_aviso() -> void:
	var expected := {
		"late": "CHAMP_TABLE_LATE", "version": "CHAMP_ERR_VERSION", "replaced": "CHAMP_TABLE_REPLACED",
		"bad_request": "CHAMP_ERR_OFF", "room_not_found": "CHAMP_ERR_TABLE", "busy": "CHAMP_TABLE_UNAVAILABLE",
		"unavailable": "CHAMP_TABLE_UNAVAILABLE", "desync": "CHAMP_TABLE_UNAVAILABLE", "flood": "CHAMP_TABLE_UNAVAILABLE",
	}
	for reason: String in expected:
		var desk := _desk()
		watch_signals(_net)
		_net.leave()
		desk.refused(reason)
		assert_signal_emitted_with_parameters(_net, "failed", [expected[reason]])
		assert_eq(desk.phase, DESK.Phase.CLOSED, reason)
		assert_ne(tr(expected[reason]), expected[reason], "a chave tem texto")
		await wait_process_frames(2)
		assert_false(is_instance_valid(desk), "sem mais o que fazer, a mesa some")
	assert_eq(_calls, [], "nenhuma dessas chama o servidor")


func test_bilhete_recusado_pede_outro_uma_vez() -> void:
	var desk := _desk()
	watch_signals(_net)
	_net.leave()
	desk.refused("ticket")
	await wait_process_frames(4)
	assert_eq(_calls.map(func(call: Dictionary) -> String: return call["url"]), ["/matches/m1/access"])
	assert_eq(JSON.parse_string(_calls[0]["body"]), {"v": 3.0})
	assert_eq(_net.tickets.size(), 1)
	assert_eq(_net.tickets[0][1], "novo.bilhete")
	assert_eq([_net.tickets[0][0]["slug"], _net.tickets[0][0]["match_id"], _net.tickets[0][0]["retried"]], ["copa", "m1", true])
	assert_signal_not_emitted(_net, "failed")
	# A mesa nova nasce sabendo que já houve uma tentativa.
	var second := _desk({"retried": true})
	_net.leave()
	_calls.clear()
	second.refused("ticket")
	await wait_process_frames(4)
	assert_eq(_calls, [], "outra recusa não pede outro bilhete")
	assert_signal_emitted_with_parameters(_net, "failed", ["CHAMP_TABLE_TICKET"])


func test_sem_bilhete_novo_a_entrada_falha() -> void:
	var desk := _desk()
	watch_signals(_net)
	_net.leave()
	_queue = [[409, JSON.stringify({"erro": {"codigo": "partida_encerrada", "mensagem": "x"}})]]
	desk.refused("ticket")
	await wait_process_frames(4)
	assert_eq(_net.tickets, [])
	assert_signal_emitted_with_parameters(_net, "failed", ["CHAMP_TABLE_TICKET"])


func test_mesa_encerrada_entrega_o_registro_final() -> void:
	var desk := _desk()
	watch_signals(_net)
	# A sala responde ao bilhete com o registro e fecha com `closed`.
	var proof := _record({"events": [["gone", 2, NOW + 90]]})
	desk.take_record(proof)
	_net.leave()
	desk.refused("closed")
	await wait_process_frames(5)
	assert_eq(JSON.parse_string(_posts()[0]["body"]), {"record": proof})
	assert_signal_emitted_with_parameters(_net, "official_changed", ["CHAMP_TABLE_CLOSED"])
	assert_signal_not_emitted(_net, "failed")
	await wait_process_frames(3)
	assert_false(is_instance_valid(desk), "entregue, a mesa some")


func test_sem_ligacao_nao_ha_a_quem_pedir_registro() -> void:
	var desk := _desk()
	await _playing(desk)
	GameEventBus.match_completed.emit("quatro_em_linha", {"official": true})
	await wait_process_frames(2)
	var asked := _net.asks
	_net.leave()
	_ms += 60000
	await wait_process_frames(4)
	assert_eq(_net.asks, asked)
	assert_eq(desk.ending, "finished", "o fim que já aconteceu não vira abandono")


func test_ligacao_que_acaba_no_meio_e_saida_da_partida() -> void:
	var desk := _desk()
	await _playing(desk)
	_net.leave()
	assert_eq([desk.phase, desk.ending], [DESK.Phase.OVER, "left"])
	assert_eq(desk.strip_state().slice(0, 2), ["", "Voltar ao campeonato"])


func test_a_mesa_fica_enquanto_a_entrega_nao_termina() -> void:
	var desk := _desk()
	var table := await _playing(desk)
	desk.gone(2)
	_queue = [[0, ""]]
	desk.take_record(_record({"events": [["gone", 2, NOW + 90]]}))
	await wait_process_frames(3)
	_net.leave()
	_net._table = null
	table.free()
	await wait_process_frames(4)
	assert_true(is_instance_valid(desk), "a cena fechou, mas o registro ainda não chegou ao RicaGames")
	_ms += 2000
	await wait_process_frames(5)
	assert_false(is_instance_valid(desk), "entregue, não sobra nada")
	assert_eq(_posts().size(), 2)


# ----------------------------------------------------------------- cena da mesa

func test_a_cena_oficial_nao_oferece_jogar_de_novo() -> void:
	var desk := _desk()
	var table := await _playing(desk)
	table.btn_restart = Button.new()
	table.add_child(table.btn_restart)
	var card := Node.new()
	var again := Button.new()
	again.name = "BtnPrimario"
	var menu := Button.new()
	menu.name = "BtnMenu"
	menu.text = "Menu"
	card.add_child(again)
	card.add_child(menu)
	table.result_panel = card
	table.add_child(card)
	await wait_process_frames(2)
	assert_false(table.btn_restart.visible)
	assert_false(again.visible)
	assert_eq(menu.text, "Voltar ao campeonato")
	# O jogo mostra o botão de novo no fim da partida; a mesa o esconde outra vez.
	table.btn_restart.show()
	again.show()
	await wait_process_frames(2)
	assert_false(table.btn_restart.visible or again.visible)
	assert_true(desk.owns(table))


func test_a_faixa_aparece_so_quando_ha_o_que_dizer() -> void:
	var desk := _desk()
	var table := await _playing(desk)
	await wait_process_frames(2)
	var strip := table.find_child("Faixa", true, false) as Control
	assert_not_null(strip)
	assert_false(strip.visible, "em jogo, sem nada a dizer, a faixa não cobre a mesa")
	_net.catching = true
	await wait_process_frames(2)
	assert_true(strip.visible)
	assert_eq((strip.find_child("TextoDaFaixa", true, false) as Label).text, "Recuperando a partida…")
	assert_false((strip.find_child("BtnDaFaixa", true, false) as Button).visible)
	_net.catching = false
	await wait_process_frames(2)
	assert_false(strip.visible, "posição refeita: a faixa sai")
	_ms += 243000
	await wait_process_frames(2)
	var button := strip.find_child("BtnDaFaixa", true, false) as Button
	assert_eq([button.visible, button.text], [true, "Pedir vitória por tempo"])
	_tap(button)
	await wait_process_frames(2)
	assert_eq(_net.asks, 1, "o botão da faixa pede a vitória por tempo")
