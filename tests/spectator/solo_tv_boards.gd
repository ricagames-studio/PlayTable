extends "res://tests/spectator/solo_tv_base.gd"

## Tentativas individuais de tabuleiro na TV, lidas das cenas de verdade.
## No Giro de Palavras, uma mesa de teste também isola os campos privados.
##
##   godot --headless --path . -s tests/spectator/solo_tv_boards.gd


class CrossTable extends Node:
	var game_id := "palavras_cruzadas"
	var game_over := false
	var state: Variant = {}


func cases() -> Array[Callable]:
	return [_coverage, _refusals, _peg, _mines, _mines_end, _sudoku, _words, _words_duel,
		_cross, _cross_secret, _cross_refusals, _cross_engine, _express, _hanoi, _path, _path_codes]


## A lista é a do catálogo: jogo sem rede que conta para o progresso. Os
## simuladores ficam fora dela.
func _coverage() -> bool:
	var catalog: GDScript = load("res://core/configs/GameCatalog.gd")
	var wanted: Array = catalog.all_game_ids()
	for def: Variant in catalog.get_net_games():
		wanted.erase(catalog.game_id_of(def))
	var ours: Array = solo.NEEDS.keys()
	wanted.sort()
	ours.sort()
	same(ours, wanted, "os jogos solo do catálogo")
	same(ours.size(), 11, "onze jogos")
	return true


func _refusals() -> bool:
	var table := Bare.new()
	for id: String in ["roleta_americana", "keno", "video_poker", "quatro_em_linha", ""]:
		table.game_id = id
		same(solo.project(id, table), {}, "recusa '%s'" % id)
	for id: String in solo.NEEDS:
		table.game_id = id
		same(solo.project(id, table), {}, "%s sem os campos" % id)
		same(solo.project(id, null), {}, "%s sem cena" % id)
	table.free()
	var scene: Node = await open("res://games/solitario/PegSolitaireGame.tscn")
	same(solo.project("sudoku", scene), {}, "cena de outro jogo")
	scene.free()
	return true


## A grade pública não revela nem as respostas do motor nem as letras digitadas.
func _express() -> bool:
	if not ClassDB.class_exists("PlayTableExpress"):
		check(false, "o motor da Cruzadinha Express precisa estar carregado")
		return false
	var scene: Node = await open("res://games/cruzadinha_express/ExpressGame.tscn")
	scene._choose("mini")
	scene._play("clear")
	var first := see(scene)
	same([first.rows, first.cols, first.scores], [5, 6, [0, 4, 100]], "mini sem resposta")
	scene._play("type", 90)
	var typed := see(scene)
	same(typed.cells.count(3), 1, "uma casa preenchida sem a letra")
	scene._play("check")
	same(see(scene).cells.count(4), 1, "marca o erro")
	scene._play("hint")
	var hint := see(scene)
	same(hint.cells.count(1), 1, "dica sem expor a letra")
	for i in 30:
		if scene.state.finished:
			break
		scene._play("hint")
	var last := see(scene)
	check(last.finished and last.scores[0] == 4, "fim do desafio")
	var table := CrossTable.new()
	table.game_id = "cruzadinha_express"
	table.state = scene.state.duplicate(true)
	table.state.letters = "Z".repeat(30)
	table.state.words[0].clue = "texto privado"
	table.state.words[0].answer = "resposta privada"
	same(solo.project(table.game_id, table), last, "o conteúdo privado não altera a projeção")
	for bad in [["marks", "X".repeat(30)], ["letters", ""], ["width", 9], ["solved", 5], ["score", 101]]:
		table.state = scene.state.duplicate(true)
		table.state[bad[0]] = bad[1]
		same(solo.project(table.game_id, table), {}, "recusa %s" % bad[0])
	table.free()
	scene.free()
	return true


