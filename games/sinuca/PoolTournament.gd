extends RefCounted

## Uma mesa física por confronto. Todos os aparelhos recebem as mesmas
## tacadas ordenadas, mas só a mesa em primeiro plano precisa de animação.
var draw = ClassDB.instantiate("PlayTablePoolCup")
var matches: Array = []
var boards: Array = []
var featured := -1
var champion := 0
var pending := false
var local := 0
var _seed := 0


func start(seats: PackedInt32Array, seed_value: int, seat: int) -> void:
	local = seat
	_seed = seed_value
	draw.start(seats, seed_value)
	refresh()


func refresh() -> void:
	var state: Dictionary = JSON.parse_string(draw.state())
	matches = state.matches
	champion = int(state.champion)
	while boards.size() < matches.size():
		var table = ClassDB.instantiate("PlayTablePool")
		table.new_rack(false, _seed + boards.size())
		boards.append(table)
	var mine: int = draw.table_for(local)
	_focus(mine)


## Na internet a chave e os tabuleiros são projeções da sala. Uma tacada
## em outra mesa atualiza só a posição final, sem repetir a simulação.
func project(view: Dictionary, seat: int) -> void:
	local = seat
	matches = view.cup.matches
	champion = view.cup.champion
	while boards.size() < matches.size():
		boards.append(ClassDB.instantiate("PlayTablePool"))
	for entry in view.tables:
		boards[entry[0]].load_table(JSON.stringify(entry[1], "", false, true))
	var mine := matches.find_custom(func(duel: Dictionary) -> bool:
			return duel.winner == 0 and local in duel.seats)
	_focus(mine)


func _focus(mine: int) -> void:
	var previous := featured
	if champion != 0:
		featured = matches.size() - 1
	elif mine >= 0:
		featured = mine
	elif featured < 0 or matches[featured].winner != 0:
		for i in matches.size():
			if matches[i].winner == 0:
				featured = i
				break
	if previous != featured or champion != 0:
		pending = false


func side() -> int:
	if featured >= 0:
		for i in 2:
			if matches[featured].seats[i] == local:
				return i + 1
	return 0


func seat_for(side_id: int) -> int:
	return int(matches[featured].seats[side_id - 1])


func stage() -> int:
	return int(matches[featured].stage)


func watching() -> bool:
	return side() == 0


func eliminated() -> bool:
	for duel in matches:
		if duel.winner != 0 and duel.winner != local and (duel.seats[0] == local or duel.seats[1] == local):
			return true
	return false


func watch(index: int) -> bool:
	if not watching() or index < 0 or index >= matches.size() or matches[index].winner != 0:
		return false
	featured = index
	return true


func packet(command: PackedFloat64Array, turn: int) -> Dictionary:
	pending = true
	return {"shot": Array(command), "turn": turn, "table": featured}


func accepts(index: int, sender: int, turn: int) -> bool:
	if index < 0 or index >= matches.size() or matches[index].winner != 0:
		return false
	var state: Dictionary = JSON.parse_string(boards[index].state())
	return state.shots == turn and matches[index].seats[int(state.turn) - 1] == sender


func settle(index: int, winning_side: int) -> void:
	if draw.finish(index, winning_side):
		refresh()


func other_table(index: int, command: PackedFloat64Array) -> void:
	var board = boards[index]
	if not board.strike(command):
		return
	while board.advance(90):
		pass
	var result: Dictionary = JSON.parse_string(board.state())
	if result.winner != 0:
		settle(index, int(result.winner))


func withdraw(seat: int) -> void:
	draw.withdraw(seat)
	refresh()


# Os lados da mesa podem mudar de uma fase para a seguinte.
func best_run() -> int:
	var best := 0
	for i in matches.size():
		for side_id in 2:
			if matches[i].seats[side_id] == local:
				var state: Dictionary = JSON.parse_string(boards[i].state())
				best = maxi(best, int(state.best[side_id]))
	return best


func summary() -> Dictionary:
	var records := []
	for board in boards:
		var balls := []
		for p: Vector2 in board.positions():
			balls.append([p.x, p.y])
		records.append({"balls": balls, "state": JSON.parse_string(board.state())})
	return {"matches": matches, "champion": champion, "boards": records}
