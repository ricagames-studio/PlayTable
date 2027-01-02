extends Control

signal picked(cell: int)

const INK := Color("183537")
const MINT := Color("95ebce")
var state := {}
var _numbers := {}
var _finger := -2
var _pressed := -1
var _tiles := {
	"plain": TableStyle.plate(Color("fff4da"), Color("c9af7c")),
	"word": TableStyle.plate(Color("ffe099"), Color("eda53b")),
	"cursor": TableStyle.plate(Color("ffb83f"), Color("fff3b8")),
	"+": TableStyle.plate(MINT, Color("44ae90")),
	"!": TableStyle.plate(Color("ffafa0"), Color("d4504a")),
	"?": TableStyle.plate(Color("cfc5ff"), Color("9880dc")),
}
var _focus := TableStyle.plate(Color.TRANSPARENT, INK)
var _bounce: Tween
var _pulse := 0.0
var _last := -1


func _ready() -> void:
	_focus.draw_center = false
	_focus.shadow_size = 0
	resized.connect(queue_redraw)
	mouse_default_cursor_shape = CURSOR_POINTING_HAND


func refresh(data: Dictionary, typed := false) -> void:
	if typed and not state.is_empty() and not Quality3D.reduced_motion():
		_last = int(state.cursor)
		if _bounce:
			_bounce.kill()
		_bounce = create_tween()
		_bounce.tween_method(_animate, 0.0, 1.0, 0.18)
	state = data
	_numbers.clear()
	for word in state.words:
		for p in word.cells:
			_numbers.get_or_add(int(p), "")
		_numbers[int(word.cells[0])] = str(int(word.number))
	queue_redraw()


func _animate(t: float) -> void:
	_pulse = sin(PI * t) * 0.07
	queue_redraw()


func spacing() -> float:
	return minf(size.x / state.width, size.y / state.height)


func center_of(cell: int) -> Vector2:
	var point := Vector2(cell % int(state.width), floorf(cell / state.width))
	return size * 0.5 + (point + Vector2.ONE * 0.5 - Vector2(state.width, state.height) * 0.5) * spacing()


func _cell_at(point: Vector2) -> int:
	var nearest := -1
	var distance := spacing() * 0.71
	for p: int in _numbers:
		var d := center_of(p).distance_to(point)
		if d < distance:
			distance = d
			nearest = p
	return nearest


func _gui_input(event: InputEvent) -> void:
	if state.is_empty() or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	var touch := event is InputEventScreenTouch
	if not touch and not (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT):
		return
	var finger := int(event.index) if touch else -1
	var cell := _cell_at(event.position)
	if event.pressed and _finger == -2:
		_pressed = cell
		_finger = finger
	elif not event.pressed and _finger == finger:
		_finger = -2
		if not event.canceled and _pressed == cell and cell >= 0:
			picked.emit(cell)
	accept_event()


func _draw() -> void:
	if state.is_empty() or spacing() <= 0:
		return
	var step := spacing()
	var font := get_theme_default_font()
	var word: Dictionary = state.words[int(state.word)]
	for style: StyleBoxFlat in _tiles.values():
		style.set_corner_radius_all(roundi(step * 0.13))
		style.border_width_bottom = maxi(3, roundi(step * 0.06))
		style.shadow_size = 3
	for cell: int in _numbers:
		var at := center_of(cell)
		var edge := step * 0.932 * (1.0 + (_pulse if cell == _last else 0.0))
		var rect := Rect2(at - Vector2.ONE * edge * 0.5, Vector2.ONE * edge)
		var mark: String = state.marks[cell]
		var active: bool = not state.finished and state.cursor == cell
		var selected: bool = not state.finished and word.cells.has(float(cell))
		var tile := mark if mark != " " else ("word" if selected else "plain")
		if active and mark == " ":
			tile = "cursor"
		draw_style_box(_tiles[tile], rect)
		if active or selected and mark != " ":
			_focus.border_color = INK if active else Color("cd8428")
			_focus.set_border_width_all(maxi(2, roundi(edge * 0.038)))
			_focus.set_corner_radius_all(roundi(edge * 0.093))
			draw_style_box(_focus, rect.grow(-edge * 0.044))
		var small := maxi(14, roundi(edge * 0.23))
		var inset := edge * (0.135 if active else 0.095)
		var base := rect.position + Vector2(inset, inset + font.get_ascent(small) * 0.84)
		draw_string(font, base, _numbers[cell], HORIZONTAL_ALIGNMENT_LEFT, -1, small, INK)
		if mark == "!" or mark == "?":
			draw_string(font, base, "X" if mark == "!" else "?", HORIZONTAL_ALIGNMENT_RIGHT,
				edge - 2.0 * inset, small, Color("a21d29") if mark == "!" else Color("5035a7"))
		var px := roundi(edge * 0.54)
		var y := at.y + (font.get_ascent(px) - font.get_descent(px)) * 0.5 + edge * 0.075
		draw_string(font, Vector2(rect.position.x, y), state.letters[cell],
			HORIZONTAL_ALIGNMENT_CENTER, edge, px, INK)
		if active and state.letters[cell] == " ":
			draw_line(at + Vector2(-0.19, 0.23) * edge, at + Vector2(0.19, 0.23) * edge, INK, 3, true)
