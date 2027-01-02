# PlayTable · Catálogo de jogos

[Índice](INDEX.md) · [Gamificação](GAMIFICACAO.md) · [Regras de integração](ARQUITETURA_E_STACK.md#como-adicionar-um-jogo)

A lista segue [GameCatalog.gd](../core/configs/GameCatalog.gd). Cada link abre o módulo. A coluna **Sala** indica os lugares de `.networked()` em LAN ou internet. Um traço indica ausência dessa modalidade de sala. Duas pessoas no mesmo aparelho, mesas do cassino e a [RicaGames TV](RICAGAMES_TV.md) têm fluxos próprios. Os 46 jogos têm projeção de mesa. Os 18 sem sala usam convite privado.

Consulte [o verificador](../tools/check_docs.py) para obter o total de jogos e salas por categoria na revisão em uso. A presença no catálogo não comprova publicação em uma loja.

Em **Jogar com amigos**, escolha de duas a oito pessoas. A lista combina o limite da sala com a capacidade no mesmo aparelho. Para seis, por exemplo, Stop aceita as duas opções. Dados do Blefe e Sinuca usam a rede. Ao abrir a sala pelo jogo, o tamanho escolhido já vem preenchido.

## Treine seu cérebro

| Jogo | Sala | Destaque |
|---|---|---|
| [Giro de Palavras](../games/palavras_cruzadas/) | — | [21.000 cruzadas](gameplay/giro-de-palavras.md) em português com dicionário offline. |
| [Cruzadinha Express](../games/cruzadinha_express/) | — | [Grade diária e quatro pacotes](gameplay/cruzadinha-express.md) com pistas em português. Solo ou dupla no mesmo aparelho. |
| [Caça-Palavras](../games/caca_palavras/) | — | Solo e duelo com Clara. [Temas, dicas e retomada](gameplay/caca-palavras.md). |
| [Stop](../games/stop/) | 2–6 | Categorias, tempo e revisão em grupo. |
| [Solitário · Resta Um](../games/solitario/) | — | Cruz de 33 posições e saltos com remoção. |
| [Torres de Hanói](../games/hanoi/) | — | Transferência de discos, desfazer e demonstração. |
| [Campo Minado](../games/campo_minado/) | — | Primeira abertura segura, bandeiras e tempo. |
| [Sudoku](../games/sudoku/) | — | Grade 9 × 9, anotações e dificuldade progressiva. |
| [Caminho Numérico](../games/caminho_numerico/) | — | Percursos, obstáculos, portais e estrelas. [Projeto](caminho_numerico/PROJETO.md). |
| [Memória](../games/memoria/) | 2–4 | Encontre os pares com o menor número de jogadas. |
| [Onde está o Ás?](../games/onde_esta_as/) | — | Acompanhe a carta em velocidade crescente. |

## Jogos de mesa

| Jogo | Sala | Destaque |
|---|---|---|
| [Sinuca](../games/sinuca/) | 2–8 | Bola 8, treino, Copa e dupla local. [Mira, força, efeito e salas](gameplay/sinuca.md). |
| [Dominó](../games/domino/) | 2–4 | Duplo seis, compra e encaixe nas pontas. |
| [Batalha Naval](../games/batalha_naval/) | 2 | Radar, frota oculta e cinco navios. |
| [Quatro em Linha](../games/quatro_em_linha/) | 2 | Grade 7 × 6, queda por coluna e alinhamento de quatro peças. Piloto previsto da [TV](RICAGAMES_TV_PILOTO.md). |
| [Jogo da Velha](../games/jogo_da_velha/) | 2 | Grade 3 × 3, duelo local e IA. |
| [Xadrez](../games/xadrez/) | 2 | [Cor, nível e desfazer](gameplay/xadrez.md). Consulte o [motor](../rust/src/chess/README.md). |
| [Damas](../games/damas/) | 2 | Capturas múltiplas e promoção. |
| [Reversi](../games/reversi/) | 2 | Viradas em oito direções, cantos e passes. |
| [Mancala](../games/mancala/) | 2 | Semeadura, captura e jogada extra. |
| [Nim](../games/nim/) | 2 | Pilhas nos modos normal e misère. |
| [Ludo](../games/ludo/) | 2–4 | Corrida de peões, dado e captura. |
| [Gamão](../games/gamao/) | 2 | Dados, barra, retirada e arrasto. |
| [Senet Egípcio](../games/senet/) | 2 | Percurso em serpentina, varetas e casas especiais. |
| [Dados do Blefe](../games/dados_blefe/) | 2–6 | Dados ocultos e desafios. Também tem [mesa própria](server/jogos-sociais.md). |
| [Batalha de Dados](../games/batalha_dados/) | 2–3 | Seis rodadas com escolhas secretas. |
| [Purrinha](../games/purrinha/) | 2–3 | Palitos ocultos e palpite do total. |

## Cartas

| Jogo | Sala | Destaque |
|---|---|---|
| [Truco Paulista](../games/truco_paulista/) | 2–4 | Duplas e manilhas definidas pela vira. |
| [Truco Mineiro](../games/truco_mineiro/) | 2–4 | Duplas e manilhas fixas. |
| [Fodinha](../games/fodinha/) | 2–4 | Palpites de vazas e soma de erros. |
| [Buraco](../games/buraco/) | 2–4 | Canastras, mortos e batida. |
| [Cacheta](../games/cacheta/) | 2–4 | Jogos de cartas com curinga. |
| [Pife](../games/pife/) | 2–4 | Trincas e sequências sem curinga. |
| [Cartas das Cores](../games/unolike/) | 2–4 | Cores, ações e curingas. |
| [Poker](../games/poker/) | 2–5 | Texas Hold’em com adversários, blinds e potes paralelos. |
| [21 · Blackjack](../games/blackjack/) | 2–5 | Comprar, parar ou dobrar contra a banca. |
| [Sete e Meio](../games/sete_e_meio/) | 2–4 | Figuras valem meio ponto. |
| [Paciência Klondike](../games/paciencia/) | — | Sete colunas, monte e quatro fundações. |
| [Paciência Spider](../games/paciencia_spider/) | — | De um a quatro naipes e [desafios diários](gameplay/paciencia-spider.md). |

## Cassino simulado

`get_casino_games()` separa as simulações dos clássicos. `get_casino_menu_games()` acrescenta um atalho para o mesmo Poker de Cartas. Essa segunda entrada não cria um jogo nem transforma Texas Hold’em em Video Poker.

| Simulador | Participação | Unidade |
|---|---|---|
| [Roleta Americana](../games/roleta_americana/) | Local ou mesa com relógio compartilhado | PT |
| [Keno](../games/keno/) | Individual | PT |
| [Baccarat](../games/baccarat/) | Individual | PT |
| [Caça-níqueis](../games/caca_niqueis/) | Individual | PT |
| [Roda da Fortuna](../games/roda_da_fortuna/) | Individual | PT |
| [Dragão x Tigre](../games/dragon_tiger/) | Local ou mesa com relógio compartilhado | PT |
| [Video Poker](../games/video_poker/) | Individual | Fichas da mesa |

Consulte [desbloqueio, retornos e recibos](server/cassino.md) e [sincronização por instalação](server/cassino-instalacoes.md). O [plano para apostas reais](ESTAGIOS_E_ROADMAP.md#conta-web-e-apostas-reais) é uma frente futura.

## Ideias fora do catálogo

Preservam-se as propostas de Maior Carta, Guerra, Paciência Simples, Golf, Pirâmide, FreeCell, central de paciências, Canastra independente, Sueca, Escopa, cartas autorais, construção de baralho, Kakuro, Nonogram, Hex, Mahjong, palavras em tabuleiro, propriedades, Go e estratégia com múltiplas unidades. Não há ordem de entrega definida. Regras auxiliares ou uma pasta antiga em `games/` não bastam para declarar uma modalidade disponível.
