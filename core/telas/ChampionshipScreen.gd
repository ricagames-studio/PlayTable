extends Control

## Campeonatos: lista, detalhe, fase, minha partida e resultado.
##
## É uma cena só. As vistas trocam dentro da página e o Voltar desfaz uma por
## vez, até o Início. Tudo o que aparece é a última resposta do RicaGames: o
## botão principal segue `my.state`, e a contagem usa o relógio do servidor.

## A pessoa pediu a mesa e o servidor deu o acesso.
signal table_requested(access: Dictionary)

const UI := preload("res://core/telas/HubUI.gd")
const PAGE := preload("res://core/telas/HubPage.gd")
const SHEET := preload("res://core/telas/HubSheet.gd")
const SERVICE := preload("res://core/services/ChampionshipService.gd")
const TEXT := preload("res://core/telas/ChampionshipText.gd")
const SHEETS := preload("res://core/telas/ChampionshipSheets.gd")
const VIEWS := {
	"list": preload("res://core/telas/ChampionshipList.gd"),
	"detail": preload("res://core/telas/ChampionshipDetail.gd"),
	"stage": preload("res://core/telas/ChampionshipStage.gd"),
	"match": preload("res://core/telas/ChampionshipMatch.gd"),
}
const MAIN_MENU := "res://core/telas/MainMenu.tscn"
const REHEARSAL := "res://core/telas/ChampionshipRehearsal.gd"
const Glyph := TableGlyph.Kind

## Caminho de vistas de quando a pessoa saiu para a mesa. Não há pilha de
## telas: a cena da partida substitui esta.
static var resume: Array = []
## O último acesso à mesa, com o confronto, o evento e a divisão de onde veio.
static var table: Dictionary = {}

var service: Node
var text := TEXT.new()
## Só a suíte troca: quem põe o texto na área de transferência.
var copier: Callable = DisplayServer.clipboard_set
## Do Início até a vista aberta. Cada passo: `{"view", "slug", "division", ...}`.
var route: Array = []
## Por onde se entra na mesa oficial. Vazio sob a suíte e nas capturas: lá a
## tela é filha de outra raiz e o acesso vem de um servidor de mentira.
var net: Node = null

var _page: PAGE
var _notice: Label
var _notice_key := ""
var _notice_is_error := true
## Folhas abertas, da mais antiga à de cima: `{"sheet", "first", "note"}`.
var _sheets: Array = []
var _first: Control
var _clocks: Array = []
var _fired: Dictionary = {}
var _tick: Timer
var _render_queued := false
var _keys := false
var _forced := false
var _record := ""
var _rehearsal: RefCounted
var _table_clock: Label


## `{"slug", "division", "view": "match"}` abre direto num campeonato, e
## `match` diz de que confronto a pessoa está voltando; `{"record"}` é a volta
## da mesa com um registro assinado ainda por entregar; `{"resume": true}` volta
## para onde a pessoa estava.
func on_scene_args(args: Dictionary) -> void:
	_record = str(args.get("record", ""))
	var slug := str(args.get("slug", ""))
	var played := str(args.get("match", ""))
	if played != "" and str(table.get("match_id", "")) != played:
		table = {"match_id": played, "slug": slug, "division": str(args.get("division", ""))}
	if slug != "":
		var division := str(args.get("division", ""))
		route = [step("list"), step("detail", slug, division)]
		if str(args.get("view", "")) == "match":
			route.append(step("match", slug, division))
	elif _record != "" or bool(args.get("resume", false)):
		route = resume.duplicate(true)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	service = SERVICE.new()
	service.name = "Servico"
	add_child(service)
	_page = PAGE.new()
	_page.setup("")
	add_child(_page)
	# Criado aqui, e não na declaração: a cena instanciada que nunca entra na
	# árvore não deixa um nó solto para trás.
	_tick = Timer.new()
	_tick.wait_time = 1.0
	_tick.timeout.connect(_on_tick)
	add_child(_tick)
	_tick.start()
	if route.is_empty():
		route = [step("list")]
	service.changed.connect(_queue_render)
	service.failed.connect(say)
	_page.layout_changed.connect(render)
	if LocaleManager and LocaleManager.has_signal("locale_changed"):
		LocaleManager.locale_changed.connect(func(_locale: String) -> void:
			_page.refresh()
			render())
	render()
	_find_net.call_deferred()
	if active():
		_start.call_deferred()


