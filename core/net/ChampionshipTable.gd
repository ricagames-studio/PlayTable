extends Node

## A mesa oficial de uma partida de campeonato, do bilhete ao resultado.
##
## Nasce em `NetworkManager.connect_ticket()` e fica como filho dele: a cena
## troca da tela do campeonato para o jogo e de volta, e quem cuida do fim da
## partida tem de sobreviver a isso. É este nó que pede o registro assinado à
## sala, entrega ao RicaGames, repetindo até o servidor responder, e leva a
## pessoa de volta à tela do campeonato.
##
## O resultado oficial não sai daqui: sai do registro, que o servidor de salas
## assina e o RicaGames reexecuta. Aqui só se decide quando pedir, e se garante
## a entrega. O registro ainda não entregue fica na memória do processo.
##
## Fala com a rede por `net`, sem tipo: o gerente de rede carrega este arquivo
## só quando alguém entra por bilhete, e a suíte põe um gerente de mentira.

## Mudou o que a faixa da mesa e a tela do campeonato mostram.
signal changed

enum Phase { ENTERING, WAITING, PLAYING, OVER, CLOSED }

const SERVICE := preload("res://core/services/ChampionshipService.gd")
const HOME := "res://core/telas/ChampionshipScreen.tscn"
## A jogada oficial de cada jogo: a chave e quantos valores ela aceita.
const MOVES := {"quatro_em_linha": ["col", 7], "jogo_da_velha": ["idx", 9]}
## Vez parada que o regulamento aceita, em segundos. A folga cobre a diferença
## entre o instante em que a jogada saiu daqui e o que a sala carimbou.
const TURN_LIMIT := 240
const TURN_SLACK := 3
## O relógio da mesa pode estar um segundo atrás do relógio do serviço.
const DEADLINE_SLACK := 2
## A sala atende um pedido de registro a cada dois segundos por lugar.
const RECORD_GAP_MS := 2200
## Tempo que a saída espera o registro do fim, que vem pela mesma ligação.
const EXIT_WAIT_MS := 3000
## Uma cena que não carrega não pode prender a pessoa numa troca sem fim.
const HOME_TRIES := 5
const RETRIES_MS: Array[int] = [2000, 4000, 8000, 15000, 30000]
## Estados da partida, no RicaGames, em que a mesa continua valendo.
const STILL_OPEN := ["", "pending", "open"]
const BELOW_BAR := 104.0
const STRIP_WIDTH := 600.0

var net: Node
## Quem troca de cena. Só a suíte põe outro.
var nav: Node
var service: Node
## `{slug, division, match_id, game_id, game, table, seat, deadline_at, names}`.
var context: Dictionary = {}
var phase: int = Phase.ENTERING
## Por que a partida acabou neste aparelho: vazio enquanto ela corre, depois
## `finished`, `gone`, `irregular`, `time` ou `left`.
var ending := ""
## Chave do aviso em curso.
var notice := ""
## A entrega do registro: vazio, `sending`, `retrying`, `sent` ou `refused`.
var delivery := ""
## O que o RicaGames respondeu ao último registro entregue.
var receipt: Dictionary = {}
## O último registro que a sala mandou.
var record := ""
## Só a suíte troca: milissegundos que só crescem, e a hora Unix do aparelho.
var ticks: Callable = Time.get_ticks_msec
var unix: Callable = Time.get_unix_time_from_system

var _linked := false
var _online := true
var _table: Node = null
## O registro que falta pedir: vazio, `final`, `gone`, `deadline` ou `time`.
var _want := ""
var _asked_at := -RECORD_GAP_MS
var _post := ""
var _post_why := ""
var _posting := false
var _tries := 0
var _retry_at := 0
var _their_since := -1
var _deadline_done := false
var _renewing := false
var _leaving := false
var _leave_at := 0
var _home_asks := 0
var _offset := 0
var _strip: CanvasLayer = null
var _strip_box: PanelContainer = null
var _strip_text: Label = null
var _strip_button: Button = null
var _confirm: Control = null
var _painted := []
var _card_again: Button = null
var _card_menu: Button = null


# -------------------------------------------------------------------- formato

