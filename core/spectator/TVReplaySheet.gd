extends "res://core/telas/HubSheet.gd"

## A folha das gravações: lista, visualização, confirmação e autorização para
## gravar. Assistir não emite evento nenhum: não conta como jogar.

const Library := preload("res://core/spectator/TVReplayLibrary.gd")
const Recording := preload("res://core/spectator/TVReplayMatch.gd")
const Archive := preload("res://addons/jogos_core/spectator/jogos_spectator_replay_archive.gd")
const Player := preload("res://addons/jogos_core/spectator/jogos_spectator_replay_player.gd")
const Board := preload("res://core/spectator/TVLocalBoard.gd")
const Outcome := preload("res://core/spectator/TVLocalText.gd")
const Text := preload("res://core/spectator/TVReplayText.gd")

enum View { LIST, WATCH, CONFIRM, RECORD }

const SPEEDS: Array[float] = [0.5, 1.0, 2.0, 4.0, 8.0]
## Quadro que demora mais que isto é aplicativo suspenso: a reprodução segue de
## onde estava em vez de pular os lances.
const SUSPENDED_MSEC := 1000
const BOARD_MIN := 220.0
const BOARD_MAX := 570.0
## O que a folha ocupa além do tabuleiro.
const BOARD_REST := 640.0

var library: Library
var recording: Recording
var view: View = View.LIST
var player: Player = null

var _archive: Archive = null
var _board: Board = null
var _where: Label = null
var _slider: HSlider = null
var _play: Button = null
var _speed_button: Button = null
var _speed := 1.0
var _seen := 0
var _next_expiry := 0
var _cancel := Callable()
var _first: Button = null
var _by_keys := false


func _ready() -> void:
	super()
	recording.changed.connect(_on_recording_changed)
	closed.connect(_leave_player)
	resized.connect(_fit_board)


func _input(event: InputEvent) -> void:
	if event is InputEventKey or event is InputEventJoypadButton:
		_by_keys = true
	elif event is InputEventMouseButton or event is InputEventScreenTouch:
		_by_keys = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED and player != null:
		player.pause()
		_draw_player()


func _process(_delta: float) -> void:
	if not visible:
		return
	if player == null:
		if view == View.LIST and _next_expiry > 0 and library.now() >= _next_expiry:
			show_library(Text.of("expired"))
		return
	if not _archive.enforce(library.now()):
		player = null
		show_library(Text.of("expired"))
		return
	if not player.is_playing():
		return
	var ticks: int = library.ticks.call()
	if ticks - _seen > SUSPENDED_MSEC:
		player.pause()
		player.play()
	_seen = ticks
	if player.tick(ticks) or not player.is_playing():
		_draw_player()


## O Voltar dentro da folha. Falso quando já está na primeira tela.
func step_back() -> bool:
	match view:
		View.CONFIRM:
			_cancel.call()
			return true
		View.WATCH:
			show_library()
			return true
	return false


# --------------------------------------------------------------------- lista

func show_library(notice := "") -> void:
	_leave_player()
	_start(View.LIST, "library")
	if notice != "":
		content.add_child(UI.paragraph(notice, UIKit.FONTE_CORPO, UI.ACCENT))
	content.add_child(UI.paragraph(Text.of("library_about")))
	var items := library.items()
	_next_expiry = 0
	for item in items:
		if item.expires > library.now() and (_next_expiry == 0 or item.expires < _next_expiry):
			_next_expiry = item.expires
		content.add_child(_row(item))
	if items.is_empty():
		content.add_child(UI.empty(Text.of("empty")))
	_focus()


func _row(item: Dictionary) -> Control:
	var panel := UI.surface(18, UI.BACK)
	var column := UIKit.vbox(10)
	panel.add_child(column)
	column.add_child(UI.trimmed(Text.date(item.saved, true)))
	var facts := PackedStringArray()
	if item.problem != "":
		facts.append(Text.problem(item.problem))
	else:
		facts.append(Outcome.of(item.result) if item.finished else Text.of("interrupted"))
		facts.append(Text.of("moves") % item.moves)
	if item.expires > 0 and item.problem != "grant":
		facts.append(Text.of("until") % Text.date(item.expires))
	column.add_child(UI.paragraph(" · ".join(facts)))
	var actions := UIKit.hbox(12)
	column.add_child(actions)
	if item.problem == "":
		_button("BtnVer_" + item.id, Text.of("watch"), show_watch.bind(item.id), UI.Look.PRIMARY, actions)
	_button("BtnExcluir_" + item.id, Text.of("delete"),
		_ask_delete.bind(item.id, show_library), UI.Look.PLAIN, actions)
	return panel


