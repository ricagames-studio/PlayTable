extends GutTest

signal released

## As telas dos Campeonatos contra um servidor de mentira: o botão principal
## segue o estado do servidor, a inscrição pede conta, aceite e TV em separado,
## o Voltar desfaz uma vista por vez e tudo cabe nas telas da casa.

const SCENE := "res://core/telas/ChampionshipScreen.tscn"
const HOME := "res://core/telas/MainMenu.tscn"
const SCREEN := preload("res://core/telas/ChampionshipScreen.gd")
const SERVICE := preload("res://core/services/ChampionshipService.gd")
const REHEARSAL := preload("res://core/telas/ChampionshipRehearsal.gd")
const SHEETS := preload("res://core/telas/ChampionshipSheets.gd")
const BASE := "https://games.ricasolucoes.com.br/api/v1/championships"
const CUP := "copa-quatro-em-linha"
const LEAGUE := "liga-jogo-da-velha"
const NOW := 1800000000
const TOKEN := "t"
const GET := HTTPClient.METHOD_GET
const POST := HTTPClient.METHOD_POST

## As mesmas telas que a régua de `test_hub.gd` mede.
const SCREENS := [
	Vector2(360, 800), Vector2(375, 812), Vector2(390, 844), Vector2(430, 932),
	Vector2(768, 1024), Vector2(820, 1180), Vector2(1024, 768), Vector2(844, 390),
]
const DESKTOP := [
	Vector2(1024, 768), Vector2(1152, 648), Vector2(1280, 800),
	Vector2(1280, 720), Vector2(1366, 768), Vector2(1600, 900), Vector2(1920, 1080),
	Vector2(3440, 1440), Vector2(3840, 2160),
]

var _server: RefCounted
var _calls: Array = []
var _friends_calls: Array = []
## Pedaço de URL -> resposta forçada, usada uma vez.
var _forced: Dictionary = {}
var _down := false
var _slow := false
## Segura a resposta até `released`, para ver a tela esperando.
var _hold := false
var _bearer := TOKEN
var _local := float(NOW)
var _destinations: Array[String] = []
var _requests: Array = []
var _locale: String
var _inspected := 0


func before_each() -> void:
	_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("pt_BR")
	OS.set_environment("PLAYTABLE_CHAMPIONSHIPS", "1")
	OS.set_environment("PLAYTABLE_CHAMPIONSHIPS_API", "")
	OS.set_environment("PLAYTABLE_FRIENDS", "1")
	_server = REHEARSAL.new("can_register", "list")
	_calls = []
	_friends_calls = []
	_forced = {}
	_down = false
	_slow = false
	_hold = false
	_bearer = TOKEN
	_local = float(NOW)
	_destinations = []
	_requests = []
	SCREEN.table = {}
	SCREEN.resume = []
	SERVICE.pending_record = {}
	FriendsService.transport = _friends_answer
	SceneManager.scene_changing.connect(_note)
	SceneManager.scene_swapper = func(scene: Node) -> void: scene.free()


func after_each() -> void:
	FriendsService.transport = func(_m: int, _u: String, _h: PackedStringArray, _b: String) -> Array: return [0, ""]
	FriendsService._forget()
	await wait_process_frames(3)
	FriendsService.transport = Callable()
	OS.set_environment("PLAYTABLE_CHAMPIONSHIPS", "")
	OS.set_environment("PLAYTABLE_FRIENDS", "")
	SceneManager.scene_changing.disconnect(_note)
	SceneManager.scene_swapper = Callable()
	SCREEN.table = {}
	SCREEN.resume = []
	SERVICE.pending_record = {}
	NetworkManager.leave()
	TranslationServer.set_locale(_locale)


func _note(path: String) -> void:
	_destinations.append(path)


## O servidor de mentira: o exemplo do ensaio, com as chamadas anotadas, falhas
## sob encomenda e o bloco `my` só para quem manda o Bearer.
func _answer(method: int, url: String, headers: PackedStringArray, body: String) -> Array:
	_calls.append({"method": method, "url": url, "headers": headers, "body": body})
	if _slow:
		await get_tree().process_frame
	if _hold:
		await released
	if _down:
		return [0, ""]
	for piece: String in _forced:
		if url.contains(piece):
			var forced: Array = _forced[piece]
			_forced.erase(piece)
			return forced
	var out: Array = _server.answer(method, url, headers, body)
	var signed := false
	for header in headers:
		signed = signed or header.begins_with("Authorization: Bearer ")
	if not signed and out[0] == 200:
		out[1] = out[1].replace("\"my\":", "\"mine_hidden\":")
	return out


func _friends_answer(method: int, url: String, _headers: PackedStringArray, body: String) -> Array:
	_friends_calls.append({"method": method, "url": url, "body": body})
	if url.ends_with("/api/v2/friends"):
		return [200, JSON.stringify({"online": [], "invites": [], "sent": false})]
	var data := {"me": {"id": "01jfqk7z3v0000000000000001", "handle": "Torre 1234", "avatar": "dado", "friend_code": "ABCDEFGH"},
		"friends": [], "received": [], "sent": [], "blocked": [], "ticket": "x.y", "ticket_seconds": 900}
	if url.ends_with("/players"):
		data["token"] = "c".repeat(64)
	return [200, JSON.stringify({"status": "success", "data": data})]


func _refused(status: int, code: String) -> Array:
	return [status, JSON.stringify({"erro": {"codigo": code, "mensagem": "x"}})]


func _open(args := {}, extent := Vector2i(720, 1280)) -> Control:
	var view := SubViewport.new()
	view.size = extent
	add_child_autofree(view)
	var screen: Control = (load(SCENE) as PackedScene).instantiate()
	if not args.is_empty():
		screen.on_scene_args(args)
	view.add_child(screen)
	# O serviço nasce no `_ready`; a primeira chamada só sai no fim do quadro.
	screen.service.transport = _answer
	screen.service.clock = func() -> float: return _local
	screen.service.bearer_override = _bearer
	screen.text.bias_override = 0
	screen.table_requested.connect(func(access: Dictionary) -> void: _requests.append(access))
	await wait_process_frames(6)
	return screen


func _detail(state: String) -> Control:
	_server.state = state
	return await _open({"slug": CUP, "division": "principal"})


func _press(host: Node, id: String) -> void:
	var button := host.find_child(id, true, false) as Button
	assert_not_null(button, id)
	if button != null:
		button.pressed.emit()
	await wait_process_frames(6)


