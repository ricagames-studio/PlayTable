extends "res://tests/spectator/solo_tv_base.gd"

## Gravações locais do Quatro em Linha, com arquivos de verdade numa pasta só da
## suíte e relógios controlados. Sem rede.
##
##   godot --headless --path . -s tests/spectator/replay_tv.gd
##
## O total sai na linha `SOLO_TV`, que é a da base compartilhada.

const DIRECTORY := "user://test_tv_replays"
const START := 1800000000
const DAY := 86400
## O vermelho fecha a coluna 0 no sétimo lance.
const RED_WINS: Array[int] = [0, 1, 0, 1, 0, 1, 0]

var now := START
var ticks := 1000
var library
var replay


class Table extends Node:
	var game_id := "quatro_em_linha"
	var vs_ai := true
	var em_rede := false
	var game_over := false


class NetTable extends Table:
	func net_active() -> bool:
		return true


func cases() -> Array[Callable]:
	return [_texts, _off_by_default, _refusals, _full_match, _one_match_only, _from_the_middle,
		_stopping, _broken_state, _limit, _cut_file, _damaged, _watching, _suspension, _deleting,
		_expiry, _asking, _real_scene]


# --------------------------------------------------------------------- apoio

func _setup() -> void:
	_wipe()
	now = START
	ticks = 1000
	library = load("res://core/spectator/TVReplayLibrary.gd").new(DIRECTORY)
	library.clock = func() -> int: return now
	library.ticks = func() -> int: return ticks
	replay = load("res://core/spectator/TVReplay.gd").new(library)
	root.add_child(replay)


func _teardown() -> void:
	replay.queue_free()
	_wipe()


func _wipe() -> void:
	if DirAccess.dir_exists_absolute(DIRECTORY):
		for file in DirAccess.get_files_at(DIRECTORY):
			DirAccess.remove_absolute(DIRECTORY.path_join(file))


func _files() -> PackedStringArray:
	return DirAccess.get_files_at(DIRECTORY) if DirAccess.dir_exists_absolute(DIRECTORY) else PackedStringArray()


func _table() -> Node:
	var table := Table.new()
	root.add_child(table)
	return table


## A posição depois das colunas dadas, contando a partir do vermelho.
func _state(columns: Array) -> Dictionary:
	var board: Array[int] = []
	board.resize(42)
	board.fill(0)
	for turn in columns.size():
		for row in range(5, -1, -1):
			var at: int = row * 7 + columns[turn]
			if board[at] == 0:
				board[at] = 1 + turn % 2
				break
	return load("res://addons/jogos_core/spectator/jogos_spectator_connect_four.gd").describe(board)


## Entrega as posições de `from` a `to` lances, meio segundo entre elas.
func _play(table: Node, from: int, to: int) -> void:
	for count in range(from, to + 1):
		ticks += 500
		replay.observe(table, _state(RED_WINS.slice(0, count)))


## Uma gravação completa no disco. Devolve o id.
func _saved(days := 30) -> String:
	var table := _table()
	_play(table, 0, 0)
	same(replay.recording.allow(days), OK, "autorização aceita")
	_play(table, 1, 7)
	table.free()
	var items: Array = library.items()
	check(not items.is_empty(), "gravação na lista")
	return items[0].id if not items.is_empty() else ""


func _phase() -> String:
	return replay.recording.Phase.find_key(replay.recording.phase)


func _press(id: String) -> void:
	var button := replay.find_child(id, true, false) as Button
	check(button != null, "botão " + id)
	if button != null:
		button.pressed.emit()
	await process_frame


func _has(id: String) -> bool:
	return replay.find_child(id, true, false) != null


## Um quadro da folha com o relógio adiantado.
func _advance(msec: int) -> void:
	ticks += msec
	replay._sheet._process(0.0)


# --------------------------------------------------------------------- casos

