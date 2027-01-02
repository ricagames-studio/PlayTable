extends RefCounted

## O que sai do aparelho no acompanhamento privado, e nada além disso.
##
## v1: o tipo do simulador (1 a 7) e a fase genérica da rodada (0 a 2).
## v2: o id de um dos 18 jogos só por convite e a `view` pública inteira, no
## formato de `TVBoardView`, montada por `TVSolo` ou `TVSimTable`.
##
## A fase vem só de atributos de andamento da cena. Fichas, escolhas, cartas,
## recibo, resultado e carteira nunca são lidos aqui.

const Link := preload("res://core/spectator/TVControlLink.gd")
const View := preload("res://core/spectator/TVBoardView.gd")

const VERSION := 1
const VISUAL_VERSION := 2
const GAME_PREFIX := "playtable/"
## O maior quadro que o serviço aceita.
const MAX_MESSAGE := 4096
const PATH := "/api/tv/v1/private"
const MAX_REPLY := 256
const ID := "^[0-9a-f]{32}\\z"

enum Kind { NONE, ROULETTE, KENO, BACCARAT, SLOTS, WHEEL, DRAGON_TIGER, VIDEO_POKER }
enum Phase { WAITING, RUNNING, DONE }

const KINDS := {
	"res://games/roleta_americana/RouletteGame.tscn": Kind.ROULETTE,
	"res://games/keno/KenoGame.tscn": Kind.KENO,
	"res://games/baccarat/BaccaratGame.tscn": Kind.BACCARAT,
	"res://games/caca_niqueis/SlotsGame.tscn": Kind.SLOTS,
	"res://games/roda_da_fortuna/FortuneGame.tscn": Kind.WHEEL,
	"res://games/dragon_tiger/DragonTigerGame.tscn": Kind.DRAGON_TIGER,
	"res://games/video_poker/VideoPokerGame.tscn": Kind.VIDEO_POKER,
}

## Os dez jogos individuais, pela cena. Os ids são os de `TVSolo.NEEDS`.
const SOLO := {
	"res://games/solitario/PegSolitaireGame.tscn": "solitario",
	"res://games/campo_minado/MinesweeperGame.tscn": "campo_minado",
	"res://games/sudoku/SudokuGame.tscn": "sudoku",
	"res://games/caca_palavras/WordSearchGame.tscn": "caca_palavras",
	"res://games/palavras_cruzadas/CrosswordsGame.tscn": "palavras_cruzadas",
	"res://games/cruzadinha_express/ExpressGame.tscn": "cruzadinha_express",
	"res://games/hanoi/HanoiGame.tscn": "hanoi",
	"res://games/caminho_numerico/NumberPathGame.tscn": "caminho_numerico",
	"res://games/paciencia/KlondikeGame.tscn": "paciencia",
	"res://games/paciencia_spider/SpiderGame.tscn": "paciencia_spider",
	"res://games/onde_esta_as/Game.tscn": "onde_esta_as",
}


## Zero para qualquer cena que não seja um dos sete simuladores.
static func kind_of(scene: Node) -> int:
	return KINDS.get(scene.scene_file_path, Kind.NONE)


## Vazio para qualquer cena que não seja um dos onze jogos individuais.
static func solo_of(scene: Node) -> String:
	return SOLO.get(scene.scene_file_path, "")


## O id do simulador é a pasta da cena dele.
static func sim_of(kind: int) -> String:
	var path: Variant = KINDS.find_key(kind)
	return str(path).get_base_dir().get_file() if path != null else ""


## Os 18 jogos da v2, pelo id curto.
static func is_visual(game_id: String) -> bool:
	return SOLO.values().has(game_id) \
		or KINDS.values().any(func(kind: int) -> bool: return sim_of(kind) == game_id)


static func hello_visual(game_id: String) -> String:
	if not is_visual(game_id):
		return ""
	return JSON.stringify({"v": VISUAL_VERSION, "consent": true, "game": GAME_PREFIX + game_id}, "", false)


## O batimento da v2, ou "" quando a vista foge do contrato ou do tamanho.
static func beat_view(view: Dictionary) -> String:
	if not View.is_valid(view):
		return ""
	var text := JSON.stringify({"view": view}, "", false)
	return text if text.to_utf8_buffer().size() <= MAX_MESSAGE else ""


static func hello(kind: int) -> String:
	if kind < Kind.ROULETTE or kind > Kind.VIDEO_POKER:
		return ""
	return JSON.stringify({"v": VERSION, "consent": true, "kind": kind}, "", false)


static func beat(phase: int) -> String:
	return JSON.stringify({"phase": clampi(phase, Phase.WAITING, Phase.DONE)})


## O id da resposta, ou "" quando ela não é exatamente `{"id": "<32 hex>"}`.
static func read_id(text: String) -> String:
	if text.length() > MAX_REPLY:
		return ""
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return ""
	var reply: Dictionary = json.data
	var id: Variant = reply.get("id")
	if reply.size() != 1 or not id is String:
		return ""
	return id if RegEx.create_from_string(ID).search(id) != null else ""


## `Link.base()` só devolve HTTPS ou HTTP deste aparelho: aqui vira WSS ou WS local.
static func socket_url() -> String:
	return "ws" + Link.base().trim_prefix("http") + PATH


static func viewer_link(id: String) -> String:
	return Link.viewer("/tv/p/" + id) if id != "" else ""


## Traduz o andamento da cena para as três fases. Valor desconhecido é espera.
class PhaseReader extends RefCounted:
	## Sem animação a rodada abre e fecha no mesmo quadro. Ela ainda aparece.
	const RUNNING_MS := 500
	const DONE_MS := 4000
	const ROULETTE_STEPS: Array[int] = [Phase.WAITING, Phase.WAITING, Phase.RUNNING, Phase.RUNNING, Phase.DONE]
	const DRAGON_STEPS: Array[int] = [Phase.WAITING, Phase.WAITING, Phase.RUNNING, Phase.DONE]
	const POKER_STEPS := {"bet": Phase.WAITING, "deal": Phase.RUNNING, "hold": Phase.RUNNING,
		"draw": Phase.RUNNING, "result": Phase.DONE}

	var _kind: int
	var _mark: Variant
	var _ran := false
	var _running_until := 0
	var _done_until := 0

	func _init(scene: Node, kind: int) -> void:
		_kind = kind
		_mark = scene.get("_next_submit_ms")

	func read(scene: Node, now: int) -> int:
		match _kind:
			Kind.ROULETTE:
				return _step(ROULETTE_STEPS, scene.get("phase"))
			Kind.DRAGON_TIGER:
				return _step(DRAGON_STEPS, scene.get("phase"))
			Kind.VIDEO_POKER:
				return POKER_STEPS.get(scene.get("game_phase"), Phase.WAITING)
		return _round(scene, now)

	func _step(steps: Array[int], at: Variant) -> int:
		if at is int and at >= 0 and at < steps.size():
			return steps[at]
		return Phase.WAITING

	## `locked` vale do comando até o fim da apresentação. `_next_submit_ms` muda
	## a cada comando aceito e denuncia a rodada que coube num quadro só.
	func _round(scene: Node, now: int) -> int:
		var mark: Variant = scene.get("_next_submit_ms")
		if mark != _mark:
			_mark = mark
			_running_until = now + RUNNING_MS
		if scene.get("locked") == true or now < _running_until:
			_ran = true
			return Phase.RUNNING
		if _ran:
			_ran = false
			_done_until = now + DONE_MS
		return Phase.DONE if now < _done_until else Phase.WAITING
