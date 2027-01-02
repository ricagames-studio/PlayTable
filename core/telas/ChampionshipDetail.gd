extends VBoxContainer

## Um campeonato: o que é, quando acontece, e o botão que segue o estado da
## minha inscrição na divisão escolhida.

const UI := preload("res://core/telas/HubUI.gd")
const TEXT := preload("res://core/telas/ChampionshipText.gd")
const SERVICE := preload("res://core/services/ChampionshipService.gd")
const SHEETS := preload("res://core/telas/ChampionshipSheets.gd")
const SIDE_COLUMN := 480.0
## Estados em que a vaga ainda é minha e dá para abrir mão dela.
const HOLDING := ["waitlisted", "registered", "presence_open", "present", "awaiting_opponent", "table_ready"]
const PLAYING := ["awaiting_opponent", "table_ready", "under_review"]

var screen: Control
var at: Dictionary
var first: Control


func _init(host: Control, place: Dictionary) -> void:
	screen = host
	at = place
	add_theme_constant_override("separation", 24)
	mouse_filter = MOUSE_FILTER_PASS
	size_flags_horizontal = SIZE_EXPAND_FILL
	_build()


func title() -> String:
	var event: Dictionary = screen.service.details.get(at["slug"], {})
	return str(event.get("name", "")) if event.get("name", "") != "" else tr("CHAMP_TITLE")


func _build() -> void:
	var event: Dictionary = screen.service.details.get(at["slug"], {})
	var division: Dictionary = screen.division_of(at["slug"], at["division"])
	if event.is_empty() or division.is_empty():
		var panel: Control = screen.pending_panel() if event.is_empty() else screen.state_panel(tr("CHAMP_NO_DIVISIONS"))
		add_child(panel)
		first = panel.find_child("BtnTentarDeNovo", true, false) as Control
		return
	at["division"] = division["id"]
	var intro := _intro(event, division)
	var main: Control = screen.main_block(str(event["slug"]), division)
	var facts := _facts(event, division)
	var more := _more(event, division)
	var chain: Array = [main.find_child("BtnPrincipal", true, false)]
	chain.append_array(more.get_children())
	if screen._page.wide:
		var row := UIKit.hbox(40)
		var about := UIKit.vbox(20)
		about.size_flags_horizontal = SIZE_EXPAND_FILL
		about.add_child(intro)
		about.add_child(facts)
		var side := UIKit.vbox(14)
		side.custom_minimum_size.x = SIDE_COLUMN
		side.add_child(main)
		side.add_child(more)
		row.add_child(about)
		row.add_child(side)
		add_child(row)
	else:
		# No telefone a ação vem antes dos fatos: é o que a pessoa veio fazer,
		# e não pode ficar abaixo da dobra.
		for block: Control in [intro, main, facts, more]:
			if block.get_child_count() > 0:
				add_child(block)
			else:
				block.free()
	# Só agora os comandos têm um ancestral comum para o caminho do foco.
	first = screen.link_column(chain)


## O resumo do evento e, com mais de uma divisão, a escolha entre elas.
func _intro(event: Dictionary, division: Dictionary) -> Control:
	var column := UIKit.vbox(20)
	if event["summary"] != "":
		var summary := UI.paragraph(event["summary"], UIKit.FONTE_CORPO, UI.TEXT)
		summary.name = "ResumoCampeonato"
		column.add_child(summary)
	var divisions: Array = event["divisions"]
	if divisions.size() > 1:
		var options: Array = []
		for entry: Dictionary in divisions:
			options.append([entry["id"], entry["name"] if entry["name"] != "" else screen.text.game_of(entry)])
		column.add_child(UI.strip(UI.choices(options, division["id"], _pick, "Divisao_", false)))
	return column