func _peg() -> bool:
	var scene: Node = await open("res://games/solitario/PegSolitaireGame.tscn")
	var start := [
		-1, -1, 1, 1, 1, -1, -1,
		-1, -1, 1, 1, 1, -1, -1,
		1, 1, 1, 1, 1, 1, 1,
		1, 1, 1, 0, 1, 1, 1,
		1, 1, 1, 1, 1, 1, 1,
		-1, -1, 1, 1, 1, -1, -1,
		-1, -1, 1, 1, 1, -1, -1]
	var before := see(scene)
	same(before, format.make("grid", 7, 7, start, 1, [32, 0], false), "abertura")
	scene._on_furo_tocado(Vector2i(3, 1))
	same(see(scene), before, "escolher a esfera não é jogada")
	scene._on_furo_tocado(Vector2i(3, 3))
	var jumped := see(scene)
	same(jumped.cells.slice(21, 28), [1, 0, 0, 1, 1, 1, 1], "salto")
	same(jumped.scores[0], 31, "uma esfera a menos")
	scene._on_undo_pressed()
	same(see(scene), before, "desfazer volta a posição")
	scene._on_furo_tocado(Vector2i(1, 3))
	scene._on_furo_tocado(Vector2i(3, 3))
	var other := see(scene)
	same([other.cells[10], other.cells[17], other.cells[24]], [0, 0, 1], "outro caminho depois de desfazer")
	ended(scene)
	scene.free()
	return true


func _mines() -> bool:
	var scene: Node = await open("res://games/campo_minado/MinesweeperGame.tscn")
	var grid: Grid2D = scene.grid_data
	var before := see(scene)
	same([before.rows, before.cols], [grid.rows, grid.cols], "tamanho do campo")
	same(before.cells.count(-1), grid.cells.size(), "tudo fechado")
	same(before.scores, [0, scene.total_minas, 0], "contadores")
	scene._toggle_flag(0, 0)
	var flagged := see(scene)
	same([flagged.cells[0], flagged.scores[0]], [-2, 1], "bandeira")
	# O que está debaixo das casas fechadas e da bandeira não muda nada.
	grid.cells[0].is_mine = true
	grid.cells[5].is_mine = true
	grid.cells[6].adjacent_mines = 4
	same(see(scene), flagged, "minas e números cobertos")
	grid.cells[6].is_revealed = true
	same(see(scene).cells.slice(5, 7), [-1, 4], "só a casa aberta")
	scene.free()
	return true


func _mines_end() -> bool:
	var scene: Node = await open("res://games/campo_minado/MinesweeperGame.tscn")
	var grid: Grid2D = scene.grid_data
	for i in [0, 1, 2]:
		grid.cells[i].is_mine = true
	for i in [2, 3]:
		grid.cells[i].is_flagged = true
	same(see(scene).cells.slice(0, 5), [-1, -1, -2, -2, -1], "em jogo")
	scene._origin = Vector2i(0, 1)
	ended(scene)
	same(see(scene).cells.slice(0, 5), [9, 10, -2, -3, -1], "derrota")
	scene.game_won = true
	same(see(scene).cells.slice(0, 5), [-1, -1, -2, -2, -1], "a vitória não abre minas")
	scene.free()
	return true


func _sudoku() -> bool:
	var scene: Node = await open("res://games/sudoku/SudokuGame.tscn")
	var before := see(scene)
	var blank: int = before.cells.find(0)
	check(blank >= 0, "há casa em branco")
	same(before.cells.filter(func(v: int) -> bool: return v < 0), [], "só pistas na abertura")
	same(before.scores, [81 - before.cells.count(0), 0], "preenchidas e relógio")
	@warning_ignore("integer_division")
	scene._on_cell_clicked(blank / 9, blank % 9)
	scene._on_btn_notes_toggled(true)
	scene._on_numpad_pressed(5)
	same(scene.selected_cell.notes, [5], "anotação na cena")
	same(see(scene), before, "seleção e anotação ficam de fora")
	scene._on_btn_notes_toggled(false)
	scene._on_numpad_pressed(5)
	var written := see(scene)
	same(written.cells[blank], -5, "número da pessoa")
	same(written.scores[0], before.scores[0] + 1, "uma casa a mais")
	scene.solution_grid = []
	same(see(scene), written, "a solução nem é lida")
	ended(scene)
	scene.free()
	return true


## A cena com uma receita fixa, igual em qualquer aparelho.
func _open_words(duel: bool) -> Node:
	var scene: Node = await open("res://games/caca_palavras/WordSearchGame.tscn")
	check(scene._engine != null, "biblioteca nativa do Caça-palavras")
	if scene._engine == null:
		return scene
	scene.duel = duel
	check(scene._engine.start(0, 0, 3, duel, 81), "receita")
	scene._refresh()
	return scene


