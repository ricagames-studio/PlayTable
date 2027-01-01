extends "res://core/telas/HubSheet.gd"

## A central da TV: explica, pergunta, mostra o link e encerra. Só desenha a
## situação que recebe; quem decide e fala com a sala é o `TVControls`.

signal allow_requested(listed: bool)
signal withdraw_requested
signal copy_requested

const Text := preload("res://core/spectator/TVControlText.gd")
const Buttons := preload("res://core/spectator/TVControlButton.gd")
const Stage := Buttons.Stage

var _first: Button = null


## `info`: `link`, `listed`, `copied`, `ended` e `over`.
func show_stage(stage: int, info: Dictionary) -> void:
	title = Text.of("title")
	if _title != null:
		_title.text = title
	UI.clear(content)
	_first = null
	match stage:
		Stage.WAITING:
			_waiting(info)
		Stage.LIVE:
			_live(info)
		Stage.ENDING:
			_ending()
		_:
			_off(info)


## `quiet` deixa o foco pronto para o teclado sem desenhar o contorno em quem
## chegou pelo toque.
func focus_first(quiet: bool) -> void:
	if is_instance_valid(_first) and _first.is_inside_tree():
		_first.grab_focus(quiet)


func _off(info: Dictionary) -> void:
	if bool(info.get("over", false)):
		_heading("off_over", UI.TEXT)
		_button("BtnTVAgoraNao", "not_now", close_sheet, UI.Look.PLAIN)
		return
	_heading("off_ended" if bool(info.get("ended", false)) else "off", UI.TEXT)
	for key: String in ["about", "about_rules"]:
		_line(key)
	_button("BtnTVPermitirLink", "allow_link", func() -> void: allow_requested.emit(false), UI.Look.PRIMARY)
	_line("about_link")
	_button("BtnTVPermitirPublica", "allow_public", func() -> void: allow_requested.emit(true), UI.Look.PLAIN)
	_line("about_public")
	_button("BtnTVAgoraNao", "not_now", close_sheet, UI.Look.QUIET)


func _waiting(info: Dictionary) -> void:
	_heading("waiting", UI.ACCENT)
	_line("waiting_about")
	_choice(info)
	_button("BtnTVRetirar", "withdraw", func() -> void: withdraw_requested.emit(), UI.Look.PLAIN)


func _live(info: Dictionary) -> void:
	_heading("live", Buttons.LIVE_COLOR)
	_choice(info)
	var link := str(info.get("link", ""))
	if link == "":
		_line("link_bad")
	else:
		_line("live_about")
		var plate := UI.surface(18, UI.BACK)
		var address := UI.trimmed(link, UIKit.FONTE_MIUDA)
		address.name = "EnderecoTV"
		plate.add_child(address)
		content.add_child(plate)
		_button("BtnTVCopiar", "copied" if bool(info.get("copied", false)) else "copy",
			func() -> void: copy_requested.emit(), UI.Look.PRIMARY)
	_button("BtnTVEncerrar", "stop", func() -> void: withdraw_requested.emit(), UI.Look.PLAIN)


func _ending() -> void:
	_heading("ending", UI.ACCENT)
	_line("ending_about")
	_button("BtnTVEncerrar", "retry", func() -> void: withdraw_requested.emit(), UI.Look.PLAIN)


func _choice(info: Dictionary) -> void:
	_line("mine_public" if bool(info.get("listed", false)) else "mine_link")


func _heading(key: String, color: Color) -> void:
	var out := UI.paragraph(Text.of(key), UI.FONT_SECTION, color)
	out.name = "SituacaoTV"
	content.add_child(out)


func _line(key: String) -> void:
	content.add_child(UI.paragraph(Text.of(key)))


func _button(id: String, key: String, action: Callable, look: UI.Look) -> void:
	var out := UI.button(Text.of(key), action, look)
	out.name = id
	out.size_flags_horizontal = SIZE_EXPAND_FILL
	content.add_child(out)
	if _first == null:
		_first = out
