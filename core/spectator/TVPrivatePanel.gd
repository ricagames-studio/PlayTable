extends Node

## O convite, o estado e o fim do acompanhamento privado nos sete simuladores.
##
## Reconhece a cena pelo `scene_file_path` e usa espaço que ela já reserva: a
## folha de ajustes das mesas e, no Video Poker, a barra de cima. Nada fica
## solto sobre a mesa. Sair da cena, suspender ou fechar o aplicativo revoga, e
## só um novo toque em "Permitir por link" abre outra sessão.
##
## A sessão é sempre a v2: quem assiste vê o que `TVSimTable` lê da mesa.

const Protocol := preload("res://core/spectator/TVPrivateProtocol.gd")
const Session := preload("res://core/spectator/TVPrivateSession.gd")
const SimTable := preload("res://core/spectator/TVSimTable.gd")
const Buttons := preload("res://core/spectator/TVControlButton.gd")
const Sheet := preload("res://core/telas/HubSheet.gd")
const UI := preload("res://core/telas/CasinoUI.gd")

const BOX := "TVPrivate"
const BAR := "BtnTVPrivate"
const ALLOW := "BtnTVPrivateAllow"
const COPY := "BtnTVPrivateCopy"
const STOP := "BtnTVPrivateStop"
## A mesma altura da central da TV.
const LAYER := 95

const PT := {
	"title": "Acompanhamento privado",
	"off": "Desligado",
	"about": "Quem tiver o link vê o nome do simulador, o que a mesa já mostrou (roda, bola, números, símbolos ou cartas viradas) e se a rodada está em espera, em andamento ou concluída. Seu nome, a imagem da tela, suas moedas, fichas, apostas e escolhas não são enviados, nem cartas fechadas ou resultados que a mesa ainda não mostrou.",
	"terms": "Vale para esta sessão, por até 30 minutos, e não aparece em listas. Quem receber o link pode repassar. Sair da mesa ou do aplicativo encerra.",
	"allow": "Permitir por link",
	"connecting": "Conectando",
	"live": "Ativo",
	"live_about": "Sair da mesa ou do aplicativo encerra o acompanhamento.",
	"copy": "Copiar link",
	"copied": "Link copiado",
	"stop": "Parar",
	"stopped": "Encerrado. O link não vale mais.",
	"failed": "Não foi possível conectar.",
	"lost": "A conexão caiu e o acompanhamento foi encerrado.",
	"expired": "Encerrado ao completar 30 minutos.",
}

const EN := {
	"title": "Private viewing",
	"off": "Off",
	"about": "Anyone with the link sees the simulator's name, what the table has already shown (wheel, ball, numbers, symbols or face-up cards) and whether the round is waiting, in progress or finished. Your name, screen image, coins, chips, bets and choices are not sent, nor are face-down cards or results the table has not shown yet.",
	"terms": "It covers this session, for up to 30 minutes, and is not shown in any list. Whoever gets the link can pass it on. Leaving the table or the app ends it.",
	"allow": "Allow by link",
	"connecting": "Connecting",
	"live": "On",
	"live_about": "Leaving the table or the app ends the viewing.",
	"copy": "Copy link",
	"copied": "Link copied",
	"stop": "Stop",
	"stopped": "Ended. The link no longer works.",
	"failed": "Could not connect.",
	"lost": "The connection dropped and the viewing ended.",
	"expired": "Ended after 30 minutes.",
}

const ES := {
	"title": "Seguimiento privado",
	"off": "Apagado",
	"about": "Quien tenga el enlace ve el nombre del simulador, lo que la mesa ya mostró (rueda, bola, números, símbolos o cartas descubiertas) y si la ronda está en espera, en curso o terminada. No se envían tu nombre, la imagen de la pantalla, tus monedas, fichas, apuestas ni elecciones, ni las cartas cerradas o los resultados que la mesa aún no mostró.",
	"terms": "Vale para esta sesión, por hasta 30 minutos, y no aparece en listas. Quien reciba el enlace puede compartirlo. Salir de la mesa o de la aplicación lo termina.",
	"allow": "Permitir por enlace",
	"connecting": "Conectando",
	"live": "Activo",
	"live_about": "Salir de la mesa o de la aplicación termina el seguimiento.",
	"copy": "Copiar enlace",
	"copied": "Enlace copiado",
	"stop": "Detener",
	"stopped": "Terminado. El enlace ya no funciona.",
	"failed": "No se pudo conectar.",
	"lost": "Se perdió la conexión y el seguimiento terminó.",
	"expired": "Terminado al cumplir 30 minutos.",
}

const ENDINGS := {
	Session.Reason.STOPPED: "stopped", Session.Reason.FAILED: "failed",
	Session.Reason.LOST: "lost", Session.Reason.EXPIRED: "expired",
}

## Trocáveis pela suíte: nem rede nem área de transferência de verdade.
var make_session: Callable = func() -> Session: return Session.new()
var copy_text: Callable = func(text: String) -> void: DisplayServer.clipboard_set(text)
var project: Callable = func(game_id: String, table: Node, phase: int) -> Dictionary:
	return SimTable.project(game_id, table, phase)

var _scene: Node = null
var _kind := 0
## Quando a mesa volta a ser lida. Ler mais que o envio aceita é desperdício.
var _look_at := 0
var _session: Session = null
## A sessão da cena anterior, enquanto o socket dela termina de fechar.
var _leaving: Session = null
var _reader: Protocol.PhaseReader = null
var _copied := false
var _layer := CanvasLayer.new()
var _sheet: Sheet = null
var _box: VBoxContainer = null
var _button: Button = null
var _gear: Button = null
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
	get_tree().node_added.connect(_on_node_added)
	var manager := get_node_or_null("/root/SceneManager")
	if manager != null:
		manager.connect(&"scene_changing", _on_scene_changing)
	for node in get_tree().root.get_children():
		_on_node_added(node)


