extends GutTest

## O serviço dos Campeonatos contra um servidor de mentira: rotas, cabeçalhos,
## envelope, erros, relógio do servidor e o que acontece quando a rede falha.

const SERVICE := preload("res://core/services/ChampionshipService.gd")
const TEXT := preload("res://core/telas/ChampionshipText.gd")
const BASE := "https://games.ricasolucoes.com.br/api/v1/championships"
const SEGMENT := "abcdefgh01234567"
const TOKEN := SEGMENT + SEGMENT + SEGMENT + SEGMENT
const GET := HTTPClient.METHOD_GET
const POST := HTTPClient.METHOD_POST

var _service: Node
var _calls: Array = []
var _friends_calls: Array = []
## Respostas na ordem das chamadas; sem fila, sucesso vazio.
var _queue: Array = []
var _friends_status := 200
var _local := 1000.0
var _server := 5000
var _travel := 0.0
var _slow := false
var _failures: Array = []
var _token: String
var _locale: String


func before_each() -> void:
	_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("pt_BR")
	OS.set_environment("PLAYTABLE_CHAMPIONSHIPS", "")
	OS.set_environment("PLAYTABLE_CHAMPIONSHIPS_API", "")
	OS.set_environment("PLAYTABLE_FRIENDS", "1")
	_calls = []
	_friends_calls = []
	_queue = []
	_failures = []
	_friends_status = 200
	_local = 1000.0
	_server = 5000
	_travel = 0.0
	_slow = false
	_token = FriendsService._token
	FriendsService._token = ""
	FriendsService.transport = _friends_answer
	SERVICE.pending_record = {}
	_service = SERVICE.new()
	_service.transport = _answer
	_service.clock = func() -> float: return _local
	_service.failed.connect(func(key: String) -> void: _failures.append(key))
	add_child_autofree(_service)


func after_each() -> void:
	await wait_process_frames(3)
	FriendsService._token = _token
	FriendsService.me = {}
	FriendsService.transport = Callable()
	OS.set_environment("PLAYTABLE_FRIENDS", "")
	OS.set_environment("PLAYTABLE_CHAMPIONSHIPS", "")
	OS.set_environment("PLAYTABLE_CHAMPIONSHIPS_API", "")
	SERVICE.pending_record = {}
	TranslationServer.set_locale(_locale)


func _answer(method: int, url: String, headers: PackedStringArray, body: String) -> Array:
	_calls.append({"method": method, "url": url, "headers": headers, "body": body})
	if _slow:
		await get_tree().process_frame
	_local += _travel
	if not _queue.is_empty():
		return _queue.pop_front()
	return _ok({})


func _friends_answer(method: int, url: String, _headers: PackedStringArray, _body: String) -> Array:
	_friends_calls.append({"method": method, "url": url})
	if url.ends_with("/api/v2/friends"):
		return [200, JSON.stringify({"online": [], "invites": [], "sent": false})]
	if _friends_status != 200:
		return [_friends_status, JSON.stringify({"erro": {"codigo": "nao_autenticado"}})]
	return [200, JSON.stringify({"status": "success", "data": {
		"me": {"id": "01jfqk7z3v0000000000000001", "handle": "Torre 1234", "avatar": "dado", "friend_code": "ABCDEFGH"},
		"friends": [], "received": [], "sent": [], "blocked": [], "ticket": "x.y", "ticket_seconds": 900}})]


func _ok(data: Variant) -> Array:
	return [200, JSON.stringify({"status": "success", "server_time": _server, "data": data})]


func _refused(status: int, code: String) -> Array:
	return [status, JSON.stringify({"erro": {"codigo": code, "mensagem": "x"}})]


func _last() -> Dictionary:
	return _calls.back()


func _authorization(call: Dictionary) -> String:
	for header: String in call["headers"]:
		if header.begins_with("Authorization:"):
			return header
	return ""


func _body(call: Dictionary) -> Dictionary:
	return JSON.parse_string(call["body"])


# ------------------------------------------------------- bandeira e endereço

func test_a_bandeira_nasce_desligada_e_a_variavel_forca() -> void:
	assert_false(LiveOpsManager.is_feature_enabled("championships", true), "desligada no liveops_config.json")
	assert_false(SERVICE.enabled())
	OS.set_environment("PLAYTABLE_CHAMPIONSHIPS", "1")
	assert_true(SERVICE.enabled())
	OS.set_environment("PLAYTABLE_CHAMPIONSHIPS", "0")
	assert_false(SERVICE.enabled())