func _texts() -> bool:
	var text: GDScript = load("res://core/spectator/TVReplayText.gd")
	for table: Dictionary in [text.EN, text.ES]:
		same(table.keys(), text.PT.keys(), "mesmos textos")
		for key: String in table:
			same(table[key].count("%"), text.PT[key].count("%"), "mesmos campos em " + key)
	return true


func _off_by_default() -> bool:
	_setup()
	var table := _table()
	_play(table, 0, 7)
	same(_files().size(), 0, "partida inteira sem arquivo")
	check(not replay.is_recording(), "desligada")
	table.free()
	_teardown()
	return true


func _refusals() -> bool:
	_setup()
	for change: Array in [["vs_ai", false], ["em_rede", true], ["game_id", "damas"]]:
		var table := _table()
		table.set(change[0], change[1])
		_play(table, 0, 1)
		same([_phase(), replay.recording.allow(7)], ["NONE", ERR_UNAVAILABLE], "recusa %s" % change[0])
		table.free()
	var online := NetTable.new()
	root.add_child(online)
	_play(online, 0, 1)
	same(replay.recording.allow(7), ERR_UNAVAILABLE, "recusa partida em rede")
	online.free()

	var table := _table()
	_play(table, 0, 0)
	same(replay.recording.allow(0), ERR_INVALID_PARAMETER, "não há gravação sem prazo")
	table.em_rede = true
	same(replay.recording.allow(7), ERR_UNAVAILABLE, "virou rede com a pergunta aberta")
	table.free()

	# Trocar para duas pessoas encerra o que vinha sendo gravado.
	table = _table()
	_play(table, 0, 0)
	replay.recording.allow(7)
	_play(table, 1, 2)
	table.vs_ai = false
	_play(table, 3, 7)
	same([_phase(), library.items()[0].moves], ["NONE", 2], "lances da outra pessoa ficam de fora")
	table.free()
	_teardown()
	return true


func _full_match() -> bool:
	_setup()
	var id := _saved()
	same(_files().size(), 1, "um arquivo")
	var item: Dictionary = library.items()[0]
	same([item.moves, item.result, item.finished, item.problem], [7, "red", true, ""], "resumo")
	same(item.expires, START + 30 * DAY, "prazo escolhido")

	var lines := FileAccess.get_file_as_string(library.path_for(id)).split("\n", false)
	same(lines.size(), 10, "cabeçalho, oito posições e fim")
	var header: Dictionary = JSON.parse_string(lines[0])
	same(header.scopes, ["record"], "só o escopo de gravar")
	same(header.keys(), ["format", "v", "id", "source", "game", "versions", "scopes", "expires"], "campos do cabeçalho")
	for i in range(1, 9):
		var record: Dictionary = JSON.parse_string(lines[i])
		same(record.envelope.keys(), ["v", "game", "generation", "seq", "board", "turn", "result"], "campos do lance")
		same(int(record.envelope.seq), i, "sequência")

	var archive = library.open(id)
	check(archive != null, "arquivo aceito pelo leitor da E12")
	if archive != null:
		same([archive.count(), archive.duration(), archive.end_reason()], [8, 3500, "finished"], "conteúdo")
	_teardown()
	return true


func _one_match_only() -> bool:
	_setup()
	var table := _table()
	_play(table, 0, 0)
	replay.recording.allow(7)
	_play(table, 1, 3)
	_play(table, 0, 7)
	same(_files().size(), 1, "a partida seguinte não é gravada")
	var item: Dictionary = library.items()[0]
	same([item.moves, item.finished], [3, false], "a reiniciada fica interrompida")

	_play(table, 0, 0)
	replay.recording.allow(7)
	_play(table, 0, 0)
	same(_files().size(), 1, "reiniciar sem lance não deixa arquivo")
	table.free()
	_teardown()
	return true