func _text_of(host: Node, id: String) -> String:
	var node := host.find_child(id, true, false)
	assert_not_null(node, id)
	return str(node.text) if node != null else ""


func _urls(method := -1) -> Array:
	return _calls.filter(func(c: Dictionary) -> bool: return method == -1 or c["method"] == method) \
		.map(func(c: Dictionary) -> String: return c["url"].trim_prefix(BASE))


func _key(view: Viewport, code: Key) -> void:
	var key := InputEventKey.new()
	key.keycode = code
	key.pressed = true
	view.push_input(key)
	key = key.duplicate()
	key.pressed = false
	view.push_input(key)


# ------------------------------------------------------------------ bandeira

func test_desligado_nao_aparece_nem_chama_o_servidor() -> void:
	OS.set_environment("PLAYTABLE_CHAMPIONSHIPS", "0")
	var screen := await _open()
	assert_eq(_calls, [], "com a bandeira desligada a tela não fala com o servidor")
	assert_eq(_text_of(screen, "EstadoCampeonato"), "Campeonatos indisponíveis no momento.")
	assert_true((screen.find_child("BtnAtualizar", true, false) as Button).disabled)
	var menu: Control = add_child_autofree((load(HOME) as PackedScene).instantiate())
	await wait_process_frames(3)
	assert_null(menu.find_child("BtnCampeonatos", true, false), "nem a porta aparece no Início")


func test_a_porta_do_inicio_leva_aos_campeonatos() -> void:
	var view := SubViewport.new()
	view.size = Vector2i(720, 1560)
	add_child_autofree(view)
	var menu: Control = (load(HOME) as PackedScene).instantiate()
	view.add_child(menu)
	await wait_process_frames(4)
	assert_eq(_text_of(menu, "BtnCampeonatos").length(), 0, "a porta é um cartão, com o texto dentro")
	assert_string_contains((menu.find_child("BtnCampeonatos", true, false) as Button).accessibility_name, "Campeonatos")
	await _press(menu, "BtnCampeonatos")
	await wait_until(func() -> bool: return not SceneManager.is_navigating(), 3.0)
	assert_eq(_destinations, [SCENE] as Array[String])


# --------------------------------------------------------------------- lista

func test_lista_carregando_vazia_sem_conexao_e_tentar_de_novo() -> void:
	_bearer = ""
	_slow = true
	_down = true
	var screen := await _open()
	assert_eq(_text_of(screen, "EstadoCampeonato"), "Sem conexão com o servidor.")
	assert_null(screen.find_child("Campeonato_" + CUP, true, false))
	_slow = false
	_down = false
	await _press(screen, "BtnTentarDeNovo")
	assert_not_null(screen.find_child("Campeonato_" + CUP, true, false), "a lista aparece depois do Tentar de novo")
	assert_null(screen.find_child("BtnTentarDeNovo", true, false))
	_server.view = "empty"
	await _press(screen, "BtnAtualizar")
	assert_eq(_text_of(screen, "EstadoCampeonato"), "Nenhum campeonato com inscrição aberta agora.")


func test_enquanto_a_resposta_nao_chega_a_lista_diz_carregando() -> void:
	_bearer = ""
	_hold = true
	var screen := await _open()
	assert_eq(_calls.size(), 1, "a chamada saiu")
	assert_true(screen.service.busy)
	assert_eq(_text_of(screen, "EstadoCampeonato"), "Carregando…")
	assert_null(screen.find_child("BtnTentarDeNovo", true, false), "esperar não é erro")
	_hold = false
	released.emit()
	await wait_process_frames(6)
	assert_not_null(screen.find_child("Campeonato_" + CUP, true, false))
	assert_null(screen.find_child("EstadoCampeonato", true, false))


func test_erro_do_servidor_aparece_com_o_tentar_de_novo() -> void:
	_bearer = ""
	_forced["/?estado=abertos"] = _refused(429, "muitas")
	var screen := await _open()
	assert_eq(_text_of(screen, "EstadoCampeonato"), "Muitas tentativas. Espere um pouco.")
	assert_not_null(screen.find_child("BtnTentarDeNovo", true, false))


func test_abertos_mostra_jogo_formato_prazo_e_vagas() -> void:
	_bearer = ""
	var screen := await _open()
	assert_eq(_urls(), ["/?estado=abertos"], "sem conta a lista só consulta o catálogo")
	var row := screen.find_child("Campeonato_" + CUP, true, false) as Button
	assert_not_null(row)
	var said: String = row.accessibility_name
	for piece in ["Copa de Quatro em Linha", "Mata-mata melhor de 3", "Inscrições até 17 jan, 19:00", "Vagas: 11 de 16"]:
		assert_string_contains(said, piece)
	assert_string_contains((screen.find_child("Campeonato_" + LEAGUE, true, false) as Button).accessibility_name, "2 divisões")
	await _press(screen, "Campeonato_" + CUP)
	assert_eq(_text_of(screen, "TituloDaVista"), "Copa de Quatro em Linha")
	assert_eq(_text_of(screen, "BtnPrincipal"), "Inscrever-me")


func test_meus_campeonatos_pede_a_conta_e_depois_lista() -> void:
	_bearer = ""
	var screen := await _open()
	await _press(screen, "Aba_mine")
	assert_not_null(screen.find_child("BtnAtivarContaLista", true, false))
	assert_false(_urls().has("/me"), "sem conta não se pede /me")
	assert_eq(_friends_calls, [], "abrir a aba não cria conta")
	await _press(screen, "BtnAtivarContaLista")
	assert_true(FriendsService.has_account())
	assert_true(_urls().has("/me"))
	assert_not_null(screen.find_child("Inscricao_%s_ouro" % LEAGUE, true, false))
	assert_null(screen.find_child("BtnAtivarContaLista", true, false))


func test_meus_campeonatos_mostra_o_estado_de_cada_inscricao() -> void:
	_server.state = "presence_open"
	var screen := await _open()
	await _press(screen, "Aba_mine")
	var row := screen.find_child("Inscricao_%s_principal" % CUP, true, false) as Button
	assert_not_null(row)
	assert_string_contains(row.accessibility_name, "Confirmar presença")
	assert_string_contains(row.accessibility_name, "Confirme até 08:25")
	_server.view = "empty"
	await _press(screen, "BtnAtualizar")
	assert_eq(_text_of(screen, "EstadoCampeonato"), "Você ainda não se inscreveu em nenhum campeonato.")