## O corpo de um bilhete ou de um registro: `base64url(JSON).selo`. Só lê; o
## selo é conferido por quem tem o segredo, que não é este aparelho.
static func read_sealed(sealed: String) -> Dictionary:
	var parts := sealed.split(".")
	if parts.size() != 2 or parts[0] == "" or parts[0].length() % 4 == 1:
		return {}
	for c in parts[0]:
		if not c in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_":
			return {}
	var padded := parts[0].replace("-", "+").replace("_", "/")
	while padded.length() % 4 != 0:
		padded += "="
	var json := JSON.new()
	if json.parse(Marshalls.base64_to_raw(padded).get_string_from_utf8()) != OK or not json.data is Dictionary:
		return {}
	return json.data


## A forma que o campeonato aceita para um quadro da partida, a mesma que o
## RicaGames exige ao reexecutar: `{"k": "m", "r": 1, "p": {chave: inteiro}}`,
## sem nada a mais nem a menos. O que foge disso é irregularidade de quem
## mandou, e não pode chegar ao tabuleiro.
static func canonical(game: String, payload: Dictionary) -> bool:
	var shape: Array = MOVES.get(game, [])
	if shape.is_empty() or payload.size() != 3:
		return false
	for key: Variant in payload:
		if typeof(key) != TYPE_STRING:
			return false
	if typeof(payload.get("k")) != TYPE_STRING or payload["k"] != "m":
		return false
	if typeof(payload.get("r")) != TYPE_INT or payload["r"] != 1:
		return false
	var move: Variant = payload.get("p")
	if typeof(move) != TYPE_DICTIONARY or move.size() != 1 or typeof(move.keys()[0]) != TYPE_STRING:
		return false
	var value: Variant = move.get(shape[0])
	return typeof(value) == TYPE_INT and value >= 0 and value < shape[1]


# ---------------------------------------------------------------------- vida

## Liga a mesa ao gerente de rede que abriu a ligação.
func open(owner_net: Node, table_context: Dictionary) -> void:
	net = owner_net
	context = table_context
	_linked = true
	if context.has("now"):
		_offset = int(context["now"]) - int(unix.call())


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if nav == null:
		nav = SceneManager
	if service == null:
		service = SERVICE.new()
		service.name = "Servico"
		add_child(service)
	if GameEventBus != null:
		GameEventBus.match_completed.connect(_on_match_completed)
	if net != null and net.has_signal("link_changed"):
		net.link_changed.connect(func(online: bool) -> void: _online = online)


func _process(_delta: float) -> void:
	_follow()
	_keep_scene()
	_watch_turn()
	_watch_deadline()
	_ask()
	_send()
	_walk_home()
	_paint()
	if _idle():
		queue_free()


## Agora, no relógio do RicaGames.
func now() -> int:
	return int(unix.call()) + _offset


## Esta mesa ainda tem o que fazer: ligação, entrega, cena ou saída em curso.
func _idle() -> bool:
	return not _linked and not _posting and not _renewing and not _leaving \
		and not delivery in ["sending", "retrying"] and not is_instance_valid(_table)


func _follow() -> void:
	if not _linked:
		return
	if net.is_active():
		if phase < Phase.PLAYING:
			phase = Phase.PLAYING
			notice = ""
			# Quem esperava o prazo do adversário não espera mais.
			if _want == "deadline":
				_want = ""
			changed.emit()
		var table: Variant = net.get("_table")
		if is_instance_valid(table):
			_table = table
	elif net.in_lobby() and phase == Phase.ENTERING:
		phase = Phase.WAITING
		changed.emit()


## O gerente abre a cena do jogo quando a partida começa, mas a troca de cena
## descarta o pedido que chega no meio de outra. A partida pode começar com a
## tela do campeonato ainda entrando.
func _keep_scene() -> void:
	if not _linked or phase != Phase.PLAYING or is_instance_valid(_table) or _leaving:
		return
	var def := GameCatalog.net_game(str(context.get("game", "")))
	if def != null and not nav.is_navigating() and nav.current_path != def.scene_path:
		nav.goto_scene(def.scene_path)


## A partida é deste aparelho, e a cena `table` é a dela.
func owns(table: Node) -> bool:
	return is_instance_valid(table) and (table == _table or (_linked and net.get("_table") == table))


# ------------------------------------------------------------ avisos da rede

