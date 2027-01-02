extends "res://core/telas/HubSheet.gd"

## O motor só recebe as opções ao aplicar. Fechar preserva até o bônus ativo.
signal applied(mode: String, support: bool, bonuses: bool)

const MODES := ["adaptive", "relaxed", "classic", "challenge"]
const TEXT := {
	"title": ["Ritmo de jogo", "Game pace", "Ritmo de juego"],
	"adaptive": ["Adaptativo", "Adaptive", "Adaptativo"],
	"relaxed": ["Leve", "Relaxed", "Relajado"],
	"classic": ["Clássico", "Classic", "Clásico"],
	"challenge": ["Desafio", "Challenge", "Desafío"],
	"adaptive_info": [
		"Poucas tentativas antecipam grades maiores. Erros e dicas reduzem o ritmo. Jogue sem pressa.",
		"Solving in a few tries brings larger grids forward. Mistakes and hints ease the pace. Take your time.",
		"Resolver en pocos intentos adelanta cuadrículas grandes. Los errores y las pistas reducen el ritmo. Juega sin prisa."],
	"relaxed_info": [
		"Segue a ordem original. Com a ajuda ligada, você pode abrir uma letra grátis no início de cada fase.",
		"Play in the original order. With help on, you can reveal a free letter at the start of each stage.",
		"Sigue el orden original. Con la ayuda activa, puedes revelar una letra gratis al inicio de cada nivel."],
	"classic_info": [
		"Segue a ordem original das grades restantes, com dicas pagas em moedas. Sem ajustes automáticos.",
		"Play remaining grids in their original order. Hints cost coins. No automatic changes.",
		"Sigue el orden original de las cuadrículas pendientes. Las pistas cuestan monedas. Sin ajustes automáticos."],
	"challenge_info": [
		"Antecipa grades com mais letras e intercala fases curtas. As dicas custam moedas.",
		"Play larger grids earlier, with shorter stages in between. Hints cost coins.",
		"Adelanta cuadrículas con más letras y alterna niveles cortos. Las pistas cuestan monedas."],
	"support": ["Oferecer dicas grátis", "Offer free hints", "Ofrecer pistas gratis"],
	"help": [
		"Se travar, toque em Grátis para abrir uma letra. Até duas por fase.",
		"Up to two per stage if you get stuck. Only tap Free when you want a letter.",
		"Hasta dos por nivel si te atascas. Solo se revela la letra al tocar Gratis."],
	"bonuses": ["Bônus na partida", "In-game bonuses", "Bonos en la partida"],
	"events": [
		"OVNI, dinamite e monstro. Desligar encerra o bônus atual.",
		"UFO, dynamite and monster. Turning this off ends any active bonus.",
		"OVNI, dinamita y monstruo. Desactivar esta opción termina el bono activo."],
	"progress": ["Fase %d de %d  ·  %d letras", "Stage %d of %d  ·  %d letters", "Nivel %d de %d  ·  %d letras"],
	"keep": ["A grade atual e seus acertos ficam salvos.", "Your current grid and answers are kept.", "Se conservan la cuadrícula y tus aciertos."],
	"free": ["Grátis", "Free", "Gratis"],
	"offer": ["Dica grátis disponível", "Free hint available", "Pista gratis disponible"],
	"apply": ["Aplicar", "Apply", "Aplicar"],
	"on": ["Sim", "On", "Sí"],
	"off": ["Não", "Off", "No"],
}

var _mode: String
var _support: bool
var _bonuses: bool
var _description: Label
var _support_row: HBoxContainer
var _support_help: Label
var _options := {}


static func caption(key: String) -> String:
	var lang := TranslationServer.get_locale().left(2)
	return TEXT[key][1 if lang == "en" else (2 if lang == "es" else 0)]


func display(host: Control, state: Dictionary) -> void:
	title = caption("title")
	span = 960
	content.add_theme_constant_override("separation", 12)
	var pace: Dictionary = state.progress.pace
	_support = pace.support
	_bonuses = pace.bonuses
	content.add_child(UI.label(caption("progress") % [state.progress.level, state.total, state.board.rack.length()], 27, TableStyle.GOLD))
	var grid := UI.grid(2, 12)
	grid.name = "Modos"
	for key: String in MODES:
		var option := UI.button(caption(key), _choose.bind(key))
		option.name = key
		option.size_flags_horizontal = SIZE_EXPAND_FILL
		option.toggle_mode = true
		option.add_theme_font_size_override("font_size", 28)
		_options[key] = option
		grid.add_child(option)
	content.add_child(grid)
	_description = UI.paragraph("", 26, UI.TEXT)
	content.add_child(_description)
	_support_row = _toggle("support", _support, func(enabled: bool) -> void: _support = enabled)
	_support_help = UI.paragraph(caption("help"), 26)
	content.add_child(_support_help)
	_toggle("bonuses", _bonuses, func(enabled: bool) -> void: _bonuses = enabled)
	content.add_child(UI.paragraph(caption("events"), 26))
	content.add_child(UI.paragraph(caption("keep"), 26, TableStyle.GREEN))
	var apply := UI.button(caption("apply"), _apply, UI.Look.PRIMARY)
	apply.name = "Aplicar"
	apply.size_flags_horizontal = SIZE_EXPAND_FILL
	footer.add_child(apply)
	_choose(pace.mode)
	open(host)
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO


func _toggle(key: String, selected: bool, change: Callable) -> HBoxContainer:
	var row := UIKit.hbox(12)
	row.name = key
	var label := UI.paragraph(caption(key), 27, UI.TEXT)
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)
	var choose := func(enabled: bool) -> void:
		# A rolagem e o botão nativo ainda processam o fim do toque neste quadro.
		UI.select.call_deferred(row.get_node("Escolha"), enabled)
		change.call(enabled)
	var choices := UI.choices([[true, caption("on")], [false, caption("off")]], selected, choose, "Valor", false)
	choices.name = "Escolha"
	for button: Button in choices.get_children():
		button.accessibility_name = caption(key) + " · " + button.text
	row.add_child(choices)
	content.add_child(row)
	return row


func _choose(mode: String) -> void:
	_mode = mode
	for key: String in MODES:
		var button: Button = _options[key]
		var active := key == mode
		UI.style(button, UI.Look.PRIMARY if active else UI.Look.PLAIN)
		button.set_pressed_no_signal.call_deferred(active)
		button.text = ("✓  " if active else "") + caption(key)
	_description.text = caption(mode + "_info")
	_support_row.visible = mode in ["adaptive", "relaxed"]
	_support_help.visible = _support_row.visible


func _apply() -> void:
	applied.emit(_mode, _support, _bonuses)
	close_sheet()