# --------------------------------------------------- o botão segue o servidor

func test_cada_estado_do_servidor_tem_rotulo_legenda_e_desenho() -> void:
	# estado -> [rótulo exato, botão ativo, pedaço da legenda]
	var expected := {
		"can_register": ["Inscrever-me", true, "Inscrições até 17 jan, 19:00"],
		"can_join_waitlist": ["Entrar na fila de espera", true, "fila de espera"],
		"waitlisted": ["Na fila de espera", false, "Posição 2 na fila de espera"],
		"registered": ["Inscrição confirmada", false, "Presença abre em 01:23:45"],
		"presence_open": ["Confirmar presença", true, "Confirme até 08:25"],
		"present": ["Aguardando adversário", false, "Presença confirmada"],
		"awaiting_opponent": ["Aguardando adversário", false, "Próxima partida: 15 jan, 10:00"],
		"table_ready": ["Entrar na mesa", true, "Tolerância: 00:08:00"],
		"under_review": ["Em análise", false, "arbitragem"],
		"eliminated": ["Encerrado", false, "Posição final: 5"],
		"finished": ["Encerrado", false, "Posição final: 1"],
		"withdrawn": ["Você desistiu", false, "abriu mão"],
		"removed": ["Inscrição removida", false, "organização"],
		"no_show": ["Presença não confirmada", false, "prazo"],
		"none": ["Inscrições encerradas", false, "terminou"],
	}
	var looks := {}
	for state: String in expected:
		var screen := await _detail(state)
		var main := screen.find_child("BtnPrincipal", true, false) as Button
		assert_not_null(main, state)
		assert_eq(main.text, expected[state][0], state)
		assert_eq(not main.disabled, expected[state][1], "%s: botão ativo" % state)
		assert_eq(main.get_meta(&"state"), state)
		assert_string_contains(_text_of(screen, "LinhaPrincipal"), expected[state][2])
		var drawing := screen.find_child("DesenhoDoEstado", true, false) as Control
		looks["%s/%s/%s" % [main.text, drawing.get_meta(&"glyph"), main.disabled]] = state
		screen.get_parent().queue_free()
		await wait_process_frames(3)
	# "present" e "awaiting_opponent" são o mesmo rótulo por contrato; os outros
	# se distinguem por texto, desenho ou botão ativo, não só por cor.
	assert_eq(looks.size(), expected.size() - 1)


func test_confirmar_presenca_chama_o_servidor_e_segue_o_estado_novo() -> void:
	var screen := await _detail("presence_open")
	_calls.clear()
	await _press(screen, "BtnPrincipal")
	assert_eq(_urls(POST), ["/%s/divisions/principal/presence" % CUP])
	assert_eq(_urls(GET), ["/" + CUP], "depois da escrita vem a leitura do estado oficial")
	assert_eq(_text_of(screen, "BtnPrincipal"), "Aguardando adversário")
	assert_false(screen.find_child("AvisoCampeonato", true, false).visible)


func test_erro_de_uma_acao_aparece_e_o_botao_continua() -> void:
	var screen := await _detail("presence_open")
	_forced["/presence"] = _refused(403, "sem_permissao")
	await _press(screen, "BtnPrincipal")
	assert_eq(_text_of(screen, "AvisoCampeonato"), "Esta ação não é permitida para a sua conta.")
	assert_true(screen.find_child("AvisoCampeonato", true, false).is_visible_in_tree())
	assert_eq(_text_of(screen, "BtnPrincipal"), "Confirmar presença")
	assert_false((screen.find_child("BtnPrincipal", true, false) as Button).disabled)


func test_entrar_na_mesa_pede_o_acesso_e_entrega_num_ponto_so() -> void:
	var screen := await _detail("table_ready")
	_calls.clear()
	await _press(screen, "BtnPrincipal")
	assert_eq(_urls(POST), ["/matches/%s/access" % REHEARSAL.MATCH])
	assert_eq(_requests.size(), 1, "um sinal por entrada")
	var access: Dictionary = _requests[0]
	assert_eq([access["game"], int(access["seat"]), access["ticket"]], ["quatro_em_linha", 1, "ensaio.ensaio"])
	assert_eq([access["match_id"], access["slug"], access["division"]], [REHEARSAL.MATCH, CUP, "principal"])
	assert_eq(SCREEN.table, access, "a próxima onda lê o acesso daqui")
	assert_eq(SCREEN.resume.back()["view"], "detail", "e a volta da mesa sabe onde a pessoa estava")
	assert_eq(_text_of(screen, "AvisoCampeonato"), "Abrindo a mesa…")


func test_mesa_indisponivel_nao_entra() -> void:
	var screen := await _detail("table_ready")
	_forced["/access"] = _refused(409, "mesa_indisponivel")
	await _press(screen, "BtnPrincipal")
	assert_eq(_requests, [])
	assert_eq(SCREEN.table, {})
	assert_eq(_text_of(screen, "AvisoCampeonato"), "A mesa ainda não está disponível.")


# ----------------------------------------------------------------- inscrição

func test_inscricao_sem_conta_pede_a_ativacao_explicita() -> void:
	_bearer = ""
	PlayerProfile.set_nickname("Segredo")
	var screen := await _detail("can_register")
	assert_eq(_text_of(screen, "BtnPrincipal"), "Inscrever-me", "sem conta a porta vem da janela de inscrição")
	for sent: Dictionary in _calls:
		assert_false("Authorization" in "".join(sent["headers"]), "consulta pública sem conta")
	_calls.clear()
	await _press(screen, "BtnPrincipal")
	assert_eq(_text_of(screen, "BtnAtivarConta"), "Ativar conta Rica Games")
	assert_null(screen.find_child("BtnConfirmarInscricao", true, false), "sem conta não há o que confirmar")
	assert_null(screen.find_child("ChkAceite", true, false))
	assert_eq(_urls(POST), [], "nada é enviado antes da conta")
	assert_eq(_friends_calls, [], "abrir a folha não cria conta")
	await _press(screen, "BtnAtivarConta")
	assert_true(FriendsService.has_account(), "a conta nasce pelo fluxo do FriendsService")
	assert_not_null(screen.find_child("ChkAceite", true, false), "com a conta vem o aceite")
	assert_not_null(screen.find_child("BtnConfirmarInscricao", true, false))
	assert_eq(_urls(POST), [], "ativar a conta não inscreve")
	await _press(screen, "ChkAceite")
	await _press(screen, "BtnConfirmarInscricao")
	var sent: Dictionary = _calls.filter(func(c: Dictionary) -> bool: return c["method"] == POST)[0]
	assert_true("Authorization: Bearer " + "c".repeat(64) in sent["headers"], "a identidade é a conta, não o apelido")
	for call: Dictionary in _calls + _friends_calls:
		assert_false(str(call["body"]).contains("Segredo"), "o apelido não sai do aparelho")
	PlayerProfile.stats.erase("nickname")


