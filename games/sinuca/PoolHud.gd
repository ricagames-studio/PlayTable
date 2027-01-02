extends Control

## HUD projetada pela câmera da mesa. Nenhum alvo das bolas é uma célula de UI.
const Sheet := preload("res://core/telas/HubSheet.gd")
const Table := preload("PoolTable.gd")
const S := preload("res://shared/table/TableStyle.gd")
const H := UIKit.TOQUE_MIN
var game
var table: Table
var status := Label.new()
var menu := Button.new()
var spin := Button.new()
var left := Button.new()
var right := Button.new()
var shoot := Button.new()
var meter := Control.new()
var sheet: Sheet
var seat := TableSeat.new()
var aiming := false
var aim_contact := Vector2.ZERO
var arrow := 0
var held := 0.0
var _portrait := true
var _guide := {}
var _pointer := -2
var _prediction: Array[PackedVector2Array] = []
var _forecast_pending := false
var _racks: Array[Vector2] = []
var _bracket: VBoxContainer

func build(owner_game, surface: Table) -> void:
	game = owner_game
	table = surface
	name = "PoolHud"
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	set_meta("allow_overlay", true)
	mouse_filter = MOUSE_FILTER_IGNORE
	status.name = "Turn"
	status.mouse_filter = MOUSE_FILTER_IGNORE
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status.add_theme_font_size_override("font_size", 27)
	status.add_theme_color_override("font_color", S.CREAM)
	status.add_theme_stylebox_override("normal", S.plate(Color("10171bf5"), Color("85623e"), 22))
	status.clip_text = true
	add_child(status)
	_button(menu, "POOL_TABLE", _open_menu)
	_button(spin, "POOL_SPIN", _open_spin)
	_button(shoot, "POOL_SHOOT", game.shoot, true)
	for pair in [[left, -1, "POOL_FINE_L"], [right, 1, "POOL_FINE_R"]]:
		var b: Button = pair[0]
		_button(b, pair[2], Callable())
		b.text = "‹" if b == left else "›"
		b.add_theme_font_size_override("font_size", 51)
		b.button_down.connect(_fine.bind(pair[1]))
		b.button_up.connect(stop_fine)
	meter.name = "Power"
	meter.accessibility_name = tr("POOL_POWER")
	meter.custom_minimum_size = Vector2.ONE * H
	meter.draw.connect(_draw_meter)
	meter.gui_input.connect(_power_input)
	add_child(meter)
	seat.hide()
	add_child(seat)


func _button(b: Button, key: String, action: Callable, primary := false) -> void:
	b.name = key
	b.text = tr(key)
	b.accessibility_name = b.text
	b.custom_minimum_size = Vector2(H, H)
	S.style_button(b, primary)
	b.add_theme_font_size_override("font_size", 28 if primary else 26)
	if action.is_valid():
		b.pressed.connect(action)
	add_child(b)


func _place(c: Control, x: float, y: float, w: float, h: float) -> void:
	c.position = Vector2(x, y).round()
	c.size = Vector2(w, h).round()