func test_o_endereco_tem_padrao_e_troca_pela_variavel() -> void:
	assert_eq(SERVICE.api_base(), BASE)
	OS.set_environment("PLAYTABLE_CHAMPIONSHIPS_API", "http://127.0.0.1:8090/api/v1/championships")
	await _service.load_catalog()
	assert_eq(_last()["url"], "http://127.0.0.1:8090/api/v1/championships/?estado=abertos")
	assert_eq(SERVICE.share_url("copa-de-verao"), "https://games.ricasolucoes.com.br/campeonatos/copa-de-verao")


# --------------------------------------------------------------------- rotas

func test_cada_consulta_chama_a_rota_do_contrato() -> void:
	_service.bearer_override = TOKEN
	for state in SERVICE.STATES:
		assert_true(await _service.load_catalog(state))
		assert_eq([_last()["method"], _last()["url"]], [GET, BASE + "/?estado=" + state])
	assert_true(await _service.load_mine())
	assert_eq([_last()["method"], _last()["url"]], [GET, BASE + "/me"])
	assert_true(await _service.load_detail("copa"))
	assert_eq([_last()["method"], _last()["url"]], [GET, BASE + "/copa"])
	assert_true(await _service.load_detail("copa", "chave secreta"))
	assert_eq(_last()["url"], BASE + "/copa?k=chave%20secreta", "a chave de acesso vai codificada")
	assert_true(await _service.load_stage("copa", "d1"))
	assert_eq([_last()["method"], _last()["url"]], [GET, BASE + "/copa/divisions/d1/stage"])
	assert_true(await _service.load_standings("copa", "d1"))
	assert_eq([_last()["method"], _last()["url"]], [GET, BASE + "/copa/divisions/d1/standings"])
	assert_true(await _service.load_match("m1"))
	assert_eq([_last()["method"], _last()["url"]], [GET, BASE + "/matches/m1"])
	for sent: Dictionary in _calls:
		assert_eq(sent["body"], "", "consulta não leva corpo")


func test_cada_escrita_chama_a_rota_do_contrato_e_le_o_estado_oficial() -> void:
	_service.bearer_override = TOKEN
	assert_true(await _service.register("copa", "d1", 3, true, false))
	assert_eq([_calls[0]["method"], _calls[0]["url"]], [POST, BASE + "/copa/divisions/d1/registration"])
	assert_eq(_body(_calls[0]), {"regulation_version": 3.0, "accept": true, "tv": {"broadcast": true, "listed": false}})
	assert_eq([_calls[1]["method"], _calls[1]["url"]], [GET, BASE + "/copa"], "depois da escrita vem a leitura")
	assert_eq(_calls.size(), 2)

	_calls.clear()
	assert_true(await _service.withdraw("copa", "d1"))
	assert_eq([_calls[0]["method"], _calls[0]["url"], _calls[0]["body"]],
		[HTTPClient.METHOD_DELETE, BASE + "/copa/divisions/d1/registration", ""])

	_calls.clear()
	assert_true(await _service.set_tv("copa", "d1", false, true))
	assert_eq([_calls[0]["method"], _calls[0]["url"]], [HTTPClient.METHOD_PUT, BASE + "/copa/divisions/d1/registration/tv"])
	assert_eq(_body(_calls[0]), {"broadcast": false, "listed": true})

	_calls.clear()
	assert_true(await _service.confirm_presence("copa", "d1"))
	assert_eq([_calls[0]["method"], _calls[0]["url"], _calls[0]["body"]], [POST, BASE + "/copa/divisions/d1/presence", ""])

	_calls.clear()
	_queue = [_ok({"game_id": "g1", "game": "quatro_em_linha", "seat": 2, "ticket": "a.b", "rooms_url": "wss://x"})]
	var access: Dictionary = await _service.request_access("m1")
	assert_eq([_calls[0]["method"], _calls[0]["url"]], [POST, BASE + "/matches/m1/access"])
	assert_eq(access["ticket"], "a.b")
	assert_eq(int(access["seat"]), 2)

	_calls.clear()
	assert_true(await _service.submit_record("g1", "corpo.mac", "copa"))
	assert_eq([_calls[0]["method"], _calls[0]["url"]], [POST, BASE + "/games/g1/record"])
	assert_eq(_body(_calls[0]), {"record": "corpo.mac"})
	assert_eq(_calls.slice(1).map(func(c: Dictionary) -> String: return c["url"]), [BASE + "/me", BASE + "/copa"])

	_calls.clear()
	assert_true(await _service.open_appeal("m1", "  a ficha caiu na coluna errada  ", "copa"))
	assert_eq([_calls[0]["method"], _calls[0]["url"]], [POST, BASE + "/matches/m1/appeal"])
	assert_eq(_body(_calls[0]), {"reason": "a ficha caiu na coluna errada"})