func test_aceite_do_regulamento_e_tv_sao_escolhas_separadas() -> void:
	var screen := await _detail("can_register")
	_calls.clear()
	await _press(screen, "BtnPrincipal")
	var confirm := screen.find_child("BtnConfirmarInscricao", true, false) as Button
	var accept := screen.find_child("ChkAceite", true, false) as Button
	var show := screen.find_child("ChkTransmitir", true, false) as Button
	var list := screen.find_child("ChkListar", true, false) as Button
	assert_eq(confirm.text, "Inscrever-me")
	assert_string_contains(accept.accessibility_name, "versão 2")
	assert_true(accept.accessibility_name.ends_with(": desmarcado"))
	assert_false(SHEETS.is_on(accept), "o aceite nasce desmarcado")
	assert_false(SHEETS.is_on(show), "transmitir nasce desligado")
	assert_false(SHEETS.is_on(list), "aparecer na lista nasce desligado")
	assert_true(confirm.disabled, "sem o aceite não há inscrição")
	await _press(screen, "BtnConfirmarInscricao")
	assert_eq(_urls(POST), [])
	# Ligar a TV não aceita o regulamento.
	await _press(screen, "ChkTransmitir")
	assert_true(SHEETS.is_on(show))
	assert_true(confirm.disabled)
	assert_false(SHEETS.is_on(accept))
	# Aceitar o regulamento não liga a TV.
	await _press(screen, "ChkTransmitir")
	await _press(screen, "ChkAceite")
	assert_true(SHEETS.is_on(accept))
	assert_true(accept.accessibility_name.ends_with(": marcado"), "o leitor de tela diz o estado")
	assert_false(SHEETS.is_on(show))
	assert_false(confirm.disabled)
	await _press(screen, "BtnConfirmarInscricao")
	var sent: Dictionary = _calls.filter(func(c: Dictionary) -> bool: return c["method"] == POST)[0]
	assert_eq(sent["url"], BASE + "/%s/divisions/principal/registration" % CUP)
	assert_eq(JSON.parse_string(sent["body"]), {"regulation_version": 2.0, "accept": true, "tv": {"broadcast": false, "listed": false}})
	assert_null(screen.find_child("ChkAceite", true, false), "a folha fecha")
	assert_eq(_text_of(screen, "BtnPrincipal"), "Inscrição confirmada")


func test_as_duas_opcoes_de_tv_vao_como_a_pessoa_marcou() -> void:
	var screen := await _detail("can_register")
	await _press(screen, "BtnPrincipal")
	var list := screen.find_child("ChkListar", true, false) as Button
	assert_true(list.disabled, "lista pública só com a transmissão permitida")
	await _press(screen, "ChkListar")
	assert_false(SHEETS.is_on(list))
	await _press(screen, "ChkTransmitir")
	assert_false(list.disabled)
	assert_false(SHEETS.is_on(list), "permitir a transmissão não põe na lista")
	await _press(screen, "ChkListar")
	await _press(screen, "ChkAceite")
	_calls.clear()
	await _press(screen, "BtnConfirmarInscricao")
	assert_eq(JSON.parse_string(_calls[0]["body"])["tv"], {"broadcast": true, "listed": true})


func test_fila_de_espera_usa_o_rotulo_da_fila() -> void:
	var screen := await _detail("can_join_waitlist")
	await _press(screen, "BtnPrincipal")
	assert_eq(_text_of(screen, "BtnConfirmarInscricao"), "Entrar na fila de espera")
	await _press(screen, "ChkAceite")
	await _press(screen, "BtnConfirmarInscricao")
	assert_eq(_text_of(screen, "BtnPrincipal"), "Na fila de espera")


func test_regulamento_que_mudou_pede_o_aceite_de_novo() -> void:
	var screen := await _detail("can_register")
	await _press(screen, "BtnPrincipal")
	await _press(screen, "ChkAceite")
	_forced["/registration"] = _refused(409, "regulamento_desatualizado")
	_calls.clear()
	await _press(screen, "BtnConfirmarInscricao")
	assert_eq(_urls(GET), ["/" + CUP], "a folha relê o regulamento vigente")
	assert_eq(_text_of(screen, "AvisoFolha"), "O regulamento mudou. Leia a versão nova antes de aceitar.")
	assert_false(SHEETS.is_on(screen.find_child("ChkAceite", true, false)), "o aceite antigo não vale para a versão nova")
	assert_true((screen.find_child("BtnConfirmarInscricao", true, false) as Button).disabled)
	assert_eq(_text_of(screen, "BtnPrincipal"), "Inscrever-me")


func test_inscricao_sem_resposta_nao_se_repete_e_oferece_a_releitura() -> void:
	var screen := await _detail("can_register")
	await _press(screen, "BtnPrincipal")
	await _press(screen, "ChkAceite")
	_down = true
	_calls.clear()
	await _press(screen, "BtnConfirmarInscricao")
	assert_eq(_urls(POST).size(), 1, "a inscrição não é reenviada sozinha")
	assert_eq(_text_of(screen, "AvisoFolha"), "Não deu para falar com o servidor.")
	_down = false
	# O servidor gravou, mas a resposta se perdeu.
	_server.state = "registered"
	screen.voltar_do_aparelho()
	await wait_process_frames(4)
	assert_not_null(screen.find_child("AvisoIncerto", true, false))
	_calls.clear()
	await _press(screen, "BtnRecarregar")
	assert_eq(_urls(POST), [], "recarregar lê; não escreve")
	assert_eq(_urls(GET), ["/me", "/" + CUP])
	assert_eq(_text_of(screen, "BtnPrincipal"), "Inscrição confirmada")
	assert_null(screen.find_child("BtnRecarregar", true, false))