func layout(area: Rect2) -> void:
	if area.size.x < 200 or area.size.y < 200:
		return
	var center := area.get_center()
	_portrait = area.size.y > area.size.x
	var wide := area.size.x >= 1120 and not _portrait
	var a := area.grow(-6)
	var height := maxf(H, shoot.get_combined_minimum_size().y)
	var plate_h := maxf(54, status.get_combined_minimum_size().y)
	var grouped: bool = game.state.groups[0] != 0
	var separate: bool = grouped and a.size.x < 1120
	var w := minf(a.size.x - (452 if grouped and not separate else 0), 770)
	_place(status, center.x - w * 0.5, a.position.y, w, plate_h)
	var rack_y := a.position.y + (plate_h + 21 if separate else plate_h * 0.5)
	var gap := 118.0 if separate else w * 0.5 + 113
	_racks = [Vector2(center.x - gap, rack_y), Vector2(center.x + gap, rack_y)]
	var band := plate_h + (46 if separate else 6)
	a.position.y += band
	a.size.y -= band
	var narrow := _portrait and a.size.x - a.size.y / Table.SIZE.aspect() >= 230
	if narrow:
		# No tablet em pé os trilhos ficam ao lado, liberando altura para a mesa.
		var col := clampf((a.size.x - a.size.y / Table.SIZE.aspect()) / 2, 110, 150)
		var r := a.end.x - col
		var l := a.position.x
		seat.hide()
		_place(menu, l, a.position.y, col, height)
		_place(spin, l, a.end.y - height, col, height)
		_place(left, l, a.end.y - 2 * height - 12, col, height)
		_place(right, r, a.end.y - 2 * height - 12, col, height)
		_place(shoot, r, a.end.y - height, col, height)
		_place(meter, r, a.position.y, col, a.size.y - height * 2 - 24)
		a = a.grow_individual(-col - 5, 0, -col - 5, 0)
	elif wide:
		var col := clampf((a.size.x - a.size.y * Table.SIZE.aspect()) / 2, 184, 238)
		var l := a.position.x
		var r := a.end.x - col
		_place(menu, l, a.end.y - height, col, height)
		_place(spin, l, a.end.y - 2 * height - 12, col, height)
		_place(left, r, a.end.y - 2 * height - 12, col * 0.5 - 3, height)
		_place(right, r + col * 0.5 + 3, a.end.y - 2 * height - 12, col * 0.5 - 3, height)
		_place(shoot, r, a.end.y - height, col, height)
		_place(meter, r, a.position.y, col, a.size.y - height * 2 - 24)
		seat.visible = game.computer() and a.size.y > 424
		_place(seat, l, a.position.y, col, a.size.y - height * 2 - 24)
		a = a.grow_individual(-col - 7, 0, -col - 7, 0)
	else:
		seat.hide()
		var y := a.end.y - height
		var l := a.position.x
		var r := a.end.x
		var bw := maxf(108, spin.get_combined_minimum_size().x)
		_place(menu, l, y, 100, height)
		_place(spin, l + 107, y, bw, height)
		_place(shoot, r - 115, y, 115, height)
		_place(right, r - 122 - H, y, H, height)
		_place(left, l + 114 + bw, y, H, height)
		_place(meter, left.position.x + H + 6, y, right.position.x - left.position.x - H - 12, height)
		a.size.y -= height + 6
	table.frame(a, size, _portrait)
	queue_redraw()


func refresh(show_guide: bool) -> void:
	aiming = show_guide
	_guide = {}
	if aiming:
		_guide = JSON.parse_string(game.engine.guide(game.points[0], game.aim))
	_prediction.clear()
	# Agrupa os eventos de um arrasto em uma simulação por quadro.
	_forecast_pending = aiming and game.training()
	var can: bool = game.can_control()
	for button in [left, right, spin, shoot]:
		button.disabled = not can
	shoot.disabled = not can or game.needs_call()
	spin.text = tr("POOL_SPIN")
	spin.modulate = S.GOLD if game.english.length() > 0.01 else Color.WHITE
	menu.disabled = game.net_active() and game.busy()
	menu.text = tr("POOL_CUP" if game.cup != null else "POOL_TABLE")
	menu.accessibility_name = tr("POOL_DRAW") if game.cup != null else menu.text
	seat.active = game.computer() and game.state.turn == 2
	meter.queue_redraw()
	queue_redraw()


func _fine(signum: int) -> void:
	arrow = signum
	held = 0
	game.adjust(arrow * 0.0018)


func stop_fine() -> void:
	arrow = 0
	_pointer = -2


func _process(delta: float) -> void:
	if arrow != 0:
		held += delta
		if held > 0.23:
			game.adjust(arrow * delta * minf(0.35, held * 0.09))
	if _forecast_pending:
		_forecast_pending = false
		_prediction = game.engine.forecast(game.shot_command())
		queue_redraw()