func _select(scene: Node, index: int) -> Array:
	var cells: Array = scene.state.words[index].cells.map(func(at: Variant) -> int: return int(at))
	scene._select(cells[0], cells[-1])
	return cells


func _words() -> bool:
	var scene: Node = await _open_words(false)
	if scene._engine == null:
		scene.free()
		return true
	var before := see(scene)
	same([before.rows, before.cols, before.scores, before.turn], [8, 8, [0], 1], "abertura")
	same(before.cells.filter(func(v: int) -> bool: return v < 1 or v > 27), [], "só letras")
	same(before.cells[0], "ABCDEFGHIJKLMNOPQRSTUVWXYZÑ".find(scene.state.letters[0]) + 1, "código da letra")
	scene._give_hint()
	check(scene.state.hint != null, "dica na cena")
	same(see(scene), before, "a dica não sai")
	var places: Array = scene.state.words[1].cells
	scene.state.words[1].cells = [0, 1, 2]
	same(see(scene), before, "o lugar das palavras que faltam não sai")
	scene.state.words[1].cells = places

	var found := _select(scene, 0)
	var after := see(scene)
	for i in 64:
		same(after.cells[i], before.cells[i] + (32 if i in found else 0), "casa %d" % i)
	same(after.scores, [int(scene.state.scores[0])], "pontos")
	check(after.scores[0] > 0, "palavra pontuada")
	scene.state.finished = true
	same([see(scene).finished, see(scene).turn], [true, 0], "todas achadas")
	scene.free()
	return true


func _words_duel() -> bool:
	var scene: Node = await _open_words(true)
	if scene._engine == null:
		scene.free()
		return true
	var letters: Array = see(scene).cells
	_select(scene, 0)
	var waiting := see(scene)
	same([waiting.turn, waiting.scores.size()], [2, 2], "vez da Clara")
	scene._opponent()
	var answered := see(scene)
	same(answered.turn, 1, "vez da pessoa")
	same(answered.scores, [int(scene.state.scores[0]), int(scene.state.scores[1])], "placar dos dois")
	var word: Dictionary = scene.state.words[int(scene.state.last)]
	same(int(word.owner), 2, "palavra da Clara")
	# A mesma letra pode ser das duas.
	scene.state.words[0].cells = word.cells.duplicate()
	var shared := int(word.cells[0])
	same(see(scene).cells[shared], letters[shared] + 96, "letra dos dois lados")
	scene.free()
	return true


## Três palavras cruzadas em 5 × 4, no formato de `snapshot()`. Passa pelo JSON
## como na cena, o que deixa os números em float.
func _cross_state(found: Array, revealed: Array, score: int) -> Dictionary:
	var words := [
		{"entry": {"key": "AMOR", "text": "amor", "meaning": "afeto"}, "cells": [33, 34, 35, 36]},
		{"entry": {"key": "MAR", "text": "mar", "meaning": "água"}, "cells": [22, 33, 44]},
		{"entry": {"key": "RAMO", "text": "ramo", "meaning": "galho"}, "cells": [2, 13, 24, 35]}]
	return JSON.parse_string(JSON.stringify({
		"board": {"rack": "MAOR", "words": words, "width": 4, "height": 5},
		"progress": {"level": 1, "coins": 36, "found": found, "extras": [], "revealed": revealed,
			"streak": 0, "mistakes": 0, "score": score, "bonus_left": 0, "caught": 0,
			"earned": 0, "order": "MAOR"},
		"bonus": "", "finished": found.size() == words.size(), "total": 3, "price": 12,
		"flight_ms": 10000, "preview_ms": 8000, "preview_coins": 24}))


func _cross() -> bool:
	var table := CrossTable.new()
	table.state = _cross_state([], [], 0)
	same(see(table), format.make("grid", 5, 4, [
		-1, -1, 0, -1,
		-1, -1, 0, -1,
		0, -1, 0, -1,
		0, 0, 0, 0,
		0, -1, -1, -1], 1, [0, 3, 0], false), "abertura")
	# A dica na casa 35 também é da palavra achada, que prevalece.
	table.state = _cross_state([0], [24, 35], 4)
	same(see(table), format.make("grid", 5, 4, [
		-1, -1, 0, -1,
		-1, -1, 0, -1,
		0, -1, 1, -1,
		2, 2, 2, 2,
		0, -1, -1, -1], 1, [1, 3, 4], false), "dica e palavra achada")
	ended(table)
	table.game_over = false
	table.state = _cross_state([2, 0, 1], [], 24)
	var done := see(table)
	same([done.finished, done.turn, done.scores], [true, 0, [3, 3, 24]], "todas achadas")
	same([done.cells.count(0), done.cells.count(2)], [0, 9], "cruzada aberta")
	table.free()
	return true