func test_identificadores_vao_codificados_na_rota() -> void:
	await _service.load_detail("../me")
	assert_eq(_last()["url"], BASE + "/..%2Fme", "um slug não muda de rota")


# --------------------------------------------------------------- cabeçalhos

func test_consulta_publica_sem_conta_nao_leva_authorization() -> void:
	await _service.load_catalog()
	await _service.load_detail("copa")
	await _service.load_stage("copa", "d1")
	await _service.load_standings("copa", "d1")
	assert_eq(_calls.size(), 4)
	for sent: Dictionary in _calls:
		assert_eq(_authorization(sent), "", sent["url"])
		assert_true("Accept: application/json" in sent["headers"])


func test_com_conta_toda_chamada_leva_o_bearer_do_friends_service() -> void:
	FriendsService._token = TOKEN
	assert_true(_service.has_account())
	await _service.load_catalog()
	await _service.load_mine()
	await _service.confirm_presence("copa", "d1")
	await _service.request_access("m1")
	assert_eq(_calls.size(), 6, "catálogo, /me, presença com as duas releituras e acesso")
	for sent: Dictionary in _calls:
		assert_eq(_authorization(sent), "Authorization: Bearer " + TOKEN, sent["url"])


func test_rota_de_conta_sem_conta_nao_chega_ao_servidor() -> void:
	assert_false(await _service.load_mine())
	assert_false(await _service.register("copa", "d1", 1))
	assert_false(await _service.withdraw("copa", "d1"))
	assert_false(await _service.confirm_presence("copa", "d1"))
	assert_false(await _service.set_tv("copa", "d1", true, true))
	assert_false(await _service.load_match("m1"))
	assert_eq(await _service.request_access("m1"), {})
	assert_false(await _service.submit_record("g1", "a.b"))
	assert_false(await _service.open_appeal("m1", "motivo"))
	assert_eq(_calls, [], "nenhuma chamada sai sem conta")
	assert_eq(_failures.size(), 9)
	for key: String in _failures:
		assert_eq(key, "CHAMP_ERR_ACCOUNT")


# ------------------------------------------------------------------ envelope

func test_sucesso_exige_2xx_e_data() -> void:
	_queue = [[200, JSON.stringify({"status": "success"})], [200, "<html>"], [204, ""]]
	for i in 3:
		assert_false(await _service.load_catalog(), "resposta %d" % i)
	assert_eq(_failures, ["CHAMP_ERR_SERVER", "CHAMP_ERR_SERVER", "CHAMP_ERR_SERVER"])
	assert_false(_service.catalog.has("abertos"))


