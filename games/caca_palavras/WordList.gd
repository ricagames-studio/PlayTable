extends Control

## O valor acompanha cada cruzamento. A cor do risco identifica o dono.
const Board := preload("res://games/caca_palavras/WordSearchBoard.gd")
var state := {}
var columns := 3
var _background := TableStyle.plate(Color("18232af5"), Color("ae8553"), 20)


func _draw() -> void:
	if state.is_empty():
		return
	draw_style_box(_background, Rect2(Vector2.ZERO, size))
	var font := get_theme_default_font()
	var rows := ceili(float(state.words.size()) / columns)
	var width := (size.x - 16.0) / columns
	var height := (size.y - 20.0) / rows
	var price_px := 26
	for col in range(1, columns):
		var x := 8 + col * width
		draw_line(Vector2(x, 16), Vector2(x, size.y - 16), Color("ffffff2e"), 2)
	for i in state.words.size():
		var word: Dictionary = state.words[i]
		var text: String = word.text
		var price := str(int(word.points))
		var start := Vector2(8 + floori(float(i) / rows) * width, 10 + (i % rows + 0.5) * height)
		var price_width := font.get_string_size(price, HORIZONTAL_ALIGNMENT_LEFT, -1, price_px).x
		var available := width - price_width - 34
		var px := mini(32, floori(height * 0.72))
		var measure := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		if measure > available:
			px = floori(available * px / measure)
			measure = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		var ink := TableStyle.GOLD if state.hint == i else TableStyle.CREAM
		if word.owner != 0:
			ink = Board.MINE if word.owner == 1 else Board.RIVAL
			if not state.save.recipe.duel:
				ink = Board.HIGHLIGHTERS[i % Board.HIGHLIGHTERS.size()]
		var base := (font.get_ascent(px) - font.get_descent(px)) * 0.5
		draw_string(font, start + Vector2(12, base), text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, ink)
		if word.owner != 0:
			draw_line(start + Vector2(10, 0), start + Vector2(14 + measure, 0), ink, 3, true)
		var baseline := (font.get_ascent(price_px) - font.get_descent(price_px)) * 0.5
		draw_string(font, start + Vector2(width - 12 - price_width, baseline), price,
			HORIZONTAL_ALIGNMENT_LEFT, -1, price_px, TableStyle.GOLD if word.owner == 0 else ink)