func test_regulamento_mostra_a_versao_e_o_texto() -> void:
	var screen := await _detail("can_register")
	await _press(screen, "BtnRegulamento")
	assert_eq(_text_of(screen, "VersaoRegulamento"), "Versão 2")
	assert_string_contains(_text_of(screen, "TextoRegulamento"), "A inscrição é gratuita")
	assert_true(screen.voltar_do_aparelho())
	await wait_process_frames(3)
	assert_null(screen.find_child("TextoRegulamento", true, false), "o Voltar fecha a folha")
	assert_eq(screen.route.back()["view"], "detail", "e a tela continua onde estava")


func test_desistir_pede_confirmacao() -> void:
	var screen := await _detail("registered")
	_calls.clear()
	await _press(screen, "BtnDesistir")
	assert_eq(_urls(HTTPClient.METHOD_DELETE), [], "tocar em desistir ainda não desiste")
	await _press(screen, "BtnConfirmarDesistencia")
	assert_eq(_urls(HTTPClient.METHOD_DELETE), ["/%s/divisions/principal/registration" % CUP])
	assert_eq(_text_of(screen, "BtnPrincipal"), "Você desistiu")
	assert_null(screen.find_child("BtnDesistir", true, false))


func test_opcoes_de_tv_mudam_depois_da_inscricao() -> void:
	var screen := await _detail("registered")
	await _press(screen, "BtnTV")
	assert_true(SHEETS.is_on(screen.find_child("ChkTransmitir", true, false)), "a folha abre com o que está gravado")
	assert_false(SHEETS.is_on(screen.find_child("ChkListar", true, false)))
	await _press(screen, "ChkListar")
	_calls.clear()
	await _press(screen, "BtnSalvarTV")
	assert_eq(_calls[0]["method"], HTTPClient.METHOD_PUT)
	assert_eq(_calls[0]["url"], BASE + "/%s/divisions/principal/registration/tv" % CUP)
	assert_eq(JSON.parse_string(_calls[0]["body"]), {"broadcast": true, "listed": true})


func test_compartilhar_usa_o_endereco_publico() -> void:
	var screen := await _detail("can_register")
	assert_eq(SERVICE.share_url(CUP), "https://games.ricasolucoes.com.br/campeonatos/" + CUP)
	var copied: Array = []
	screen.copier = func(words: String) -> void: copied.append(words)
	await _press(screen, "BtnCompartilhar")
	assert_eq(copied, ["https://games.ricasolucoes.com.br/campeonatos/" + CUP])
	assert_eq(_text_of(screen, "BtnCompartilhar"), "Link copiado")


func test_divisoes_trocam_o_botao_principal() -> void:
	var screen := await _open({"slug": LEAGUE})
	assert_eq(_text_of(screen, "BtnPrincipal"), "Aguardando adversário", "a primeira divisão é a Ouro")
	assert_eq(_text_of(screen, "FatoFormato"), "Pontos corridos")
	assert_eq(_text_of(screen, "BtnFase"), "Classificação")
	_calls.clear()
	await _press(screen, "Divisao_prata")
	assert_eq(_text_of(screen, "BtnPrincipal"), "Inscrições encerradas")
	assert_eq(_calls, [], "trocar de divisão não chama o servidor")


func test_datas_do_detalhe_saem_no_horario_local() -> void:
	var screen := await _detail("can_register")
	assert_eq(_text_of(screen, "FatoInicio"), "17 jan, 22:00")
	assert_eq(_text_of(screen, "FatoPresenca"), "17 jan, 20:00 – 21:00")
	assert_eq(_text_of(screen, "FatoVagas"), "11 de 16")
	screen.text.bias_override = -180
	screen.render()
	assert_eq(_text_of(screen, "FatoInicio"), "17 jan, 19:00", "o mesmo instante, no fuso do aparelho")


# ------------------------------------------------------------------- relógio

func test_a_contagem_anda_sem_refazer_a_tela() -> void:
	var screen := await _detail("registered")
	var line := screen.find_child("LinhaPrincipal", true, false) as Label
	var main := screen.find_child("BtnPrincipal", true, false) as Button
	assert_eq(line.text, "Presença abre em 01:23:45")
	_calls.clear()
	_local += 5.0
	screen._on_tick()
	assert_eq(line.text, "Presença abre em 01:23:40")
	_local += 55.0
	screen._on_tick()
	await wait_process_frames(3)
	assert_eq(line.text, "Presença abre em 01:22:45")
	assert_true(is_instance_valid(main) and main.is_inside_tree(), "o botão é o mesmo: a tela não foi refeita")
	assert_eq(screen.find_child("LinhaPrincipal", true, false), line)
	assert_eq(_calls, [], "contar não chama o servidor")


func test_a_contagem_usa_o_relogio_do_servidor_e_nao_o_do_aparelho() -> void:
	# O aparelho está uma hora adiantado; o servidor diz que horas são.
	_local = float(NOW + 3600)
	var screen := await _detail("table_ready")
	assert_eq(_text_of(screen, "LinhaPrincipal"), "Tolerância: 00:08:00")
	_local += 30.0
	screen._on_tick()
	assert_eq(_text_of(screen, "LinhaPrincipal"), "Tolerância: 00:07:30")


func test_quando_o_prazo_vira_a_tela_le_o_estado_uma_vez() -> void:
	var screen := await _detail("registered")
	_calls.clear()
	_server.state = "presence_open"
	_local += 5025.0 + 2.0
	screen._on_tick()
	await wait_process_frames(6)
	assert_eq(_urls(), ["/" + CUP], "uma leitura na virada")
	assert_eq(_text_of(screen, "BtnPrincipal"), "Confirmar presença")
	_calls.clear()
	for i in 5:
		_local += 1.0
		screen._on_tick()
	await wait_process_frames(6)
	assert_eq(_calls, [], "e nenhuma leitura em laço depois")


# ------------------------------------------------------- partida e resultado

