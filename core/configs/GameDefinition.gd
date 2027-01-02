## GameDefinition: Resource that defines a game entry for dynamic menu generation.
##
## Use this to register games without hardcoding paths in menu scripts.
## Each GameDefinition holds the display metadata and scene path for a game.
class_name GameDefinition
extends Resource

## Chave de tradução do nome do jogo (`GAME_CONNECT4`, `GAME_GAMAO`...).
##
## Era texto fixo em português — "Quatro em Linha" escrito no catálogo — e o
## CSV tinha uma chave traduzida por jogo que ninguém lia. O aplicativo virava
## para o inglês e os dezenove nomes continuavam em português, no menu, na
## barra de cima e no aviso de maestria. Quem mostra o nome chama
## `display_name()`; `title` sozinho é a chave, e não serve de rótulo.
@export var title: String = ""

## The emoji or icon character displayed alongside the title
@export var icon: String = "🎲"

## Path to the game's main scene file (res://games/...)
@export var scene_path: String = ""

## Category for menu grouping
@export var category: StringName = &"board"

## Brief description (translatable key)
@export var description: String = ""

## Whether this game is fully implemented (false = shows GenericGame placeholder)
@export var is_implemented: bool = true

## Nível necessário para desbloquear o jogo.
@export var unlock_level: int = 1

## Como se joga uma partida. É bandeira, e não escolha única, porque um jogo
## pode ser mais de um: o Gamão e o Nim valem contra a IA e contra outra pessoa
## no mesmo aparelho, e o cartão do menu precisa dizer os dois.
enum Mode {
	SOLO = 1,    ## Sem oponente — quebra-cabeça, paciência, contra o relógio.
	AI = 2,      ## Contra o computador.
	VERSUS = 4,  ## Duas pessoas passando o aparelho.
	ONLINE = 8,  ## Cada pessoa no seu aparelho, no Wi-Fi ou pela internet (`NetworkManager`).
	TABLE = 16,  ## Até seis participantes sincronizados pelo serviço das mesas.
}

## Gênero curto que aparece na tag do cartão. Chave de tradução, não texto:
## os subtítulos nasceram fixos em português dentro do menu e nunca mudavam de
## idioma junto com o resto da tela.
@export var genre: String = ""
## Seção da categoria e habilidade nas estatísticas de treino.
var section: String = ""

## Bandeira de `Mode`. Zero é "não classificado", e o filtro do menu deixa a
## entrada passar em vez de escondê-la.
@export_flags("Solo", "IA", "2 Jogadores", "Em rede", "Mesa compartilhada") var modes: int = 0

## Quantos aparelhos uma partida em rede aceita. Zero fora dos jogos em rede.
@export var net_min: int = 0
@export var net_max: int = 0

## A máquina ocupa as cadeiras vazias e assume a de quem sair. Sem isso, a
## saída de alguém encerra a partida.
@export var net_bots: bool = false

## Com três ou mais pessoas, a saída elimina só quem saiu e mantém a chave.
@export var net_knockout: bool = false

## Create a GameDefinition with the given parameters
static func create(p_title: String, p_icon: String, p_scene_path: String, p_category: StringName, p_description: String = "", p_implemented: bool = true) -> GameDefinition:
	var def := GameDefinition.new()
	def.title = p_title
	def.icon = p_icon
	def.scene_path = p_scene_path
	def.category = p_category
	def.description = p_description
	def.is_implemented = p_implemented
	return def


## Classifica a entrada e devolve a si mesma, para o catálogo continuar sendo
## uma lista de uma linha por jogo.
func tagged(p_genre: String, p_modes: int, p_section := "") -> GameDefinition:
	genre = p_genre
	section = p_section
	modes = p_modes
	return self


## Liga a partida em rede, para `minimum` a `maximum` aparelhos.
func networked(minimum: int = 2, maximum: int = 2, bots: bool = false, knockout: bool = false) -> GameDefinition:
	modes |= Mode.ONLINE
	net_min = minimum
	net_max = maximum
	net_bots = bots
	net_knockout = knockout
	return self


## Stop permite passar o telefone entre mais de duas pessoas. O limite
## da sala é independente (por exemplo, Sinuca tem dupla local e Copa em rede).
func local_capacity() -> int:
	if not has_mode(Mode.VERSUS):
		return 0
	return 6 if title == "SOCIAL_STOP" else 2


func fits_players(players: int, mode: int = 0) -> bool:
	if players == 0:
		return mode == 0 or has_mode(mode)
	if players < 2:
		return false
	var local := mode == 0 or (mode & Mode.VERSUS) != 0
	var online := mode == 0 or (mode & Mode.ONLINE) != 0
	return (local and players <= local_capacity()) or (online and players >= net_min and players <= net_max)


## Define o nível mínimo para desbloquear este jogo.
func locked_until(level: int) -> GameDefinition:
	unlock_level = level
	return self


## Se a partida aceita este modo. Jogo sem classificação responde `false` — quem
## filtra é que decide o que fazer com isso.
func has_mode(mode: int) -> bool:
	return (modes & mode) != 0


## Jogos com projeção pública na RicaGames TV, pela pasta da cena. O valor é o
## nome do jogo no contrato. São os mesmos de `GameCatalog.get_net_games()` e da
## lista de `rust/rooms/src/room_tv.rs`; Quatro em Linha tem esquema próprio e os
## outros usam a `view` de `TVNetworkView`.
const TV_GAMES: Dictionary = {
	"quatro_em_linha": "playtable/quatro_em_linha",
	"jogo_da_velha": "playtable/jogo_da_velha",
	"nim": "playtable/nim",
	"damas": "playtable/damas",
	"xadrez": "playtable/xadrez",
	"reversi": "playtable/reversi",
	"mancala": "playtable/mancala",
	"ludo": "playtable/ludo",
	"gamao": "playtable/gamao",
	"senet": "playtable/senet",
	"batalha_dados": "playtable/batalha_dados",
	"domino": "playtable/domino",
	"batalha_naval": "playtable/batalha_naval",
	"memoria": "playtable/memoria",
	"unolike": "playtable/unolike",
	"poker": "playtable/poker",
	"truco_paulista": "playtable/truco_paulista",
	"truco_mineiro": "playtable/truco_mineiro",
	"dados_blefe": "playtable/dados_blefe",
	"stop": "playtable/stop",
	"sinuca": "playtable/sinuca",
	"blackjack": "playtable/blackjack",
	"fodinha": "playtable/fodinha",
	"buraco": "playtable/buraco",
	"cacheta": "playtable/cacheta",
	"pife": "playtable/pife",
	"sete_e_meio": "playtable/sete_e_meio",
	"purrinha": "playtable/purrinha",
}


## O nome deste jogo na TV, ou "" quando ele não tem transmissão.
func tv_game() -> String:
	return str(TV_GAMES.get(scene_path.trim_prefix("res://games/").get_slice("/", 0), ""))


## O nome do jogo no idioma de agora. Use isto em qualquer lugar que o nome
## apareça na tela; `title` é a chave, não o rótulo.
##
## `TranslationServer.translate` em vez de `tr()` porque `Resource` não é `Node`
## e não tem o atalho — é a mesma chamada que `GameMenu.get_game_subtitle` faz.
func display_name() -> String:
	return TranslationServer.translate(title)


## A descrição no idioma de agora, ou vazio quando a entrada não tem chave.
func display_description() -> String:
	return TranslationServer.translate(description) if description != "" else ""