func _ask_delete(id: String, back: Callable) -> void:
	_confirm(_delete.bind(id), back)


func _delete(id: String) -> void:
	var removed := library.remove(id) == OK
	show_library("" if removed else Text.of("delete_failed"))


func _confirm(action: Callable, back: Callable) -> void:
	_leave_player()
	_cancel = back
	_start(View.CONFIRM, "delete_title")
	content.add_child(UI.paragraph(Text.of("delete_ask"), UIKit.FONTE_CORPO, UI.TEXT))
	_button("BtnManter", Text.of("keep"), back, UI.Look.PRIMARY)
	_button("BtnConfirmarExclusao", Text.of("delete"), action, UI.Look.PLAIN)
	_focus()


# -------------------------------------------------------------- visualização

func show_watch(id: String) -> void:
	_leave_player()
	_archive = library.open(id)
	if _archive == null:
		show_library(Text.problem(library.last_error))
		return
	player = Player.new(_archive)
	# Ponto que não serve é recusado e a gravação abre do começo.
	player.restore(library.points.get(id, {}))
	player.set_speed(_speed)
	_start(View.WATCH, "library")
	_where = UI.paragraph("", UIKit.FONTE_CORPO, UI.TEXT)
	_where.name = "LanceAtual"
	_where.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(_where)
	_board = Board.new()
	content.add_child(_board)
	_fit_board()
	if _archive.end_reason() != Library.Format.END_FINISHED:
		content.add_child(UI.paragraph(Text.of("interrupted_about")))
	_build_controls(id)
	_draw_player()
	_focus()


func _build_controls(id: String) -> void:
	var column := UIKit.vbox(12)
	column.size_flags_horizontal = SIZE_EXPAND_FILL
	footer.add_child(column)
	_slider = HSlider.new()
	_slider.name = "BuscarLance"
	_slider.max_value = maxi(1, _archive.count() - 1)
	_slider.step = 1
	_slider.editable = _archive.count() > 1
	_slider.accessibility_name = Text.of("seek")
	_slider.custom_minimum_size.y = UIKit.TOQUE_MIN
	_slider.value_changed.connect(func(value: float) -> void: seek_move(int(value)))
	column.add_child(_slider)

	var line := UIKit.hbox(12)
	column.add_child(line)
	var previous := UI.icon_button(TableGlyph.Kind.BACK, Text.of("previous"), _step.bind(-1))
	previous.name = "BtnLanceAnterior"
	line.add_child(previous)
	_play = _button("BtnTocar", Text.of("play"), toggle_play, UI.Look.PRIMARY, line)
	_first = _play
	var next := UI.icon_button(TableGlyph.Kind.NEXT, Text.of("next"), _step.bind(1))
	next.name = "BtnProximoLance"
	line.add_child(next)
	_speed_button = _button("BtnVelocidade", "", _next_speed, UI.Look.PLAIN, line)

	var ends := UIKit.hbox(12)
	column.add_child(ends)
	_button("BtnVoltarLista", Text.of("back"), show_library, UI.Look.PLAIN, ends)
	_button("BtnExcluirAtual", Text.of("delete"), _ask_delete.bind(id, show_watch.bind(id)), UI.Look.QUIET, ends)


func toggle_play() -> void:
	if player == null:
		return
	if player.is_playing():
		player.pause()
	else:
		_seen = library.ticks.call()
		player.play()
	_draw_player()


## Vai direto a uma posição gravada, contada a partir de zero.
func seek_move(index: int) -> void:
	if player == null:
		return
	player.seek_to(_archive.generation_at(index), _archive.sequence_at(index))
	_draw_player()


func _step(amount: int) -> void:
	if player != null:
		player.step(amount)
		_draw_player()


func _next_speed() -> void:
	_speed = SPEEDS[(SPEEDS.find(_speed) + 1) % SPEEDS.size()]
	if player != null:
		player.set_speed(_speed)
		_draw_player()


