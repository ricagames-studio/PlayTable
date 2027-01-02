extends VBoxContainer

## A fase de uma divisão: a chave do mata-mata, rodada por rodada, ou a
## classificação e as rodadas dos pontos corridos.
##
## Lista, e não árvore desenhada: no telefone a miniatura da chave não se lê.

const UI := preload("res://core/telas/HubUI.gd")
const SERVICE := preload("res://core/services/ChampionshipService.gd")
const Glyph := TableGlyph.Kind
const ROUND_WIDTH := 460.0
const TABLE_WIDTH := 980.0
const NUMBER_WIDTH := 50.0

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
	return tr("CHAMP_STANDINGS") if at.get("mode", "bracket") == "table" else \
		(tr("CHAMP_ROUNDS") if at.get("mode") == "rounds" else tr("CHAMP_BRACKET"))


func _build() -> void:
	var slug := str(at["slug"])
	var division: Dictionary = screen.division_of(slug, at["division"])
	var key := SERVICE.key(slug, str(division.get("id", "")))
	var stage: Dictionary = screen.service.stages.get(key, {})
	if division.is_empty() or stage.is_empty():
		_state(screen.pending_panel())
		return
	var event: Dictionary = screen.service.details[slug]
	var heading := event["name"] as String
	if division["name"] != "":
		heading += " · " + division["name"]
	add_child(UI.paragraph("%s · %s" % [heading, screen.text.format_of(division)]))
	var league: bool = division["format"] == "league"
	if league:
		var tabs := UI.choices([["table", tr("CHAMP_STANDINGS")], ["rounds", tr("CHAMP_ROUNDS")]],
			at.get("mode", "table"), _pick, "Fase_")
		add_child(UI.strip(tabs))
		first = tabs.get_node("Fase_" + str(at.get("mode", "table")))
	if league and at.get("mode", "table") == "table":
		_table(screen.service.standings.get(key, []))
	else:
		_rounds(stage, "league" if league else "knockout")


func _pick(mode: String) -> void:
	at["mode"] = mode
	screen.render()


func _state(panel: Control) -> void:
	add_child(panel)
	var again := panel.find_child("BtnTentarDeNovo", true, false) as Control
	if again != null:
		first = again


# ------------------------------------------------------------------ rodadas

func _rounds(stage: Dictionary, format: String) -> void:
	var rounds: Array = stage["rounds"]
	if rounds.is_empty():
		_state(screen.state_panel(tr("CHAMP_STAGE_EMPTY")))
		return
	var now: int = screen.service.now()
	var grid := UI.grid(mini(rounds.size(), UI.columns_for(screen._page.content_width(), ROUND_WIDTH, 24, 4)), 24)
	grid.name = "Rodadas"
	for entry: Dictionary in rounds:
		var block := UIKit.vbox(12)
		block.name = "Rodada_%d" % entry["number"]
		block.size_flags_horizontal = SIZE_EXPAND_FILL
		block.size_flags_vertical = SIZE_SHRINK_BEGIN
		block.add_child(UI.section(screen.text.round_name(entry["number"], rounds.size(), format)))
		for pair: Dictionary in entry["matches"]:
			block.add_child(_pair(pair, now))
		grid.add_child(block)
	add_child(grid)


## Um confronto: os dois lados, o placar da série e em que pé está.
func _pair(pair: Dictionary, now: int) -> Control:
	var panel := UI.surface(16)
	panel.name = "Confronto_" + str(pair["id"])
	var column := UIKit.vbox(6)
	panel.add_child(column)
	var played: bool = pair["wins_a"] + pair["wins_b"] + pair["draws"] > 0 or pair["winner"] != ""
	for side in ["a", "b"]:
		var won: bool = pair["winner"] == side
		var row := UIKit.hbox(10)
		# O vencedor leva a marca, e não só a cor.
		var mark := UI.icon(Glyph.CHECK, 26, UI.ACCENT if won else Color.TRANSPARENT)
		mark.name = "Venceu_" + side if won else "Lado_" + side
		row.add_child(mark)
		var slot: Dictionary = pair[side]
		var known: bool = slot["kind"] == "player"
		var who := UI.trimmed(screen.text.slot_name(slot), UIKit.FONTE_CORPO,
			UI.TEXT if known and (won or pair["winner"] == "") else UI.MUTED)
		who.name = "Nome_" + side
		row.add_child(who)
		if played and known:
			row.add_child(UI.label(str(pair["wins_" + side]), UIKit.FONTE_CORPO, UI.TEXT if won else UI.MUTED))
		column.add_child(row)
	var status := UI.paragraph(screen.text.pair_status(pair, now))
	status.name = "Situacao"
	column.add_child(status)
	return panel


# ------------------------------------------------------------ classificação

func _table(rows: Array) -> void:
	if rows.is_empty():
		_state(screen.state_panel(tr("CHAMP_STANDINGS_EMPTY")))
		return
	var panel := UI.surface(16)
	panel.name = "TabelaClassificacao"
	# Numa tela muito larga a tabela não estica: nome e números ficariam longe
	# demais um do outro para ler a linha.
	if screen._page.content_width() > TABLE_WIDTH + 240.0:
		panel.size_flags_horizontal = SIZE_SHRINK_BEGIN
		panel.custom_minimum_size.x = TABLE_WIDTH
	var grid := UI.grid(8, 8)
	panel.add_child(grid)
	var heads := [tr("CHAMP_COL_RANK"), tr("CHAMP_COL_NAME"), tr("CHAMP_COL_PLAYED"), tr("CHAMP_COL_WINS"),
		tr("CHAMP_COL_DRAWS"), tr("CHAMP_COL_LOSSES"), tr("CHAMP_COL_BALANCE"), tr("CHAMP_COL_POINTS")]
	for i in heads.size():
		grid.add_child(_cell(heads[i], i, UI.MUTED, UIKit.FONTE_MIUDA))
	var mine := str(FriendsService.me.get("handle", ""))
	for row: Dictionary in rows:
		var me: bool = row["me"] or (mine != "" and row["handle"] == mine)
		var ink := UI.ACCENT if me else UI.TEXT
		var who: String = tr("CHAMP_YOU") % row["handle"] if me else row["handle"]
		var balance := ("+%d" if row["balance"] > 0 else "%d") % row["balance"]
		var values := [str(row["rank"]), who, str(row["played"]), str(row["wins"]), str(row["draws"]),
			str(row["losses"]), balance, str(row["points"])]
		for i in values.size():
			var cell := _cell(values[i], i, ink, UIKit.FONTE_CORPO)
			if i == 1:
				cell.name = "Linha_%d" % row["rank"]
			grid.add_child(cell)
	add_child(panel)
	add_child(UI.paragraph(tr("CHAMP_TABLE_LEGEND")))


## A coluna do nome cede espaço; as de número têm largura fixa e alinham à direita.
func _cell(words: String, column: int, ink: Color, px: int) -> Label:
	if column == 1:
		return UI.trimmed(words, px, ink)
	var out := UI.label(words, px, ink)
	out.custom_minimum_size.x = NUMBER_WIDTH
	out.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return out