func test_com_mesa_pronta_a_porta_leva_direto_a_partida() -> void:
	_server.state = "table_ready"
	var screen := await _open()
	assert_eq(_urls().slice(0, 2), ["/me", "/" + CUP], "a porta lê /me e abre o campeonato da mesa pronta")
	assert_eq(screen.route.map(func(at: Dictionary) -> String: return at["view"]), ["list", "detail", "match"])
	assert_eq(_text_of(screen, "TituloDaVista"), "Minha próxima partida")
	assert_eq(_text_of(screen, "NomeAdversario"), "Coruja 2718")
	assert_eq(_text_of(screen, "FatoRodada"), "Quartas de final")
	assert_eq(_text_of(screen, "FatoHorario"), "15 jan, 07:58")
	assert_eq(_text_of(screen, "FatoSerie"), "Melhor de 3")
	assert_eq(_text_of(screen, "FatoPlacar"), "Você 1 × 0 adversário · 1 empate")
	assert_eq(_text_of(screen, "BtnPrincipal"), "Entrar na mesa")
	assert_eq(_text_of(screen, "LinhaPrincipal"), "Tolerância: 00:08:00")
	await _press(screen, "BtnPrincipal")
	assert_eq(_requests.size(), 1)
	assert_eq(SCREEN.resume.back()["view"], "match")


func test_sem_mesa_pronta_a_porta_abre_a_lista() -> void:
	_server.state = "registered"
	var screen := await _open()
	assert_eq(screen.route.size(), 1)
	assert_eq(_urls(), ["/me", "/?estado=abertos"], "/me é lido uma vez só")
	assert_not_null(screen.find_child("Campeonato_" + CUP, true, false))
	assert_eq(_text_of(screen.find_child("Campeonato_" + CUP, true, false), "MeuEstado"), "Inscrição confirmada")


func test_fim_da_mesa_entrega_o_registro_e_mostra_o_resultado() -> void:
	_server.state = "table_ready"
	var screen := await _open()
	await _press(screen, "BtnPrincipal")
	_calls.clear()
	assert_true(await screen.on_table_finished("corpo.assinatura"))
	await wait_process_frames(4)
	assert_eq(_urls(POST), ["/games/01jensaio0partida000000002/record"])
	assert_eq(JSON.parse_string(_calls[0]["body"]), {"record": "corpo.assinatura"})
	assert_eq(_urls(GET), ["/me", "/" + CUP], "e relê o estado oficial")
	assert_eq(_text_of(screen, "BtnPrincipal"), "Em análise")
	assert_true((screen.find_child("BtnPrincipal", true, false) as Button).disabled)
	assert_eq(_text_of(screen, "AvisoCampeonato"), "Registro da partida entregue.")
	assert_eq(SERVICE.pending_record, {})
	# Homologado: o servidor aponta o próximo adversário ou a posição final.
	_server.state = "eliminated"
	await _press(screen, "BtnAtualizar")
	assert_eq(_text_of(screen, "BtnPrincipal"), "Encerrado")
	assert_eq(_text_of(screen, "LinhaPrincipal"), "Posição final: 5")


func test_a_volta_da_mesa_por_argumento_de_cena_entrega_o_registro() -> void:
	SCREEN.table = {"game_id": "g7", "match_id": "m7", "slug": CUP, "division": "principal"}
	SCREEN.resume = [SCREEN.step("list"), SCREEN.step("detail", CUP, "principal"), SCREEN.step("match", CUP, "principal")]
	_server.state = "table_ready"
	var screen := await _open({"record": "corpo.assinatura"})
	assert_eq(_urls(POST), ["/games/g7/record"])
	assert_eq(screen.route.back()["view"], "match")
	assert_eq(_text_of(screen, "BtnPrincipal"), "Em análise")


func test_registro_sem_resposta_fica_guardado_para_reenviar() -> void:
	_server.state = "table_ready"
	var screen := await _open()
	await _press(screen, "BtnPrincipal")
	_down = true
	assert_false(await screen.on_table_finished("corpo.assinatura"))
	await wait_process_frames(4)
	assert_eq(SERVICE.pending_record["record"], "corpo.assinatura", "o registro não se perde")
	assert_not_null(screen.find_child("BtnReenviarRegistro", true, false))
	assert_not_null(screen.find_child("BtnRecarregar", true, false))
	_down = false
	_calls.clear()
	await _press(screen, "BtnReenviarRegistro")
	assert_eq(_urls(POST), ["/games/01jensaio0partida000000002/record"], "reenviar é um toque da pessoa")
	assert_eq(SERVICE.pending_record, {})
	assert_null(screen.find_child("BtnReenviarRegistro", true, false))
	assert_eq(_text_of(screen, "BtnPrincipal"), "Em análise")


func test_contestar_exige_motivo_e_abre_o_recurso() -> void:
	_server.state = "under_review"
	var screen := await _open({"slug": CUP, "division": "principal", "view": "match"})
	assert_eq(_text_of(screen, "BtnPrincipal"), "Em análise")
	_calls.clear()
	await _press(screen, "BtnContestar")
	await _press(screen, "BtnEnviarRecurso")
	assert_eq(_urls(POST), [], "sem motivo não há recurso")
	assert_eq(_text_of(screen, "AvisoFolha"), "Escreva o motivo do recurso.")
	var reason := screen.find_child("MotivoRecurso", true, false) as LineEdit
	reason.text = "A ficha caiu na coluna errada"
	_forced["/appeal"] = [0, ""]
	await _press(screen, "BtnEnviarRecurso")
	assert_eq(reason.text, "A ficha caiu na coluna errada", "o motivo digitado fica quando o envio falha")
	assert_false((screen.find_child("BtnEnviarRecurso", true, false) as Button).disabled)
	_calls.clear()
	await _press(screen, "BtnEnviarRecurso")
	assert_eq(_urls(POST), ["/matches/%s/appeal" % REHEARSAL.MATCH])
	assert_eq(JSON.parse_string(_calls[0]["body"]), {"reason": "A ficha caiu na coluna errada"})
	assert_null(screen.find_child("MotivoRecurso", true, false), "a folha fecha")
	assert_eq(_text_of(screen, "AvisoCampeonato"), "Recurso enviado. O confronto fica em análise.")


# ------------------------------------------------------ chave e classificação