func test_o_detalhe_vira_evento_regulamento_e_divisoes() -> void:
	_queue = [_ok({
		"event": {"slug": "copa", "name": "Copa de Quatro em Linha", "summary": "Resumo", "timezone": "America/Sao_Paulo", "status": "published"},
		"regulation": {"version": 4, "body": "Texto"},
		"divisions": [
			{"id": "d1", "name": "Principal", "game": "quatro_em_linha", "format": "knockout", "best_of": 3,
				"capacity": 16, "registered": 9, "waitlist": true, "window": "open", "status": "open",
				"registration_opens_at": 100, "registration_closes_at": 200, "checkin_opens_at": 300,
				"checkin_closes_at": 400, "starts_at": 500, "tolerance_minutes": 10},
			{"id": "d2", "game": "jogo_da_velha", "format": "league", "capacity": 4, "registered": 4,
				"waitlist": true, "window": "full"},
			{"id": "d3", "game": "jogo_da_velha", "format": "league", "capacity": 4, "registered": 4,
				"waitlist": false, "window": "full"},
			{"id": "d4", "window": "closed", "my": {"state": "table_ready", "final_rank": null,
				"registration": {"id": "r1", "status": "active", "queue_position": null, "regulation_version": 4,
					"tv": {"broadcast": true, "listed": false}, "checked_in_at": 350},
				"presence": {"opens_at": 300, "closes_at": 400},
				"next": {"match_id": "m1", "game_id": "g1", "round": "Semifinal", "scheduled_at": 600, "deadline_at": 1200,
					"opponent": {"handle": "Coruja 2718", "avatar": "torre", "player_id": "vaza"},
					"series": {"best_of": 3, "wins_me": 1, "wins_opponent": 0, "draws": 2}}}},
		]})]
	assert_true(await _service.load_detail("copa"))
	var event: Dictionary = _service.details["copa"]
	assert_eq([event["slug"], event["name"], event["summary"]], ["copa", "Copa de Quatro em Linha", "Resumo"])
	assert_eq(event["regulation"], {"version": 4, "body": "Texto"})
	var first: Dictionary = event["divisions"][0]
	assert_eq([first["id"], first["format"], first["best_of"], first["capacity"], first["registered"]],
		["d1", "knockout", 3, 16, 9])
	assert_eq([first["registration_closes_at"], first["checkin_opens_at"], first["starts_at"]], [200, 300, 500])
	assert_eq(first["my"]["state"], "can_register", "sem bloco `my`, a janela aberta vira a porta de entrada")
	assert_eq(event["divisions"][1]["my"]["state"], "can_join_waitlist", "lotada com fila")
	assert_eq(event["divisions"][2]["my"]["state"], "none", "lotada sem fila")
	var my: Dictionary = event["divisions"][3]["my"]
	assert_eq(my["state"], "table_ready")
	assert_eq(my["registration"]["broadcast"], true)
	assert_eq(my["registration"]["listed"], false)
	assert_eq(my["presence"], {"opens_at": 300, "closes_at": 400})
	assert_eq(my["next"]["opponent"], {"handle": "Coruja 2718", "avatar": "torre"}, "só o retrato público")
	assert_eq([my["next"]["match_id"], my["next"]["round"], my["next"]["deadline_at"]], ["m1", "Semifinal", 1200])
	assert_eq([my["next"]["best_of"], my["next"]["wins_me"], my["next"]["wins_opponent"], my["next"]["draws"]], [3, 1, 0, 2])


func test_catalogo_minhas_fase_e_classificacao() -> void:
	_service.bearer_override = TOKEN
	_queue = [
		_ok({"championships": [{"slug": "a", "name": "A", "divisions": [{"id": "d1", "window": "open"}]}, {"name": "sem slug"}]}),
		_ok({"registrations": [
			{"championship": {"slug": "a", "name": "A"}, "division": {"id": "d1", "my": {"state": "registered"}}},
			{"championship": {"slug": "b", "name": "B"}, "division": {"id": "d9"}, "my": {"state": "presence_open"}}]}),
		_ok({"format": "knockout", "rounds": [{"number": 1, "matches": [
			{"id": "m1", "status": "official", "scheduled_at": 10, "a": {"handle": "Torre 1234", "avatar": "dado"},
				"b": {"kind": "bye"}, "wins_a": 2, "wins_b": 0, "draws": 0, "winner": "a", "walkover": null},
			{"id": "m2", "status": "waiting", "a": {"kind": "winner_of", "match": "m1"}, "b": null}]}]}),
		_ok({"standings": [{"rank": 1, "handle": "Torre 1234", "avatar": "dado", "played": 2, "wins": 2, "draws": 0,
			"losses": 0, "balance": 3, "points": 6}, {"handle": "Lobo 1", "wins": 0, "draws": 1, "losses": 1, "points": 1}]}),
	]
	await _service.load_catalog()
	assert_eq(_service.catalog["abertos"].size(), 1, "evento sem slug não entra")
	await _service.load_mine()
	assert_true(_service.mine_loaded)
	assert_eq(_service.mine.map(func(e: Dictionary) -> Array: return [e["slug"], e["division"]["id"], e["division"]["my"]["state"]]),
		[["a", "d1", "registered"], ["b", "d9", "presence_open"]])
	await _service.load_stage("a", "d1")
	var pairs: Array = _service.stages["a/d1"]["rounds"][0]["matches"]
	assert_eq(pairs[0]["a"], {"kind": "player", "handle": "Torre 1234", "avatar": "dado"})
	assert_eq(pairs[0]["b"]["kind"], "bye")
	assert_eq([pairs[0]["winner"], pairs[0]["walkover"]], ["a", ""])
	assert_eq([pairs[1]["a"]["kind"], pairs[1]["b"]["kind"], pairs[1]["winner"]], ["open", "open", ""])
	await _service.load_standings("a", "d1")
	var rows: Array = _service.standings["a/d1"]
	assert_eq([rows[0]["rank"], rows[0]["played"], rows[0]["balance"], rows[0]["points"]], [1, 2, 3, 6])
	assert_eq([rows[1]["rank"], rows[1]["played"]], [2, 2], "o que falta é derivado, não inventado")