## Com a bandeira desligada a tela não fala com o servidor.
func active() -> bool:
	return _forced or SERVICE.enabled()


static func step(view: String, slug := "", division := "", extra := {}) -> Dictionary:
	var out := {"view": view, "slug": slug, "division": division}
	out.merge(extra)
	return out


func _start() -> void:
	if _record != "":
		var record := _record
		_record = ""
		await on_table_finished(record)
		return
	var fresh := false
	if route.size() == 1 and service.has_account():
		# Mesa pronta não espera a pessoa achar o campeonato na lista.
		fresh = await service.load_mine()
		for entry: Dictionary in service.mine:
			if TEXT.state_of(entry["division"]) == "table_ready":
				var id := str(entry["division"]["id"])
				route = [step("list"), step("detail", entry["slug"], id), step("match", entry["slug"], id)]
				render(true)
				break
	await reload(fresh)


# ---------------------------------------------------------------- navegação

func open(view: String, slug := "", division := "", extra := {}) -> void:
	route.append(step(view, slug, division, extra))
	say("")
	render(true)
	reload()


func back() -> void:
	if route.size() <= 1:
		SceneManager.goto_scene(MAIN_MENU)
		return
	route.pop_back()
	say("")
	render(true)


func voltar_do_aparelho() -> bool:
	if not SHEET.dismiss(self):
		if at_table():
			ask_to_leave_table()
		else:
			back()
	return true


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		voltar_do_aparelho()


## A primeira seta leva ao comando principal da vista, e não à navegação.
func _input(event: InputEvent) -> void:
	if event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion:
		_keys = true
	elif event is InputEventMouseButton or event is InputEventScreenTouch:
		_keys = false
	if get_viewport().gui_get_focus_owner() != null or not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right") \
			or event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down"):
		var target: Variant = _top_sheet().get("first", _first)
		if is_instance_valid(target) and target.is_visible_in_tree():
			target.grab_focus()
			get_viewport().set_input_as_handled()


## A folha visível mais em cima, ou vazio.
func _top_sheet() -> Dictionary:
	for i in range(_sheets.size() - 1, -1, -1):
		var sheet: Variant = _sheets[i]["sheet"]
		if is_instance_valid(sheet) and sheet.visible and not sheet.is_queued_for_deletion():
			return _sheets[i]
	return {}


## Abre a folha. `first` é onde o foco entra pela primeira seta (sem ele, o
## fechar da folha) e `note` é onde o erro aparece enquanto ela está aberta.
func attach_sheet(sheet: Control, first: Control = null, note: Label = null) -> void:
	_sheets = _sheets.filter(func(entry: Dictionary) -> bool:
		return is_instance_valid(entry["sheet"]) and entry["sheet"] != sheet)
	if not sheet.visible:
		sheet.open(self)
	if first == null:
		first = sheet.find_child("BtnFechar", true, false) as Control
	_sheets.append({"sheet": sheet, "first": first, "note": note})
	if _keys and is_instance_valid(first):
		first.grab_focus.call_deferred()


# -------------------------------------------------------------------- dados

## Lê o que a vista aberta mostra. `skip_mine` evita pedir `/me` duas vezes.
func reload(skip_mine := false) -> void:
	if not active():
		return
	var at: Dictionary = route.back()
	var slug := str(at["slug"])
	match at["view"]:
		"list":
			if service.has_account() and not skip_mine:
				await service.load_mine()
			await service.load_catalog()
		"detail", "match":
			await service.load_detail(slug, str(at.get("k", "")))
		"stage":
			if not service.details.has(slug):
				await service.load_detail(slug, str(at.get("k", "")))
			var chosen := division_of(slug, str(at["division"]))
			if chosen.is_empty():
				return
			await service.load_stage(slug, chosen["id"])
			if chosen["format"] == "league":
				await service.load_standings(slug, chosen["id"])