func _draw_player() -> void:
	if player == null or view != View.WATCH:
		return
	var state := player.state()
	if state.is_empty():
		return
	_board.show_state(state, true)
	_slider.set_value_no_signal(player.index())
	var total := Library.moves_of(_archive.state_at(_archive.count() - 1))
	var situation := Outcome.of(state.result)
	if state.result == Recording.PLAYING:
		situation = Outcome.of("turn_red" if state.turn == 1 else "turn_yellow")
	_where.text = "%s · %s" % [Text.of("move") % [Library.moves_of(state), total], situation]
	_label(_play, Text.of("pause" if player.is_playing() else "play"))
	_label(_speed_button, "%s×" % String.num(_speed, 1).trim_suffix(".0"))
	_speed_button.accessibility_name = Text.of("speed") % _speed_button.text


func _fit_board() -> void:
	if is_instance_valid(_board):
		_board.custom_minimum_size.y = clampf(size.y - BOARD_REST, BOARD_MIN, BOARD_MAX)


## Guarda o ponto em que parou. Quem viu até o fim recomeça do início.
func _leave_player() -> void:
	if player == null:
		return
	if player.is_at_end():
		library.points.erase(_archive.id())
	else:
		library.points[_archive.id()] = player.checkpoint()
	player = null
	_archive.close()


# ------------------------------------------------------------------ gravação

func show_recording(notice := "") -> void:
	_leave_player()
	_start(View.RECORD, "record")
	if notice != "":
		content.add_child(UI.paragraph(notice, UIKit.FONTE_CORPO, UI.ACCENT))
	match recording.phase:
		Recording.Phase.RECORDING:
			_heading("recording")
			content.add_child(UI.paragraph(Text.of("recording_about")))
			_button("BtnPararGuardar", Text.of("stop_keep"), recording.stop.bind(true), UI.Look.PRIMARY)
			_button("BtnPararExcluir", Text.of("stop_delete"), _ask_stop, UI.Look.PLAIN)
		Recording.Phase.SAVED:
			_heading("saved")
		Recording.Phase.FAILED:
			_heading("failed")
			content.add_child(UI.paragraph(Text.of("failed_about")))
		Recording.Phase.READY:
			_offer()
		_:
			content.add_child(UI.paragraph(Text.of("unavailable")))
	_button("BtnBiblioteca", Text.of("library"), show_library, UI.Look.QUIET)
	_focus()


func _offer() -> void:
	if not recording.can_allow():
		content.add_child(UI.paragraph(Text.of("over")))
		return
	if library.is_full():
		content.add_child(UI.paragraph(Text.of("full") % Library.LIMIT))
		return
	_heading("record_ask")
	content.add_child(UI.paragraph(Text.of("record_about")))
	content.add_child(UI.paragraph(Text.of("record_scope")))
	_button("BtnAgoraNao", Text.of("not_now"), close_sheet, UI.Look.PLAIN)
	for days in Library.DAYS:
		_button("BtnGravar%d" % days, Text.of("allow") % days, _allow.bind(days), UI.Look.PRIMARY)


func _allow(days: int) -> void:
	var error := recording.allow(days)
	if error != OK and recording.phase != Recording.Phase.FAILED:
		show_recording(Text.of("start_failed"))


func _ask_stop() -> void:
	_confirm(_stop_and_delete.bind(library.busy), show_recording)


## A partida pode ter acabado com a pergunta na tela. Aí o arquivo já está
## fechado, e o sim da pessoa vale para ele do mesmo jeito.
func _stop_and_delete(id: String) -> void:
	if library.busy == id:
		recording.stop(false)
		show_recording()
	else:
		_delete(id)


func _on_recording_changed() -> void:
	if visible and view == View.RECORD:
		show_recording()


# --------------------------------------------------------------------- peças

func _start(next: View, key: String) -> void:
	view = next
	title = Text.of(key)
	_title.text = title
	UI.clear(content)
	UI.clear(footer)
	_first = null
	_scroll.scroll_vertical = 0


func _heading(key: String) -> void:
	content.add_child(UI.paragraph(Text.of(key), UI.FONT_SECTION, UI.TEXT))


func _button(id: String, text: String, action: Callable, look: UI.Look, host: Node = null) -> Button:
	var out := UI.button(text, action, look)
	out.name = id
	out.size_flags_horizontal = SIZE_EXPAND_FILL
	(content if host == null else host).add_child(out)
	if _first == null:
		_first = out
	return out


func _label(button: Button, text: String) -> void:
	button.text = text
	button.accessibility_name = text


func _focus() -> void:
	_take_focus.call_deferred()


## O contorno só aparece para quem está no teclado ou no controle.
func _take_focus() -> void:
	if is_instance_valid(_first) and _first.is_visible_in_tree():
		_first.grab_focus(not _by_keys)
