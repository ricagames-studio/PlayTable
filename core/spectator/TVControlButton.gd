extends RefCounted

## Os dois botões da TV: a porta "Assistir" do início e o da barra da partida.
## O desenho muda de forma com a situação, não só de cor.

const UI := preload("res://core/telas/HubUI.gd")
const Text := preload("res://core/spectator/TVControlText.gd")

enum Stage { UNAVAILABLE, OFF, WAITING, LIVE, ENDING }

const DOOR := "BtnAssistirTV"
const BAR := "BtnTV"
const LIVE_COLOR := Color("ff7468")
const BAR_LABEL := {
	Stage.OFF: "bar_off", Stage.WAITING: "bar_waiting",
	Stage.LIVE: "bar_live", Stage.ENDING: "bar_ending",
}


## Mesmo formato da porta "Jogar online", para as duas lerem como um par.
static func door(action: Callable) -> Button:
	var host := UI.pressable(action, 20)
	host.name = DOOR
	var row := UIKit.hbox(20)
	var picture := Control.new()
	picture.custom_minimum_size = Vector2(64, 64)
	picture.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	picture.draw.connect(func() -> void:
		paint(picture, Rect2(Vector2.ZERO, Vector2(64, 64)), UI.ACCENT, Stage.LIVE, UI.ACCENT))
	row.add_child(picture)
	var texts := UIKit.vbox(2)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	texts.add_child(UI.trimmed(Text.of("watch"), UI.FONT_SECTION))
	var hint := UI.paragraph(Text.of("watch_hint"))
	hint.name = "Aviso"
	texts.add_child(hint)
	row.add_child(texts)
	row.add_child(UI.icon(TableGlyph.Kind.NEXT, 28))
	UI.fill(host, row, "%s. %s" % [Text.of("watch"), Text.of("watch_hint")])
	return host


static func bar(action: Callable) -> Button:
	var out := UIKit.icone("")
	out.name = BAR
	TableStyle.style_button(out)
	out.set_meta(&"tv_stage", Stage.OFF)
	out.draw.connect(func() -> void:
		var side := minf(minf(out.size.x, out.size.y) * 0.5, 46.0)
		paint(out, Rect2((out.size - Vector2.ONE * side) * 0.5, Vector2.ONE * side),
			out.get_theme_color("font_color"), int(out.get_meta(&"tv_stage")), LIVE_COLOR))
	UI.connect_action(out, action)
	return out


static func set_stage(button: Button, stage: int) -> void:
	var spoken := Text.of(str(BAR_LABEL.get(stage, "bar_off")))
	button.set_meta(&"tv_stage", stage)
	button.accessibility_name = spoken
	button.tooltip_text = spoken
	button.queue_redraw()


## Tela vazia é desligada, reticências é espera, triângulo é ao vivo.
static func paint(canvas: CanvasItem, area: Rect2, color: Color, stage: int, live: Color) -> void:
	var unit := area.size.x / 24.0
	var width := 2.3 * unit
	var at := func(x: float, y: float) -> Vector2: return area.position + Vector2(x, y) * unit
	var ink := live if stage == Stage.LIVE else color
	canvas.draw_rect(Rect2(at.call(2.5, 7.0), Vector2(19.0, 13.0) * unit), ink, false, width, true)
	canvas.draw_polyline(PackedVector2Array([at.call(8.0, 2.0), at.call(12.0, 6.6), at.call(16.0, 2.0)]), ink, width, true)
	canvas.draw_line(at.call(8.0, 23.0), at.call(16.0, 23.0), ink, width, true)
	if stage == Stage.LIVE:
		canvas.draw_colored_polygon(PackedVector2Array([at.call(9.6, 9.8), at.call(15.8, 13.5), at.call(9.6, 17.2)]), ink)
	elif stage in [Stage.WAITING, Stage.ENDING]:
		for x: float in [7.6, 12.0, 16.4]:
			canvas.draw_circle(at.call(x, 13.5), 1.4 * unit, ink, true, -1.0, true)
