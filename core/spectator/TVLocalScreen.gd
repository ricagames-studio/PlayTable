extends Control

## A tela da sala: digita-se o endereço e o código, e a mesa aparece. Roda
## sozinha, sem partida e sem internet:
##
##   godot --path . res://core/spectator/TVLocalScreen.tscn

const Receiver := preload("res://core/spectator/TVLocalReceiver.gd")
const Board := preload("res://core/spectator/TVLocalBoard.gd")
const Text := preload("res://core/spectator/TVLocalText.gd")
const Wire := preload("res://core/spectator/TVLocalWire.gd")

const BACKGROUND := Color("0b1229")
const MARGIN := 32

var receiver := Receiver.new()

var _notice := Label.new()
var _form := VBoxContainer.new()
var _address := LineEdit.new()
var _code := LineEdit.new()
var _board := Board.new()
var _turn := Label.new()
var _leave := Button.new()
var _kept_on := false
var _was_on := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	receiver.changed.connect(_refresh)
	_refresh()
	_address.grab_focus()


func _process(_delta: float) -> void:
	receiver.poll()


func _exit_tree() -> void:
	receiver.leave()
	_keep_on(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED:
		receiver.refresh()


func _build() -> void:
	var back := ColorRect.new()
	back.color = BACKGROUND
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	var frame := MarginContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "top", "right", "bottom"]:
		frame.add_theme_constant_override("margin_" + side, MARGIN)
	add_child(frame)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	frame.add_child(column)

	_line(_notice, 26)
	column.add_child(_notice)
	_form.add_theme_constant_override("separation", 12)
	column.add_child(_form)
	_field(_address, "address", "192.168.1.5:%d" % Wire.PORT, 21)
	_field(_code, "code", "XXXXX-XXXXX", Wire.CODE_LENGTH + 1)
	_code.text_submitted.connect(func(_text: String) -> void: _connect_now())
	_form.add_child(_button(Button.new(), "connect", _connect_now))
	_board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_board)
	_line(_turn, 32)
	column.add_child(_turn)
	column.add_child(_button(_leave, "leave", receiver.leave))


func _field(edit: LineEdit, key: String, example: String, length: int) -> void:
	var title := Label.new()
	title.text = Text.of(key)
	_form.add_child(title)
	edit.placeholder_text = example
	edit.max_length = length
	edit.custom_minimum_size.y = 56
	_form.add_child(edit)


func _button(button: Button, key: String, action: Callable) -> Button:
	button.text = Text.of(key)
	button.custom_minimum_size.y = 56
	button.pressed.connect(action)
	return button


func _line(label: Label, font_size: int) -> void:
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)


func _connect_now() -> void:
	receiver.pair(_address.text, _code.text)
	# Código usado não serve de novo.
	_code.clear()


func _refresh() -> void:
	var typing := receiver.phase in [Receiver.Phase.IDLE, Receiver.Phase.ENDED]
	var state := receiver.state()
	_form.visible = typing
	_leave.visible = not typing
	_board.visible = not typing
	_board.show_state(state, receiver.is_fresh())
	_notice.text = _message()
	_turn.text = _outcome(state)
	_keep_on(receiver.phase in [Receiver.Phase.READY, Receiver.Phase.LOST])


func _message() -> String:
	match receiver.phase:
		Receiver.Phase.IDLE:
			return Text.of("form")
		Receiver.Phase.CONNECTING:
			return Text.of("connecting")
		Receiver.Phase.CONFIRMING:
			return Text.of("confirming") % receiver.check
		Receiver.Phase.LOST:
			return Text.of("lost")
		Receiver.Phase.ENDED:
			return Text.ending(receiver.reason)
	if receiver.status == Wire.LIVE and not receiver.is_fresh():
		return Text.of("updating")
	return Text.of(receiver.status)


func _outcome(state: Dictionary) -> String:
	if state.is_empty():
		return ""
	if state["result"] != "playing":
		return Text.of(state["result"])
	return Text.of("turn_red" if state["turn"] == 1 else "turn_yellow")


## A tela não apaga enquanto mostra a sala, e volta ao que era depois.
func _keep_on(wanted: bool) -> void:
	if wanted == _kept_on:
		return
	_kept_on = wanted
	if wanted:
		_was_on = DisplayServer.screen_is_kept_on()
	DisplayServer.screen_set_keep_on(wanted or _was_on)
