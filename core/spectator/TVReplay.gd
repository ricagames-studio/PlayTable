extends CanvasLayer

## Gravações locais do Quatro em Linha contra a IA. Nada é gravado sem o sim
## desta partida, e nada daqui usa rede, perfil ou progresso.
##
## Ligação, como autoload depois de `TVPanel` no `project.godot`:
##
##   TVReplay="*res://core/spectator/TVReplay.gd"
##
## Em `ConnectFourGame.gd`, `_publish_tv()` já é chamado no início, em cada lance
## aceito e na partida nova. Ele passa a entregar a posição nos dois casos, porque
## é aqui que mesa em rede ou de duas pessoas é recusada:
##
##   func _publish_tv(turn: int, result: String) -> void:
##       var cells := board.cells.map(func(cell: Variant) -> int: return int(cell))
##       var state := {"board": cells, "turn": turn, "result": result}
##       if em_rede:
##           NetworkManager.publish_tv(state, result != "playing")
##       var replay := get_node_or_null("/root/TVReplay")
##       if replay != null:
##           replay.observe(self, state)
##
## Botões, em qualquer tela:
##
##   botao_menu.pressed.connect(TVReplay.open_library)
##   botao_da_partida.pressed.connect(TVReplay.open_recording)
##
## O botão da partida pode mostrar que está gravando com `is_recording()` e o
## sinal `recording_changed`. O Voltar do Android passa pela cena, não por aqui:
## no começo de `BaseGame.voltar_do_aparelho()` e de `MainMenu.handle_back()`:
##
##   if TVReplay.handle_back():
##       return true

signal recording_changed

const Library := preload("res://core/spectator/TVReplayLibrary.gd")
const Recording := preload("res://core/spectator/TVReplayMatch.gd")
const Sheet := preload("res://core/spectator/TVReplaySheet.gd")

## Logo acima da central da TV (95) e abaixo do aviso de recompensa (100).
const LAYER := 96

var library: Library
var recording: Recording

var _sheet: Sheet = null
var _behind: Control = null
var _behind_focus: Control.FocusBehaviorRecursive = Control.FOCUS_BEHAVIOR_INHERITED


## `custom` serve à suíte, que usa outra pasta e outro relógio.
func _init(custom: Library = null) -> void:
	library = Library.new() if custom == null else custom
	recording = Recording.new(library)
	recording.changed.connect(recording_changed.emit)


func _ready() -> void:
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	library.purge()
	var scenes := get_node_or_null("/root/SceneManager")
	if scenes != null and scenes.has_signal(&"scene_changing"):
		scenes.connect(&"scene_changing", func(_path: String) -> void: close())


func _exit_tree() -> void:
	recording.leave()
	_release_behind()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and handle_back():
		get_viewport().set_input_as_handled()


## Cada posição confirmada pela regra do jogo. Sem autorização, nada vai ao disco.
func observe(table: Node, state: Dictionary) -> void:
	recording.observe(table, state)


func is_recording() -> bool:
	return recording.phase == Recording.Phase.RECORDING


func open_library() -> void:
	_open()
	_sheet.show_library()


## A pergunta desta partida ou, já gravando, os botões de parar.
func open_recording() -> void:
	_open()
	_sheet.show_recording()


func is_open() -> bool:
	return is_instance_valid(_sheet) and not _sheet.is_queued_for_deletion() and _sheet.visible


func close() -> void:
	if is_open():
		_sheet.close_sheet()


## Volta uma tela ou fecha a folha. Falso quando não havia nada aberto.
func handle_back() -> bool:
	if not is_open():
		return false
	if not _sheet.step_back():
		_sheet.close_sheet()
	return true


func _open() -> void:
	if is_open():
		return
	_sheet = Sheet.new()
	_sheet.library = library
	_sheet.recording = recording
	_sheet.closed.connect(_release_behind)
	_sheet.open(self)
	_hold_behind()


## Com a folha aberta, o Tab não passeia pela tela que está atrás.
func _hold_behind() -> void:
	_release_behind()
	_behind = get_tree().current_scene as Control
	if _behind != null:
		_behind_focus = _behind.focus_behavior_recursive
		_behind.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED


func _release_behind() -> void:
	if is_instance_valid(_behind):
		_behind.focus_behavior_recursive = _behind_focus
	_behind = null
