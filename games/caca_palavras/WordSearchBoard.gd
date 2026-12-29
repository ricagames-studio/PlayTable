extends Control

## A grade é a própria superfície de toque. Prévia, tinta e gesto usam as
## mesmas coordenadas até quando a janela muda de orientação.
signal traced(first: int, last: int)
signal preview(text: String)

const INK := Color("202b38")
const MINE := Color("6ae2bd")
const RIVAL := Color("ff987e")
const LIVE := Color("ffcb59")
const HIGHLIGHTERS := [MINE, Color("93cfff"), Color("f5aece"), Color("c4b3ff"), Color("bdda78")]
const IDLE := -2

var state := {}
var enabled := true
var _pointer := IDLE
var _start := -1
var _end := -1
var _pinned := false
var _anim: Tween
var _fraction := 1.0
var _frame := TableStyle.plate(Color("603621"), Color("dba456"), 24)
var _page := TableStyle.plate(Color("fff6df"), Color("b48551"), 16)


func _ready() -> void:
	mouse_default_cursor_shape = CURSOR_CROSS
	_frame.border_width_bottom = 7
	_frame.shadow_size = 12
	_frame.shadow_offset = Vector2(0, 9)
	_page.shadow_size = 0
	resized.connect(cancel)


func load_state(data: Dictionary, animate := false) -> void:
	state = data
	enabled = not state.cpu and not state.finished
	if _anim:
		_anim.kill()
	_fraction = 1.0
	if animate and not Quality3D.reduced_motion():
		_fraction = 0.0
		_anim = create_tween()
		_anim.tween_method(_reveal, 0.0, 1.0, 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	queue_redraw()


func _reveal(fraction: float) -> void:
	_fraction = fraction
	queue_redraw()


func _cell_size() -> float:
	return (size.x - 36.0) / int(state.side)


func center_of(index: int) -> Vector2:
	var side := int(state.side)
	return Vector2(18, 15) + (Vector2(index % side, floori(float(index) / side)) + Vector2.ONE * 0.5) * _cell_size()


func _cell_at(point: Vector2) -> int:
	if not Rect2(Vector2.ZERO, size).has_point(point):
		return -1
	var cell := Vector2i(((point - Vector2(18, 15)) / _cell_size()).floor())
	var side := int(state.side)
	cell = cell.clampi(0, side - 1)
	return cell.y * side + cell.x


func _line_to(index: int) -> PackedInt32Array:
	if index < 0 or _start < 0:
		return PackedInt32Array()
	var diff := (center_of(index) - center_of(_start)) / _cell_size()
	var direction := Vector2i(Vector2.RIGHT.rotated(snappedf(diff.angle(), PI / 4.0)).round())
	var steps := roundi(diff.dot(direction) / direction.length_squared())
	var indices := PackedInt32Array([_start])
	for step in range(1, steps + 1):
		var cell := _cell_at(center_of(_start) + Vector2(direction) * step * _cell_size())
		if cell == -1:
			break
		indices.append(cell)
	return indices


func cancel() -> void:
	_pointer = IDLE
	_start = -1
	_end = -1
	_pinned = false
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		cancel()
		preview.emit("")


func _gui_input(event: InputEvent) -> void:
	if not enabled or state.is_empty() or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_press(-1, event.position, event.pressed, event.canceled)
	elif event is InputEventScreenTouch:
		_press(event.index, event.position, event.pressed, event.canceled)
	elif event is InputEventMouseMotion and _pointer == -1:
		_follow(event.position)
	elif event is InputEventScreenDrag and _pointer == event.index:
		_follow(event.position)
	else:
		return
	accept_event()


func _press(id: int, point: Vector2, down: bool, canceled: bool) -> void:
	var cell := _cell_at(point)
	if down and not canceled:
		if _pointer != IDLE or cell < 0:
			return
		_pointer = id
		if not _pinned:
			_start = cell
		_follow(point)
		return
	if id != _pointer:
		return
	_pointer = IDLE
	if canceled or cell < 0 or (_pinned and cell == _start):
		cancel()
		preview.emit("")
	elif cell == _start:
		_pinned = true
		_end = cell
		preview.emit(tr("WS_TAP"))
		queue_redraw()
	else:
		var first := _start
		var last := _line_to(cell)[-1]
		cancel()
		traced.emit(first, last)


func _follow(point: Vector2) -> void:
	var path := _line_to(_cell_at(point))
	var last := -1 if path.is_empty() else path[-1]
	if _end == last:
		return
	_end = last
	var text := ""
	for index in path:
		text += state.letters[index]
	preview.emit(text)
	queue_redraw()


func _stroke(a: Vector2, b: Vector2, color: Color, width: float) -> void:
	draw_circle(a, width * 0.5, color, true, -1, true)
	if a.distance_squared_to(b) > 1:
		draw_line(a, b, color, width, true)
		draw_circle(b, width * 0.5, color, true, -1, true)


func _draw() -> void:
	if state.is_empty() or size.x < 40:
		return
	draw_style_box(_frame, Rect2(Vector2.ZERO, size))
	draw_style_box(_page, Rect2(10, 9, size.x - 20, size.y - 24))
	var cell := _cell_size()
	var side := int(state.side)
	var grid := Color("d9cdb6")
	for i in range(1, side):
		var d := cell * i
		draw_line(Vector2(18, 15 + d), Vector2(size.x - 18, 15 + d), grid, 1.0, true)
		draw_line(Vector2(18 + d, 15), Vector2(18 + d, size.y - 21), grid, 1.0, true)
	for i in state.words.size():
		var word: Dictionary = state.words[i]
		if word.owner == 0:
			continue
		var a := center_of(int(word.cells[0]))
		var b := center_of(int(word.cells[-1]))
		var tint := MINE if word.owner == 1 else RIVAL
		if not state.save.recipe.duel:
			tint = HIGHLIGHTERS[i % HIGHLIGHTERS.size()]
		if state.last == i:
			b = a.lerp(b, _fraction)
		_stroke(a, b, tint, cell * 0.79)
	if state.hint != null:
		var at := center_of(int(state.words[int(state.hint)].cells[0]))
		draw_circle(at, cell * 0.43, LIVE, true, -1, true)
		draw_circle(at, cell * 0.43, Color("aa620d"), false, 3, true)
	if _start >= 0 and _end >= 0:
		_stroke(center_of(_start), center_of(_end), LIVE, cell * 0.88)
	var font := get_theme_default_font()
	var px := roundi(cell * 0.55)
	var baseline := (font.get_ascent(px) - font.get_descent(px)) * 0.5
	for i in side * side:
		var pos := center_of(i) + Vector2(-cell * 0.5, baseline)
		draw_string(font, pos.round(), state.letters[i], HORIZONTAL_ALIGNMENT_CENTER, cell, px, INK)