func test_a_chave_e_uma_lista_de_rodadas_e_confrontos() -> void:
	var screen := await _detail("awaiting_opponent")
	assert_eq(_text_of(screen, "BtnFase"), "Chave")
	_calls.clear()
	await _press(screen, "BtnFase")
	assert_eq(_urls(), ["/%s/divisions/principal/stage" % CUP])
	assert_eq(_text_of(screen, "TituloDaVista"), "Chave")
	var rounds := screen.find_child("Rodadas", true, false)
	assert_eq(rounds.get_child_count(), 3)
	var titles: Array = []
	for block in rounds.get_children():
		titles.append((block.get_child(0).get_child(0) as Label).text)
	assert_eq(titles, ["Quartas de final", "Semifinal", "Final"])
	var first := screen.find_child("Confronto_01jensaio0confronto0000001", true, false)
	assert_eq(_text_of(first, "Nome_a"), "Torre 1234")
	assert_eq(_text_of(first, "Nome_b"), "Lobo 4821")
	assert_not_null(first.find_child("Venceu_a", true, false), "o vencedor leva a marca, não só a cor")
	assert_null(first.find_child("Venceu_b", true, false))
	assert_eq(_text_of(first, "Situacao"), "Homologado")
	var waiting := screen.find_child("Confronto_01jensaio0confronto0000006", true, false)
	assert_eq(_text_of(waiting, "Nome_a"), "A definir")
	assert_eq(_text_of(waiting, "Situacao"), "15 jan, 10:00")
	assert_eq(_text_of(screen.find_child("Confronto_01jensaio0confronto0000004", true, false), "Situacao"), "Em análise")


func test_a_classificacao_e_uma_tabela_e_as_rodadas_ficam_ao_lado() -> void:
	var screen := await _open({"slug": LEAGUE, "division": "ouro"})
	_calls.clear()
	await _press(screen, "BtnFase")
	assert_eq(_urls(), ["/%s/divisions/ouro/stage" % LEAGUE, "/%s/divisions/ouro/standings" % LEAGUE])
	assert_eq(_text_of(screen, "TituloDaVista"), "Classificação")
	var table := screen.find_child("TabelaClassificacao", true, false)
	var cells: Array = []
	for cell: Label in table.get_child(0).get_children():
		cells.append(cell.text)
	assert_eq(cells.slice(0, 8), ["#", "Nome", "J", "V", "E", "D", "S", "P"])
	assert_eq(cells.slice(8, 16), ["1", "Coruja 2718", "4", "3", "1", "0", "+3", "10"])
	assert_eq(cells.slice(16, 24), ["2", "Torre 1234 (você)", "4", "3", "0", "1", "+2", "9"])
	assert_eq(cells.slice(40, 48), ["4", "Dama 3141", "4", "1", "1", "2", "-1", "4"], "posição dividida vem do servidor")
	assert_eq(cells.size(), 8 * 7)
	_calls.clear()
	await _press(screen, "Fase_rounds")
	assert_eq(_calls, [], "trocar de aba não chama o servidor")
	assert_eq(_text_of(screen, "TituloDaVista"), "Rodadas")
	assert_eq(screen.find_child("Rodadas", true, false).get_child_count(), 3)


func test_fase_sem_chave_publicada_diz_quando_ela_sai() -> void:
	var screen := await _detail("registered")
	_forced["/stage"] = [200, JSON.stringify({"status": "success", "server_time": NOW, "data": {"format": "knockout", "rounds": []}})]
	await _press(screen, "BtnFase")
	assert_eq(_text_of(screen, "EstadoCampeonato"), "A chave sai depois do fecho da presença.")


# -------------------------------------------------------------------- voltar

func test_voltar_desfaz_uma_vista_por_vez_ate_o_inicio() -> void:
	var screen := await _detail("awaiting_opponent")
	await _press(screen, "BtnFase")
	assert_eq(screen.route.back()["view"], "stage")
	assert_true(screen.has_method("voltar_do_aparelho"))
	var cancel := InputEventAction.new()
	cancel.action = "ui_cancel"
	cancel.pressed = true
	screen.get_viewport().push_input(cancel)
	await wait_process_frames(3)
	assert_eq(screen.route.back()["view"], "detail", "o ui_cancel volta da chave para o detalhe")
	assert_eq(_text_of(screen, "TituloDaVista"), "Copa de Quatro em Linha")
	await _press(screen, "BtnVoltar")
	assert_eq(screen.route.back()["view"], "list", "o botão Voltar faz o mesmo")
	assert_eq(_text_of(screen, "TituloDaVista"), "Campeonatos")
	assert_eq(_destinations, [] as Array[String], "até aqui ninguém saiu da cena")
	assert_true(screen.voltar_do_aparelho())
	await wait_until(func() -> bool: return not SceneManager.is_navigating(), 3.0)
	assert_eq(_destinations, [HOME] as Array[String], "da lista o Voltar leva ao Início")


func test_voltar_fecha_a_folha_antes_de_sair_da_vista() -> void:
	var screen := await _detail("can_register")
	await _press(screen, "BtnPrincipal")
	await _press(screen, "BtnLerRegulamento")
	assert_not_null(screen.find_child("TextoRegulamento", true, false))
	screen.voltar_do_aparelho()
	await wait_process_frames(3)
	assert_null(screen.find_child("TextoRegulamento", true, false), "fecha o regulamento")
	assert_not_null(screen.find_child("ChkAceite", true, false), "a inscrição continua aberta por baixo")
	screen.voltar_do_aparelho()
	await wait_process_frames(3)
	assert_null(screen.find_child("ChkAceite", true, false))
	assert_eq(screen.route.back()["view"], "detail")


# ---------------------------------------------------------------------- foco

func test_a_primeira_seta_vai_ao_comando_principal_e_as_outras_seguem_a_coluna() -> void:
	var screen := await _detail("presence_open")
	var view := screen.get_viewport()
	assert_null(view.gui_get_focus_owner(), "sem teclado ninguém nasce com foco")
	_key(view, KEY_DOWN)
	assert_eq(view.gui_get_focus_owner(), screen.find_child("BtnPrincipal", true, false))
	_key(view, KEY_DOWN)
	assert_eq(view.gui_get_focus_owner(), screen.find_child("BtnRegulamento", true, false))
	_key(view, KEY_DOWN)
	assert_eq(view.gui_get_focus_owner(), screen.find_child("BtnFase", true, false))
	_key(view, KEY_UP)
	_key(view, KEY_UP)
	assert_eq(view.gui_get_focus_owner(), screen.find_child("BtnPrincipal", true, false))
	# Enter no comando em foco faz a ação, e o foco sobrevive à tela refeita.
	_calls.clear()
	_key(view, KEY_ENTER)
	await wait_process_frames(6)
	assert_eq(_urls(POST), ["/%s/divisions/principal/presence" % CUP])
	assert_eq(_text_of(screen, "BtnPrincipal"), "Aguardando adversário")
	assert_not_null(view.gui_get_focus_owner(), "quem joga no controle não fica sem foco")