## Trocar tudo o que é secreto ou particular não muda nada na vista.
func _cross_secret() -> bool:
	var table := CrossTable.new()
	table.state = _cross_state([0], [24], 8)
	var before := see(table)
	var state: Dictionary = table.state
	for word: Dictionary in state.board.words:
		word.entry = {"key": "ZZZZ", "text": "segredo", "meaning": "outra pista"}
	state.board.rack = "ZZZZ"
	state.progress.merge({"level": 77.0, "coins": 999.0, "extras": ["ROMA"], "streak": 4.0,
		"mistakes": 9.0, "bonus_left": 3.0, "caught": 2.0, "earned": 50.0, "order": "ROAM"}, true)
	state.merge({"bonus": "ufo", "total": 500.0}, true)
	same(see(table), before, "letras, pistas, fase e moedas ficam de fora")
	for word: Dictionary in state.board.words:
		word.erase("entry")
	state.board.erase("rack")
	state.progress.erase("order")
	same(see(table), before, "a solução nem é lida")
	table.free()
	return true


func _cross_refusals() -> bool:
	var table := CrossTable.new()
	for broken: Variant in [null, {}, [], "estado"]:
		table.state = broken
		same(solo.project(table.game_id, table), {}, "estado %s" % [broken])
	for key: String in ["board", "progress", "finished"]:
		table.state = _cross_state([0], [24], 8)
		table.state.erase(key)
		same(solo.project(table.game_id, table), {}, "sem %s" % key)
	for bad: Array in [
			["board", "width", 12.0], ["board", "width", 3.0], ["board", "width", "4"],
			["board", "height", 0.0], ["board", "height", 4.5], ["board", "words", []],
			["board", "words", {}], ["board", "words", ["AMOR"]],
			["progress", "found", null], ["progress", "found", [3.0]],
			["progress", "found", [0.0, 0.0]], ["progress", "found", ["AMOR"]],
			["progress", "found", [0.0, 1.0, 2.0]],
			["progress", "revealed", null], ["progress", "revealed", [0.0]],
			["progress", "revealed", [121.0]], ["progress", "revealed", [24.0, 24.0]],
			["progress", "score", -1.0], ["progress", "score", 100000.0], ["progress", "score", "8"]]:
		table.state = _cross_state([0], [24], 8)
		table.state[bad[0]][bad[1]] = bad[2]
		same(solo.project(table.game_id, table), {}, "recusa %s" % [bad])
	for places: Variant in [null, [], [33.0], [33.0, 35.0], [33.0, 34.0, 36.0], [10.0, 11.0],
			[34.0, 33.0], [-1.0, 0.0], ["A", "M"]]:
		table.state = _cross_state([0], [24], 8)
		table.state.board.words[0].cells = places
		same(solo.project(table.game_id, table), {}, "recusa as casas %s" % [places])
	table.state = _cross_state([0], [24], 8)
	table.state.finished = true
	same(solo.project(table.game_id, table), {}, "fim com palavra faltando")
	table.free()
	return true


## A cena e o motor nativo aplicam uma dica sem enviar nenhuma letra à TV.
func _cross_engine() -> bool:
	if not ClassDB.class_exists("PlayTableCrosswords"):
		print("  aviso: biblioteca nativa sem PlayTableCrosswords, motor não conferido")
		return true
	var table: Node = await open("res://games/palavras_cruzadas/CrosswordsGame.tscn")
	same(table.game_id, "palavras_cruzadas", "identificador da cena")
	same(table.state.progress.level, 1.0, "fase inicial")
	var before := see(table)
	same([before.rows, before.cols], [int(table.state.board.height), int(table.state.board.width)], "tamanho")
	same(before.scores, [0, table.state.board.words.size(), 0], "contadores")
	same(before.cells.filter(func(v: int) -> bool: return v > 0), [], "tudo fechado")
	table._give_hint()
	same(table.state.progress.revealed.size(), 1, "dica do motor")
	same(see(table).cells.count(1), 1, "uma casa aberta pela dica")
	table.free()
	return true