func _exit_tree() -> void:
	stop()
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
	if _session != null:
		if _session.is_active() and is_instance_valid(_scene):
			_look()
		_session.poll()
	_place()


## A fase é lida a cada quadro, porque uma rodada pode caber num só.
func _look() -> void:
	var now := Time.get_ticks_msec()
	var phase := _reader.read(_scene, now)
	if now >= _look_at:
		_look_at = now + Session.VIEW_GAP_MS
		_session.set_view(project.call(Protocol.sim_of(_kind), _scene, phase))


# ------------------------------------------------------------------ comandos

## O simulador aberto, de 1 a 7, ou 0.
func kind() -> int:
	return _kind


## Um valor de `TVPrivateSession.State`.
func state() -> int:
	return _session.state if _session != null else Session.State.IDLE


## O aceite da pessoa, só para esta sessão. É o único caminho que abre conexão.
func allow() -> bool:
	if _kind == 0 or not is_instance_valid(_scene) or (_session != null and _session.is_active()):
		return false
	_copied = false
	_reader = Protocol.PhaseReader.new(_scene, _kind)
	_session = make_session.call()
	_session.changed.connect(_render)
	if not _session.start_visual(true, Protocol.sim_of(_kind)):
		return false
	_look_at = 0
	_look()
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


## A folha do Video Poker. As outras mesas mostram o mesmo conteúdo nos ajustes.
func open() -> void:
	if _kind != Protocol.Kind.VIDEO_POKER or is_open():
		return
	_sheet = Sheet.new()
	_sheet.title = text("title")
	_sheet.closed.connect(_release_behind)
	_box = _new_box()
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

func _on_node_added(node: Node) -> void:
	if Protocol.kind_of(node) != 0:
		# Adiado: a cena monta a barra e os ajustes no `_ready()` dela.
		_adopt.call_deferred(node)


func _adopt(node: Variant) -> void:
	if not is_instance_valid(node) or not (node as Node).is_inside_tree() or node == _scene:
		return
	_release()
	_scene = node
	_kind = Protocol.kind_of(_scene)
	_scene.tree_exiting.connect(_on_scene_exiting.bind(_scene), CONNECT_ONE_SHOT)
	if _kind != Protocol.Kind.VIDEO_POKER:
		_gear = _scene.find_child("Settings", true, false) as Button
		if _gear != null:
			_gear.draw.connect(_draw_mark.bind(_gear))


func _release() -> void:
	if _session != null:
		_session.stop()
		_leaving = _session
		_session = null
	close()
	_scene = null
	_kind = 0
	_reader = null
	_gear = null


func _on_scene_exiting(node: Node) -> void:
	if node == _scene:
		_release()


## A saída começa com um esmaecer. O link não espera por ele.
func _on_scene_changing(_path: String) -> void:
	stop()
	close()


# --------------------------------------------------------------------- telas

## As folhas da mesa se refazem sozinhas, então o lugar é conferido a cada quadro.
func _place() -> void:
	if not is_instance_valid(_scene):
		return
	if _kind == Protocol.Kind.VIDEO_POKER:
		_place_button()
	else:
		_place_box()


## Entra na fila da barra, ao lado da ajuda: é espaço que já não é da mesa.
func _place_button() -> void:
	if is_instance_valid(_button):
		return
	var bar := _scene.get("top_bar") as GameTopBar
	var line: Node = bar.get_node_or_null("Linha") if bar != null else null
	if line == null:
		return
	_button = Buttons.bar(open)
	_button.name = BAR
	line.add_child(_button)
	var help := line.get_node_or_null("BtnRules")
	if help != null:
		line.move_child(_button, help.get_index())
	_render()


## No fim dos ajustes. O controle de volume só existe nessa página do painel.
func _place_box() -> void:
	if is_instance_valid(_box) and _box.is_inside_tree() and not _box.is_queued_for_deletion():
		return
	var panel := _scene.get_node_or_null("CasinoPanel")
	if panel == null or panel.is_queued_for_deletion():
		return
	var body := panel.get("_body") as VBoxContainer
	if body == null:
		return
	var volume := body.get_node_or_null("Volume")
	if volume == null or volume.is_queued_for_deletion():
		return
	_box = _new_box()
	body.add_child(_box)
	_render()


func _new_box() -> VBoxContainer:
	var out := UIKit.vbox(16)
	out.name = BOX
	out.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return out


## Marca na engrenagem enquanto há sessão no ar. Só desenho, sem área de toque.
func _draw_mark(gear: Button) -> void:
	if state() == Session.State.LIVE:
		gear.draw_circle(Vector2(gear.size.x - 16.0, 16.0), 7.0, UIKit.VERDE, true, -1.0, true)


func _render() -> void:
	var now := state()
	if is_instance_valid(_gear):
		_gear.accessibility_description = "%s: %s" % [text("title"), text("live")] \
			if now == Session.State.LIVE else ""
		_gear.queue_redraw()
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
	# Na folha própria o título já está no alto.
	if not is_instance_valid(_sheet) or not _sheet.is_ancestor_of(_box):
		_box.add_child(UIKit.paragrafo(text("title"), UIKit.FONTE_CORPO, UIKit.OURO))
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
			_status(ENDINGS.get(_session.reason, "off") if _session != null else "off")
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
