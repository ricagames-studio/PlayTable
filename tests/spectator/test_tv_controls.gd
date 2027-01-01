extends SceneTree

## A interface da TV sem rede, navegador nem área de transferência:
##   godot --headless --path . -s tests/spectator/test_tv_controls.gd
##
## Os scripts entram por `load()` porque este arquivo é compilado antes de os
## autoloads existirem.

const ID := "0123456789abcdef0123456789abcdef"
const OTHER_ID := "fedcba9876543210fedcba9876543210"
const PUBLISHER := ID + OTHER_ID
const ENV := "PLAYTABLE_TV_BASE"


class FakeNetwork extends Node:
	signal tv_changed
	signal players_changed
	signal state_changed(state: int)
	signal link_changed(online: bool)
	signal match_started(game_id: String)
	signal restart_received
	signal peer_left

	var game_id := "quatro_em_linha"
	var room_code := "ABCDE"
	var room := {"code": "ABCDE", "token": "credencial-do-lugar"}
	var active := true
	var supported := true
	var link := ""
	var calls: Array = []

	func is_active() -> bool:
		return active

	func tv_supported() -> bool:
		return supported

	func tv_link() -> String:
		return link

	func set_tv_consent(allow: bool, listed: bool = false) -> void:
		calls.append([allow, listed])

	func change(next: String) -> void:
		link = next
		tv_changed.emit()


## Com a situação que o `NetworkManager` informa além do contrato mínimo.
class StatusNetwork extends FakeNetwork:
	var tv_status := "off"

	func report(status: String, next := "") -> void:
		tv_status = status
		change(next)


## O `NetworkManager` de uma versão sem TV.
class OldNetwork extends Node:
	var game_id := "quatro_em_linha"

	func is_active() -> bool:
		return true