## A sala mandou um registro: a pedido, no abandono de alguém, antes de o
## serviço parar ou em resposta ao bilhete de uma mesa encerrada.
func take_record(sealed: String) -> void:
	var body := read_sealed(sealed)
	if body.get("k") != "record" or str(body.get("table", "")) != str(context.get("table", "")):
		return
	record = sealed
	match _want:
		"deadline":
			if body.get("started") != null:
				_want = ""
			elif int(body.get("issued", 0)) >= int(body.get("deadline", 0)):
				_want = ""
				_deadline_done = true
				_deliver(sealed, "deadline")
			# Senão o relógio da mesa ainda não chegou ao prazo: o pedido se repete.
		"time":
			if _stalled(body):
				_want = ""
				_deliver(sealed, "time")
		"gone":
			if _has_event(body, "gone"):
				_want = ""
				_deliver(sealed, "gone")
		"final":
			_want = ""
			_deliver(sealed, "final")
		_:
			# Sem pedido, só interessa o registro que encerra a mesa. Depois de
			# um fim já registrado, a saída de alguém não acrescenta nada.
			if ending in ["", "gone"] and (_has_event(body, "gone") or phase == Phase.ENTERING):
				_deliver(sealed, "gone")


## O adversário abandonou. A sala manda o registro logo depois do aviso; se
## ele ainda não chegou, a mesa pede.
func gone(_seat: int) -> void:
	if ending != "":
		return
	ending = "gone"
	phase = Phase.OVER
	if _has_event(read_sealed(record), "gone"):
		_deliver(record, "gone")
	else:
		_want = "gone"
	changed.emit()


## Chegou um quadro fora da forma oficial. Ele não entra no tabuleiro, a
## partida para aqui e o registro, com o quadro dentro, vai para a arbitragem.
func irregular(_seat: int) -> void:
	if ending != "":
		return
	ending = "irregular"
	phase = Phase.OVER
	notice = "CHAMP_TABLE_IRREGULAR"
	_want = "final"
	net.official_stop(notice)
	changed.emit()


## A ligação com a sala acabou, ou a pessoa saiu: daqui em diante não há a
## quem pedir registro.
func released() -> void:
	if not _linked:
		return
	_linked = false
	_want = ""
	if phase == Phase.PLAYING:
		ending = "left"
		phase = Phase.OVER
	elif phase < Phase.PLAYING:
		phase = Phase.CLOSED
	changed.emit()


## A sala recusou a entrada, ou encerrou a ligação antes de a partida começar.
func refused(reason: String) -> void:
	match reason:
		"ticket":
			# O bilhete vale dois minutos. Um novo resolve, e só um: outra recusa
			# é problema que repetir não conserta.
			if bool(context.get("retried", false)):
				_fail("CHAMP_TABLE_TICKET")
			else:
				_renew()
		"closed":
			# A mesa já acabou. O registro final chegou antes do fechamento e
			# `take_record` o pôs na fila de entrega.
			notice = "CHAMP_TABLE_CLOSED"
			_tell()
		"late":
			_fail("CHAMP_TABLE_LATE")
		"version":
			_fail("CHAMP_ERR_VERSION")
		"replaced":
			_fail("CHAMP_TABLE_REPLACED")
		"bad_request":
			_fail("CHAMP_ERR_OFF")
		"room_not_found":
			_fail("CHAMP_ERR_TABLE")
		_:
			_fail("CHAMP_TABLE_UNAVAILABLE")


func _renew() -> void:
	_renewing = true
	var access: Dictionary = await service.request_access(str(context.get("match_id", "")))
	_renewing = false
	var ticket := str(access.get("ticket", ""))
	# A pessoa pode ter ido para outra sala enquanto o bilhete vinha.
	if ticket == "" or net.state != 0:
		if ticket == "":
			_fail("CHAMP_TABLE_TICKET")
		return
	var next := context.duplicate(true)
	next.merge(access, true)
	next["retried"] = true
	net.connect_ticket(next, ticket)


func _fail(key: String) -> void:
	notice = key
	changed.emit()
	net.failed.emit(key)


## Avisa a tela do campeonato, que relê o estado oficial.
func _tell() -> void:
	changed.emit()
	if net.has_signal("official_changed"):
		net.official_changed.emit(notice)


# ------------------------------------------------------------------- partida

func _on_match_completed(game: String, result: Dictionary) -> void:
	if not _linked or phase != Phase.PLAYING or game != str(context.get("game", "")) \
			or not bool(result.get("official", false)):
		return
	ending = "finished"
	phase = Phase.OVER
	notice = ""
	_want = "final"
	changed.emit()


## Há quantos segundos a mesa espera o adversário jogar.
func their_turn_seconds() -> int:
	return 0 if _their_since < 0 else int((int(ticks.call()) - _their_since) / 1000)