func _facts(event: Dictionary, division: Dictionary) -> Control:
	var column := UIKit.vbox(20)
	var now: int = screen.service.now()
	var facts := UI.grid(2, 12)
	facts.name = "Fatos"
	for fact: Array in [
		["Jogo", tr("CHAMP_FACT_GAME"), screen.text.game_of(division)],
		["Formato", tr("CHAMP_FACT_FORMAT"), screen.text.format_of(division)],
		["Vagas", tr("CHAMP_FACT_SEATS"), screen.text.seats_of(division)],
		["Inicio", tr("CHAMP_FACT_START"), screen.text.day_time(division["starts_at"], now)],
		["Inscricoes", tr("CHAMP_FACT_REGISTRATION"),
			screen.text.span(division["registration_opens_at"], division["registration_closes_at"], now)],
		["Presenca", tr("CHAMP_FACT_PRESENCE"),
			screen.text.span(division["checkin_opens_at"], division["checkin_closes_at"], now)],
		["Nivel", tr("CHAMP_FACT_LEVEL"), division["level"]],
		["Edicao", tr("CHAMP_FACT_EDITION"), event["edition"]],
	]:
		if fact[2] != "":
			facts.add_child(_fact(fact[0], fact[1], fact[2]))
	column.add_child(facts)
	var note := tr("CHAMP_TIME_NOTE")
	if division["tolerance_minutes"] > 0:
		note += " " + tr("CHAMP_TOLERANCE_NOTE") % division["tolerance_minutes"]
	column.add_child(UI.paragraph(note))
	return column


## Rótulo em cima, valor embaixo: a data inteira cabe em meia largura.
func _fact(id: String, caption: String, value: String) -> Control:
	var panel := UI.surface(16)
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	var column := UIKit.vbox(2)
	panel.add_child(column)
	column.add_child(UI.trimmed(caption, UIKit.FONTE_MIUDA, UI.MUTED))
	var words := UI.paragraph(value, UIKit.FONTE_CORPO, UI.TEXT)
	words.name = "Fato" + id
	column.add_child(words)
	return panel


## Os comandos que não dependem do estado: minha partida, regulamento, fase,
## compartilhar e, com a vaga na mão, TV e desistência.
func _more(event: Dictionary, division: Dictionary) -> Control:
	var slug := str(event["slug"])
	var my: Dictionary = division["my"]
	var state := TEXT.state_of(division)
	var column := UIKit.vbox(14)
	if my.has("next") and state in PLAYING:
		_button(column, "BtnMinhaPartida", tr("CHAMP_MY_MATCH"), screen.open.bind("match", slug, division["id"]))
	_button(column, "BtnRegulamento", tr("CHAMP_REGULATION"), func() -> void: SHEETS.regulation(screen, event))
	var league: bool = division["format"] == "league"
	_button(column, "BtnFase", tr("CHAMP_STANDINGS") if league else tr("CHAMP_BRACKET"),
		screen.open.bind("stage", slug, division["id"], {"mode": "table" if league else "bracket"}))
	var share := _button(column, "BtnCompartilhar", tr("CHAMP_SHARE"), Callable())
	UI.connect_action(share, func() -> void:
		screen.copier.call(SERVICE.share_url(slug))
		share.text = tr("CHAMP_SHARED")
		share.accessibility_name = share.text)
	if my.has("registration") and state in HOLDING:
		_button(column, "BtnTV", tr("CHAMP_TV_OPTIONS"), func() -> void: SHEETS.tv(screen, slug, division), UI.Look.QUIET)
		var leave := _button(column, "BtnDesistir", tr("CHAMP_WITHDRAW"),
			func() -> void: SHEETS.withdraw(screen, slug, division), UI.Look.QUIET)
		leave.add_theme_color_override("font_color", TableStyle.RED)
	return column


func _button(host: Control, id: String, words: String, action: Callable, look := UI.Look.PLAIN) -> Button:
	var out := UI.button(words, action, look)
	out.name = id
	host.add_child(out)
	return out


func _pick(id: String) -> void:
	at["division"] = id
	screen.say("")
	screen.render()
