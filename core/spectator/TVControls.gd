extends CanvasLayer

## A TV dentro do aplicativo: a porta "Assistir" no início e, na partida em rede
## que aceita transmissão, um botão na barra de cima que abre a central.
##
## Nenhuma cena conhece esta classe. Ela percebe a barra e o menu entrando na
## árvore e conversa com o `NetworkManager` só por `tv_supported()`,
## `tv_link()`, `set_tv_consent()` e `tv_changed`. Sem isso, ou numa sala que não
## transmite, o botão da partida não existe.
##
## Nada é autorizado sozinho. O aceite sai apenas do toque no botão que diz o
## alcance, e vale para uma partida: rodada nova o retira.

const Link := preload("res://core/spectator/TVControlLink.gd")
const Text := preload("res://core/spectator/TVControlText.gd")
const Buttons := preload("res://core/spectator/TVControlButton.gd")
const Sheet := preload("res://core/spectator/TVControlSheet.gd")
const Stage := Buttons.Stage
const LocalHost := preload("res://core/spectator/TVLocalHost.gd")
const LocalScreen := preload("res://core/spectator/TVLocalScreen.tscn")

var _local_host: LocalHost
var _receiver: Control

## Acima do cartão de resultado (90) e abaixo do aviso de recompensa (100).
const LAYER := 95
const HOME := "res://core/telas/MainMenu.gd"
const API: Array[StringName] = [&"tv_supported", &"tv_link", &"set_tv_consent", &"is_active"]

## Trocáveis pela suíte: nem navegador nem área de transferência de verdade.
var network: Node = null
var open_url: Callable = func(url: String) -> int: return OS.shell_open(url)
var copy_text: Callable = func(text: String) -> void: DisplayServer.clipboard_set(text)

var stage: int = Stage.UNAVAILABLE

var _asked := false
var _listed := false
var _ended := false
var _copied := false
## O endereço que pedimos para encerrar e a sala ainda não confirmou.
var _closing := ""
## A sala já respondeu ao nosso sim: daí em diante um "off" vale como fim.
var _heard := false
## Retirada feita sem ligação: a sala só fica sabendo na volta.
var _unsent := false
var _link_up := true
var _queued := false
var _by_keys := false
var _bar: GameTopBar = null
var _button: Button = null
var _sheet: Sheet = null
var _private_panel: Node
var _solo_panel: Node
var _behind: Control = null
var _behind_focus: Control.FocusBehaviorRecursive = Control.FOCUS_BEHAVIOR_INHERITED


func _ready() -> void:
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	if name == &"TVPanel" and get_parent() == get_tree().root:
		_private_panel = preload("res://core/spectator/TVPrivatePanel.gd").new()
		_private_panel.name = "PrivateViewing"
		add_child(_private_panel)
		_solo_panel = preload("res://core/spectator/TVSoloPanel.gd").new()
		_solo_panel.name = "SoloViewing"
		add_child(_solo_panel)
	if network == null:
		network = get_node_or_null("/root/NetworkManager")
	_listen(network, &"tv_changed", _queue_sync)
	_listen(network, &"players_changed", _queue_sync)
	_listen(network, &"peer_left", _queue_sync)
	_listen(network, &"state_changed", _queue_sync.unbind(1))
	_listen(network, &"link_changed", _on_link_changed)
	_listen(network, &"match_started", _on_match_started)
	_listen(network, &"restart_received", _on_round_restarted)
	_listen(get_node_or_null("/root/SceneManager"), &"scene_changing", _on_scene_changing)
	get_tree().node_added.connect(_on_node_added)
	_queue_sync()


func _exit_tree() -> void:
	_release_behind()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_queue_sync()