func _from_the_middle() -> bool:
	_setup()
	var table := _table()
	_play(table, 0, 3)
	same(replay.recording.allow(7), OK, "aceite no meio da partida")
	check(replay.is_recording(), "gravando")
	same(library.items(), [], "a gravação em curso não aparece na lista")
	_play(table, 4, 5)
	table.free()
	same(_phase(), "NONE", "sair da mesa encerra")
	var item: Dictionary = library.items()[0]
	same([item.moves, item.finished, item.problem], [5, false, ""], "vai até o último lance")
	var archive = library.open(item.id)
	same(library.moves_of(archive.state_at(0)), 3, "começa na posição do aceite")
	same(archive.duration(), 1000, "o tempo parado antes de sair não conta")
	_teardown()
	return true


func _stopping() -> bool:
	_setup()
	var table := _table()
	_play(table, 0, 0)
	replay.recording.allow(7)
	_play(table, 1, 2)
	replay.recording.stop(false)
	same(_files().size(), 0, "parar e excluir")
	same(_phase(), "READY", "outra gravação pede outro aceite")
	_play(table, 3, 3)
	same(_files().size(), 0, "nada depois de parar")
	replay.recording.allow(7)
	_play(table, 4, 5)
	replay.recording.stop(true)
	_play(table, 6, 7)
	same([_phase(), library.items()[0].moves], ["SAVED", 5], "parar e guardar")
	same(replay.recording.allow(7), ERR_UNAVAILABLE, "partida terminada")
	table.free()
	_teardown()
	return true


func _broken_state() -> bool:
	_setup()
	var table := _table()
	_play(table, 0, 0)
	replay.recording.allow(7)
	_play(table, 1, 2)
	var private := _state(RED_WINS.slice(0, 3))
	private["name"] = "Ana"
	replay.observe(table, private)
	same(_phase(), "FAILED", "campo extra para a gravação")
	check(not FileAccess.get_file_as_string(DIRECTORY.path_join(_files()[0])).contains("Ana"), "e não chega ao disco")
	_play(table, 0, 0)
	replay.recording.allow(7)
	_play(table, 1, 1)
	_play(table, 3, 3)
	same(_phase(), "FAILED", "lance pulado para a gravação")
	table.free()
	_teardown()
	return true


func _limit() -> bool:
	_setup()
	library.prepare()
	for i in library.LIMIT:
		_store(library.path_for("%032x" % i), "x")
	var table := _table()
	_play(table, 0, 0)
	same(replay.recording.allow(7), ERR_OUT_OF_MEMORY, "limite de gravações")
	same(_files().size(), library.LIMIT, "sem arquivo a mais")
	table.free()
	_teardown()
	return true