func _watch_turn() -> void:
	var waiting: bool = phase == Phase.PLAYING and is_instance_valid(_table) and not _table.game_over \
		and not net.catching_up() and not _table.net_waiting_me()
	if not waiting:
		_their_since = -1
		if _want == "time":
			# O adversário jogou enquanto o pedido ia.
			_want = ""
			notice = ""
			changed.emit()
	elif _their_since < 0:
		_their_since = int(ticks.call())


## O adversário estourou o tempo da vez e continua à mesa. Fora da mesa quem
## resolve é a sala: noventa segundos sem voltar viram abandono.
func can_claim() -> bool:
	return phase == Phase.PLAYING and _linked and _online and _want == "" and not _leaving \
		and their_turn_seconds() >= TURN_LIMIT + TURN_SLACK and net.is_online(_rival_seat())


## Pede a vitória por tempo: o registro da sala prova a vez parada, e o
## aparelho continua na mesa enquanto o RicaGames julga.
func claim() -> void:
	if not can_claim():
		return
	_want = "time"
	notice = "CHAMP_TABLE_CLAIMING"
	changed.emit()


func _rival_seat() -> int:
	return 3 - int(context.get("seat", 1))


func _rival_name() -> String:
	return str(net.player_name_of(_rival_seat()))


## Antes do começo: passado o prazo sem o adversário, o registro prova a
## ausência dele e a presença daqui.
func _watch_deadline() -> void:
	if phase != Phase.WAITING or _deadline_done or _want != "" or not _linked:
		return
	var deadline := int(context.get("deadline_at", 0))
	if deadline > 0 and now() >= deadline + DEADLINE_SLACK:
		_want = "deadline"


static func _has_event(body: Dictionary, kind: String) -> bool:
	var events: Variant = body.get("events")
	for entry: Variant in events if events is Array else []:
		if entry is Array and not entry.is_empty() and entry[0] == kind:
			return true
	return false


## A vez está parada há mais do que o regulamento aceita, pelos carimbos da
## sala? É a mesma conta que o RicaGames faz.
static func _stalled(body: Dictionary) -> bool:
	if body.get("started") == null or _has_event(body, "gone"):
		return false
	var last := int(body["started"])
	var frames: Variant = body.get("frames")
	for frame: Variant in frames if frames is Array else []:
		if frame is Array and frame.size() >= 3:
			last = maxi(last, int(frame[2]))
	return int(body.get("issued", 0)) - last >= TURN_LIMIT


# ------------------------------------------------------------------ registro

func _ask() -> void:
	if _want == "" or not _linked:
		return
	var at := int(ticks.call())
	if at - _asked_at >= RECORD_GAP_MS and net.ask_record():
		_asked_at = at


func _deliver(sealed: String, why: String) -> void:
	if sealed == "" or sealed == _post:
		return
	_post = sealed
	_post_why = why
	_tries = 0
	_retry_at = 0
	delivery = "sending"
	changed.emit()


func _send() -> void:
	if _post == "" or _posting or delivery in ["sent", "refused"] or int(ticks.call()) < _retry_at:
		return
	_posting = true
	var sealed := _post
	var answer: Dictionary = await service.deliver_record(str(context.get("game_id", "")), sealed,
		str(context.get("slug", "")))
	_posting = false
	if sealed != _post:
		return
	if answer["ok"]:
		delivery = "sent"
		receipt = answer["data"] if answer["data"] is Dictionary else {}
	elif bool(answer.get("final", false)) or not service.has_account():
		delivery = "refused"
	else:
		delivery = "retrying"
		_retry_at = int(ticks.call()) + RETRIES_MS[mini(_tries, RETRIES_MS.size() - 1)]
		_tries += 1
		changed.emit()
		return
	_delivered()


## O RicaGames respondeu. `game_status` diz se a partida continua aberta: o
## registro pode não ter bastado para um veredito.
func _delivered() -> void:
	var line: Variant = receipt.get("record")
	var status := str(line.get("game_status", "")) if line is Dictionary else ""
	var decided := delivery == "sent" and not status in STILL_OPEN
	match _post_why:
		"deadline":
			if decided:
				notice = "CHAMP_TABLE_NO_SHOW"
				if _linked:
					net.leave()
		"time":
			if decided:
				ending = "time"
				phase = Phase.OVER
				notice = "CHAMP_TABLE_TIME_WIN"
				net.official_stop(notice)
			else:
				# A mesa segue. O pedido volta a ser oferecido mais adiante.
				notice = "CHAMP_TABLE_CLAIM_EARLY" if delivery == "sent" else ""
				delivery = ""
				_post = ""
	_tell()


# --------------------------------------------------------------------- saída

