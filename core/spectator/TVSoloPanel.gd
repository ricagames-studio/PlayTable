extends Node

## O convite por link nos onze jogos individuais.
##
## Reconhece a cena pelo `scene_file_path` e põe um botão na barra de cima, que
## já é espaço reservado. O botão abre a folha com a explicação, o aceite, o link
## e o fim. Numa sala, pela internet ou na rede local, nada disto existe. Sair da
## cena, suspender ou fechar o aplicativo revoga, e só um novo toque em "Permitir
## por link" abre outra sessão.
##
## Só lê a cena, por `TVSolo.project()`. Nada daqui joga ou mexe em progresso.

const Protocol := preload("res://core/spectator/TVPrivateProtocol.gd")
const Session := preload("res://core/spectator/TVPrivateSession.gd")
const Solo := preload("res://core/spectator/TVSolo.gd")
const Buttons := preload("res://core/spectator/TVControlButton.gd")
const Sheet := preload("res://core/telas/HubSheet.gd")
const UI := preload("res://core/telas/CasinoUI.gd")

const BOX := "TVSolo"
const BAR := "BtnTVSolo"
const ALLOW := "BtnTVSoloAllow"
const COPY := "BtnTVSoloCopy"
const STOP := "BtnTVSoloStop"
## A mesma altura da central da TV.
const LAYER := 95
const ROOM_CHECKS: Array[StringName] = [&"is_active", &"in_lobby"]

const PT := {
	"title": "Assistir por link",
	"off": "Desligado",
	"about": "Quem tiver o link vê o nome do jogo, o tabuleiro ou as cartas abertas, os contadores da partida e se ela terminou. Seu nome, a imagem da tela, suas moedas e suas anotações não são enviados, nem a solução, as minas escondidas, as cartas fechadas ou onde estão as palavras que faltam.",
	"terms": "Vale para esta sessão, por até 30 minutos, e não aparece em listas. Quem receber o link pode repassar. Sair do jogo ou do aplicativo encerra.",
	"allow": "Permitir por link",
	"unavailable": "Este jogo ainda não está pronto para ser assistido.",
	"connecting": "Conectando",
	"live": "Ativo",
	"live_about": "Sair do jogo ou do aplicativo encerra a transmissão.",
	"copy": "Copiar link",
	"copied": "Link copiado",
	"stop": "Parar",
	"stopped": "Encerrado. O link não vale mais.",
	"failed": "Não foi possível conectar.",
	"lost": "A conexão caiu e a transmissão foi encerrada.",
	"expired": "Encerrado ao completar 30 minutos.",
}

const EN := {
	"title": "Watch by link",
	"off": "Off",
	"about": "Anyone with the link sees the game's name, the board or the face-up cards, the counters and whether the game has ended. Your name, screen image, coins and notes are not sent, nor are the solution, hidden mines, face-down cards or where the missing words are.",
	"terms": "It covers this session, for up to 30 minutes, and is not shown in any list. Whoever gets the link can pass it on. Leaving the game or the app ends it.",
	"allow": "Allow by link",
	"unavailable": "This game is not ready to be watched yet.",
	"connecting": "Connecting",
	"live": "On",
	"live_about": "Leaving the game or the app ends the broadcast.",
	"copy": "Copy link",
	"copied": "Link copied",
	"stop": "Stop",
	"stopped": "Ended. The link no longer works.",
	"failed": "Could not connect.",
	"lost": "The connection dropped and the broadcast ended.",
	"expired": "Ended after 30 minutes.",
}

const ES := {
	"title": "Ver por enlace",
	"off": "Apagado",
	"about": "Quien tenga el enlace ve el nombre del juego, el tablero o las cartas descubiertas, los contadores de la partida y si terminó. No se envían tu nombre, la imagen de la pantalla, tus monedas ni tus notas, ni la solución, las minas ocultas, las cartas cerradas o dónde están las palabras que faltan.",
	"terms": "Vale para esta sesión, por hasta 30 minutos, y no aparece en listas. Quien reciba el enlace puede compartirlo. Salir del juego o de la aplicación la termina.",
	"allow": "Permitir por enlace",
	"unavailable": "Este juego todavía no está listo para verse.",
	"connecting": "Conectando",
	"live": "Activo",
	"live_about": "Salir del juego o de la aplicación termina la transmisión.",
	"copy": "Copiar enlace",
	"copied": "Enlace copiado",
	"stop": "Detener",
	"stopped": "Terminado. El enlace ya no funciona.",
	"failed": "No se pudo conectar.",
	"lost": "Se perdió la conexión y la transmisión terminó.",
	"expired": "Terminado al cumplir 30 minutos.",
}

