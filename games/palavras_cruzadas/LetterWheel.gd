extends Control

## A trilha guarda os índices das peças. Duas letras iguais são duas peças.
signal submitted(path: PackedInt32Array)
signal changed(text: String)
signal shuffle_requested

const IDLE := -2
const INK := Color("163338")
const HONEY := Color("ffc761")
const IVORY := Color("fff2cf")
var letters := ""
var path := PackedInt32Array()
var _pointer := IDLE
var _dragging := false
var _middle := false
var _start := Vector2.ZERO
var _tip := Vector2.ZERO
var _angle := 0.0
var _spin: Tween


func _ready() -> void:
	resized.connect(cancel)
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	accessibility_name = tr("CW_TRACE")


func set_letters(value: String, spin := false) -> void:
	cancel()
	letters = value
	if _spin:
		_spin.kill()
	_angle = 0.0
	if spin and not Quality3D.reduced_motion():
		_spin = create_tween()
		_spin.tween_method(_rotate, -0.6, 0.0, 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	queue_redraw()


func _rotate(value: float) -> void:
	_angle = value
	queue_redraw()


func center_of(index: int) -> Vector2:
	var direction := Vector2.UP.rotated(_angle + TAU * index / letters.length())
	return size * 0.5 + direction * size.x * 0.335


func radius() -> float:
	return size.x * minf(0.13, sin(PI / letters.length()) * 0.305)


func _nearest(point: Vector2) -> int:
	var nearest := -1
	var distance := maxf(radius() * 1.12, 44.0)
	for i in letters.length():
		var d := point.distance_to(center_of(i))
		if d <= distance:
			nearest = i
			distance = d
	return nearest


func cancel() -> void:
	_pointer = IDLE
	_dragging = false
	_middle = false
	if not path.is_empty():
		path.clear()
		_publish()
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		cancel()


func _gui_input(event: InputEvent) -> void:
	if letters.is_empty() or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_press(-1, event.position, event.pressed, event.canceled)
	elif event is InputEventScreenTouch:
		_press(event.index, event.position, event.pressed, event.canceled)
	elif event is InputEventMouseMotion and _pointer == -1:
		_move_to(event.position)
	elif event is InputEventScreenDrag and _pointer == event.index:
		_move_to(event.position)
	else:
		return
	accept_event()


func _press(id: int, at: Vector2, down: bool, canceled: bool) -> void:
	if down and not canceled:
		if _pointer != IDLE:
			return
		_middle = at.distance_to(size * 0.5) <= maxf(44, size.x * 0.113)
		var index := _nearest(at)
		if not _middle and index < 0:
			cancel()
			return
		_pointer = id
		_start = at
		_tip = at
		_dragging = false
		if _spin:
			_spin.kill()
			_angle = 0.0
		if not _middle:
			if not path.is_empty() and index == path[-1]:
				path.remove_at(path.size() - 1)
				_publish()
			else:
				_visit(index)
		return
	if id != _pointer:
		return
	if canceled or not Rect2(Vector2.ZERO, size).grow(8).has_point(at):
		cancel()
		return
	if _middle:
		if at.distance_to(size * 0.5) > maxf(44, size.x * 0.113):
			cancel()
		elif path.is_empty():
			cancel()
			shuffle_requested.emit()
		else:
			_submit()
		return
	if _start.distance_to(at) > radius() * 0.55:
		_move_to(at)
		if _dragging:
			_visit(_nearest(at))
	_pointer = IDLE
	if _dragging:
		_submit()


func _move_to(at: Vector2) -> void:
	if _middle:
		return
	if not _dragging and _start.distance_to(at) < radius() * 0.55:
		return
	_dragging = true
	# A corda que pula uma peça passa perto de sua borda em rodas grandes.
	# Limitar o miolo de passagem pela distância dessa corda até o centro
	# mantém a borda inteira disponível para começar e terminar o gesto.
	var clearance := size.x * 0.335 * (1.0 - cos(TAU / letters.length()))
	var hit := minf(radius() * 0.86, clearance * 0.81)
	var steps := clampi(ceili(_tip.distance_to(at) / (radius() * 0.55)), 1, 48)
	for i in range(1, steps + 1):
		var sample := _tip.lerp(at, float(i) / steps)
		var index := _nearest(sample)
		if index >= 0 and sample.distance_to(center_of(index)) <= hit:
			_visit(index)
	_tip = at
	queue_redraw()


func _visit(index: int) -> void:
	if index < 0 or (not path.is_empty() and path[-1] == index):
		return
	if path.size() >= 2 and path[-2] == index:
		path.remove_at(path.size() - 1)
	elif not path.has(index):
		path.append(index)
	else:
		return
	AudioManager.play_sound("click", -9.0, 0.86 + path.size() * 0.08)
	_publish()


func _publish() -> void:
	var text := ""
	for i in path:
		text += letters[i]
	accessibility_name = tr("CW_TRACE") if text.is_empty() else text
	if path.size() >= 3 and not _dragging:
		accessibility_name += ". " + tr("CW_SEND")
	changed.emit(text)
	queue_redraw()


func _submit() -> void:
	var answer := path.duplicate()
	cancel()
	if answer.size() >= 3:
		submitted.emit(answer)


func _draw() -> void:
	if letters.is_empty() or size.x < 1:
		return
	var c := size * 0.5
	var s := size.x
	var r := radius()
	draw_circle(c + Vector2(0, 7), s * 0.49, Color("071d20a8"), true, -1, true)
	draw_circle(c, s * 0.49, Color("5e3720"), true, -1, true)
	draw_circle(c, s * 0.486, Color("d2a45d"), false, 3.0, true)
	draw_circle(c, s * 0.466, Color("0b3037"), true, -1, true)
	draw_circle(c, s * 0.465, Color("f2cf86"), false, 2.0, true)
	draw_circle(c, s * 0.335, Color("407471"), false, 2.0, true)
	for i in letters.length():
		var mark := Vector2.UP.rotated(TAU * (i + 0.5) / letters.length() + _angle)
		draw_circle(c + mark * s * 0.43, s * 0.008, TableStyle.BRASS, true, -1, true)
	for i in range(1, path.size()):
		draw_line(center_of(path[i - 1]), center_of(path[i]), HONEY, r * 0.28, true)
	var action := TableGlyph.Kind.RESTART if path.is_empty() else TableGlyph.Kind.CHECK
	if path.size() in [1, 2]:
		action = TableGlyph.Kind.CLOSE
	if not _dragging:
		var d := maxf(88, s * 0.195)
		draw_circle(c, d * 0.5, Color("174950"), true, -1, true)
		draw_circle(c, d * 0.5, TableStyle.BRASS, false, 2.2, true)
		TableGlyph.draw(self, action, Rect2(c - Vector2.ONE * d * 0.245, Vector2.ONE * d * 0.49), TableStyle.GOLD)
	if _dragging and not path.is_empty():
		draw_line(center_of(path[-1]), c + (_tip - c).limit_length(s * 0.48), HONEY, r * 0.22, true)
	var font := get_theme_default_font()
	var px := roundi(r * 1.16)
	for i in letters.length():
		var p := center_of(i)
		var selected := path.has(i)
		draw_circle(p + Vector2(0, r * 0.09), r, Color("98642f") if selected else Color("bc995f"), true, -1, true)
		draw_circle(p, r, HONEY if selected else IVORY, true, -1, true)
		draw_circle(p, r * 0.9, Color("e5b871") if not selected else Color("d29032"), false, 2, true)
		var baseline := p + Vector2(-r, (font.get_ascent(px) - font.get_descent(px)) * 0.5)
		draw_string(font, baseline, letters[i], HORIZONTAL_ALIGNMENT_CENTER, 2*r, px, INK)
