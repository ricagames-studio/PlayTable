## GameCatalog: Central registry of all available games.
##
## Provides a single source of truth for game definitions, replacing
## hardcoded scene paths scattered across menu scripts. To add a new game,
## simply add a new entry to the appropriate list below.
class_name GameCatalog
extends RefCounted

## Modos de partida, encurtados para o catálogo caber numa linha por jogo.
##
## Cada jogo é marcado pelo que o seu código realmente faz hoje. Os jogos com
## `DUPLA` exibem uma alternância local na própria mesa, enquanto os demais
## continuam restritos ao modo indicado.
const SOLO := GameDefinition.Mode.SOLO
const IA := GameDefinition.Mode.AI
const DUPLA := GameDefinition.Mode.VERSUS


static func get_training_games() -> Array[GameDefinition]:
	return [
		GameDefinition.create("GAME_CROSSWORDS", "Ab", "res://games/palavras_cruzadas/CrosswordsGame.tscn", &"training", "GAME_DESC_CROSSWORDS")
			.tagged("GENRE_WORDS", SOLO, "MENU_SEC_WORDS"),
		GameDefinition.create("GAME_EXPRESS", "A+", "res://games/cruzadinha_express/ExpressGame.tscn", &"training", "GAME_DESC_EXPRESS")
			.tagged("GENRE_WORDS", SOLO | DUPLA, "MENU_SEC_WORDS"),
		GameDefinition.create("GAME_WORD_SEARCH", "Aa", "res://games/caca_palavras/WordSearchGame.tscn", &"training", "GAME_DESC_WORD_SEARCH")
			.tagged("GENRE_WORDS", SOLO | IA, "MENU_SEC_WORDS"),
		GameDefinition.create("SOCIAL_STOP", "Ab", "res://games/stop/Game.tscn", &"training", "SOCIAL_DESC_STOP")
			.tagged("GENRE_WORDS", DUPLA, "MENU_SEC_WORDS").networked(2, 6, true),
		GameDefinition.create("GAME_SOLITAIRE", "🔘", "res://games/solitario/PegSolitaireGame.tscn", &"training", "GAME_DESC_PEG_SOLITAIRE")
			.tagged("GENRE_PUZZLE", SOLO, "MENU_SEC_LOGIC"),
		GameDefinition.create("GAME_HANOI", "🗼", "res://games/hanoi/HanoiGame.tscn", &"training", "GAME_DESC_HANOI")
			.tagged("GENRE_LOGIC", SOLO, "MENU_SEC_LOGIC"),
		GameDefinition.create("GAME_MINESWEEPER", "💣", "res://games/campo_minado/MinesweeperGame.tscn", &"training", "GAME_DESC_MINESWEEPER")
			.tagged("GENRE_LOGIC", SOLO, "MENU_SEC_LOGIC"),
		GameDefinition.create("GAME_SUDOKU", "🔢", "res://games/sudoku/SudokuGame.tscn", &"training", "GAME_DESC_SUDOKU")
			.tagged("GENRE_LOGIC", SOLO, "MENU_SEC_NUMBERS"),
		GameDefinition.create("GAME_NUMBER_PATH", "🛣️", "res://games/caminho_numerico/NumberPathGame.tscn", &"training", "GAME_DESC_NUMBER_PATH")
			.tagged("GENRE_PUZZLE", SOLO, "MENU_SEC_NUMBERS"),
		GameDefinition.create("GAME_MEMORY", "🧠", "res://games/memoria/MemoryGame.tscn", &"training", "GAME_DESC_MEMORY")
			.tagged("GENRE_MEMORY", SOLO | DUPLA, "MENU_SEC_ATTENTION").networked(2, 4, true),
		GameDefinition.create("SOCIAL_ONDE_ESTA_AS", "A♠", "res://games/onde_esta_as/Game.tscn", &"training", "SOCIAL_DESC_ONDE_ESTA_AS")
			.tagged("GENRE_ATTENTION", SOLO, "MENU_SEC_ATTENTION"),
	]