const ENDINGS := {
	Session.Reason.STOPPED: "stopped", Session.Reason.FAILED: "failed",
	Session.Reason.LOST: "lost", Session.Reason.EXPIRED: "expired",
}

## Trocáveis pela suíte: nem rede nem área de transferência de verdade.
var network: Node = null
var make_session: Callable = func() -> Session: return Session.new()
var copy_text: Callable = func(text: String) -> void: DisplayServer.clipboard_set(text)
var project: Callable = func(game_id: String, table: Node) -> Dictionary:
	return Solo.project(game_id, table)

var _scene: Node = null
var _id := ""
var _session: Session = null
## A sessão da cena anterior, enquanto o socket dela termina de fechar.
var _leaving: Session = null
var _look_at := 0
var _copied := false
var _unready := false
var _layer := CanvasLayer.new()
var _sheet: Sheet = null
var _box: VBoxContainer = null
var _button: Button = null
var _behind: Control = null
var _behind_focus: Control.FocusBehaviorRecursive = Control.FOCUS_BEHAVIOR_INHERITED


static func text(key: String) -> String:
	var code := TranslationServer.get_locale().to_lower()
	var table: Dictionary = PT if code.begins_with("pt") else ES if code.begins_with("es") else EN
	return table.get(key, key)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_layer.layer = LAYER
	add_child(_layer)
	if network == null:
		network = get_node_or_null("/root/NetworkManager")
	get_tree().node_added.connect(_on_node_added)
	var manager := get_node_or_null("/root/SceneManager")
	if manager != null:
		manager.connect(&"scene_changing", _on_scene_changing)
	for node in get_tree().root.get_children():
		_on_node_added(node)


func _exit_tree() -> void:
	stop()
	_remove_button()
	_release_behind()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST:
			stop()
		NOTIFICATION_TRANSLATION_CHANGED:
			if is_node_ready():
				_render()


func _input(event: InputEvent) -> void:
	if is_open() and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if _leaving != null:
		_leaving.poll()
		if _leaving.is_settled():
			_leaving = null
	if _id == "":
		return
	if not available():
		stop()
		close()
	if _session != null:
		if _session.is_active() and Time.get_ticks_msec() >= _look_at:
			_look_at = Time.get_ticks_msec() + Session.VIEW_GAP_MS
			_session.set_view(project.call(_id, _scene))
		_session.poll()
	_place_button()


# ------------------------------------------------------------------ comandos

## O id do jogo individual aberto, ou "".
func game() -> String:
	return _id


## Um valor de `TVPrivateSession.State`.
func state() -> int:
	return _session.state if _session != null else Session.State.IDLE


## A cena é mesmo a do jogo e não há sala em andamento, na internet ou na LAN.
func available() -> bool:
	return _id != "" and is_instance_valid(_scene) and _scene.get("game_id") == _id and not _in_room()


## O aceite da pessoa, só para esta sessão. É o único caminho que abre conexão.
func allow() -> bool:
	if not available() or (_session != null and _session.is_active()):
		return false
	var view: Dictionary = project.call(_id, _scene)
	_unready = view.is_empty()
	if _unready:
		_render()
		return false
	_copied = false
	_session = make_session.call()
	_session.changed.connect(_render)
	if not _session.start_visual(true, _id):
		return false
	_session.set_view(view)
	_look_at = Time.get_ticks_msec() + Session.VIEW_GAP_MS
	return true


func stop() -> void:
	if _session != null:
		_session.stop()


func viewer_link() -> String:
	return _session.link() if _session != null else ""


func copy_link() -> bool:
	var link := viewer_link()
	if link == "":
		return false
	copy_text.call(link)
	_copied = true
	_render()
	return true


func open() -> void:
	if not available() or is_open():
		return
	_unready = false
	_sheet = Sheet.new()
	_sheet.title = text("title")
	_sheet.closed.connect(_release_behind)
	_box = UIKit.vbox(16)
	_box.name = BOX
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sheet.content.add_child(_box)
	_sheet.open(_layer)
	_render()
	_behind = _scene as Control
	if _behind != null:
		_behind_focus = _behind.focus_behavior_recursive
		_behind.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED


func close() -> void:
	if is_open():
		_sheet.close_sheet()


func is_open() -> bool:
	return is_instance_valid(_sheet) and not _sheet.is_queued_for_deletion() and _sheet.visible


## Para o Voltar do aparelho: `true` quando a folha estava aberta e fechou.
func handle_back() -> bool:
	if not is_open():
		return false
	close()
	return true


# --------------------------------------------------------------------- cenas

