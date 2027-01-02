extends VBoxContainer

## A lista dos Campeonatos: os que estão com inscrição aberta e os meus.

const UI := preload("res://core/telas/HubUI.gd")
const TEXT := preload("res://core/telas/ChampionshipText.gd")
const Glyph := TableGlyph.Kind

var screen: Control
var at: Dictionary
## Onde o foco entra pela primeira seta.
var first: Control


func _init(host: Control, place: Dictionary) -> void:
	screen = host
	at = place
	add_theme_constant_override("separation", 24)
	mouse_filter = MOUSE_FILTER_PASS
	size_flags_horizontal = SIZE_EXPAND_FILL
	_build()


func title() -> String:
	return tr("CHAMP_TITLE")


func _build() -> void:
	var tab := str(at.get("tab", "open"))
	var tabs := UI.choices([["open", tr("CHAMP_TAB_OPEN")], ["mine", tr("CHAMP_TAB_MINE")]], tab, _pick, "Aba_")
	add_child(UI.strip(tabs))
	first = tabs.get_node("Aba_" + tab)
	if tab == "mine":
		_mine()
	else:
		_open()


func _pick(tab: String) -> void:
	at["tab"] = tab
	screen.say("")
	screen.render()
	if tab == "mine" and screen.service.has_account() and not screen.service.mine_loaded:
		screen.reload()


func _open() -> void:
	var service: Node = screen.service
	if not service.catalog.has("abertos"):
		_state(screen.pending_panel())
		return
	var events: Array = service.catalog["abertos"]
	if events.is_empty():
		_state(screen.state_panel(tr("CHAMP_EMPTY_OPEN")))
		return
	var grid := _grid()
	for event: Dictionary in events:
		var divisions: Array = event["divisions"]
		var lines: Array[String] = []
		if not divisions.is_empty():
			var lead: Dictionary = divisions[0]
			lines.append("%s · %s" % [screen.text.game_of(lead), screen.text.format_of(lead)])
			var closes := int(lead["registration_closes_at"])
			var facts := PackedStringArray()
			if closes > 0:
				facts.append(tr("CHAMP_REG_UNTIL") % screen.text.day_time(closes, service.now()))
			facts.append(tr("CHAMP_SEATS_LINE") % screen.text.seats_of(lead))
			if divisions.size() > 1:
				facts.append(tr("CHAMP_DIVISIONS_COUNT") % divisions.size())
			lines.append(" · ".join(facts))
		var row := _row("Campeonato_" + str(event["slug"]), event["name"], lines, _mine_label(divisions),
			screen.open.bind("detail", event["slug"]))
		grid.add_child(row)
		if first is Button and (first as Button).has_meta(&"choice"):
			first = row
	add_child(grid)


func _mine() -> void:
	var service: Node = screen.service
	if not service.has_account():
		add_child(_no_account())
		return
	if not service.mine_loaded:
		_state(screen.pending_panel())
		return
	if service.mine.is_empty():
		_state(screen.state_panel(tr("CHAMP_EMPTY_MINE")))
		return
	var grid := _grid()
	for entry: Dictionary in service.mine:
		var division: Dictionary = entry["division"]
		var lines: Array[String] = ["%s · %s" % [screen.text.game_of(division), screen.text.format_of(division)]]
		if division["name"] != "":
			lines[0] = "%s · %s" % [division["name"], lines[0]]
		var caption: String = screen.text.caption_of(division, service.now())
		if caption != "":
			lines.insert(0, caption)
		var row := _row("Inscricao_%s_%s" % [entry["slug"], division["id"]], entry["name"], lines,
			screen.text.label_of(division), screen.open.bind("detail", entry["slug"], division["id"]))
		grid.add_child(row)
		if first is Button and (first as Button).has_meta(&"choice"):
			first = row
	add_child(grid)


## O estado da minha inscrição, quando o evento da lista já tem uma.
func _mine_label(divisions: Array) -> String:
	for division: Dictionary in divisions:
		if division["my"].has("registration"):
			return screen.text.label_of(division)
	return ""


func _grid() -> GridContainer:
	return UI.grid(2 if screen._page.wide else 1)


func _state(panel: Control) -> void:
	add_child(panel)
	var again := panel.find_child("BtnTentarDeNovo", true, false) as Control
	if again != null:
		first = again


## Uma linha da lista: nome, duas linhas de fatos e, quando há, o meu estado.
func _row(id: String, heading: String, lines: Array[String], mine: String, action: Callable) -> Button:
	var host := UI.pressable(action, 20)
	host.name = id
	var row := UIKit.hbox(16)
	var texts := UIKit.vbox(4)
	texts.size_flags_horizontal = SIZE_EXPAND_FILL
	texts.size_flags_vertical = SIZE_SHRINK_CENTER
	texts.add_child(UI.trimmed(heading, UI.FONT_SECTION))
	var spoken := PackedStringArray([heading])
	# O que é meu vem antes dos fatos do evento.
	if mine != "":
		var state := UI.trimmed(mine, UIKit.FONTE_CORPO, UI.TEXT)
		state.name = "MeuEstado"
		texts.add_child(state)
		spoken.append(mine)
	for line in lines:
		texts.add_child(UI.paragraph(line))
	row.add_child(texts)
	row.add_child(UI.icon(Glyph.NEXT, 28))
	spoken.append_array(PackedStringArray(lines))
	UI.fill(host, row, ". ".join(spoken))
	return host


## Sem conta não há "meus": o pedido de ativação é explícito.
func _no_account() -> Control:
	var panel := UI.surface(24)
	var column := UIKit.vbox(18)
	panel.add_child(column)
	var why := UI.paragraph(tr("CHAMP_MINE_NO_ACCOUNT"), UIKit.FONTE_CORPO, UI.TEXT)
	why.name = "EstadoCampeonato"
	column.add_child(why)
	column.add_child(UI.paragraph(tr("FRIENDS_WELCOME_DATA")))
	var go := UI.button(tr("CHAMP_ACTIVATE"), _activate, UI.Look.PRIMARY)
	go.name = "BtnAtivarContaLista"
	go.disabled = FriendsService.busy
	column.add_child(go)
	first = go
	return panel


func _activate() -> void:
	screen.say("")
	if await FriendsService.activate():
		screen.reload()
	else:
		# O motivo veio do dono da conta; a tela só precisa sair do "carregando".
		screen.say("CHAMP_ERR_SERVER")