func _input(event: InputEvent) -> void:
	if event is InputEventKey or event is InputEventJoypadButton:
		_by_keys = true
	elif event is InputEventMouseButton or event is InputEventScreenTouch:
		_by_keys = false
	if event.is_action_pressed("ui_cancel"):
		if is_instance_valid(_receiver):
			_receiver.queue_free()
			get_viewport().set_input_as_handled()
			return
		if is_instance_valid(_local_host) and _local_host.visible:
			_local_host.hide()
			get_viewport().set_input_as_handled()
			return
	if is_open() and event.is_action_pressed("ui_cancel"):
		close_center()
		get_viewport().set_input_as_handled()


# ------------------------------------------------------------------ comandos

func open_portal() -> void:
	if int(open_url.call(Link.portal())) == OK:
		return
	for door in get_tree().root.find_children(Buttons.DOOR, "Button", true, false):
		var hint := door.find_child("Aviso", true, false) as Label
		if hint != null:
			hint.text = Text.of("watch_failed")


func _is_lan() -> bool:
	return is_instance_valid(network) and network.has_method(&"tv_lan") and network.call(&"tv_lan")


func _open_receiver() -> void:
	if is_instance_valid(_receiver) or _in_match():
		return
	_receiver = LocalScreen.instantiate()
	add_child(_receiver)
	var close := Button.new()
	close.text = LocalHost.Text.of("close")
	close.pressed.connect(_receiver.queue_free)
	_receiver.add_child(close)
	close.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)


func open_center() -> void:
	if _is_lan():
		if not is_instance_valid(_local_host):
			_local_host = LocalHost.new()
			_local_host.network = network
			add_child(_local_host)
		_local_host.show()
		return
	if stage == Stage.UNAVAILABLE or is_open():
		return
	_copied = false
	_sheet = Sheet.new()
	_sheet.allow_requested.connect(allow)
	_sheet.withdraw_requested.connect(withdraw)
	_sheet.copy_requested.connect(copy_link)
	_sheet.closed.connect(_on_sheet_closed)
	_draw_sheet()
	_sheet.open(self)
	_hold_behind()
	_sheet.focus_first.call_deferred(not _by_keys)


func close_center() -> void:
	if is_open():
		_sheet.close_sheet()


func is_open() -> bool:
	return is_instance_valid(_sheet) and not _sheet.is_queued_for_deletion() and _sheet.visible


## Para o Voltar do aparelho: `true` quando a central estava aberta e fechou.
func handle_back() -> bool:
	if is_instance_valid(_solo_panel) and _solo_panel.handle_back():
		return true
	if is_instance_valid(_private_panel) and _private_panel.handle_back():
		return true
	if is_instance_valid(_receiver):
		_receiver.queue_free()
		return true
	if is_instance_valid(_local_host) and _local_host.visible:
		_local_host.hide()
		return true
	if not is_open():
		return false
	close_center()
	return true


## O sim desta pessoa. Os outros continuam precisando dar o deles.
func allow(listed: bool) -> void:
	if stage != Stage.OFF or _match_over():
		_draw_sheet()
		return
	_asked = true
	_listed = listed
	_ended = false
	_heard = false
	network.call(&"set_tv_consent", true, listed)
	_sync()


## Retira o sim desta pessoa, o que encerra a transmissão para todos.
func withdraw() -> void:
	_take_back()
	_sync()


func copy_link() -> void:
	var link := viewer_link()
	if link == "":
		return
	copy_text.call(link)
	_copied = true
	_draw_sheet()
	_sheet_focus()


## Só existe ao vivo, e só depois da conferência.
func viewer_link() -> String:
	if stage != Stage.LIVE:
		return ""
	var secrets: Array[String] = [str(network.get(&"room_code"))]
	var room: Variant = network.get(&"room")
	if room is Dictionary:
		for key: String in ["code", "token"]:
			secrets.append(str(room.get(key, "")))
	return Link.viewer(_raw_link(), secrets)


# ------------------------------------------------------------------ situação

func _available() -> bool:
	if not is_instance_valid(network):
		return false
	for method in API:
		if not network.has_method(method):
			return false
	return bool(network.call(&"is_active")) and bool(network.call(&"tv_supported"))


