extends Control

## A grade do Quatro em Linha vista de longe. Desenha só o estado público já
## validado; não recebe toque. O amarelo leva um anel, para as cores não serem a
## única diferença.

const COLUMNS := 7
const ROWS := 6
const PANEL := Color("1f4e9e")
const HOLE := Color("0b1229")
const RED := Color("d8382f")
const YELLOW := Color("f4c430")
const RING := Color("7a5600")
const STALE_ALPHA := 0.35

var _cells: Array = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	resized.connect(queue_redraw)


## `fresh` falso esmaece a mesa que pode não ser a atual. {} apaga tudo.
func show_state(state: Dictionary, fresh: bool) -> void:
	_cells = state.get("board", [])
	modulate.a = 1.0 if fresh else STALE_ALPHA
	queue_redraw()


func _draw() -> void:
	if _cells.size() != COLUMNS * ROWS:
		return
	var side := minf(size.x / COLUMNS, size.y / ROWS)
	var extent := Vector2(COLUMNS, ROWS) * side
	var origin := (size - extent) * 0.5
	draw_rect(Rect2(origin, extent), PANEL)
	for index in _cells.size():
		var center := origin + Vector2(index % COLUMNS + 0.5, index / COLUMNS + 0.5) * side
		var piece: int = _cells[index]
		draw_circle(center, side * 0.4, [HOLE, RED, YELLOW][piece])
		if piece == 2:
			draw_arc(center, side * 0.24, 0.0, TAU, 32, RING, side * 0.06, true)
