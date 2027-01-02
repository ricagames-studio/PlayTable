extends "res://tools/covers/cover_recipe.gd"


func compose() -> void:
	await open("res://games/cruzadinha_express/ExpressGame.tscn")
	game._choose("mini")
	for letter in "SOLUAMO":
		game._play("type", letter.unicode_at(0))
	for control in [game._toolbar, game._ribbon, game._actions, game._scroll, game._keys]:
		control.hide()
	full_room(0.10)
	game.board.hide()
	var board = game.board.get_script().new()
	add_child(board)
	board.refresh(game.state)
	board.size = Vector2(774, 645)
	board.position = Vector2(253, 38)
	board.pivot_offset = board.size * 0.5
	board.rotation = -0.21
	await wait(8)