func _hanoi() -> bool:
	root.get_node("DifficultyManager").set_level("hanoi", 1)
	var scene: Node = await open("res://games/hanoi/HanoiGame.tscn")
	var before := see(scene)
	same(before, format.make("grid", 3, 3, [1, 0, 0, 2, 0, 0, 3, 0, 0], 1, [0, 0], false), "torre inteira")
	scene._on_peg_pressed(0)
	same(see(scene), before, "disco erguido não é jogada")
	scene._on_peg_pressed(2)
	scene.shell.timer.stop()
	scene.shell.timer.elapsed_time = 0.0
	var moved := see(scene)
	same([moved.cells, moved.scores], [[0, 0, 0, 2, 0, 0, 3, 0, 1], [1, 0]], "disco no pino 3")
	await create_timer(1.0).timeout
	scene._start_demo()
	check(scene.is_auto_solving, "demonstração no ar")
	check(scene.pegs != scene._manual_pegs, "a demonstração já mexeu na torre")
	same(see(scene), moved, "a demonstração não é a tentativa")
	scene._cancel_auto_solver()
	same(see(scene), moved, "a tentativa continua")
	scene._on_btn_undo_pressed()
	same(see(scene), before, "desfazer volta o disco e a contagem")
	scene.pegs.assign([[], [], [3, 2, 1]])
	ended(scene)
	same(see(scene).cells, [0, 0, 1, 0, 0, 2, 0, 0, 3], "torre concluída")
	scene.free()
	return true


func _open_path() -> Node:
	var scene: Node = await open("res://games/caminho_numerico/NumberPathGame.tscn")
	scene.is_timer_running = false
	scene.time_remaining = 12.4
	return scene


func _path() -> bool:
	var scene: Node = await _open_path()
	var model: RefCounted = scene.num_board.model
	var route: Array = model.solution_path.duplicate()
	var before := see(scene)
	same([before.rows, before.cols, before.scores], [6, 3, [0, 1, 13]], "fase 1")
	var first: int = route[0].y * 3 + route[0].x
	var second: int = route[1].y * 3 + route[1].x
	same([before.cells[first], before.cells[9 + first]], [1, 1], "o 1 é a partida")
	same(before.cells.slice(9).count(0), 8, "nada além dela foi pisado")
	model.solution_path.reverse()
	same(see(scene), before, "a solução nem é lida")
	check(model.extend_to(route[1]), "passo aceito")
	same(see(scene).cells[9 + second], 2, "segundo passo")
	check(model.truncate_to(route[0]), "volta atrás")
	same(see(scene), before, "voltar apaga o caminho")
	ended(scene)

	# A maior prancha cabe no perfil, com todas as marcas do gerador.
	scene.current_level = 45
	scene._start_new_game()
	scene.is_timer_running = false
	var big := see(scene)
	same([big.rows, big.cols, big.scores[1]], [14, 7, 45], "fase 45")
	scene.free()
	return true


func _path_codes() -> bool:
	var scene: Node = await _open_path()
	var model: RefCounted = scene.num_board.model
	model.clues = {Vector2i(0, 0): 1, Vector2i(2, 2): 2}
	model.obstacles.assign([Vector2i(1, 0)])
	model.stars.assign([Vector2i(2, 0)])
	model.bridges.assign([Vector2i(1, 1)])
	model.portals = {Vector2i(0, 1): Vector2i(2, 1), Vector2i(2, 1): Vector2i(0, 1)}
	model.directional = {Vector2i(0, 2): Vector2i.RIGHT}
	model.player_path.assign([Vector2i(0, 0), Vector2i(1, 1), Vector2i(2, 2), Vector2i(1, 1)])
	same(see(scene).cells, [
		1, -1, 16,
		-2, 32, -2,
		64, 0, 2,
		1, 0, 0,
		0, 4, 0,
		0, 0, 3], "prancha e caminho")
	model.clues[Vector2i(1, 2)] = 16
	same(solo.project("caminho_numerico", scene), {}, "número que não cabe no código")
	scene.free()
	return true