func _in_room() -> bool:
	if not is_instance_valid(network):
		return false
	return ROOM_CHECKS.any(func(method: StringName) -> bool:
		return network.has_method(method) and bool(network.call(method)))


func _on_node_added(node: Node) -> void:
	if Protocol.solo_of(node) != "":
		# Adiado: a cena monta a barra enquanto entra na árvore.
		_adopt.call_deferred(node)


func _adopt(node: Variant) -> void:
	if not is_instance_valid(node) or not (node as Node).is_inside_tree() or node == _scene:
		return
	_release()
	_scene = node
	_id = Protocol.solo_of(_scene)
	_scene.tree_exiting.connect(_on_scene_exiting.bind(_scene), CONNECT_ONE_SHOT)


func _release() -> void:
	if _session != null:
		_session.stop()
		_leaving = _session
		_session = null
	close()
	_remove_button()
	_scene = null
	_id = ""


func _on_scene_exiting(node: Node) -> void:
	if node == _scene:
		_release()


## A saída começa com um esmaecer. O link não espera por ele.
func _on_scene_changing(_path: String) -> void:
	stop()
	close()


# --------------------------------------------------------------------- telas

## Entra na fila da barra, ao lado da ajuda: não cobre a mesa nem outro botão.
func _place_button() -> void:
	if not available():
		_remove_button()
		return
	if is_instance_valid(_button):
		return
	var bar := _scene.get("top_bar") as GameTopBar
	if bar == null:
		return
	var line := bar.get_node_or_null("Linha") as HBoxContainer
	if line == null:
		return
	_button = Buttons.bar(open)
	_button.name = BAR
	line.add_theme_constant_override("separation", GameTopBar.RESPIRO_APERTADO)
	line.add_child(_button)
	var help := line.get_node_or_null("BtnRules")
	if help != null:
		line.move_child(_button, help.get_index())
	_render()


func _remove_button() -> void:
	if is_instance_valid(_button):
		var line := _button.get_parent() as HBoxContainer
		if line != null:
			var mode := line.get_node_or_null("BtnMode") as Control
			if mode == null or not mode.visible:
				line.add_theme_constant_override("separation", GameTopBar.RESPIRO)
		_button.hide()
		_button.queue_free()
	_button = null


func _render() -> void:
	var now := state()
	if is_instance_valid(_button):
		var stage := Buttons.Stage.OFF
		var spoken := "off"
		if now == Session.State.LIVE:
			stage = Buttons.Stage.LIVE
			spoken = "live"
		elif now == Session.State.CONNECTING:
			stage = Buttons.Stage.WAITING
			spoken = "connecting"
		Buttons.set_stage(_button, stage)
		_button.accessibility_name = "%s: %s" % [text("title"), text(spoken)]
		_button.tooltip_text = _button.accessibility_name
	if is_instance_valid(_box) and not _box.is_queued_for_deletion():
		_fill(now)


func _fill(now: int) -> void:
	var owner_of_focus: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	var focused := owner_of_focus != null and _box.is_ancestor_of(owner_of_focus)
	for child in _box.get_children():
		_box.remove_child(child)
		child.queue_free()
	match now:
		Session.State.CONNECTING:
			_status("connecting")
			_add_button(STOP, "stop", stop)
		Session.State.LIVE:
			_status("live")
			_box.add_child(UIKit.paragrafo(text("live_about")))
			_add_button(COPY, "copied" if _copied else "copy", copy_link)
			_add_button(STOP, "stop", stop)
		_:
			var ending: String = ENDINGS.get(_session.reason, "off") if _session != null else "off"
			_status("unavailable" if _unready else ending)
			_box.add_child(UIKit.paragrafo(text("about")))
			_box.add_child(UIKit.paragrafo(text("terms")))
			_add_button(ALLOW, "allow", allow)
	if focused:
		var first := _box.find_children("*", "Button", false, false)
		if not first.is_empty() and (first[0] as Button).is_inside_tree():
			(first[0] as Button).grab_focus()


func _status(key: String) -> void:
	var out := UIKit.paragrafo(text(key), UIKit.FONTE_CORPO, UIKit.TEXTO)
	out.name = "Status"
	_box.add_child(out)


func _add_button(id: String, key: String, action: Callable) -> void:
	var out := UIKit.chip(text(key))
	out.name = id
	# O conteúdo troca debaixo do dedo: o segundo toque de um toque duplo não
	# pode virar outro comando, menos ainda um aceite.
	(out as JogosTapButton).tap_group = self
	UI.connect_action(out, action)
	_box.add_child(out)


func _release_behind() -> void:
	if is_instance_valid(_behind):
		_behind.focus_behavior_recursive = _behind_focus
	_behind = null
