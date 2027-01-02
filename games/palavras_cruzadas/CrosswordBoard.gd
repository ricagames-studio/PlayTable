extends Control

signal picked(indices: Array)
const SIDE := 11
var state := {}
var _cells := {}
var _owners := {}
var _solved := {}
var _last: Array = []
var _tween: Tween
var _fraction := 1.0
var _empty := TableStyle.plate(Color("fff1d2"), Color("b99762"), 11)
var _found := TableStyle.plate(Color("86ebcb"), Color("339683"), 11)
var _hint := TableStyle.plate(TableStyle.GOLD, Color("ca813b"), 11)
var _press := -1
var _pointer := -2


func _ready() -> void:
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	for style: StyleBoxFlat in [_empty, _found, _hint]:
		style.border_width_bottom = 5
		style.shadow_size = 3
		style.shadow_offset = Vector2(0, 2)
	resized.connect(queue_redraw)


func load_state(data: Dictionary) -> void:
	state = data
	_cells.clear()
	_owners.clear()
	_solved.clear()
	_last = []
	_press = -1
	_pointer = -2
	var solved: Array = state.progress.found
	for i in state.board.words.size():
		var word: Dictionary = state.board.words[i]
		for k in word.cells.size():
			var cell := int(word.cells[k])
			_cells[cell] = word.entry.key[k]
			if not _owners.has(cell):
				_owners[cell] = []
			_owners[cell].append(i)
			if float(i) in solved:
				_solved[cell] = true
	if _tween:
		_tween.kill()
	_fraction = 1.0
	queue_redraw()


func show_answer() -> void:
	var index := int(state.progress.found[-1])
	_last = state.board.words[index].cells
	for cell in _last:
		_solved[int(cell)] = true
	if _tween:
		_tween.kill()
	_fraction = 1.0
	if not Quality3D.reduced_motion():
		_fraction = 0
		_tween = create_tween()
		_tween.tween_method(_reveal, 0.0, 1.0, 0.4)
	queue_redraw()


func _reveal(value: float) -> void:
	_fraction = value
	queue_redraw()


## Trocar os eixos mantém a leitura para a direita e para baixo.
## Os índices salvos, as pistas e os cruzamentos continuam os mesmos.
func _transpose() -> bool:
	return (size.x - size.y) * (state.board.width - state.board.height) < 0


func spacing() -> float:
	if _transpose():
		return minf(size.x / state.board.height, size.y / state.board.width)
	return minf(size.x / state.board.width, size.y / state.board.height)


func center_of(cell: int) -> Vector2:
	var dims := Vector2(state.board.width, state.board.height)
	var point := Vector2(cell % SIDE, floori(float(cell) / SIDE))
	if _transpose():
		dims = Vector2(dims.y, dims.x)
		point = Vector2(point.y, point.x)
	return size * 0.5 + (point + Vector2.ONE * 0.5 - dims * 0.5) * spacing()


func _cell_at(point: Vector2) -> int:
	var nearest := -1
	var distance := maxf(44.0, spacing() * 0.7)
	for key: int in _cells:
		var d := point.distance_to(center_of(key))
		if d < distance:
			nearest = key
			distance = d
	return nearest


func _gui_input(event: InputEvent) -> void:
	if event.device == InputEvent.DEVICE_ID_EMULATION or _cells.is_empty():
		return
	var touch := event is InputEventScreenTouch
	if not touch and not (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT):
		return
	var id := int(event.index) if touch else -1
	var cell := _cell_at(event.position)
	if event.pressed and _pointer == -2:
		_press = cell
		_pointer = id
	elif not event.pressed and _pointer == id:
		_pointer = -2
		if not event.canceled and cell != -1 and cell == _press:
			picked.emit(_owners[cell])
		_press = -1
	accept_event()


func _draw() -> void:
	if _cells.is_empty() or size.x <= 0 or size.y <= 0:
		return
	var step := spacing()
	var edge := step * 0.925
	var font := get_theme_default_font()
	for style: StyleBoxFlat in [_empty, _found, _hint]:
		style.set_corner_radius_all(clampi(int(step * 0.14), 5, 19))
		style.border_width_bottom = clampi(int(step * 0.067), 3, 8)
	for cell: int in _cells:
		var p := center_of(cell)
		var solved := _solved.has(cell)
		var shown: bool = float(cell) in state.progress.revealed
		var side := edge
		var n := _last.find(float(cell))
		if n >= 0 and _fraction < 1.0:
			var delay := 0.54 * n / _last.size()
			side *= 1.0 + 0.1 * sin(PI * clampf((_fraction - delay) / 0.46, 0.0, 1.0))
		var rect := Rect2(p - Vector2.ONE * side * 0.5, Vector2.ONE * side)
		draw_style_box(_found if solved else (_hint if shown else _empty), rect)
		if solved or shown:
			var px := maxi(20, roundi(side * 0.62))
			var base := p + Vector2(-side * 0.5, (font.get_ascent(px) - font.get_descent(px)) * 0.5 - side * 0.03)
			draw_string(font, base, _cells[cell], HORIZONTAL_ALIGNMENT_CENTER, side, px, Color("13383b"))
		elif _owners[cell].size() > 1:
			draw_circle(p, step * 0.052, Color("c9a879"), true, -1, true)
