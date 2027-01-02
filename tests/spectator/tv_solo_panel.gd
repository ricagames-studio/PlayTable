extends "res://tests/spectator/tv_private_scenes.gd"

## Convite por link nas onze cenas individuais de verdade.
##
##   PLAYTABLE_TV_BASE=http://127.0.0.1:8094 \
##   PLAYTABLE_CASINO_URL=http://127.0.0.1:8076 \
##   godot --headless --path . -s tests/spectator/tv_solo_panel.gd
##
## Nada abre rede: o socket é o falso de `tv_private.gd` e a sala é `FakeRoom`.
## O perfil descartável e a recusa de endereço externo vêm de
## `tv_private_scenes.gd`.

const PEG := "res://games/solitario/PegSolitaireGame.tscn"
const NATIVE := {"caca_palavras": "PlayTableWordSearch", "palavras_cruzadas": "PlayTableCrosswords",
	"cruzadinha_express": "PlayTableExpress", "onde_esta_as": "SocialMatch"}

var solo_script: GDScript
var net: FakeRoom


class FakeRoom extends Node:
	var active := false
	var lobby := false

	func is_active() -> bool:
		return active

	func in_lobby() -> bool:
		return lobby


func cases() -> Array[Callable]:
	_load()
	solo_script = load("res://core/spectator/TVSoloPanel.gd")
	# A base aponta o save para um arquivo fixo. Este volta para a pasta do teste.
	root.get_node("SaveManager").setup(_folder + "/solo.json")
	var out: Array[Callable] = [_solo_texts]
	for path: String in protocol.SOLO:
		out.append(_solo_scene.bind(path, protocol.SOLO[path]))
	out.append(_solo_rooms)
	out.append(_solo_wrong_game)
	out.append(_solo_leaving)
	return out


# --------------------------------------------------------------------- apoio

func _solo_panel() -> Node:
	# O painel integrado ao autoload disputaria a mesma cena com este.
	for child in root.get_node("TVPanel").get_children():
		if child.get_script() == solo_script:
			child.free()
	sockets.clear()
	copied.clear()
	_projected.clear()
	net = FakeRoom.new()
	var out: Node = solo_script.new()
	out.add_child(net)
	out.network = net
	out.make_session = _session
	out.copy_text = func(text: String) -> void: copied.append(text)
	out.project = func(id: String, from: Node) -> Dictionary: return _record(solo.project(id, from))
	root.add_child(out)
	return out


func _bar_button(scene: Node) -> Button:
	var found := scene.find_child("BtnTVSolo", true, false) as Button
	return found if found != null and not found.is_queued_for_deletion() else null


func _solo_shows(panel: Node, key: String) -> void:
	var box := panel.find_child("TVSolo", true, false) as Control
	check(box != null and box.is_visible_in_tree(), "folha à vista")
	var status := box.get_node_or_null("Status") as Label if box != null else null
	same(status.text if status != null else "", solo_script.PT[key], "situação na tela")


## Uma mudança pública que não chega a encerrar a partida nem paga nada.
func _change(scene: Node, id: String) -> void:
	match id:
		"onde_esta_as":
			scene._history.append(true)
		"caca_palavras":
			scene.state.finished = true
		"cruzadinha_express":
			scene._play("hint")
		_:
			scene.game_over = true


func _changed(view: Dictionary, id: String) -> bool:
	if view.is_empty():
		return false
	if id == "cruzadinha_express":
		return view.cells.has(1.0)  # JSON.parse_string lê os números da grade como float.
	return int(view.scores[0]) == 1 if id == "onde_esta_as" else view.finished


# --------------------------------------------------------------------- casos

func _solo_texts() -> bool:
	for table: Dictionary in [solo_script.EN, solo_script.ES]:
		same(table.keys(), solo_script.PT.keys(), "mesmos textos")
	for locale: Array in [["pt_BR", solo_script.PT], ["es", solo_script.ES], ["en", solo_script.EN]]:
		TranslationServer.set_locale(locale[0])
		same(solo_script.text("about"), locale[1]["about"], "idioma " + locale[0])
	TranslationServer.set_locale("pt_BR")
	return true