static func get_board_games() -> Array[GameDefinition]:
	return [
		GameDefinition.create("GAME_POOL", "⑧", "res://games/sinuca/PoolGame.tscn", &"board", "GAME_DESC_POOL")
			.tagged("GENRE_CLASSIC", SOLO | IA | DUPLA, "MENU_SEC_CLASSICS").networked(2, 8, false, true),
		GameDefinition.create("GAME_DOMINO", "🁣", "res://games/domino/DominoGame.tscn", &"board", "GAME_DESC_DOMINO")
			.tagged("GENRE_CLASSIC", IA, "MENU_SEC_CLASSICS").networked(2, 4, true),
		GameDefinition.create("GAME_BATTLESHIP", "🚢", "res://games/batalha_naval/BattleshipGame.tscn", &"board", "GAME_DESC_BATTLESHIP")
			.tagged("GENRE_STRATEGY", IA, "MENU_SEC_CLASSICS").networked(),
		GameDefinition.create("GAME_CONNECT4", "🔴", "res://games/quatro_em_linha/ConnectFourGame.tscn", &"board", "GAME_DESC_CONNECT_FOUR")
			.tagged("GENRE_STRATEGY", IA | DUPLA, "MENU_SEC_CLASSICS").networked(),
		GameDefinition.create("GAME_TICTACTOE", "❌", "res://games/jogo_da_velha/TicTacToeGame.tscn", &"board", "GAME_DESC_TIC_TAC_TOE")
			.tagged("GENRE_CLASSIC", IA | DUPLA, "MENU_SEC_CLASSICS").networked(),
		GameDefinition.create("GAME_CHESS", "♞", "res://games/xadrez/ChessGame.tscn", &"board", "GAME_DESC_CHESS")
			.tagged("GENRE_STRATEGY", IA | DUPLA, "MENU_SEC_STRATEGY").networked(),
		GameDefinition.create("GAME_CHECKERS", "⬛", "res://games/damas/CheckersGame.tscn", &"board", "GAME_DESC_CHECKERS")
			.tagged("GENRE_CLASSIC", IA | DUPLA, "MENU_SEC_STRATEGY").networked(),
		GameDefinition.create("GAME_REVERSI", "⚫", "res://games/reversi/ReversiGame.tscn", &"board", "GAME_DESC_REVERSI")
			.tagged("GENRE_STRATEGY", IA | DUPLA, "MENU_SEC_STRATEGY").networked(),
		GameDefinition.create("GAME_MANCALA", "💎", "res://games/mancala/MancalaGame.tscn", &"board", "GAME_DESC_MANCALA")
			.tagged("GENRE_ANCESTRAL", IA | DUPLA, "MENU_SEC_STRATEGY").networked(),
		GameDefinition.create("GAME_NIM", "🪙", "res://games/nim/NimGame.tscn", &"board", "GAME_DESC_NIM")
			.tagged("GENRE_STRATEGY", IA | DUPLA, "MENU_SEC_STRATEGY").networked(),
		GameDefinition.create("GAME_LUDO", "🎲", "res://games/ludo/LudoGame.tscn", &"board", "GAME_DESC_LUDO")
			.tagged("GENRE_RACE", IA | DUPLA, "MENU_SEC_RACE").networked(2, 4, true),
		GameDefinition.create("GAME_GAMAO", "🎲", "res://games/gamao/BackgammonGame.tscn", &"board", "GAME_DESC_BACKGAMMON")
			.tagged("GENRE_STRATEGY", IA | DUPLA, "MENU_SEC_RACE").networked(),
		GameDefinition.create("GAME_SENET", "𓁹", "res://games/senet/SenetGame.tscn", &"board", "GAME_DESC_SENET")
			.tagged("GENRE_EGYPT", IA | DUPLA, "MENU_SEC_RACE").networked(),
		GameDefinition.create("SOCIAL_DADOS_BLEFE", "⚄", "res://games/dados_blefe/Game.tscn", &"board", "SOCIAL_DESC_DADOS_BLEFE")
			.tagged("GENRE_BLUFF", IA | GameDefinition.Mode.TABLE, "MENU_SEC_DICE").networked(2, 6, true),
		GameDefinition.create("SOCIAL_BATALHA_DADOS", "⚂", "res://games/batalha_dados/Game.tscn", &"board", "SOCIAL_DESC_BATALHA_DADOS")
			.tagged("GENRE_DICE", IA, "MENU_SEC_DICE").networked(2, 3, true),
		GameDefinition.create("SOCIAL_PURRINHA", "Ⅲ", "res://games/purrinha/Game.tscn", &"board", "SOCIAL_DESC_PURRINHA")
			.tagged("GENRE_BLUFF", IA, "MENU_SEC_DICE").networked(2, 3, true),
	]