func _power_input(event: InputEvent) -> void:
	if not game.can_control() or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventMouseButton and event.button_index != MOUSE_BUTTON_LEFT:
		return
	var finger: int = event.index if event is InputEventScreenTouch or event is InputEventScreenDrag else -1
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		if event.pressed and _pointer == -2:
			_pointer = finger
		elif not event.pressed and _pointer == finger:
			_pointer = -2
	if _pointer != finger or not (event is InputEventMouse or event is InputEventScreenTouch or event is InputEventScreenDrag):
		return
	var p: Vector2 = event.position
	var vertical := meter.size.y > meter.size.x
	var t := 1.0 - (p.y - 12) / (meter.size.y - 62) if vertical else (p.x - 12) / (meter.size.x - 24)
	game.power = clampf(t, 0.035, 1.0)
	game.preview()
	meter.accept_event()


func _draw_meter() -> void:
	var box := Rect2(Vector2.ZERO, meter.size)
	meter.draw_style_box(S.plate(Color("0c161a"), Color("88683e"), 18), box)
	var vertical := box.size.y > box.size.x
	var n := 28 if vertical else 18
	var d := (box.size.y - 60 if vertical else box.size.x - 24) / n
	for i in n:
		var part := Rect2(0.26 * box.size.x, box.size.y - 46 - d * (i + 1), 0.48 * box.size.x, d - 2) if vertical else Rect2(12 + d * i, 13, d - 2, 23)
		var color := Color("2bc3a4") if i < n * 0.55 else S.AMBER if i < n * 0.83 else Color("ff724e")
		meter.draw_rect(part, color if i < n * game.power else Color("384349"))
	meter.draw_string(get_theme_default_font(), Vector2(0, box.size.y - 13), "%d%%" % roundi(game.power * 100), HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 27, S.CREAM)


func _draw() -> void:
	if game == null or game.points.size() < 16 or table.px <= 1:
		return
	if game.state.groups[0] != 0 and _racks.size() == 2:
		for side in 2:
			var player: int = 1 - side if game.net_active() and game.net_side() == 2 else side
			_draw_rack(_racks[side], int(game.state.groups[player]), game.state.turn == player + 1)
	var r := table.px * table.radius
	var cue := table.project(game.points[0])
	if aiming and not _guide.is_empty():
		var ghost := table.project(_vec(_guide.at))
		var color := Color("e4fffb") if _guide.legal else Color("ff8271")
		if game._gesture == "aim" and game._finger >= 0 and cue.distance_to(aim_contact) > r:
			_draw_contact(cue.angle_to_point(aim_contact), color)
		if _prediction.is_empty() and ghost.distance_to(cue) > 2 * r:
			var dir := cue.direction_to(ghost)
			draw_line(cue + dir * r, ghost - dir * r, Color(0,0,0,0.28), 5, true)
			draw_line(cue + dir * r, ghost - dir * r, color, 2.2, true)
		draw_arc(ghost, r, 0, TAU, 48, color, 2.5, true)
		var target := table.project(game.points[int(_guide.hit)]) if _guide.hit else ghost
		var out := table.project(_vec(_guide.out))
		if not _prediction.is_empty():
			_draw_prediction(_prediction[0], 0, Color("a8ffffff"), r)
			_draw_prediction(_prediction[1], 1, S.GOLD, r)
		elif target.distance_to(out) > r:
			draw_dashed_line(target + target.direction_to(out) * r, out, S.GOLD if _guide.legal else color, 3, 9)
		var white := table.project(_vec(_guide.white))
		if _prediction.is_empty() and _guide.hit and white.distance_to(ghost) > r:
			draw_line(ghost + ghost.direction_to(white) * r, white, color, 2, true)
		if game.state.hand or game.training():
			draw_arc(cue, r * 1.42, 0, TAU, 48, S.GOLD, 2.5, true)
	if game.state.target == 8 and not game.busy() and not game.game_over:
		for i in 6:
			var p := table.project(table.pocket_center(game.state.pockets[i]))
			draw_arc(p, r * 2, 0, TAU, 48, S.GOLD if game.called == i else S.CREAM, 7 if game.called == i else 2, true)
	for i in range(1,16):
		if game.points[i].x > 2:
			continue
		var p := table.project(game.points[i])
		var radius := r * 0.49
		draw_circle(p, radius, Color("fff9e9"), true, -1, true)
		var font := get_theme_default_font()
		var fs := maxi(9, roundi(r * (0.78 if i < 10 else 0.68)))
		draw_string(font, p + Vector2(-r, font.get_ascent(fs) - font.get_height(fs) * 0.5), str(i), HORIZONTAL_ALIGNMENT_CENTER, 2 * r, fs, Color("0e1013"))


