extends "res://tools/covers/cover_recipe.gd"

## A grade do próprio jogo em meio a um duelo, sem a HUD.
func compose() -> void:
	await open("res://games/caca_palavras/WordSearchGame.tscn")
	game._header.hide()
	game._controls.hide()
	game.words.hide()
	game._seat.hide()
	full_room(0.24)
	var engine = ClassDB.instantiate("PlayTableWordSearch")
	engine.start(0, 0, 2, true, 128)
	for turn in 2:
		var view: Dictionary = JSON.parse_string(engine.snapshot())
		for word in view.words:
			if word.owner == 0:
				engine.select_word(int(word.cells[0]), int(word.cells[-1]))
				break
		engine.opponent()
	engine.hint()
	var board = game.board
	board.reparent(self)
	board.load_state(JSON.parse_string(engine.snapshot()))
	board.size = Vector2.ONE * 870
	board.position = Vector2(205, -75)
	board.pivot_offset = board.size * 0.5
	board.rotation = -0.14
	await wait(5)