static func get_card_games() -> Array[GameDefinition]:
	return [
		GameDefinition.create("SOCIAL_TRUCO_PAULISTA", "4♣", "res://games/truco_paulista/Game.tscn", &"cards", "SOCIAL_DESC_TRUCO_PAULISTA")
			.tagged("GENRE_TRICKS", IA, "MENU_SEC_TRICKS").networked(2, 4, true),
		GameDefinition.create("SOCIAL_TRUCO_MINEIRO", "7♥", "res://games/truco_mineiro/Game.tscn", &"cards", "SOCIAL_DESC_TRUCO_MINEIRO")
			.tagged("GENRE_TRICKS", IA, "MENU_SEC_TRICKS").networked(2, 4, true),
		GameDefinition.create("SOCIAL_FODINHA", "3♠", "res://games/fodinha/Game.tscn", &"cards", "SOCIAL_DESC_FODINHA")
			.tagged("GENRE_TRICKS", IA, "MENU_SEC_TRICKS").networked(2, 4, true),
		GameDefinition.create("SOCIAL_BURACO", "♦", "res://games/buraco/Game.tscn", &"cards", "SOCIAL_DESC_BURACO")
			.tagged("GENRE_MELDS", IA, "MENU_SEC_MELDS").networked(2, 4, true),
		GameDefinition.create("SOCIAL_CACHETA", "Q♣", "res://games/cacheta/Game.tscn", &"cards", "SOCIAL_DESC_CACHETA")
			.tagged("GENRE_MELDS", IA, "MENU_SEC_MELDS").networked(2, 4, true),
		GameDefinition.create("SOCIAL_PIFE", "J♦", "res://games/pife/Game.tscn", &"cards", "SOCIAL_DESC_PIFE")
			.tagged("GENRE_MELDS", IA, "MENU_SEC_MELDS").networked(2, 4, true),
		GameDefinition.create("GAME_UNOLIKE", "🌈", "res://games/unolike/UnoLikeGame.tscn", &"cards", "GAME_DESC_UNO_LIKE")
			.tagged("GENRE_SHEDDING", IA, "MENU_SEC_MELDS").networked(2, 4, true),
		GameDefinition.create("GAME_POKER", "♠", "res://games/poker/PokerGame.tscn", &"cards", "GAME_DESC_POKER")
			.tagged("GENRE_HOLDEM", IA, "MENU_SEC_BANKER").networked(2, 5, true),
		GameDefinition.create("GAME_BLACKJACK", "🂡", "res://games/blackjack/BlackjackGame.tscn", &"cards", "GAME_DESC_BLACKJACK")
			.tagged("GENRE_CASINO", IA, "MENU_SEC_BANKER").networked(2, 5, true),
		GameDefinition.create("SOCIAL_SETE_E_MEIO", "7½", "res://games/sete_e_meio/Game.tscn", &"cards", "SOCIAL_DESC_SETE_E_MEIO")
			.tagged("GENRE_BANKER", IA, "MENU_SEC_BANKER").networked(2, 4, true),
		GameDefinition.create("GAME_KLONDIKE", "🃏", "res://games/paciencia/KlondikeGame.tscn", &"cards", "GAME_DESC_KLONDIKE")
			.tagged("GENRE_PATIENCE", SOLO, "MENU_SEC_PATIENCE"),
		GameDefinition.create("GAME_SPIDER", "🕷️", "res://games/paciencia_spider/SpiderGame.tscn", &"cards", "GAME_DESC_SPIDER")
			.tagged("GENRE_PATIENCE", SOLO, "MENU_SEC_PATIENCE"),
	]


## Só o que aposta: os simuladores com moedas PT e o Video Poker, que joga com
## as fichas da própria mesa. Têm acesso próprio pelo MenuCassino. Entrar na
## lista geral os colocaria nas sugestões da tela inicial antes do desbloqueio
## e do aviso.
static func get_casino_games() -> Array[GameDefinition]:
	return [
		GameDefinition.create("GAME_ROULETTE", "🎰", "res://games/roleta_americana/RouletteGame.tscn", &"casino", "GAME_DESC_ROULETTE")
			.tagged("GENRE_CASINO", SOLO | GameDefinition.Mode.TABLE),
		GameDefinition.create("GAME_KENO", "⑧", "res://games/keno/KenoGame.tscn", &"casino", "GAME_DESC_KENO")
			.tagged("GENRE_CASINO", SOLO),
		GameDefinition.create("GAME_BACCARAT", "♠", "res://games/baccarat/BaccaratGame.tscn", &"casino", "GAME_DESC_BACCARAT")
			.tagged("GENRE_CASINO", SOLO),
		GameDefinition.create("GAME_SLOTS", "7", "res://games/caca_niqueis/SlotsGame.tscn", &"casino", "GAME_DESC_SLOTS")
			.tagged("GENRE_CASINO", SOLO),
		GameDefinition.create("GAME_FORTUNE", "✧", "res://games/roda_da_fortuna/FortuneGame.tscn", &"casino", "GAME_DESC_FORTUNE")
			.tagged("GENRE_CASINO", SOLO),
		GameDefinition.create("GAME_DRAGON_TIGER", "♦", "res://games/dragon_tiger/DragonTigerGame.tscn", &"casino", "GAME_DESC_DRAGON_TIGER")
			.tagged("GENRE_CASINO", SOLO | GameDefinition.Mode.TABLE),
		GameDefinition.create("GAME_VIDEO_POKER", "J♠", "res://games/video_poker/VideoPokerGame.tscn", &"casino", "GAME_DESC_VIDEO_POKER")
			.tagged("GENRE_CASINO", SOLO),
	]