## A divisão pedida; sem pedido ou sem ela, a primeira do evento.
func division_of(slug: String, id: String) -> Dictionary:
	var event: Dictionary = service.details.get(slug, {})
	var all: Array = event.get("divisions", [])
	for division: Dictionary in all:
		if division["id"] == id:
			return division
	return all[0] if not all.is_empty() else {}


## Executa uma escrita e mostra o motivo quando ela não sai.
func run(action: Callable) -> bool:
	say("")
	var ok: bool = await action.call()
	if ok:
		say("")
	return ok


func reload_official() -> void:
	say("")
	await service.reload_official(str(route.back()["slug"]))


# -------------------------------------------------------------------- a mesa

func request_table(slug: String, division: Dictionary) -> void:
	var next: Dictionary = division["my"].get("next", {})
	if str(next.get("match_id", "")) == "":
		say("CHAMP_ERR_TABLE")
		return
	say("")
	var access: Dictionary = await service.request_access(next["match_id"])
	if access.is_empty():
		return
	access = access.duplicate(true)
	access.merge({"match_id": next["match_id"], "slug": slug, "division": division["id"]})
	_enter_table(access)


## Ponto único de entrada na mesa oficial: recebe a resposta de
## `POST /matches/{id}/access`, com `match_id`, `slug` e `division` a mais.
## A sala abre a cena do jogo sozinha quando os dois estiverem na mesa; até lá
## a pessoa espera nesta tela.
func _enter_table(access: Dictionary) -> void:
	table = access.duplicate(true)
	resume = route.duplicate(true)
	say("CHAMP_OPENING_TABLE", false)
	table_requested.emit(table)
	if net != null:
		var context := table.duplicate(true)
		# O prazo do adversário corre no relógio do servidor.
		context["now"] = service.now()
		net.connect_ticket(context, str(table.get("ticket", "")))


## Só a cena corrente entra em sala.
func _find_net() -> void:
	if net == null and is_inside_tree() and get_tree().current_scene == self:
		attach_net(NetworkManager)


func attach_net(node: Node) -> void:
	net = node
	net.state_changed.connect(_on_table_moved.unbind(1))
	net.players_changed.connect(_on_table_moved)
	net.failed.connect(_on_table_failed)
	net.official_changed.connect(_on_table_settled)
	_on_table_moved()


## Este aparelho está numa mesa oficial: a de `match_id`, ou qualquer uma.
func at_table(match_id := "") -> bool:
	if net == null or net.official.is_empty():
		return false
	return match_id == "" or str(net.official.get("match_id", "")) == match_id


## Quanto falta do prazo do adversário, pelo relógio do servidor.
func table_line() -> String:
	var deadline := int(net.official.get("deadline_at", 0)) if at_table() else 0
	if deadline <= 0:
		return ""
	var left: int = service.remaining(deadline)
	return tr("CHAMP_TABLE_DEADLINE") % TEXT.countdown(left) if left > 0 else tr("CHAMP_TABLE_DEADLINE_OVER")


func watch_table(label: Label) -> void:
	_table_clock = label


## Sair pela navegação deixaria a mesa aberta sem ninguém olhando.
func _on_table_moved() -> void:
	_page.set_nav_visible(not at_table())
	_queue_render()


## A sala recusou a entrada. O motivo pode ser uma virada no servidor (prazo
## vencido, mesa encerrada), então o estado oficial é lido de novo.
func _on_table_failed(reason_key: String) -> void:
	say(reason_key)
	_on_table_moved()
	if active():
		service.reload_official(str(route.back()["slug"]))


## A mesa oficial entregou um registro, ou desistiu de entregar.
func _on_table_settled(notice_key: String) -> void:
	if notice_key != "":
		say(notice_key, false)
	_on_table_moved()
	if active():
		service.reload_official(str(route.back()["slug"]))