func _raw_link() -> String:
	return str(network.call(&"tv_link")) if _available() else ""


func _read_stage() -> int:
	if _is_lan():
		match _status():
			"live": return Stage.LIVE
			"waiting": return Stage.WAITING
		return Stage.OFF
	if not _available():
		return Stage.UNAVAILABLE
	if _unsent:
		return Stage.ENDING
	var link := _raw_link()
	if link != "":
		return Stage.ENDING if link == _closing else Stage.LIVE
	return Stage.WAITING if _asked else Stage.OFF


## "off", "waiting" ou "live" quando a rede informa; "" quando não.
func _status() -> String:
	var value: Variant = network.get(&"tv_status") if is_instance_valid(network) else null
	return value if value is String else ""


## O sim que está na tela ainda vale do outro lado? Sem ligação não se sabe.
func _consent_gone(before: int) -> bool:
	if not _link_up:
		return false
	match _status():
		"waiting":
			return false
		"off":
			return _heard or before == Stage.LIVE or _match_over()
	return before == Stage.LIVE


func _queue_sync() -> void:
	if not _queued:
		_queued = true
		_sync.call_deferred()


func _sync() -> void:
	_queued = false
	if not is_inside_tree():
		return
	var before := stage
	if _link_up:
		_unsent = false
	stage = _read_stage()
	if _asked and _status() in ["waiting", "live"]:
		_heard = true
	if stage == Stage.LIVE:
		_asked = true
	elif stage == Stage.WAITING and _consent_gone(before):
		# Alguém encerrou ou a partida acabou. A sala pode ainda guardar o nosso
		# sim: retirá-lo impede que a TV volte sem uma pergunta nova.
		_take_back()
		stage = _read_stage()
	if stage == Stage.UNAVAILABLE and (_link_up or not _in_match()):
		_forget()
	if stage != Stage.ENDING and _raw_link() != _closing:
		_closing = ""
	if stage == Stage.OFF and before in [Stage.LIVE, Stage.ENDING]:
		_ended = true
	if stage != before:
		_copied = false
	_refresh_bar()
	if stage != before:
		_flash(before)
	if stage == Stage.UNAVAILABLE:
		close_center()
	elif is_open():
		_draw_sheet()
		if stage != before:
			_sheet_focus()


## A sala sem TV recusa este controle, então ele só vai para quem anunciou.
func _take_back() -> void:
	_closing = _raw_link()
	_unsent = not _link_up
	_heard = false
	_asked = false
	_listed = false
	if _available():
		network.call(&"set_tv_consent", false)


func _forget() -> void:
	_asked = false
	_listed = false
	_ended = false
	_heard = false
	_unsent = false
	_closing = ""


func _in_match() -> bool:
	return is_instance_valid(network) and network.has_method(&"is_active") and bool(network.call(&"is_active"))


func _match_over() -> bool:
	var game := _game()
	return game != null and game.game_over


func _on_link_changed(online: bool) -> void:
	_link_up = online
	_queue_sync()


func _on_match_started(_game_id: String) -> void:
	_link_up = true
	_forget()
	_queue_sync()


## O link vale por uma partida. A revanche precisa de outro sim de todos.
func _on_round_restarted() -> void:
	if _asked or stage in [Stage.LIVE, Stage.WAITING]:
		_take_back()
		_ended = true
	else:
		_ended = false
	_queue_sync()


func _on_scene_changing(_path: String) -> void:
	if is_instance_valid(_local_host):
		_local_host.hide()
	if is_instance_valid(_receiver):
		_receiver.queue_free()
	close_center()


# --------------------------------------------------------------------- telas

func _on_node_added(node: Node) -> void:
	if node is GameTopBar:
		_bar = node
		_queue_sync()
	elif node.name == &"BtnOnline" and node is Button:
		_add_door.call_deferred(node)


