extends Control

signal caught
const ATLAS := preload("res://games/palavras_cruzadas/bonus.png")
const ART := {"ufo": 0, "fuse": 1, "monster": 2}
var kind := ""
var remaining := 0
var duration := 1
var second := false
var count := ""
var short_count := ""
var ratio := 0.0
var _back := TableStyle.plate(Color("10181ced"), Color("956b45"), 17)


static func piece(index: int) -> AtlasTexture:
	var out := AtlasTexture.new()
	out.atlas = ATLAS
	var half := ATLAS.get_size() * 0.5
	out.region = Rect2(half * Vector2(index % 2, int(index >= 2)), half)
	return out


func set_progress(state: Dictionary) -> void:
	var p: Dictionary = state.progress
	remaining = int(p.bonus_left)
	duration = 3 if state.bonus == "fuse" else int(state.flight_ms)
	kind = state.bonus if remaining > 0 else ""
	second = p.caught > 0
	ratio = float(p.found.size()) / state.board.words.size()
	count = tr("CW_PROGRESS") % [p.found.size(), state.board.words.size()]
	short_count = "%d / %d" % [p.found.size(), state.board.words.size()]
	accessibility_name = count if kind.is_empty() else tr("CW_" + kind.to_upper())
	if kind == "fuse":
		accessibility_name = tr("CW_FUSE") % remaining if remaining > 1 else tr("CW_FUSE_LAST")
	elif kind == "monster" and second:
		accessibility_name = tr("CW_AGAIN")
	mouse_default_cursor_shape = CURSOR_POINTING_HAND if kind in ["ufo", "monster"] else CURSOR_ARROW
	queue_redraw()


func target() -> Rect2:
	var x := (size.x - 88.0) * 0.5
	var y := 0.0
	if kind != "fuse" and not Quality3D.reduced_motion():
		var t := 1.0 - float(remaining) / duration
		if kind == "monster":
			x = (size.x - 88.0) * (0.24 if not second else 0.76)
			y = -6 * absf(sin(t * TAU * 6))
		else:
			x = (size.x - 88.0) * (0.5 - 0.5 * cos(t * TAU * 1.5))
			y = 5 * sin(t * TAU * 2)
	return Rect2(x, y, 88, 88)


func _gui_input(event: InputEvent) -> void:
	if event.device == InputEvent.DEVICE_ID_EMULATION or kind not in ["ufo", "monster"]:
		return
	if event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT):
		if event.pressed and not event.canceled and target().has_point(event.position):
			accept_event()
			caught.emit()


func _draw() -> void:
	if size.x < 1:
		return
	draw_style_box(_back, Rect2(Vector2.ZERO, size))
	var font := get_theme_default_font()
	var bar := Rect2(12, size.y - 14, size.x - 24, 7)
	if kind.is_empty():
		var width := font.get_string_size(count, HORIZONTAL_ALIGNMENT_LEFT, -1, 28).x
		var px := mini(floori(28 * (size.x - 8) / maxf(width, 1.0)), 28)
		var compact := px < 22
		draw_string(font, Vector2(0, 51), short_count if compact else count, HORIZONTAL_ALIGNMENT_CENTER, size.x, 28 if compact else px, TableStyle.CREAM)
	else:
		var rect := target()
		var art: int = ART[kind]
		var half := ATLAS.get_size() * 0.5
		var source := Rect2(half * Vector2(art % 2, int(art >= 2)), half)
		draw_texture_rect_region(ATLAS, rect, source)
		if kind == "fuse":
			draw_string(font, Vector2(minf(rect.end.x, size.x - 24), 54), str(remaining), HORIZONTAL_ALIGNMENT_LEFT, -1, 32, TableStyle.GOLD)
	draw_rect(bar, Color("0f1c20"))
	bar.size.x *= ratio if kind.is_empty() else float(remaining) / duration
	draw_rect(bar, Color("85e7ce") if kind.is_empty() else TableStyle.AMBER)