## A cena da partida pediu para sair. Devolve `true` quando a saída é desta
## mesa: no meio da partida ela pergunta antes, porque sair é abandonar.
func exit_from(table: Node) -> bool:
	if not owns(table):
		return false
	if is_instance_valid(_confirm):
		# Segundo Voltar com a pergunta aberta: a pessoa desistiu de sair.
		_close_confirm()
	elif phase == Phase.PLAYING and ending == "":
		_ask_to_leave()
	else:
		go_home()
	return true


## Sai da mesa e volta à tela do campeonato.
func go_home() -> void:
	if _leaving:
		return
	_close_confirm()
	_leaving = true
	if is_instance_valid(_table):
		# Uma animação pendente não pode publicar resultado depois da saída.
		_table.set("_result_reported", true)
	# O registro do fim vem pela ligação que a saída fecha.
	_leave_at = int(ticks.call()) + (EXIT_WAIT_MS if _want != "" and _linked and _online else 0)
	changed.emit()


func _walk_home() -> void:
	if not _leaving:
		return
	if _linked:
		if _want != "" and int(ticks.call()) < _leave_at:
			return
		net.leave()
	if nav.is_navigating():
		return
	if _home_asks > 0 and (nav.current_path == HOME or _home_asks >= HOME_TRIES):
		_leaving = false
		return
	# A troca de cena descarta o pedido feito durante outra: o pedido só sai com
	# a navegação livre, e se repete até a tela do campeonato estar aberta.
	_home_asks += 1
	nav.goto_scene(HOME, {"args": {"slug": str(context.get("slug", "")),
		"division": str(context.get("division", "")), "match": str(context.get("match_id", "")),
		"view": "match"}})


# --------------------------------------------------------------------- faixa
#
# O que a mesa oficial acrescenta à cena do jogo: a faixa de estado, o pedido
# de vitória por tempo e a pergunta da saída. Mora aqui, e não no jogo, para
# nenhum jogo precisar saber de campeonato.

## O texto e o botão da faixa agora: `[texto, rótulo do botão, ação]`.
func strip_state() -> Array:
	if _leaving and _want != "":
		return [tr("CHAMP_TABLE_SENDING"), "", Callable()]
	if phase == Phase.PLAYING:
		if _want == "time":
			return [tr("CHAMP_TABLE_CLAIMING"), "", Callable()]
		if net.catching_up():
			return [tr("CHAMP_TABLE_REBUILDING"), "", Callable()]
		if can_claim():
			return [tr("CHAMP_TABLE_CLAIM_HINT") % [_rival_name(), their_turn_seconds() / 60],
				tr("CHAMP_TABLE_CLAIM"), claim]
		if notice != "":
			return [tr(notice), "", Callable()]
		return ["", "", Callable()]
	if phase != Phase.OVER:
		return ["", "", Callable()]
	var line := ""
	match delivery:
		"sending":
			line = tr("CHAMP_TABLE_SENDING")
		"retrying":
			line = tr("CHAMP_TABLE_RETRYING")
		"sent":
			line = tr("CHAMP_TABLE_SENT")
		"refused":
			line = tr("CHAMP_TABLE_REFUSED")
		_:
			line = tr("CHAMP_TABLE_SENDING") if _want != "" else ""
	if notice != "" and ending in ["irregular", "time"]:
		line = tr(notice) if line == "" else "%s\n%s" % [tr(notice), line]
	return [line, tr("CHAMP_TABLE_BACK"), go_home]


func _paint() -> void:
	if not is_instance_valid(_table) or not _table.is_inside_tree():
		if is_instance_valid(_strip):
			_strip.queue_free()
		_strip = null
		_confirm = null
		_painted = []
		return
	_dress()
	if not is_instance_valid(_strip):
		_build_strip()
	var state := strip_state()
	if state != _painted:
		_painted = state
		_strip_text.text = state[0]
		_strip_text.visible = state[0] != ""
		_strip_button.text = state[1]
		_strip_button.visible = state[1] != ""
		_strip_box.visible = state[0] != "" or state[1] != ""
		_strip_box.reset_size()
	if _strip_box.visible:
		var view := _strip.get_viewport().get_visible_rect().size
		var cut := JogosSafeArea.insets(_strip.get_viewport())
		var width := minf(STRIP_WIDTH, view.x - cut.x - cut.z - 32.0)
		_strip_box.custom_minimum_size.x = width
		_strip_box.size.x = width
		_strip_box.position = Vector2(cut.x + (view.x - cut.x - cut.z - width) / 2.0, cut.y + BELOW_BAR)


