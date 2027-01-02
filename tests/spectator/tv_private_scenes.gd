extends "res://tests/spectator/tv_private.gd"

## Acompanhamento privado nas sete cenas de verdade, montadas com `_ready()`.
##
##   PLAYTABLE_TV_BASE=http://127.0.0.1:8094 \
##   PLAYTABLE_CASINO_URL=http://127.0.0.1:8076 \
##   godot --headless --path . -s tests/spectator/tv_private_scenes.gd
##
## Nenhuma rodada é jogada e nada abre rede: o socket é o falso de
## `tv_private.gd`. O acesso às mesas é simulado só na memória do
## `WalletService`; a carteira nativa fica num perfil descartável e intocada.

const TV_LOCAL := "^http://(127\\.0\\.0\\.1|localhost):[0-9]{1,5}$"
const CASINO_LOCAL := "^http://127\\.0\\.0\\.1:[0-9]{1,5}$"
const POKER := 7
## A fase concluída dura 4 s na tela. O resto da espera é folga.
const STEP_LIMIT_MS := 8000

var _folder := "user://test_tv_private_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
var _ledger_before := ""
## Tudo o que as projeções devolveram nesta cena, já no formato do envio.
var _projected: Array[String] = []


func cases() -> Array[Callable]:
	_load()
	var out: Array[Callable] = []
	for path: String in protocol.KINDS:
		out.append(_real_scene.bind(path, protocol.KINDS[path]))
	out.append(_ledger)
	return out


# ----------------------------------------------------------------- isolamento

## Roda antes do `_ready()` dos autoloads: é a única hora de desviar o save, que
## também decide a pasta da carteira.
func _initialize() -> void:
	var save := root.get_node_or_null("SaveManager")
	var problem := ""
	if not _matches(TV_LOCAL, ENV):
		problem = "PLAYTABLE_TV_BASE precisa ser http://127.0.0.1:<porta>"
	elif not _matches(CASINO_LOCAL, "PLAYTABLE_CASINO_URL"):
		problem = "PLAYTABLE_CASINO_URL precisa ser http://127.0.0.1:<porta>"
	elif save == null or save.is_node_ready():
		problem = "o save já foi aberto, não há como isolar o perfil"
	if problem != "":
		printerr("SOLO_TV recusado: ", problem)
		# Fora da árvore ainda: sem eles nenhum `_ready()` abre perfil ou rede.
		for child in root.get_children():
			child.free()
		quit(2)
		return
	OS.unset_environment("PLAYTABLE_TOKEN")
	OS.unset_environment("PLAYTABLE_DEVICE_KEY")
	OS.unset_environment("PLAYTABLE_CASINO_URL")
	# PlayerProfile leu o ambiente ao ser instanciado, antes deste _initialize.
	# Aqui só há o diário descartável. Não inicie sincronização no _ready.
	if OS.has_feature("editor"):
		root.get_node("PlayerProfile").server_owned = false
	OS.set_environment("PLAYTABLE_FRIENDS", "0")
	OS.set_environment("PLAYTABLE_API", "http://127.0.0.1:1/api/v2")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_folder))
	save.save_path = _folder + "/save.json"
	super._initialize()


func _matches(pattern: String, variable: String) -> bool:
	return RegEx.create_from_string(pattern).search(OS.get_environment(variable)) != null


func _run() -> void:
	await process_frame
	var wallet := root.get_node("WalletService")
	if not wallet.use_profile(_folder + "/wallet") or wallet.network != null:
		printerr("SOLO_TV carteira de teste indisponível")
		_erase(_folder)
		quit(2)
		return
	_ledger_before = wallet._backend.snapshot()
	# Sem isto as mesas voltam ao menu no `_ready()`. Nada disto vai ao disco.
	wallet._status.merge({"unlocked_at": 1, "notice_version": wallet._config.notice,
		"balance": 100}, true)
	await super._run()
	_erase(_folder)


func _erase(folder: String) -> void:
	for file in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file))
	for inner in DirAccess.get_directories_at(folder):
		_erase(folder.path_join(inner))
	DirAccess.remove_absolute(folder)


# --------------------------------------------------------------------- apoio

## Aqui a sessão anda no relógio de verdade: o intervalo medido é o que vale.
func _session() -> Variant:
	var out: Variant = super._session()
	out.clock = func() -> int: return Time.get_ticks_msec()
	return out