func test_botao_desligado_nao_segura_o_foco() -> void:
	var screen := await _detail("registered")
	var view := screen.get_viewport()
	_key(view, KEY_DOWN)
	assert_eq(view.gui_get_focus_owner(), screen.find_child("BtnRegulamento", true, false),
		"o estado só informa: o foco entra no primeiro comando que faz algo")


func test_na_lista_a_seta_entra_no_primeiro_campeonato_e_a_folha_recebe_o_foco() -> void:
	_bearer = ""
	var screen := await _open()
	var view := screen.get_viewport()
	_key(view, KEY_DOWN)
	assert_eq(view.gui_get_focus_owner(), screen.find_child("Campeonato_" + CUP, true, false))
	_key(view, KEY_ENTER)
	await wait_process_frames(6)
	assert_eq(screen.route.back()["view"], "detail")
	assert_eq(view.gui_get_focus_owner(), screen.find_child("BtnPrincipal", true, false), "a vista nova já nasce com foco")
	_key(view, KEY_ENTER)
	await wait_process_frames(6)
	assert_eq(view.gui_get_focus_owner(), screen.find_child("BtnAtivarConta", true, false), "e a folha também")


# --------------------------------------------------------------------- régua

func _logical(screen: Vector2, height := 1280.0) -> Vector2i:
	var scale := minf(screen.x / 720.0, screen.y / height)
	return Vector2i((screen / scale).floor())


## A mesma régua de `test_hub.gd`: nada vaza pela lateral, todo alvo tem 48 dp
## e todo texto tem 14 sp.
func _inspect(screen: Control, context: String) -> Array[String]:
	var out: Array[String] = []
	var width := screen.get_viewport_rect().size.x
	for node: Control in screen.find_children("*", "Control", true, false):
		if not node.is_visible_in_tree() or not (node is Button or node is Label or node is LineEdit):
			continue
		_inspected += 1
		var area := node.get_global_rect()
		var rail := node.get_parent()
		while rail != screen:
			if rail is ScrollContainer and rail.horizontal_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED:
				area = rail.get_global_rect()
			rail = rail.get_parent()
		if area.position.x < -1 or area.end.x > width + 1:
			out.append("%s: %s fora da lateral %s" % [context, node.name, area])
		if node is Button:
			if minf(area.size.x, area.size.y) < UIKit.TOQUE_MIN - 0.5:
				out.append("%s: %s com toque de %s" % [context, node.name, area.size])
			if node.text == "" and node.accessibility_name == "":
				out.append("%s: %s sem nome para leitor de tela" % [context, node.name])
		if node.get_theme_font_size("font_size") < UIKit.FONTE_MIUDA:
			out.append("%s: %s com fonte %d" % [context, node.name, node.get_theme_font_size("font_size")])
	return out


const VIEWS := [["list", "can_register"], ["mine", "presence_open"], ["guest", "can_register"],
	["empty", "can_register"], ["offline", "can_register"],
	["detail", "can_register"], ["detail", "registered"], ["detail", "presence_open"], ["detail", "table_ready"],
	["detail", "waitlisted"], ["detail", "eliminated"],
	["bracket", "awaiting_opponent"], ["standings", "awaiting_opponent"], ["rounds", "awaiting_opponent"],
	["match", "table_ready"], ["match", "under_review"]]


func _measure(sizes: Dictionary, failures: Array[String]) -> void:
	for extent: Vector2i in sizes:
		var screen := await _open({}, extent)
		for entry: Array in VIEWS:
			await screen.rehearse(entry[0], entry[1])
			await wait_process_frames(3)
			failures.append_array(_inspect(screen, "%s/%s em %s" % [entry[0], entry[1], sizes[extent]]))
		# As folhas: inscrição com conta, regulamento e recurso.
		await screen.rehearse("detail", "can_register")
		await wait_process_frames(2)
		await _press(screen, "BtnPrincipal")
		failures.append_array(_inspect(screen, "folha de inscrição em %s" % sizes[extent]))
		await _press(screen, "BtnLerRegulamento")
		failures.append_array(_inspect(screen, "folha do regulamento em %s" % sizes[extent]))
		screen.voltar_do_aparelho()
		screen.voltar_do_aparelho()
		await screen.rehearse("match", "under_review")
		await wait_process_frames(2)
		await _press(screen, "BtnContestar")
		failures.append_array(_inspect(screen, "folha de recurso em %s" % sizes[extent]))
		screen.get_parent().queue_free()
		await wait_process_frames(3)


func test_cabe_nas_telas_da_casa_com_toque_e_fonte_minimos() -> void:
	var sizes := {}
	for screen: Vector2 in SCREENS:
		sizes[_logical(screen)] = "pt_BR %s" % screen
	var height := float(ProjectSettings.get_setting("display/window/size/viewport_height.pc"))
	for screen: Vector2 in DESKTOP:
		sizes[_logical(screen, height)] = "pt_BR desktop %s" % screen
	var failures: Array[String] = []
	await _measure(sizes, failures)
	for locale in ["en", "es"]:
		TranslationServer.set_locale(locale)
		await _measure({Vector2i(720, 1280): locale + " estreita", Vector2i(1280, 720): locale + " baixa"}, failures)
	assert_eq(failures.slice(0, 12), [], "%d problemas" % failures.size())
	assert_gt(_inspected, 5000, "a régua mediu as telas de verdade")


func test_tela_larga_poe_a_acao_ao_lado_do_detalhe() -> void:
	var phone := await _detail("can_register")
	assert_false(phone._page.wide)
	var about := phone.find_child("Fatos", true, false) as Control
	var main := phone.find_child("BtnPrincipal", true, false) as Control
	assert_lt(main.global_position.y, about.global_position.y, "no telefone a ação vem antes dos fatos")
	assert_lt(main.get_global_rect().end.y, 1280.0 - 112.0, "e aparece sem rolar")
	_server.state = "can_register"
	var desktop := await _open({"slug": CUP, "division": "principal"}, Vector2i(2276, 1280))
	assert_true(desktop._page.wide)
	about = desktop.find_child("Fatos", true, false) as Control
	main = desktop.find_child("BtnPrincipal", true, false) as Control
	assert_gt(main.global_position.x, about.get_global_rect().end.x - 1.0, "em tela larga, ao lado")
	assert_lt(desktop.find_child("Nav_home", true, false).global_position.x, 100.0, "com a navegação na lateral")
