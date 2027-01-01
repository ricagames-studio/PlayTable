extends RefCounted

## A porta única das salas de internet para a TV: escolhe o projetor do jogo,
## confere o resultado e devolve `{}` na dúvida.
##
## Quatro em Linha não passa por aqui: tem esquema próprio no contrato v1.

const View := preload("res://core/spectator/TVBoardView.gd")
const Boards := preload("res://core/spectator/TVBoards.gd")
const Hidden := preload("res://core/spectator/TVHidden.gd")
## Carregado no primeiro uso. Um erro nele cala só os jogos dele, e não o
## `NetworkManager`, que depende desta classe.
const EXTRA := "res://core/spectator/TVExtra.gd"

static var _extra: GDScript = null


## A `view` pública da mesa, ou `{}` se o jogo não transmite, a cena é de outro
## jogo ou o projetor não devolveu uma vista válida.
static func project(game_id: String, table: Node) -> Dictionary:
	if not is_instance_valid(table) or table.get("game_id") != game_id:
		return {}
	if not GameDefinition.TV_GAMES.has(game_id):
		return {}
	if game_id == "batalha_naval" and table.net_busy():
		# A regra marca o tiro na saída. O público espera ele cair, como quem joga.
		return {}
	var projector := _projector(game_id)
	if projector == null:
		return {}
	var view: Variant = projector.project(game_id, table)
	if not view is Dictionary or not View.is_valid(view):
		return {}
	return _poker(view, table) if game_id == "poker" else view


static func _projector(game_id: String) -> GDScript:
	if Boards.NEEDS.has(game_id):
		return Boards
	if Hidden.NEEDS.has(game_id):
		return Hidden
	if _extra == null and ResourceLoader.exists(EXTRA):
		_extra = load(EXTRA) as GDScript
	if _extra != null and _extra.get_script_constant_map().get("NEEDS", {}).has(game_id):
		return _extra
	return null


## O projetor põe as fichas no placar, e fichas não saem daqui: fica um zero por
## cadeira. As regras encerram a mão antes de a crupiê virar as últimas cartas,
## e até lá as mãos do confronto seguem fechadas.
static func _poker(view: Dictionary, table: Node) -> Dictionary:
	view.scores.fill(0)
	if table.holdem.felt.dealing:
		for i in range(view.cols, view.cells.size()):
			if view.cells[i] > 0:
				view.cells[i] = -1
	return view