## Logo abaixo de "Jogar online". O menu se remonta sozinho e a porta volta com
## ele, já no idioma novo.
func _add_door(online: Variant) -> void:
	if not is_instance_valid(online) or not (online as Node).is_inside_tree():
		return
	var host: Node = online.get_parent()
	if not _is_home(host) or host.has_node(Buttons.DOOR):
		return
	var door := Buttons.door(open_portal)
	host.add_child(door)
	host.move_child(door, online.get_index() + 1)
	var local := Buttons.UI.button(LocalHost.Text.of("title"), _open_receiver)
	local.name = "BtnTVLocal"
	host.add_child(local)
	host.move_child(local, door.get_index() + 1)
	var replay := get_node_or_null("/root/TVReplay")
	if replay != null:
		var label := preload("res://core/spectator/TVReplayText.gd").of("library")
		var recordings := Buttons.UI.button(label, replay.open_library)
		recordings.name = "BtnTVReplays"
		host.add_child(recordings)
		host.move_child(recordings, local.get_index() + 1)


func _is_home(node: Node) -> bool:
	while node != null:
		var script := node.get_script() as Script
		if script != null and script.resource_path == HOME:
			return true
		node = node.get_parent()
	return false


func _game() -> BaseGame:
	if not is_instance_valid(_bar) or not _bar.is_inside_tree():
		return null
	return _bar.get_parent() as BaseGame


## O botão entra na fila da barra, que já é espaço reservado: não cobre a mesa.
func _refresh_bar() -> void:
	var game := _game()
	var wanted := stage != Stage.UNAVAILABLE and game != null and game.game_id == str(network.get(&"game_id"))
	var line: HBoxContainer = null
	if game != null:
		line = _bar.get_node_or_null("Linha") as HBoxContainer
	if is_instance_valid(_button) and (not wanted or _button.get_parent() != line):
		var old := _button.get_parent() as HBoxContainer
		if old != null:
			old.remove_child(_button)
			var mode := old.get_node_or_null("BtnMode") as Control
			if mode == null or not mode.visible:
				old.add_theme_constant_override("separation", GameTopBar.RESPIRO)
		_button.queue_free()
		_button = null
	if not wanted or line == null:
		return
	if not is_instance_valid(_button):
		_button = Buttons.bar(open_center)
		line.add_theme_constant_override("separation", GameTopBar.RESPIRO_APERTADO)
		line.add_child(_button)
		var help := line.get_node_or_null("BtnRules")
		if help != null:
			line.move_child(_button, help.get_index())
	Buttons.set_stage(_button, stage)


## Aviso curto no lugar do nome do jogo. Se não couber, o ícone já mudou.
func _flash(before: int) -> void:
	if _game() == null or not is_instance_valid(_button):
		return
	if stage == Stage.LIVE:
		_bar.show_xp_reward(Text.of("flash_live"))
	elif stage == Stage.OFF and before in [Stage.LIVE, Stage.ENDING]:
		_bar.show_xp_reward(Text.of("flash_ended"))


func _draw_sheet() -> void:
	if not is_instance_valid(_sheet) or _sheet.is_queued_for_deletion():
		return
	_sheet.show_stage(stage, {"link": viewer_link(), "listed": _listed, "copied": _copied,
		"ended": _ended, "over": _match_over()})


func _sheet_focus() -> void:
	if is_open():
		_sheet.focus_first.call_deferred(not _by_keys)


## Com a central aberta, o Tab não passeia pela mesa que está atrás.
func _hold_behind() -> void:
	_release_behind()
	_behind = _game()
	if _behind != null:
		_behind_focus = _behind.focus_behavior_recursive
		_behind.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED


func _release_behind() -> void:
	if is_instance_valid(_behind):
		_behind.focus_behavior_recursive = _behind_focus
	_behind = null


func _on_sheet_closed() -> void:
	_release_behind()
	if _by_keys and is_instance_valid(_button) and _button.is_inside_tree():
		_button.grab_focus()


static func _listen(source: Node, event: StringName, action: Callable) -> void:
	if source != null and source.has_signal(event) and not source.is_connected(event, action):
		source.connect(event, action)