func ask_to_leave_table() -> void:
	var sheet := SHEET.new()
	sheet.name = "FolhaSairDaMesa"
	sheet.title = tr("CHAMP_TABLE_LEAVE")
	sheet.content.add_child(UI.paragraph(tr("CHAMP_TABLE_LEAVE_WAITING"), UIKit.FONTE_CORPO, UI.TEXT))
	var stay := UI.button(tr("BTN_CANCEL"), sheet.close_sheet)
	stay.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sheet.footer.add_child(stay)
	var go := UI.button(tr("CHAMP_TABLE_LEAVE"), func() -> void:
		sheet.close_sheet()
		leave_table(), UI.Look.PRIMARY)
	go.name = "BtnConfirmarSaidaDaMesa"
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sheet.footer.add_child(go)
	attach_sheet(sheet, stay)


## Antes do começo a saída não é abandono: o lugar fica guardado na sala.
func leave_table() -> void:
	if net != null:
		net.leave()
	say("")
	_on_table_moved()


func last_table() -> Dictionary:
	return table


## A mesa terminou. Entrega o registro assinado pelo servidor de salas e volta
## ao estado oficial. Sem registro (a sala caiu antes), só relê o estado.
func on_table_finished(record: String) -> bool:
	var slug := str(table.get("slug", ""))
	var division := str(table.get("division", ""))
	if slug != "" and (route.is_empty() or route.back()["view"] != "match"):
		route = [step("list"), step("detail", slug, division), step("match", slug, division)]
	render(true)
	var game_id := str(table.get("game_id", ""))
	if record == "" or game_id == "":
		await service.reload_official(slug)
		return false
	var ok: bool = await service.submit_record(game_id, record, slug)
	if ok:
		say("CHAMP_RECORD_SENT", false)
	return ok


func resend_record() -> void:
	var pending: Dictionary = SERVICE.pending_record
	if pending.is_empty():
		return
	say("")
	if await service.submit_record(pending["game_id"], pending["record"], str(pending.get("slug", ""))):
		say("CHAMP_RECORD_SENT", false)


# ------------------------------------------------------------------ montagem

func _queue_render() -> void:
	if _render_queued:
		return
	_render_queued = true
	(func() -> void:
		_render_queued = false
		if is_inside_tree():
			render()).call_deferred()


## Refaz a vista aberta. `moved` é troca de vista: a rolagem volta ao topo.
func render(moved := false) -> void:
	if _page == null:
		return
	var holder := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	var held := str(holder.name) if holder != null and _page.is_ancestor_of(holder) else ""
	# Quem estava na entrada da vista continua nela quando o conteúdo chega.
	var at_entry := holder != null and holder == _first
	UI.clear(_page.top)
	UI.clear(_page.body)
	_clocks.clear()
	var at: Dictionary = route.back()
	var view: Control = VIEWS[at["view"]].new(self, at)
	view.name = "Vista_" + str(at["view"])
	_page.top.add_child(_header(view.title()))
	_page.top.add_child(_notice_row())
	_page.body.add_child(view)
	_first = view.first if view.first != null else _page.top.find_child("BtnVoltar", true, false) as Control
	if moved:
		_page.scroll.scroll_vertical = 0
	if _keys and _top_sheet().is_empty() and (moved or held != ""):
		var target := _first if moved or at_entry else _page.find_child(held, true, false) as Control
		# O comando que tinha o foco pode ter voltado desligado.
		if target is Button and (target as Button).disabled:
			target = _first
		if is_instance_valid(target):
			target.grab_focus.call_deferred()


func _header(title: String) -> Control:
	var row := UIKit.hbox(12)
	var leave := UI.icon_button(Glyph.BACK, tr("BTN_BACK_ICON"), voltar_do_aparelho, UI.Look.QUIET)
	leave.name = "BtnVoltar"
	row.add_child(leave)
	# O nome do campeonato é de quem organiza: quando é comprido, quebra em
	# duas linhas em vez de ser cortado.
	var heading := UI.paragraph(title, UI.FONT_PAGE if title.length() <= 21 else UI.FONT_SECTION, UI.TEXT)
	heading.name = "TituloDaVista"
	heading.max_lines_visible = 2
	heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	heading.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(heading)
	var again := UI.icon_button(Glyph.RESTART, tr("CHAMP_REFRESH"), reload, UI.Look.QUIET)
	again.name = "BtnAtualizar"
	again.disabled = service.busy or not active()
	row.add_child(again)
	return row