## Partida de campeonato não tem revanche nem recomeço: o que a cena oferece
## para jogar de novo sai de vista, e o Menu do cartão de resultado leva de
## volta ao campeonato.
func _dress() -> void:
	var restart: Variant = _table.get("btn_restart")
	if is_instance_valid(restart) and restart.visible:
		restart.hide()
	if not is_instance_valid(_card_again):
		var card: Variant = _table.get("result_panel")
		if not is_instance_valid(card):
			return
		_card_again = card.find_child("BtnPrimario", true, false) as Button
		_card_menu = card.find_child("BtnMenu", true, false) as Button
	if is_instance_valid(_card_again) and _card_again.visible:
		_card_again.hide()
	if is_instance_valid(_card_menu) and _card_menu.text != tr("CHAMP_TABLE_BACK"):
		_card_menu.text = tr("CHAMP_TABLE_BACK")
		_card_menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _build_strip() -> void:
	_strip = CanvasLayer.new()
	_strip.name = "FaixaDaMesaOficial"
	# Acima do cartão de resultado: a pergunta da saída tem de cobrir tudo.
	_strip.layer = 95
	_strip_box = PanelContainer.new()
	_strip_box.name = "Faixa"
	var style := TableStyle.plate(TableStyle.NIGHT, TableStyle.GOLD, 18)
	style.set_content_margin_all(16)
	_strip_box.add_theme_stylebox_override("panel", style)
	var column := UIKit.vbox(12)
	_strip_box.add_child(column)
	_strip_text = UIKit.paragrafo("", UIKit.FONTE_CORPO, UIKit.TEXTO)
	_strip_text.name = "TextoDaFaixa"
	_strip_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_strip_text)
	_strip_button = UIKit.botao("", UIKit.FONTE_CORPO)
	_strip_button.name = "BtnDaFaixa"
	_strip_button.custom_minimum_size = Vector2(0, UIKit.TOQUE_MIN)
	TableStyle.style_button(_strip_button, true)
	UIKit.conectar_toque(_strip_button, func() -> void:
		var action: Callable = _painted[2] if _painted.size() == 3 else Callable()
		if action.is_valid():
			action.call())
	column.add_child(_strip_button)
	_strip_box.visible = false
	_strip.add_child(_strip_box)
	_table.add_child(_strip)
	_painted = []


func _ask_to_leave() -> void:
	if not is_instance_valid(_strip):
		_build_strip()
	var veil := ColorRect.new()
	veil.name = "SairDaMesa"
	veil.color = Color(0, 0, 0, 0.62)
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	var middle := CenterContainer.new()
	middle.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.add_child(middle)
	var card := PanelContainer.new()
	var style := TableStyle.plate(TableStyle.NIGHT, TableStyle.GOLD, 22)
	style.set_content_margin_all(26)
	card.add_theme_stylebox_override("panel", style)
	var view := _strip.get_viewport().get_visible_rect().size
	card.custom_minimum_size.x = minf(STRIP_WIDTH, view.x - 48.0)
	middle.add_child(card)
	var column := UIKit.vbox(18)
	card.add_child(column)
	var title := UIKit.rotulo(tr("CHAMP_TABLE_LEAVE"), UIKit.FONTE_SECAO, UIKit.OURO)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	var words := UIKit.paragrafo(tr("CHAMP_TABLE_ABANDON"), UIKit.FONTE_CORPO, UIKit.TEXTO)
	words.name = "TextoSairDaMesa"
	words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(words)
	var stay := UIKit.botao(tr("CHAMP_TABLE_STAY"), UIKit.FONTE_CORPO)
	stay.name = "BtnFicarNaMesa"
	stay.custom_minimum_size = Vector2(0, UIKit.TOQUE_MIN)
	TableStyle.style_button(stay, true)
	UIKit.conectar_toque(stay, _close_confirm)
	column.add_child(stay)
	var leave := UIKit.botao(tr("CHAMP_TABLE_LEAVE"), UIKit.FONTE_CORPO)
	leave.name = "BtnSairDaMesa"
	leave.custom_minimum_size = Vector2(0, UIKit.TOQUE_MIN)
	TableStyle.style_button(leave)
	UIKit.conectar_toque(leave, go_home)
	column.add_child(leave)
	_strip.add_child(veil)
	_confirm = veil


func _close_confirm() -> void:
	if is_instance_valid(_confirm):
		_confirm.queue_free()
	_confirm = null
