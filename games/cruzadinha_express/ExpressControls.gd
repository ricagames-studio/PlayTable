extends RefCounted

const UI := preload("res://core/telas/HubUI.gd")
const FELT := Color("174540")
const LIGHT := Color("d6f5ea")
const PURPLE := Color("6654c5")
const ROWS := ["QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM<"]


static func button(caption: String, action: Callable, fill := FELT, ink := TableStyle.CREAM) -> Button:
	var b := UI.button(caption, action)
	b.focus_mode = Control.FOCUS_CLICK
	b.custom_minimum_size = Vector2.ZERO
	b.clip_text = true
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 26)
	tint(b, fill, ink)
	return b


static func tint(b: Button, fill: Color, ink: Color) -> void:
	var normal := UI.ring(UI.box(fill, 14), fill.lightened(0.14), 2)
	normal.border_width_bottom = 4
	normal.border_color = fill.darkened(0.27)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = fill.lightened(0.10)
	var down := normal.duplicate() as StyleBoxFlat
	down.bg_color = fill.darkened(0.18)
	down.border_width_bottom = 1
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", down)
	b.add_theme_stylebox_override("disabled", UI.box(fill.darkened(0.25), 14))
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(key, ink)


static func keyboard(host: Control, play: Callable) -> void:
	for row in ROWS:
		for letter in row:
			var b: Button
			if letter == "<":
				b = button("", play.bind("erase", 0))
				b.name = "Apagar"
				TableGlyph.apply(b, TableGlyph.Kind.BACK, TranslationServer.translate("CE_ERASE"))
			else:
				b = button(letter, play.bind("type", letter.unicode_at(0)), LIGHT, Color("153432"))
				b.name = letter
			host.add_child(b)


static func fit_keys(host: Control) -> void:
	var step := Vector2(host.size.x / 10.0, host.size.y / 3.0)
	var n := 0
	for i in ROWS.size():
		var x: float = [0.0, 0.5, 0.5][i] * step.x
		for letter in ROWS[i]:
			var b := host.get_child(n) as Button
			var w := step.x * (2 if letter == "<" else 1)
			b.position = Vector2(x + 3, i * step.y + 3)
			b.size = Vector2(w - 6, step.y - 6)
			b.add_theme_font_size_override("font_size", clampi(roundi(step.y * 0.44), 26, 38))
			x += w
			n += 1


static func code(word: Dictionary) -> String:
	return "%d %s" % [word.number, "↓" if word.down else "→"]


static func clue(word: Dictionary, action: Callable, selected: bool) -> Button:
	var b := button("", action)
	b.custom_minimum_size.y = UIKit.TOQUE_MIN
	var row := UIKit.hbox(12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 15
	row.offset_right = -15
	var index := UI.label(code(word), 27, TableStyle.GOLD)
	index.custom_minimum_size.x = 72
	row.add_child(index)
	var title := UI.paragraph(word.clue, 26, TableStyle.CREAM)
	row.add_child(title)
	var count := UI.label("", 26, LIGHT)
	row.add_child(count)
	for label: Label in [index, title, count]:
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.minimum_size_changed.connect(func() -> void:
		b.custom_minimum_size.y = maxf(UIKit.TOQUE_MIN, title.get_minimum_size().y + 18))
	update_clue(b, word, selected)
	return b


static func update_clue(b: Button, word: Dictionary, selected: bool) -> void:
	var count := b.get_child(0).get_child(2) as Label
	var solved: bool = word.answer != ""
	count.text = word.answer if solved else str(word.cells.size())
	count.add_theme_color_override("font_color", TableStyle.GREEN if solved else LIGHT)
	b.accessibility_name = "%s  %s  %s" % [code(word), word.clue, count.text]
	tint(b, PURPLE if selected else Color("143b37"), LIGHT)