## O aviso da última ação e, depois de uma escrita sem resposta, a releitura.
func _notice_row() -> Control:
	var column := UIKit.vbox(10)
	_notice = UI.paragraph("", UIKit.FONTE_CORPO, TableStyle.RED)
	_notice.name = "AvisoCampeonato"
	column.add_child(_notice)
	_show_notice()
	if service.uncertain:
		var box := UI.surface(16, UI.RAISED)
		var inside := UIKit.vbox(12)
		box.add_child(inside)
		var why := UI.paragraph(tr("CHAMP_UNCERTAIN"), UIKit.FONTE_CORPO, UI.TEXT)
		why.name = "AvisoIncerto"
		inside.add_child(why)
		var go := UI.button(tr("CHAMP_RELOAD"), reload_official)
		go.name = "BtnRecarregar"
		go.disabled = service.busy
		inside.add_child(go)
		column.add_child(box)
	column.visible = _notice.visible or service.uncertain
	return column


## Mostra `key` na folha aberta ou, sem folha, no alto da página.
func say(key: String, is_error := true) -> void:
	var note: Variant = _top_sheet().get("note")
	if is_instance_valid(note):
		note.text = text.message(key)
		note.visible = key != ""
		key = ""
	_notice_key = key
	_notice_is_error = is_error
	_show_notice()


func _show_notice() -> void:
	if not is_instance_valid(_notice):
		return
	# A vista sem dados já diz o erro no próprio painel, com o "Tentar de novo".
	var covered := _notice_is_error and not _has_data()
	_notice.text = "" if covered else text.message(_notice_key)
	_notice.visible = _notice.text != ""
	_notice.add_theme_color_override("font_color", TableStyle.RED if _notice_is_error else UI.TEXT)
	if _notice.get_parent() != null:
		(_notice.get_parent() as Control).visible = _notice.visible or service.uncertain


func _has_data() -> bool:
	var at: Dictionary = route.back()
	match at["view"]:
		"list":
			if at.get("tab", "open") == "open":
				return service.catalog.has("abertos")
			return service.mine_loaded or not service.has_account()
		"stage":
			return service.stages.has(SERVICE.key(at["slug"], division_of(at["slug"], at["division"]).get("id", "")))
	return service.details.has(at["slug"])


## Carregando, sem conexão ou erro, para a vista que ainda não tem o que mostrar.
func pending_panel() -> Control:
	var failed: bool = service.last_error != "" and not service.busy
	var line := tr("CHAMP_LOADING")
	if not active():
		line = tr("CHAMP_ERR_OFF")
	elif failed:
		line = tr("CHAMP_OFFLINE") if service.unreachable else text.message(service.last_error)
	return state_panel(line, failed and active())


func state_panel(line: String, retry := false) -> Control:
	var panel := UI.surface(28)
	var column := UIKit.vbox(18)
	panel.add_child(column)
	var words := UI.paragraph(line, UIKit.FONTE_CORPO)
	words.name = "EstadoCampeonato"
	words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(words)
	if retry:
		var again := UI.button(tr("CHAMP_RETRY"), reload)
		again.name = "BtnTentarDeNovo"
		again.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		column.add_child(again)
	return panel