# Os arcos ficam fora da ponta do dedo. A abertura acompanha a direção
# da mira, sem desenhar uma trajetória fictícia depois da primeira colisão.
func _draw_contact(angle: float, color: Color) -> void:
	var radius := H * 0.5
	for side in [-PI / 2, PI / 2]:
		var middle: float = angle + side
		draw_arc(aim_contact, radius, middle - 0.76, middle + 0.76, 32, Color(0, 0, 0, 0.36), 5, true)
		draw_arc(aim_contact, radius, middle - 0.76, middle + 0.76, 32, color, 2.5, true)


# As duas fileiras seguem a ordem dos jogadores no placar. Os espaços
# vazios ficam no lugar das bolas já encaçapadas.
func _draw_rack(center: Vector2, group: int, active: bool) -> void:
	var box := Rect2(center - Vector2(107, 18), Vector2(214, 36))
	draw_style_box(S.plate(Color("10171bf5"), S.GOLD if active else Color("584331"), 18), box)
	var font := get_theme_default_font()
	for n in 7:
		var id := n + 1 + 8 * (group - 1)
		var p := center + Vector2((n - 3) * 28, 0)
		if game.points[id].x > 2:
			draw_circle(p, 9, Color("273339"), true, -1, true)
			continue
		var pigment := Color(Table.COLORS[n+1])
		draw_circle(p, 12, pigment if group == 1 else Color.IVORY, true, -1, true)
		if group == 2:
			draw_line(p - Vector2(5, 0), p + Vector2(5, 0), pigment, 14, true)
			draw_circle(p - Vector2(5, 0), 7, pigment, true, -1, true)
			draw_circle(p + Vector2(5, 0), 7, pigment, true, -1, true)
		draw_circle(p, 8, Color.IVORY, true, -1, true)
		draw_string(font, p + Vector2(-13, 5), str(id), HORIZONTAL_ALIGNMENT_CENTER, 26, 14, Color("10171b"))


func _draw_prediction(path: PackedVector2Array, index: int, color: Color, r: float) -> void:
	if path.size() < 2:
		return
	var line := PackedVector2Array()
	for p in path:
		line.append(table.project(p))
	var start := line[0]
	var end := line[-1]
	if line.size() < 3 and start.distance_to(end) < r:
		return
	line[0] = start.move_toward(line[1], r)
	draw_polyline(line, Color(color, 0.77), 2.2, true)
	draw_arc(end, r, 0, TAU, 44, color, 2.4, true)
	draw_circle(end, 2.5 if index == 0 else 3.5, color, true, -1, true)


func _vec(a: Array) -> Vector2:
	return Vector2(a[0], a[1])


func showing() -> bool:
	return is_instance_valid(sheet) and sheet.visible


func _show(title: String) -> void:
	game.cancel_input()
	sheet = Sheet.new()
	sheet.title = title
	sheet.closed.connect(game.preview)
	sheet.footer.add_child(_option("POOL_RESUME", close, true))


func close() -> void:
	if showing():
		sheet.close_sheet()