# --------------------------------------------------------------------- erros

func test_codigos_do_contrato_viram_chaves() -> void:
	_service.bearer_override = TOKEN
	var cases := {
		"conta_necessaria": [403, "CHAMP_ERR_ACCOUNT"],
		"sem_permissao": [403, "CHAMP_ERR_FORBIDDEN"],
		"mesa_indisponivel": [409, "CHAMP_ERR_TABLE"],
		"partida_encerrada": [409, "CHAMP_ERR_GAME_OVER"],
		"campeonatos_indisponiveis": [503, "CHAMP_ERR_OFF"],
		"divisao_lotada": [409, "CHAMP_ERR_FULL"],
		"regulamento_desatualizado": [409, "CHAMP_ERR_REGULATION"],
		"outra_divisao": [409, "CHAMP_ERR_OTHER_DIVISION"],
		"revisao_desatualizada": [409, "CHAMP_ERR_STALE"],
	}
	for code: String in cases:
		_queue = [_refused(cases[code][0], code)]
		assert_false(await _service.confirm_presence("copa", "d1"))
		assert_eq(_failures.back(), cases[code][1], code)
		assert_eq(_service.last_error, cases[code][1])
	assert_eq(cases.keys(), SERVICE.ERRORS.keys(), "todo código mapeado tem um caso")
	var by_status := {401: "CHAMP_ERR_SESSION", 403: "CHAMP_ERR_FORBIDDEN", 404: "CHAMP_ERR_NOT_FOUND",
		409: "CHAMP_ERR_STALE", 422: "CHAMP_ERR_INVALID", 429: "CHAMP_ERR_RATE", 500: "CHAMP_ERR_SERVER",
		0: "CHAMP_ERR_SERVER"}
	for status: int in by_status:
		_queue = [_refused(status, "codigo_que_o_app_nao_conhece")]
		assert_false(await _service.load_catalog())
		assert_eq(_failures.back(), by_status[status], str(status))


func test_toda_chave_de_erro_tem_texto_nos_tres_idiomas() -> void:
	var words := TEXT.new()
	var keys: Array = SERVICE.ERRORS.values() + SERVICE.BY_STATUS.values() + ["CHAMP_ERR_SERVER", "CHAMP_ERR_ACCOUNT"]
	for locale in ["pt_BR", "en", "es"]:
		TranslationServer.set_locale(locale)
		for key: String in keys:
			assert_ne(words.message(key), key, "%s em %s" % [key, locale])
			assert_ne(words.message(key), "", "%s em %s" % [key, locale])


func test_um_401_nao_apaga_a_conta_por_este_servico() -> void:
	FriendsService._token = TOKEN
	_queue = [_refused(401, "nao_autenticado")]
	assert_false(await _service.load_mine())
	assert_eq(_failures, ["CHAMP_ERR_SESSION"])
	assert_true(FriendsService.has_account(), "o serviço de campeonatos não apaga a conta")
	assert_eq(FriendsService.bearer(), TOKEN)
	await wait_process_frames(3)
	assert_true(_friends_calls.any(func(c: Dictionary) -> bool: return c["url"].ends_with("/players/me")),
		"quem confere a conta é o dono dela")
	assert_true(FriendsService.has_account(), "a conta existe: o dono confirmou e ela fica")


func test_quem_decide_que_a_conta_acabou_e_o_friends_service() -> void:
	FriendsService._token = TOKEN
	_friends_status = 401
	_queue = [_refused(401, "nao_autenticado")]
	assert_false(await _service.load_mine())
	assert_true(FriendsService.has_account(), "ainda não: este serviço só avisa")
	await wait_process_frames(3)
	assert_false(FriendsService.has_account(), "o dono conferiu e a conta não existe mais")


# -------------------------------------------------------------------- relógio

