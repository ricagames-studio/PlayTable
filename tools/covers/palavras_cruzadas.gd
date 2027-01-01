extends "res://tools/covers/cover_recipe.gd"


func compose() -> void:
	await open("res://games/palavras_cruzadas/CrosswordsGame.tscn")
	game._row.hide()
	game._banner.hide()
	full_room(0.15)
	var engine = ClassDB.instantiate("PlayTableCrosswords")
	engine.start("")
	engine.submit(PackedInt32Array([0, 1, 3]))
	engine.submit(PackedInt32Array([1, 0, 2, 3]))
	var board = game.board
	board.reparent(self)
	board.load_state(JSON.parse_string(engine.snapshot()))
	board.size = Vector2(530, 620)
	board.position = Vector2(55, 25)
	board.pivot_offset = board.size * 0.5
	board.rotation = -0.10
	var wheel = game.wheel
	wheel.reparent(self)
	wheel.size = Vector2.ONE * 625
	wheel.position = Vector2(576, 54)
	wheel._dragging = true
	wheel.path = PackedInt32Array([3, 1, 0])
	wheel._tip = wheel.center_of(2)
	wheel.queue_redraw()
	await wait(5)