func _option(key: String, action: Callable, primary := false) -> Button:
	var b := Button.new()
	b.text = tr(key)
	b.size_flags_horizontal = SIZE_EXPAND_FILL
	b.custom_minimum_size.y = H
	S.style_button(b, primary)
	b.add_theme_font_size_override("font_size", 26)
	b.pressed.connect(action)
	return b


func _open_menu() -> void:
	if showing():
		return
	_show(tr("POOL_DRAW" if game.cup != null else "POOL_TABLE"))
	if game.cup != null:
		_bracket = UIKit.vbox(10)
		sheet.content.add_child(_bracket)
		_fill_draw()
	if not game.net_active():
		for row in [["POOL_AI","POOL_LOCAL"],["POOL_PRACTICE","POOL_CUP"]]:
			var line := UIKit.hbox(14)
			for key in row:
				var b := _option(key, _mode.bind(key))
				if game.mode == key:
					b.modulate = S.GOLD
				line.add_child(b)
			sheet.content.add_child(line)
		if game.training() and game.state.shots > 0 and not game.busy():
			sheet.content.add_child(_option("POOL_UNDO", _undo))
		if game.recording.size() > 1 and not game.busy():
			sheet.content.add_child(_option("POOL_REPLAY", _replay))
	_customization()
	if game.cup == null and (not game.net_active() or NetworkManager.is_host()):
		sheet.content.add_child(_option("POOL_RESTART", _mode.bind(game.mode)))
	sheet.open(game)


func _customization() -> void:
	var rooms := UIKit.hbox(12)
	for i in 3:
		var id: String = ["POOL_CLUB", "POOL_HARBOR", "POOL_GARDEN"][i]
		var place := _option("", _style.bind(0, i), i == game._cloth)
		place.custom_minimum_size.y = 134
		place.accessibility_name = tr("POOL_CLOTH") + " " + tr(id)
		var photo := TextureRect.new()
		photo.texture = Table.venue(i)
		photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		photo.mouse_filter = MOUSE_FILTER_IGNORE
		place.add_child(photo)
		photo.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		photo.offset_left = 10
		photo.offset_right = -10
		photo.offset_top = 10
		photo.offset_bottom = -48
		var title := UIKit.rotulo(tr(id), 26, S.DARK if i == game._cloth else S.CREAM)
		title.mouse_filter = MOUSE_FILTER_IGNORE
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		place.add_child(title)
		title.set_anchors_and_offsets_preset(PRESET_BOTTOM_WIDE)
		title.offset_top = -44
		title.offset_bottom = -4
		rooms.add_child(place)
	sheet.content.add_child(UIKit.rotulo(tr("POOL_CLOTH"), 26, S.GOLD))
	sheet.content.add_child(rooms)
	var link := _option("POOL_CAREER", _open_career)
	link.name = "Career"
	link.text += "   ·   " + tr(Table.CUES[game._shaft]) + "   ›"
	sheet.content.add_child(link)