func _record(view: Dictionary) -> Dictionary:
	_projected.append(protocol.beat_view(view))
	return view


## A vista da última mensagem, ou vazia quando só o aceite saiu.
func _last_view(socket: FakeSocket) -> Dictionary:
	if socket.sent.size() < 2:
		return {}
	return JSON.parse_string(socket.sent.back()).view


func _last_phase(socket: FakeSocket) -> int:
	var view := _last_view(socket)
	return int(view.scores[0]) if not view.is_empty() else -1


## O tráfego inteiro: um aceite e depois só vistas que a projeção devolveu, sem
## nada a mais, no máximo uma a cada 150 ms e repetida só depois de 3 s.
func _check_traffic(socket: FakeSocket, game_id: String) -> void:
	same(socket.sent[0] if not socket.sent.is_empty() else "", _hello_text(game_id), "primeiro o aceite")
	for i in range(1, socket.sent.size()):
		var text := socket.sent[i]
		check(text != "" and text in _projected, "%s: mensagem fora da projeção: %s" % [game_id, text])
		check(text.to_utf8_buffer().size() <= 4096, "%s: quadro dentro do limite" % game_id)
		# O relógio da sessão é lido um pouco antes do envio: 5 ms de folga.
		var gap := socket.sent_at[i] - socket.sent_at[i - 1]
		check(gap >= 145, "%s: intervalo de %d ms" % [game_id, gap])
		if text == socket.sent[i - 1]:
			check(gap >= 2995, "%s: repetida depois de %d ms" % [game_id, gap])


## Atributo, valor e a fase que quem assiste deve ver. Os nomes dos passos vêm do
## enum da própria cena.
func _steps(scene: Node, kind: int) -> Array:
	match kind:
		1:
			return [["phase", scene.Phase.FLIGHT, 1], ["phase", scene.Phase.CLOSED, 1],
				["phase", scene.Phase.RESULT, 2], ["phase", scene.Phase.OPEN, 0]]
		6:
			return [["phase", scene.Phase.CLOSED, 1], ["phase", scene.Phase.RESULT, 2],
				["phase", scene.Phase.OPEN, 0]]
		POKER:
			return [["game_phase", "deal", 1], ["game_phase", "hold", 1], ["game_phase", "draw", 1],
				["game_phase", "result", 2], ["game_phase", "bet", 0]]
	# A mesa destravada mostra "concluída" e volta sozinha à espera.
	return [["locked", true, 1], ["locked", false, 2], ["locked", false, 0]]


## Abre pelo botão da cena e devolve onde os controles aparecem: a folha de
## ajustes da mesa ou, no Video Poker, a folha do painel.
func _open_controls(scene: Node, panel: Node, kind: int) -> Node:
	if kind == POKER:
		await _press(scene, "BtnTVPrivate")
		check(panel.is_open(), "a barra abre a folha")
		return panel
	await _press(scene, "Settings")
	var sheet := scene.get_node_or_null("CasinoPanel")
	check(sheet != null, "a engrenagem abre os ajustes")
	return sheet


func _close_controls(place: Node, panel: Node, kind: int) -> void:
	if kind == POKER:
		check(panel.handle_back(), "Voltar fecha a folha")
		await _frames()
	else:
		await _press(place, "ClosePanel")


func _shows(place: Node, key: String) -> void:
	var box := place.find_child("TVPrivate", true, false) as Control
	check(box != null and box.is_visible_in_tree(), "controles à vista")
	var status := box.get_node_or_null("Status") as Label if box != null else null
	same(status.text if status != null else "", panel_script.PT[key], "situação na tela")


# --------------------------------------------------------------------- casos