func _solo_scene(path: String, id: String) -> bool:
	print("     ", path)
	var panel := _solo_panel()
	var scene: Node = await open(path)
	same([panel.game(), scene.game_id], [id, id], "cena reconhecida")
	var button := _bar_button(scene)
	check(button != null, "botão na barra")
	if button == null:
		scene.free()
		panel.free()
		return false
	var line := button.get_parent() as Control
	check(scene.top_bar.is_ancestor_of(button), "dentro da barra de cima")
	check(button.size.x >= TOUCH and button.size.y >= TOUCH, "alvo de toque")
	check(button.accessibility_name != "", "nome para o leitor de tela")
	for other: Control in line.get_children():
		if other != button and other.visible:
			check(not other.get_rect().intersects(button.get_rect()), "não cobre " + str(other.name))
	check(line.get_combined_minimum_size().x <= line.size.x, "a barra ainda cabe")
	check(not panel.is_open() and sockets.is_empty(), "desligado e fechado até o toque")

	await _press(scene, "BtnTVSolo")
	check(panel.is_open() and sockets.is_empty(), "abrir não conecta")
	_solo_shows(panel, "off")
	check(panel.find_child("BtnTVSoloCopy", true, false) == null, "sem link para copiar")
	if not await _until(func() -> bool: return not solo.project(id, scene).is_empty()):
		# Só estes dependem da biblioteca nativa. Nos outros, vista vazia é falha.
		check(NATIVE.has(id) and not ClassDB.class_exists(NATIVE.get(id, "")), "vista de " + id)
		print("  aviso: %s sem estado, só a recusa foi conferida" % id)
		await _press(panel, "BtnTVSoloAllow")
		same(sockets.size(), 0, "sem tabuleiro não há conexão")
		_solo_shows(panel, "unavailable")
		scene.free()
		panel.free()
		return true

	await _press(panel, "BtnTVSoloAllow")
	same(sockets.size(), 1, "o toque abre uma sessão")
	if sockets.is_empty():
		scene.free()
		panel.free()
		return false
	check(not panel.allow(), "um aceite por vez")
	var socket := sockets[0]
	var base := OS.get_environment(ENV)
	same(socket.url, base.replace("http://", "ws://") + "/api/tv/v1/private", "só este aparelho")
	_solo_shows(panel, "connecting")
	same([socket.sent.size(), panel.viewer_link()], [0, ""], "nada sai antes de conectar")
	_answer(socket)
	await _frames()
	_solo_shows(panel, "live")
	await _press(panel, "BtnTVSoloCopy")
	same(copied, [base + "/tv/p/" + ID], "link só com o endereço da sessão")
	check(await _until(func() -> bool: return socket.sent.size() > 1), "primeira vista")
	check(not _changed(_last_view(socket), id), "partida em andamento")
	_change(scene, id)
	check(await _until(func() -> bool: return _changed(_last_view(socket), id)), "a mudança chega")
	_check_traffic(socket, id)

	var before := socket.sent.duplicate()
	await _press(panel, "BtnTVSoloStop")
	_solo_shows(panel, "stopped")
	await create_timer(0.4).timeout
	same([socket.closes, socket.sent, panel.viewer_link()], [1, before, ""], "parar revoga e cala")
	check(panel.handle_back() and not panel.is_open(), "Voltar fecha a folha")
	check(not panel.handle_back(), "e depois é da cena")
	await _frames()
	await _press(scene, "BtnTVSolo")
	same(sockets.size(), 1, "reabrir não compartilha")
	await _press(panel, "BtnTVSoloAllow")
	same(sockets.size(), 2, "outro aceite, outra sessão")
	scene.free()
	await _frames()
	same([panel.game(), panel.is_open(), sockets.back().closes], ["", false, 1], "sair do jogo encerra")
	panel.free()
	return true


## Pela internet ou na rede local, na sala de espera ou já na partida.
func _solo_rooms() -> bool:
	var panel := _solo_panel()
	var scene: Node = await open(PEG)
	for flag: String in ["active", "lobby"]:
		check(_bar_button(scene) != null, "botão fora da sala")
		check(panel.allow(), "aceite fora da sala")
		var socket: FakeSocket = sockets.back()
		_answer(socket)
		panel.open()
		await _frames()
		var count := sockets.size()
		net.set(flag, true)
		await _frames()
		same([socket.closes, panel.viewer_link(), panel.is_open()], [1, "", false], "a sala encerra: " + flag)
		check(_bar_button(scene) == null, "sem botão na sala: " + flag)
		panel.open()
		check(not panel.allow() and not panel.is_open(), "sem aceite na sala: " + flag)
		same(sockets.size(), count, "sem conexão na sala: " + flag)
		net.set(flag, false)
		await _frames()
		same(sockets.size(), count, "sair da sala não reabre: " + flag)
	scene.free()
	panel.free()
	return true


func _solo_wrong_game() -> bool:
	var panel := _solo_panel()
	var scene: Node = await open(PEG)
	scene.game_id = "sudoku"
	await _frames()
	check(_bar_button(scene) == null and not panel.allow(), "cena com id de outro jogo")
	scene.free()
	var other: Node = await open("res://games/quatro_em_linha/ConnectFourGame.tscn")
	same(panel.game(), "", "outro jogo não é reconhecido")
	check(_bar_button(other) == null and not panel.allow(), "nem ganha botão")
	same(sockets.size(), 0, "nenhuma conexão")
	other.free()
	panel.free()
	return true


func _solo_leaving() -> bool:
	var panel := _solo_panel()
	for how: String in ["navegação", "suspensão", "painel"]:
		var scene: Node = await open(PEG)
		check(panel.allow(), "aceite antes de " + how)
		var socket: FakeSocket = sockets.back()
		_answer(socket)
		await _frames()
		same(socket.closes, 0, "no ar antes de " + how)
		var count := sockets.size()
		match how:
			"navegação": root.get_node("SceneManager").scene_changing.emit("res://")
			"suspensão":
				panel.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
				panel.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
			"painel": panel.free()
		same(socket.closes, 1, "revoga: " + how)
		await _frames()
		same(sockets.size(), count, "não reabre: " + how)
		scene.free()
		await _frames()
	return true