func _open_career() -> void:
	close()
	_show(tr("POOL_CAREER"))
	var back := _option("POOL_OPTIONS", _back_to_menu)
	sheet.footer.add_child(back)
	sheet.footer.move_child(back, 0)
	var stats := UIKit.hbox(8)
	var keys := ["POOL_MATCHES", "POOL_WINS", "POOL_STREAK", "POOL_CUPS"]
	for i in keys.size():
		var cell := UIKit.vbox(0)
		cell.size_flags_horizontal = SIZE_EXPAND_FILL
		var val := UIKit.rotulo(str(PlayerProfile.get_stat(game.RECORDS[i])), 40, S.GOLD)
		var desc := UIKit.rotulo(tr(keys[i]), 23, S.CREAM)
		for label in [val, desc]:
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			cell.add_child(label)
		stats.add_child(cell)
	sheet.content.add_child(stats)
	sheet.content.add_child(UIKit.paragrafo(tr("POOL_CAREER_HELP"), 25, Color("c9c4ba")))
	var cues := UIKit.hbox(12)
	for i in 3:
		var wood: String = Table.CUES[i]
		var cue := _option(wood, _style.bind(1, i), i == game._shaft)
		cue.accessibility_name = tr("POOL_CUE") + " " + tr(wood)
		cue.text = ""
		var caption := UIKit.rotulo(tr(wood), 25, S.DARK if i == game._shaft else S.CREAM)
		caption.mouse_filter = MOUSE_FILTER_IGNORE
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cue.add_child(caption)
		caption.set_anchors_and_offsets_preset(PRESET_BOTTOM_WIDE)
		caption.offset_top = -47
		caption.offset_bottom = -6
		cue.add_theme_font_size_override("font_size", 25)
		cue.draw.connect(_draw_shaft.bind(cue, i))
		cues.add_child(cue)
	sheet.content.add_child(UIKit.rotulo(tr("POOL_CUE"), 26, S.GOLD))
	sheet.content.add_child(cues)
	sheet.content.add_child(UIKit.rotulo(tr("POOL_SPECIAL"), 26, S.GOLD))
	for i in range(3, Table.CUES.size()):
		sheet.content.add_child(_reward_cue(i))
	sheet.open(game)


func _back_to_menu() -> void:
	close()
	_open_menu()


func _reward_cue(i: int) -> Button:
	var selected: bool = i == game._shaft
	var cue := _option("", _style.bind(1, i), selected)
	cue.name = Table.CUES[i]
	cue.disabled = not game.unlocked(i)
	cue.custom_minimum_size.y = 116
	var title := tr(Table.CUES[i])
	var hint := tr("POOL_EQUIPPED" if selected else "POOL_EQUIP")
	var ink := S.DARK if selected else S.CREAM
	if cue.disabled:
		hint = tr(["POOL_UNLOCK_WIN", "POOL_UNLOCK_RUN", "POOL_UNLOCK_CUP"][i - 3])
		if i == 4:
			hint += "  %d/3" % int(PlayerProfile.get_stat(game.RECORDS[2]))
	cue.accessibility_name = title + " · " + hint
	cue.draw.connect(func() -> void:
		var font := get_theme_default_font()
		var color := ink if selected else Color(Table.SHAFTS[i])
		cue.draw_string(font, Vector2(21, 40), title, HORIZONTAL_ALIGNMENT_LEFT, 145, 29, color)
		_paint_cue(cue, i, Vector2(168, 31), Vector2(cue.size.x - 24, 31))
		cue.draw_string(font, Vector2(21, 88), hint, HORIZONTAL_ALIGNMENT_LEFT, cue.size.x - 42, 26, ink)
	)
	return cue


func _draw_shaft(button: Button, index: int) -> void:
	_paint_cue(button, index, Vector2(21, 22), Vector2(button.size.x - 21, 22))


func _paint_cue(button: Button, index: int, start: Vector2, end: Vector2) -> void:
	var grip := start.lerp(end, 0.67)
	button.draw_line(start, end, Color("141419"), 13, true)
	button.draw_line(start, grip, Color(Table.SHAFTS[index]), 7, true)
	var wrap := Color(Table.GRIPS[index])
	var ring := Color(Table.RINGS[index])
	button.draw_line(grip, end, wrap, 10, true)
	button.draw_line(grip, grip + Vector2(5, 0), ring, 11, true)
	if index >= 3:
		for mark in 3:
			var at := start.lerp(grip, 0.50 + 0.06 * mark)
			button.draw_line(at, at + Vector2(7 if mark == 1 else 4, 0), wrap, 8, true)
		button.draw_line(end - Vector2(7, 0), end, ring, 11, true)
	button.draw_line(start, start + Vector2(4, 0), Color("27b2bd"), 8, true)


func refresh_draw() -> void:
	if showing() and is_instance_valid(_bracket) and _bracket.get_parent() == sheet.content:
		_fill_draw()