## Legenda, desenho do estado e botão principal de uma divisão.
func main_block(slug: String, division: Dictionary) -> Control:
	var state := TEXT.state_of(division)
	var action := text.action_of(state)
	var column := UIKit.vbox(14)
	column.name = "BlocoPrincipal"
	var row := UIKit.hbox(14)
	var drawing := UI.icon(text.glyph_of(state), 44, UI.ACCENT if action != "" else UI.MUTED)
	drawing.name = "DesenhoDoEstado"
	drawing.set_meta(&"glyph", text.glyph_of(state))
	row.add_child(drawing)
	var line := UI.paragraph(text.caption_of(division, service.now()), UIKit.FONTE_CORPO, UI.TEXT)
	line.name = "LinhaPrincipal"
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(line)
	column.add_child(row)
	var go := UI.button(text.label_of(division), _main_action.bind(slug, division),
		UI.Look.PRIMARY if action != "" else UI.Look.PLAIN)
	go.name = "BtnPrincipal"
	go.disabled = action == "" or service.busy
	go.set_meta(&"state", state)
	column.add_child(go)
	watch(line, division)
	return column


func _main_action(slug: String, division: Dictionary) -> void:
	match text.action_of(TEXT.state_of(division)):
		"register", "waitlist":
			SHEETS.registration(self, slug, division["id"])
		"presence":
			run(service.confirm_presence.bind(slug, division["id"]))
		"table":
			request_table(slug, division)


## Cima e baixo seguem a ordem da coluna, sem depender da geometria. Devolve
## o primeiro comando habilitado, que é onde o foco entra.
static func link_column(chain: Array) -> Control:
	var live: Array[Control] = []
	for item: Variant in chain:
		if item is Button and not (item as Button).disabled:
			live.append(item)
	for i in live.size():
		if i > 0:
			live[i].focus_neighbor_top = live[i].get_path_to(live[i - 1])
			live[i].focus_previous = live[i].focus_neighbor_top
		if i < live.size() - 1:
			live[i].focus_neighbor_bottom = live[i].get_path_to(live[i + 1])
			live[i].focus_next = live[i].focus_neighbor_bottom
	return live[0] if not live.is_empty() else null


# ------------------------------------------------------------------ relógio

## A legenda que muda com o tempo. Só o texto é trocado; a vista fica.
func watch(label: Label, division: Dictionary) -> void:
	_clocks.append({"label": label, "division": division})


func _on_tick() -> void:
	var now: int = service.now()
	var due := false
	if is_instance_valid(_table_clock):
		_table_clock.text = table_line()
	for entry: Dictionary in _clocks:
		var label: Label = entry["label"]
		if not is_instance_valid(label):
			continue
		var line := text.caption_of(entry["division"], now)
		if label.text != line:
			label.text = line
		for instant: int in TEXT.turning_points(entry["division"]):
			# Um segundo de folga: o relógio daqui é uma estimativa do de lá.
			if now > instant and now - instant < 60 and not _fired.has(instant):
				_fired[instant] = true
				due = true
	# O estado virou no servidor; uma leitura por virada, nunca em laço.
	if due and active() and not service.busy:
		reload()


# -------------------------------------------------------------------- ensaio

## ENSAIO, não produção: mostra `view` com dados de exemplo respondidos por um
## servidor de mentira, sem rede e sem conta real. Serve às capturas de tela e
## à régua de layout. `view`: list, mine, guest, detail, bracket, rounds,
## standings, match, empty, offline. `state` é o `my.state` do exemplo.
func rehearse(view: String, state := "can_register") -> void:
	_forced = true
	_rehearsal = load(REHEARSAL).new(state, view)
	service.transport = _rehearsal.answer
	service.clock = _rehearsal.clock
	service.bearer_override = "" if view == "guest" else "ensaio"
	for cache: Dictionary in [service.catalog, service.details, service.stages, service.standings]:
		cache.clear()
	service.mine.clear()
	service.mine_loaded = false
	service.last_error = ""
	service.uncertain = false
	route = _rehearsal.route(view)
	say("")
	render(true)
	if view == "mine":
		await service.load_mine()
	await reload(true)


## ENSAIO: toca o comando de nome `id`, para a captura de tela alcançar as
## folhas (inscrição, regulamento, recurso).
func rehearse_press(id: String) -> void:
	var button := find_child(id, true, false) as Button
	if button != null:
		button.pressed.emit()