var _failures := 0
var _checks := 0
var _links: GDScript
var _buttons: GDScript
var _controls_script: GDScript


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	OS.unset_environment(ENV)
	_links = load("res://core/spectator/TVControlLink.gd")
	_buttons = load("res://core/spectator/TVControlButton.gd")
	_controls_script = load("res://core/spectator/TVControls.gd")
	_test_texts()
	_test_base()
	_test_links()
	await _test_home()
	await _test_match()
	await _test_status()
	await _test_old_network()
	_test_real_network()
	print("TVControls: %d verificações, %d falhas" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("FALHOU: ", what)


func _settle(frames := 4) -> void:
	for i in frames:
		await process_frame


func _test_texts() -> void:
	var text: GDScript = load("res://core/spectator/TVControlText.gd")
	var pt: Dictionary = text.table("pt_BR")
	for locale: String in ["en", "es"]:
		var other: Dictionary = text.table(locale)
		_check(other.size() == pt.size() and other.has_all(pt.keys()), "mesmos textos em " + locale)
		for key: String in other:
			_check(str(other[key]) != "", "%s vazio em %s" % [key, locale])


func _test_base() -> void:
	var standard := "https://games.ricasolucoes.com.br"
	_check(_links.portal() == standard + "/tv", "portal padrão")
	for bad: String in ["http://exemplo.com", "javascript:x", "https://a@b.com", "https://a.com/x", "https://a.com?x=1"]:
		OS.set_environment(ENV, bad)
		_check(_links.base() == standard, "base recusada: " + bad)
	OS.set_environment(ENV, "http://127.0.0.1:8094/")
	_check(_links.portal() == "http://127.0.0.1:8094/tv", "base local para teste")
	OS.unset_environment(ENV)


func _test_links() -> void:
	var portal: String = _links.portal()
	var secrets: Array[String] = ["ABCDE", "credencial-do-lugar", ""]
	for good: String in ["/" + ID, "/playtable/quatro_em_linha/" + ID, "?id=" + ID, "#" + ID,
			"?game=playtable%2Fquatro_em_linha&id=" + ID]:
		_check(_links.viewer(portal + good, secrets) == portal + good, "aceita " + good)
	_check(_links.viewer("/tv/" + ID, secrets) == portal + "/" + ID, "completa o caminho")
	for bad: String in ["", portal, portal + "/", portal + "/" + PUBLISHER, portal + "/ABCDE",
			portal + "/" + ID + "?x=abcde", portal + "/" + ID + "?token=1", portal + "/" + ID + "?seat=1",
			portal + "/credencial-do-lugar", portal + "/%63redencial-do-lugar", portal + "/../api/" + ID,
			portal + "x/" + ID, "https://outro.com/tv/" + ID, portal + "/" + ID + "\n",
			"https://games.ricasolucoes.com.br/api/v2/rooms/" + ID, portal + "/a b"]:
		# Espaço nas pontas é aparado; o resto do endereço tem de estar limpo.
		var expected := portal + "/" + ID if bad.ends_with("\n") else ""
		_check(_links.viewer(bad, secrets) == expected, "recusa " + bad)


func _new_controls(network: Node) -> Node:
	var controls: Node = _controls_script.new()
	controls.network = network
	return controls


func _test_home() -> void:
	var opened: Array[String] = []
	var controls := _new_controls(FakeNetwork.new())
	root.add_child(controls.network)
	controls.open_url = func(url: String) -> int:
		opened.append(url)
		return ERR_CANT_OPEN
	root.add_child(controls)
	var menu: Node = load("res://core/telas/MainMenu.tscn").instantiate()
	root.add_child(menu)
	await _settle(6)
	var doors := menu.find_children(_buttons.DOOR, "Button", true, false)
	_check(doors.size() == 1, "uma porta Assistir no início")
	if doors.size() == 1:
		var online := menu.find_child("BtnOnline", true, false)
		_check(doors[0].get_index() == online.get_index() + 1, "logo abaixo de Jogar online")
		_check(doors[0].focus_mode == Control.FOCUS_ALL, "alcançável pelo teclado")
	for id in [_buttons.DOOR, "BtnTVLocal", "BtnTVReplays"]:
		var button := menu.find_child(id, true, false) as Button
		_check(button != null and button.get_global_rect().size.y >= UIKit.TOQUE_MIN, "%s respeita a altura de toque" % id)
		_check(button != null and button.get_theme_font_size("font_size") >= UIKit.FONTE_MIUDA, "%s respeita a fonte mínima" % id)
	controls.open_portal()
	_check(opened.size() == 1 and opened[0] == _links.portal(), "abre /tv")
	menu._montar()
	await _settle()
	_check(menu.find_children(_buttons.DOOR, "Button", true, false).size() == 1, "volta quando o menu se remonta")
	menu.queue_free()
	controls.network.queue_free()
	controls.queue_free()
	await _settle()


func _test_match() -> void:
	var stages: Dictionary = _buttons.Stage
	var copied: Array[String] = []
	var net := FakeNetwork.new()
	var controls := _new_controls(net)
	controls.copy_text = func(text: String) -> void: copied.append(text)
	root.add_child(net)
	root.add_child(controls)
	var game: Node = load("res://games/quatro_em_linha/ConnectFourGame.tscn").instantiate()
	root.add_child(game)
	await _settle(8)

	var line: Node = game.top_bar.get_node("Linha")
	var button := line.get_node_or_null(NodePath(_buttons.BAR)) as Button
	_check(controls.stage == stages.OFF and net.calls.is_empty(), "começa desligada, sem falar com a sala")
	_check(button != null, "botão dentro da barra")
	if button == null:
		return
	_check(button.get_global_rect().end.y <= game.top_bar.BANDA + 1.0, "não desce para a mesa")
	_check(button.get_global_rect().end.x <= root.get_visible_rect().size.x, "não sai pela direita")

	controls.open_center()
	await _settle()
	_check(controls.is_open() and net.calls.is_empty(), "abrir a central não autoriza nada")
	_check(game.focus_behavior_recursive == Control.FOCUS_BEHAVIOR_DISABLED, "foco preso na central")
	_check(_has(controls, "BtnTVPermitirLink") and _has(controls, "BtnTVPermitirPublica"), "as duas escolhas")

	controls.allow(false)
	await _settle()
	_check(net.calls == [[true, false]], "sim não listado")
	_check(controls.stage == stages.WAITING, "espera os outros")
	_check(_has(controls, "BtnTVRetirar") and controls.viewer_link() == "", "esperando não há link")

	var link: String = _links.portal() + "/" + ID
	net.change(link)
	await _settle()
	_check(controls.stage == stages.LIVE and _has(controls, "BtnTVCopiar"), "ao vivo com link")
	controls.copy_link()
	_check(copied.size() == 1 and copied[0] == link, "copia o link de espectador")

	net.link = _links.portal() + "/" + PUBLISHER
	_check(controls.viewer_link() == "", "a chave de publicação nunca vira link")
	controls.copy_link()
	_check(copied.size() == 1, "nem vai para a área de transferência")
	net.link = link

	net.calls.clear()
	controls.withdraw()
	_check(net.calls == [[false, false]], "retira o sim")
	_check(controls.stage == stages.ENDING, "sem confirmação não diz que acabou")
	net.change("")
	await _settle()
	_check(controls.stage == stages.OFF, "encerrada depois da confirmação")

	net.calls.clear()
	controls.allow(true)
	_check(net.calls == [[true, true]], "sim na lista pública")
	net.change(link)
	await _settle()
	net.change("")
	await _settle()
	_check(controls.stage == stages.OFF and net.calls.back() == [false, false],
		"encerrada pelo outro: o nosso sim não fica guardado")

	controls.allow(false)
	net.change(link)
	await _settle()
	net.calls.clear()
	net.link_changed.emit(false)
	net.change("")
	await _settle()
	_check(net.calls.is_empty() and controls.stage == stages.WAITING, "queda breve não retira o sim")
	net.link_changed.emit(true)
	net.change(link)
	await _settle()
	_check(controls.stage == stages.LIVE, "volta ao vivo com a ligação")

	net.restart_received.emit()
	net.change("")
	await _settle()
	_check(net.calls == [[false, false]] and controls.stage == stages.OFF, "a revanche pede outro sim")

	net.calls.clear()
	game.game_over = true
	controls.allow(false)
	_check(net.calls.is_empty(), "partida terminada não é autorizada")
	game.game_over = false

	var escape := InputEventAction.new()
	escape.action = "ui_cancel"
	escape.pressed = true
	controls._input(escape)
	await _settle()
	_check(not controls.is_open(), "Esc fecha a central")
	_check(game.focus_behavior_recursive == Control.FOCUS_BEHAVIOR_INHERITED, "foco devolvido à mesa")

	controls.open_center()
	_check(controls.handle_back() and not controls.handle_back(), "o Voltar fecha só a central")

	controls.allow(false)
	controls.open_center()
	net.calls.clear()
	net.active = false
	net.state_changed.emit(0)
	await _settle()
	_check(controls.stage == stages.UNAVAILABLE and not controls.is_open(), "sair da partida fecha tudo")
	_check(line.get_node_or_null(NodePath(_buttons.BAR)) == null, "e tira o botão")
	_check(net.calls.is_empty(), "sem mandar controle para sala que acabou")

	net.active = true
	net.supported = false
	net.match_started.emit(net.game_id)
	await _settle()
	_check(controls.stage == stages.UNAVAILABLE, "sala sem TV não ganha botão")
	net.supported = true
	net.tv_changed.emit()
	await _settle()
	_check(controls.stage == stages.OFF, "partida nova começa desligada")

	game.queue_free()
	controls.queue_free()
	net.queue_free()
	await _settle()


func _test_status() -> void:
	var stages: Dictionary = _buttons.Stage
	var net := StatusNetwork.new()
	var controls := _new_controls(net)
	root.add_child(net)
	root.add_child(controls)
	await _settle()
	var link: String = _links.portal() + "/p/" + ID

	controls.allow(false)
	net.tv_changed.emit()
	await _settle()
	_check(controls.stage == stages.WAITING, "o off anterior à resposta não desfaz o sim")
	net.report("waiting")
	await _settle()
	net.report("off")
	await _settle()
	_check(controls.stage == stages.OFF, "sim retirado pela rede não fica como espera")

	controls.allow(false)
	net.report("live", link)
	await _settle()
	net.calls.clear()
	net.report("waiting")
	await _settle()
	_check(controls.stage == stages.WAITING and net.calls.is_empty(), "o serviço caiu e a sala guarda o sim")
	net.report("live", link)
	await _settle()

	net.link_changed.emit(false)
	controls.withdraw()
	net.report("off")
	await _settle()
	_check(controls.stage == stages.ENDING, "sem ligação a retirada ainda não chegou")
	net.link_changed.emit(true)
	await _settle()
	_check(controls.stage == stages.OFF, "encerrada quando a ligação volta")
	controls.queue_free()
	net.queue_free()
	await _settle()


## O autoload de verdade oferece o que a interface chama, e o link que ele
## monta passa na conferência.
func _test_real_network() -> void:
	var net := root.get_node_or_null("NetworkManager")
	_check(net != null, "NetworkManager registrado")
	if net == null:
		return
	for method: StringName in _controls_script.API:
		_check(net.has_method(method), "NetworkManager.%s" % method)
	_check(net.has_signal("tv_changed"), "NetworkManager.tv_changed")
	var link: String = _links.portal() + "/p/" + ID
	_check(_links.viewer(link) == link, "formato /tv/p/<transmissão>")


func _test_old_network() -> void:
	var net := OldNetwork.new()
	var controls := _new_controls(net)
	root.add_child(net)
	root.add_child(controls)
	await _settle()
	controls.open_center()
	_check(controls.stage == _buttons.Stage.UNAVAILABLE and not controls.is_open(), "sem a API não há TV na partida")
	controls.queue_free()
	net.queue_free()
	await _settle()


func _has(controls: Node, id: String) -> bool:
	return controls.find_child(id, true, false) != null