func _store(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


## O aplicativo morreu no meio de uma escrita.
func _cut_file() -> bool:
	_setup()
	var id := _saved()
	var path: String = library.path_for(id)
	var lines := FileAccess.get_file_as_string(path).split("\n", false)
	_store(path, "\n".join(lines.slice(0, 6)) + "\n" + lines[6].left(40))
	var item: Dictionary = library.items()[0]
	same([item.problem, item.finished, item.moves], ["", false, 4], "interrompida, até o último lance inteiro")
	replay.open_library()
	await _press("BtnVer_" + id)
	check(replay._sheet.player != null, "a interrompida abre")
	if replay._sheet.player != null:
		replay._sheet.seek_move(4)
		same(library.moves_of(replay._sheet.player.state()), 4, "último lance salvo")
	_teardown()
	return true


func _damaged() -> bool:
	_setup()
	library.prepare()
	var id := "%032x" % 7
	_store(library.path_for(id), "isto não é uma gravação\n")
	replay.open_library()
	check(not _has("BtnVer_" + id) and _has("BtnExcluir_" + id), "danificada só pode ser excluída")
	replay._sheet.show_watch(id)
	same(replay._sheet.view, replay.Sheet.View.LIST, "não abre")
	replay.close()
	await process_frame

	# Alterada no meio: a lista não percebe, a abertura recusa.
	_wipe()
	id = _saved()
	var path: String = library.path_for(id)
	var lines := FileAccess.get_file_as_string(path).split("\n")
	lines[4] = lines[4].replace("\"turn\":2", "\"turn\":1")
	_store(path, "\n".join(lines))
	same([library.open(id), library.last_error], [null, "turn"], "lance adulterado")
	_teardown()
	return true


func _watching() -> bool:
	_setup()
	var id := _saved()
	var observer := preload("res://tests/spectator/observer_profile.gd")
	var before := observer.snapshot(root)
	replay.open_library()
	await _press("BtnVer_" + id)
	var sheet = replay._sheet
	var player = sheet.player
	check(player != null and not player.is_playing(), "abre pausada")
	if player == null:
		_teardown()
		return true
	same(sheet._board._cells, _state([])["board"], "tabuleiro na primeira posição")

	sheet._slider.value = 5
	same([player.index(), sheet._board._cells], [5, _state(RED_WINS.slice(0, 5))["board"]], "busca o lance")
	await _press("BtnLanceAnterior")
	same(player.index(), 4, "um para trás")
	await _press("BtnProximoLance")
	same([player.index(), int(sheet._slider.value)], [5, 5], "um para frente")

	sheet.seek_move(0)
	await _press("BtnTocar")
	check(player.is_playing(), "tocando")
	_advance(0)
	_advance(500)
	same(player.index(), 1, "um lance por meio segundo")
	await _press("BtnVelocidade")
	same(player.speed(), 2.0, "duas vezes")
	_advance(500)
	same(player.index(), 3, "dois lances em meio segundo")
	await _press("BtnTocar")
	_advance(900)
	same([player.is_playing(), player.index()], [false, 3], "pausada não anda")

	check(replay.handle_back(), "voltar")
	same([sheet.view, replay.is_open()], [replay.Sheet.View.LIST, true], "volta à lista")
	await _press("BtnVer_" + id)
	player = sheet.player
	same(player.index(), 3, "continua de onde parou")
	sheet.toggle_play()
	_advance(0)
	for i in 4:
		_advance(900)
	same([player.is_playing(), player.is_at_end()], [false, true], "para no fim")
	check(replay.handle_back() and replay.handle_back() and not replay.is_open(), "volta e fecha")
	check(not replay.handle_back(), "nada mais para fechar")
	check(not library.points.has(id), "vista até o fim, recomeça")
	same(observer.snapshot(root), before, "assistir até o fim preserva progresso e carteira")
	_teardown()
	return true


func _suspension() -> bool:
	_setup()
	var id := _saved()
	replay.open_library()
	replay._sheet.show_watch(id)
	var player = replay._sheet.player
	replay._sheet.toggle_play()
	_advance(0)
	_advance(500)
	_advance(600000)
	same([player.index(), player.is_playing()], [1, true], "a suspensão não pula lances")
	_advance(500)
	same(player.index(), 2, "e a reprodução segue")
	replay._sheet.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	check(not player.is_playing(), "o aviso do sistema pausa")
	_teardown()
	return true


func _deleting() -> bool:
	_setup()
	var id := _saved()
	replay.open_library()
	await _press("BtnExcluir_" + id)
	same(_files().size(), 1, "pergunta antes de excluir")
	await _press("BtnManter")
	same([_files().size(), replay._sheet.view], [1, replay.Sheet.View.LIST], "manter")
	replay._sheet.show_watch(id)
	replay._sheet.seek_move(2)
	await _press("BtnExcluirAtual")
	check(replay.handle_back(), "voltar também desiste")
	same([_files().size(), replay._sheet.player.index()], [1, 2], "de volta ao mesmo lance")
	await _press("BtnExcluirAtual")
	await _press("BtnConfirmarExclusao")
	same([_files().size(), replay._sheet.view], [0, replay.Sheet.View.LIST], "excluída")
	_teardown()
	return true


func _expiry() -> bool:
	_setup()
	var short := _saved(7)
	replay.open_library()
	replay._sheet.show_watch(short)
	now = START + 7 * DAY - 1
	_advance(0)
	check(replay._sheet.player != null, "vale até o último segundo")
	now += 1
	_advance(0)
	same([replay._sheet.player, replay._sheet.view], [null, replay.Sheet.View.LIST], "fecha ao vencer")
	same(_files().size(), 0, "e sai do disco")

	var id := _saved(7)
	replay._sheet.show_library()
	check(_has("BtnVer_" + id), "na lista")
	now += 7 * DAY
	_advance(0)
	check(not _has("BtnVer_" + id), "a lista aberta também respeita o prazo")
	same(_files().size(), 0, "nada vencido no disco")

	_saved(7)
	now += 7 * DAY
	same(library.open(short), null, "excluída não abre")
	var again = load("res://core/spectator/TVReplay.gd").new(library)
	root.add_child(again)
	same(_files().size(), 0, "abrir o aplicativo apaga as vencidas")
	again.queue_free()
	_teardown()
	return true


func _asking() -> bool:
	_setup()
	replay.open_recording()
	check(not _has("BtnGravar7"), "sem partida não há o que autorizar")
	replay.close()
	await process_frame
	var table := _table()
	_play(table, 0, 0)
	replay.open_recording()
	same([_files().size(), replay.is_recording()], [0, false], "abrir a pergunta não grava")
	await _press("BtnGravar7")
	check(replay.is_recording() and _has("BtnPararGuardar"), "o toque grava e a folha mostra")
	_play(table, 1, 2)
	await _press("BtnPararExcluir")
	same(_files().size(), 1, "pergunta antes de excluir")
	await _press("BtnConfirmarExclusao")
	same([_files().size(), replay.is_recording()], [0, false], "parou e excluiu")
	table.free()
	check(not _has("BtnGravar7"), "a oferta some com a mesa")

	# A partida termina com a confirmação aberta: o sim ainda exclui.
	table = _table()
	_play(table, 0, 0)
	replay.recording.allow(7)
	replay.open_recording()
	await _press("BtnPararExcluir")
	_play(table, 1, 7)
	same([_phase(), _files().size()], ["SAVED", 1], "acabou com a pergunta na tela")
	await _press("BtnConfirmarExclusao")
	same(_files().size(), 0, "a gravação terminada também sai")
	table.free()
	_teardown()
	return true


## Os campos que a gravação confere existem na cena de verdade.
func _real_scene() -> bool:
	_setup()
	var scene: Node = await open("res://games/quatro_em_linha/ConnectFourGame.tscn")
	check(scene.board.cells.size() == 42, "grade da cena")
	var panel := root.get_node("TVReplay")
	var record := scene.find_child("BtnTVRecord", true, false) as Button
	check(record != null and record.visible, "botão disponível contra a IA")
	if record != null:
		record.emit_signal(&"tapped" if record.has_signal(&"tapped") else &"pressed")
		await process_frame
		check(panel.is_open(), "a barra abre o gravador real")
		check(not panel.is_recording(), "abrir não grava")
		check(scene.voltar_do_aparelho(), "o botão Voltar fecha a folha")
		await process_frame
		check(not panel.is_open(), "o botão Voltar não sai do jogo")
	_play(scene, 0, 0)
	same(replay.recording.allow(7), OK, "a cena contra a IA pode ser gravada")
	_play(scene, 1, 2)
	scene.free()
	same(library.items().map(func(item: Dictionary) -> int: return item.moves), [2], "sair da cena guarda o que houve")

	scene = await open("res://games/quatro_em_linha/ConnectFourGame.tscn")
	scene.vs_ai = false
	_play(scene, 0, 0)
	same(replay.recording.allow(7), ERR_UNAVAILABLE, "duas pessoas na mesma tela, não")
	scene.free()
	_teardown()
	return true