func _real_scene(path: String, kind: int) -> bool:
	print("     ", path)
	var game_id: String = protocol.sim_of(kind)
	var table: GDScript = load("res://core/spectator/TVSimTable.gd")
	_projected.clear()
	var panel := _panel()
	panel.project = func(id: String, from: Node, phase: int) -> Dictionary:
		same(id, game_id, "a mesa pedida é a da cena")
		return _record(table.project(id, from, phase))
	var scene: Node = await open(path)
	# O relógio da mesa não pode fechar apostas nem sortear durante o teste.
	scene.set_process(false)
	check(scene.is_inside_tree() and scene.is_node_ready(), "cena montada")
	check(not root.get_node("SceneManager").is_navigating(), "a cena não voltou ao menu")
	same(panel.kind(), kind, "cena reconhecida")

	# Desligado por padrão, inclusive com os controles abertos.
	check(scene.find_child("TVPrivate", true, false) == null, "nada solto sobre a mesa")
	var place := await _open_controls(scene, panel, kind)
	if place == null:
		scene.free()
		panel.free()
		return false
	_shows(place, "off")
	same([panel.state(), panel.viewer_link(), sockets.size()],
		[session_script.State.IDLE, "", 0], "desligado até o aceite")
	check(place.find_child("BtnTVPrivateCopy", true, false) == null, "sem link para copiar")

	await _press(place, "BtnTVPrivateAllow")
	same(sockets.size(), 1, "o toque abre uma sessão")
	if sockets.is_empty():
		scene.free()
		panel.free()
		return false
	var socket := sockets[0]
	var base := OS.get_environment(ENV)
	same(socket.url, base.replace("http://", "ws://") + "/api/tv/v1/private", "só este aparelho")
	_shows(place, "connecting")
	same([socket.sent.size(), panel.viewer_link()], [0, ""], "nada sai antes de conectar")
	_answer(socket)
	await _frames()
	_shows(place, "live")
	await _press(place, "BtnTVPrivateCopy")
	same(copied, [base + "/tv/p/" + ID], "link só com o endereço da sessão")

	# A mesa real chega a quem assiste, e a fase acompanha cada passo. Qualquer
	# mensagem que não seja o aceite ou uma vista projetada reprova.
	check(await _until(func() -> bool: return _last_phase(socket) >= 0, STEP_LIMIT_MS), "primeira vista")
	var steps := _steps(scene, kind)
	for step: Array in steps:
		scene.set(step[0], step[1])
		same(scene.get(step[0]), step[1], "a cena aceitou " + step[0])
		await _until(func() -> bool: return _last_phase(socket) == step[2], STEP_LIMIT_MS)
		same(_last_phase(socket), step[2], "fase em %s = %s" % [step[0], step[1]])
	_check_traffic(socket, game_id)
	var expected := socket.sent.duplicate()

	await _press(place, "BtnTVPrivateStop")
	_shows(place, "stopped")
	same([socket.closes, panel.viewer_link(), panel.state()],
		[1, "", session_script.State.ENDED], "parar revoga")
	scene.set(steps[0][0], steps[0][1])
	# Mais que o intervalo de envio: uma vista atrasada apareceria aqui.
	await create_timer(0.4).timeout
	same([socket.sent, sockets.size()], [expected, 1], "revogada: a mesa muda e nada sai")
	scene.set(steps.back()[0], steps.back()[1])

	# Fechar e reabrir os controles não vale como aceite.
	await _close_controls(place, panel, kind)
	place = await _open_controls(scene, panel, kind)
	same(sockets.size(), 1, "reabrir não compartilha")
	if place != null:
		await _press(place, "BtnTVPrivateAllow")
	same(sockets.size(), 2, "outro aceite, outra sessão")
	if sockets.size() == 2:
		_answer(sockets[1])
		await _frames()
		same(panel.state(), session_script.State.LIVE, "segunda sessão no ar")
		check(await _until(func() -> bool: return sockets[1].sent.size() > 1), "e com a vista dela")
		_check_traffic(sockets[1], game_id)
	var last: int = sockets.back().sent.size()

	# A roleta acerta o relógio ao sair; com ele zerado, não há sorteio.
	if "_origin" in scene:
		scene._origin = Time.get_ticks_msec()
	scene.free()
	await create_timer(0.4).timeout
	same([panel.kind(), panel.viewer_link(), sockets.size()], [0, "", 2], "sair da mesa encerra")
	if sockets.size() == 2:
		same([sockets[1].closes, sockets[1].sent.size()], [1, last], "sair revoga e cala")
	panel.free()
	return true


## A carteira nativa, e não só o que a tela mostra, termina como começou.
func _ledger() -> bool:
	same(protocol.KINDS.values(), [1, 2, 3, 4, 5, 6, 7], "as sete cenas passaram por aqui")
	var wallet := root.get_node("WalletService")
	check(wallet.network == null, "nenhuma conexão da carteira")
	check(_ledger_before != "", "carteira de teste legível")
	same(wallet._backend.snapshot(), _ledger_before, "nenhum lançamento na carteira")
	same([wallet.balance(), wallet.revision()], _wallet_before, "saldo mostrado inalterado")
	return true