## O que o MenuCassino mostra: os jogos de aposta e, antes deles, o Texas
## Hold'em. Ele continua sendo de Cartas, com progresso e rede; aqui é só um
## segundo caminho até a mesma mesa.
static func get_casino_menu_games() -> Array[GameDefinition]:
	var games: Array[GameDefinition] = [find_by_id("poker")]
	games.append_array(get_casino_games())
	return games


## As seções seguem a ordem dos jogos e desaparecem quando o filtro as esvazia.
static func sections(games: Array[GameDefinition]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var by_section := {}
	for game in games:
		if not by_section.has(game.section):
			var entries: Array[GameDefinition] = []
			by_section[game.section] = entries
			result.append({"title": game.section, "games": entries})
		by_section[game.section].append(game)
	return result


## Jogos da coleção clássica que contam para o progresso, missões e maestria.
static func get_all_games() -> Array[GameDefinition]:
	var all: Array[GameDefinition] = []
	all.append_array(get_training_games())
	all.append_array(get_board_games())
	all.append_array(get_card_games())
	return all


## Os jogos que aceitam partida em rede, na ordem dos menus.
##
## Sai do `networked()` de cada entrada, e não de uma lista de ids à parte:
## jogo novo que ganhe `_on_net_move()` entra aqui pela própria linha, com o
## número de aparelhos que aceita.
static func get_net_games() -> Array[GameDefinition]:
	var saida: Array[GameDefinition] = []
	for def in get_all_games():
		if def.has_mode(GameDefinition.Mode.ONLINE):
			saida.append(def)
	return saida


## O jogo em rede com este id, ou `null`. Anúncio, código de sala e mensagem de
## outro aparelho só abrem cena que passe por aqui.
static func net_game(game_id: String) -> GameDefinition:
	for def in get_net_games():
		if game_id_of(def) == game_id:
			return def
	return null


## Identificador do jogo no barramento de eventos e no perfil, tirado da pasta
## da cena (`res://games/gamao/BackgammonGame.tscn` -> `gamao`). O mesmo
## calculo que `BaseGame._derive_game_id()` faz, para os dois lados falarem o
## mesmo id sem uma tabela de tradução no meio.
static func game_id_of(def: GameDefinition) -> String:
	return id_from_scene_path(def.scene_path)


static func id_from_scene_path(scene_path: String) -> String:
	if scene_path.begins_with("res://games/"):
		var parts := scene_path.split("/")
		if parts.size() >= 4:
			return parts[3]
	return "playtable"


## Categoria do jogo (`board`, `cards`, `training` ou `casino`) a partir do id. Vazio quando o id não
## corresponde a nenhum jogo do catálogo.
static func categoria(game_id: String) -> StringName:
	var def := find_by_id(game_id)
	return def.category if def != null else &""


## Menu para onde o Voltar do jogo leva: o da categoria dele.
static func menu_of(game_id: String) -> String:
	match categoria(game_id):
		&"cards": return BaseGame.MENU_CARTAS
		&"training": return BaseGame.MENU_TREINO
		&"casino": return BaseGame.MENU_CASSINO
	return BaseGame.MENU_TABULEIRO


static func find_by_id(game_id: String) -> GameDefinition:
	for def in get_all_games():
		if game_id_of(def) == game_id:
			return def
	for def in get_casino_games():
		if game_id_of(def) == game_id:
			return def
	return null


## Ids da coleção clássica, na ordem em que aparecem nos menus.
static func all_game_ids() -> Array[String]:
	var ids: Array[String] = []
	for def in get_all_games():
		ids.append(game_id_of(def))
	return ids


## Nome do jogo na barra de cima, no idioma de agora.
##
## O catálogo é a única fonte do nome: até agora a tela dizia "Damas 3D" e o
## catálogo dizia "Damas", duas verdades para a mesma coisa. Nenhum título
## precisa encurtar -- o mais comprido, "Jogo de Cores & Cartas", cabe nos 720 px
## do viewport lógico ao lado do voltar e do placar, e o que passar disso o
## próprio rótulo corta com reticências.
static func bar_title(game_id: String) -> String:
	var def := find_by_id(game_id)
	return def.display_name() if def != null else ""