func _fill_draw() -> void:
	var cup = game.cup
	for node in _bracket.get_children():
		_bracket.remove_child(node)
		node.queue_free()
	if cup.watching() and not game.game_over:
		_bracket.add_child(UIKit.paragrafo(tr("POOL_WATCH_HELP"), 26, S.CREAM))
	var phase := -1
	for i in cup.matches.size():
		var duel: Dictionary = cup.matches[i]
		if duel.stage != phase:
			phase = int(duel.stage)
			_bracket.add_child(UIKit.rotulo(tr(game.ROUNDS[phase]), 29, S.GOLD))
		var text := PackedStringArray()
		for seat_id in duel.seats:
			if seat_id > 0:
				var name_tag: String = tr("POOL_YOU") if seat_id == game.net_seat() else game.net_name(int(seat_id))
				text.append(("✓ " if seat_id == duel.winner else "") + name_tag.left(17))
		var live: bool = duel.winner == 0
		var active: bool = i == cup.featured and live
		var link: bool = live and cup.watching() and not active
		var tag := ""
		if duel.walkover:
			tag = tr("POOL_BYE" if text.size() < 2 else "POOL_FORFEIT")
		elif active:
			tag = tr("POOL_WATCHING" if cup.watching() else "POOL_YOUR_TABLE")
		elif live:
			tag = tr("POOL_SPECTATE" if link else "POOL_LIVE")
		var row := UIKit.hbox(12)
		var players := UIKit.rotulo("   ×   ".join(text), 26, S.CREAM if live else Color("c9c4ba"))
		players.clip_text = true
		players.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		players.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(players)
		if link:
			var select := _option("POOL_SPECTATE", game.watch_table.bind(i), true)
			select.size_flags_horizontal = SIZE_SHRINK_END
			select.accessibility_name = tr("POOL_GAME_NO") % (i + 1) + " " + players.text
			row.add_child(select)
		elif not tag.is_empty():
			row.add_child(UIKit.rotulo(tag, 26, S.GOLD if active else Color("81d3bf")))
		var plate := PanelContainer.new()
		var frame := S.plate(Color("142b29") if active else Color("1a181b"), S.GOLD if active else Color("473731"), 16)
		frame.content_margin_left = 15
		frame.content_margin_right = 15
		plate.add_theme_stylebox_override("panel", frame)
		plate.custom_minimum_size.y = 70
		plate.add_child(row)
		_bracket.add_child(plate)


func _style(group: int, i: int) -> void:
	game.change_style(group, i)
	close()


func _mode(next: String) -> void:
	close()
	game.request_mode(next)


func _undo() -> void:
	close()
	game.undo()


func _replay() -> void:
	close()
	game.replay()


func _open_spin() -> void:
	if not game.can_control():
		return
	_show(tr("POOL_SPIN_HINT"))
	var pad := Control.new()
	pad.custom_minimum_size.y = 306
	pad.draw.connect(func() -> void:
		var c := pad.size * 0.5
		pad.draw_circle(c, 146, Color("f3eedf"), true, -1, true)
		pad.draw_arc(c, 117, 0, TAU, 96, S.BRASS, 2.5, true)
		for axis in [Vector2.UP,Vector2.LEFT]:
			pad.draw_line(c - axis * 142, c + axis * 142, S.BRASS, 2.5, true)
		pad.draw_circle(c + Vector2(game.english.x, -game.english.y) * 117, 18, Color("c12637"), true, -1, true)
	)
	pad.gui_input.connect(func(event: InputEvent) -> void:
		if (event is InputEventMouseButton or event is InputEventScreenTouch) and event.pressed or event is InputEventScreenDrag or event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			var v: Vector2 = ((event.position - pad.size * 0.5) / 117).limit_length()
			game.english = Vector2(v.x, -v.y)
			pad.queue_redraw()
			pad.accept_event()
	)
	sheet.content.add_child(pad)
	sheet.content.add_child(_option("POOL_CENTER", func() -> void:
		game.english = Vector2.ZERO
		close()
	))
	sheet.open(game)