func test_o_relogio_do_servidor_vale_para_a_contagem() -> void:
	assert_eq(_service.now(), 1000, "antes da primeira resposta vale o relógio daqui")
	await _service.load_catalog()
	assert_eq(_service.now(), 5000, "depois vale o do servidor")
	_local += 30.0
	assert_eq(_service.now(), 5030, "e anda com o relógio daqui")
	assert_eq(_service.remaining(5100), 70)
	assert_eq(_service.remaining(5030), 0)
	assert_eq(_service.remaining(4000), 0, "nunca negativo")
	# O aparelho com a hora errada não muda a contagem.
	_local = 900000.0
	_server = 5100
	await _service.load_catalog()
	assert_eq(_service.remaining(5160), 60)


func test_a_ida_e_a_volta_da_chamada_entram_no_ajuste() -> void:
	_travel = 4.0
	await _service.load_catalog()
	assert_eq(_service.now(), 5002, "a resposta foi escrita no meio do caminho")


func test_erro_nao_mexe_no_relogio() -> void:
	await _service.load_catalog()
	_server = 9999
	_queue = [_refused(404, "")]
	await _service.load_detail("nada")
	assert_eq(_service.now(), 5000)


# ----------------------------------------------------------------- sem rede

func test_falha_de_rede_marca_o_servidor_fora() -> void:
	_queue = [[0, ""]]
	assert_false(await _service.load_catalog())
	assert_true(_service.unreachable)
	assert_false(_service.uncertain, "leitura perdida não deixa dúvida")
	assert_eq(_failures, ["CHAMP_ERR_SERVER"])
	assert_true(await _service.load_catalog())
	assert_false(_service.unreachable)
	assert_eq(_service.last_error, "")


func test_escrita_sem_resposta_nao_se_repete_e_oferece_a_releitura() -> void:
	_service.bearer_override = TOKEN
	_queue = [[0, ""]]
	assert_false(await _service.register("copa", "d1", 2))
	assert_eq(_calls.size(), 1, "a escrita não é repetida às cegas")
	assert_true(_service.uncertain)
	assert_true(_service.unreachable)
	_calls.clear()
	assert_true(await _service.reload_official("copa"))
	assert_eq(_calls.map(func(c: Dictionary) -> Array: return [c["method"], c["url"]]),
		[[GET, BASE + "/me"], [GET, BASE + "/copa"]], "a saída é ler o estado oficial")
	assert_false(_service.uncertain)


func test_recusa_do_servidor_nao_deixa_duvida() -> void:
	_service.bearer_override = TOKEN
	_queue = [_refused(503, "campeonatos_indisponiveis")]
	assert_false(await _service.confirm_presence("copa", "d1"))
	assert_false(_service.uncertain, "o servidor respondeu: nada foi gravado")
	_queue = [[502, "<html>"]]
	assert_false(await _service.confirm_presence("copa", "d1"))
	assert_true(_service.uncertain, "erro de borda sem código pode ter passado")


func test_dois_toques_mandam_uma_escrita_so() -> void:
	_service.bearer_override = TOKEN
	_slow = true
	_service.confirm_presence("copa", "d1")
	assert_true(_service.busy)
	assert_false(await _service.confirm_presence("copa", "d1"), "a segunda não sai")
	await wait_process_frames(6)
	assert_false(_service.busy)
	assert_eq(_calls.filter(func(c: Dictionary) -> bool: return c["method"] == POST).size(), 1)


func test_o_registro_fica_guardado_ate_o_servidor_responder() -> void:
	_service.bearer_override = TOKEN
	_queue = [[0, ""]]
	assert_false(await _service.submit_record("g1", "corpo.mac", "copa"))
	assert_eq(SERVICE.pending_record, {"game_id": "g1", "record": "corpo.mac", "slug": "copa"})
	assert_true(_service.uncertain)
	assert_eq(_calls.size(), 1)
	assert_true(await _service.submit_record("g1", "corpo.mac", "copa"))
	assert_eq(SERVICE.pending_record, {}, "entregue")
	_queue = [_refused(422, "registro_rejeitado")]
	assert_false(await _service.submit_record("g1", "outro.mac", "copa"))
	assert_eq(SERVICE.pending_record, {}, "recusado não adianta reenviar")
	assert_eq(_failures.back(), "CHAMP_ERR_INVALID")


func test_avisa_quando_muda() -> void:
	watch_signals(_service)
	await _service.load_catalog()
	assert_signal_emitted(_service, "changed")
	assert_signal_not_emitted(_service, "failed")
	assert_false(_service.busy)
