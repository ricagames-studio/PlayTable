# Quem decide o resultado no PlayTable

Revisão do código local em 02/01/2027. A contagem usa as 45 entradas de
[`GameCatalog.gd`](../../core/configs/GameCatalog.gd). O atalho do cassino para
Texas Hold'em abre o mesmo jogo da seção de cartas. A revisão inclui arquivos
em desenvolvimento na pasta compartilhada e não atesta qual versão está em produção.

O critério para as disputas online é que uma cópia modificada do aplicativo
possa pedir uma jogada, mas não escolher o sorteio, mudar o saldo da mesa ou
declarar o vencedor. O servidor precisa conhecer o estado anterior, identificar
quem pediu a ação e calcular o novo estado, mesmo com as regras e o código
publicados. Essa separação segue a orientação da [OWASP sobre autorização de
transações](https://cheatsheetseries.owasp.org/cheatsheets/Transaction_Authorization_Cheat_Sheet.html).

## O que vale em cada modalidade

| Modalidade | Autoridade e limites |
|---|---|
| 28 jogos nas salas comuns da internet | O [servidor de salas](../../rust/rooms/src/authority.rs) executa o [motor do jogo](../../rust/rooms/src/matches/mod.rs). O aplicativo escolhe uma ação. A sala decide se a aceita, executa o lance e devolve a visão de cada cadeira. |
| 6 simuladores com moedas PT | O [servidor do cassino](../../rust/server/tables.rs) valida as apostas online. Os [motores](../../rust/src/engines/mod.rs) fazem os sorteios e calculam o retorno. A origem dos créditos na carteira é um assunto separado, descrito abaixo. |
| 11 jogos exclusivamente locais | O aparelho decide a partida. O servidor de salas não aceita esses IDs. Não há disputa entre aparelhos a proteger nesses modos. |
| Partida local, IA, treino e Wi-Fi direto | O aparelho calcula o jogo. Na [LAN](../../core/net/LanHub.gd) o anfitrião coordena a sala, e os participantes recebem a semente. Quem controla um aparelho pode conhecer dados ocultos. Usar sala de internet quando os participantes não confiam uns nos outros. |
| Campeonatos de Quatro em Linha e Jogo da Velha | O fluxo [reservado](../../rust/rooms/src/reserved.rs) exige bilhete. A sala assina o histórico. A apuração oficial pertence ao módulo `rust/src/championships/proof` da RicaGames, que verifica e reexecuta os lances. Esse fluxo é distinto do protocolo 4 das salas comuns. |
| TV | O aparelho publica uma representação para espectadores. A transmissão não comprova placar nem autoriza ações na sala. |

## Inventário dos 45 jogos

| Jogos | Decisão e dados protegidos |
|---|---|
| Quatro em Linha, Jogo da Velha, Damas, Xadrez, Reversi, Mancala, Nim | [Tabuleiros](../../rust/rooms/src/matches/boards.rs). Turno, destino, capturas, jogadas obrigatórias, fim e empate. O cliente pode calcular destaques de casas. |
| Ludo, Gamão, Senet | [Corridas](../../rust/rooms/src/matches/racing.rs). O comando de lançamento não contém faces. A sala sorteia, verifica as opções e aplica capturas, passes e turnos extras. |
| Batalha Naval, Memória | [Informação oculta](../../rust/rooms/src/matches/hidden.rs). O jogador pode escolher a própria frota ou pedir uma sugestão privada. A sala valida o arranjo e determina acertos e naufrágios. Na Memória revela só a carta virada, apura pares e define o vencedor. |
| Dominó, UnoLike | [Peças e cartas](../../rust/rooms/src/matches/cards.rs). Embaralhamento, compras, encaixes, sentido e efeitos. O participante recebe a própria mão e as contagens dos rivais até a revelação permitida. |
| Blackjack, Texas Hold'em | [Blackjack](../../rust/rooms/src/matches/cards/blackjack.rs) mantém coberta a primeira carta da banca. [Hold'em](../../rust/rooms/src/matches/cards/holdem.rs) valida apostas e aumentos, calcula os potes e não mostra a mão descartada aos adversários. São fichas de partida. |
| Sinuca | [Mesa e Copa](../../rust/rooms/src/matches/pool.rs). O servidor sorteia a chave, confere mesa, lado, vez e parâmetros da tacada, simula a física e apura falta, vitória e avanço na chave. |
| Truco Paulista, Truco Mineiro, Fodinha, Sete e Meio | [Cartas](../../rust/src/social/tricks.rs). O motor distribui as mãos e resolve lances, pedidos, vazas e pontos. A visibilidade segue a regra de cada modalidade, inclusive as mãos especiais de Truco. |
| Buraco, Cacheta, Pife | [Combinações](../../rust/src/social/rummy.rs). A sala confere posse, duplicidade, compra, descarte, combinações e batida. A seleção do jogador é privada. |
| Dados de Blefe | [Dados](../../rust/src/social/bluff.rs). Cada pessoa vê seu copo até a conferência. Também há [mesa compartilhada](../../rust/server/bluff.rs) com prazos e versão de jogada no servidor do cassino. |
| Batalha de Dados, Purrinha | [Escolhas simultâneas](../../rust/src/social/party.rs). O motor oculta escolhas até a revelação. Uma cadeira não pode substituir a escolha confirmada nem reutilizar na rodada seguinte uma mensagem da anterior. |
| STOP | [Palavras e votos](../../rust/src/social/party/stop.rs). A sala sorteia a letra, fecha a escrita, confere a inicial, compara palavras, apura votos, calcula pontos e determina o resultado das três rodadas. |
| Roleta Americana, Dragão x Tigre | O relógio da mesa fecha as apostas. O servidor registra o sorteio antes da liquidação e reutiliza o mesmo resultado após uma interrupção. |
| Keno, Baccarat, Caça-níqueis, Roda da Fortuna | A [carteira do servidor](../../rust/src/economy.rs) confere revisão, aposta, escolhas e versões das regras. Uma repetição idêntica devolve o mesmo recibo. |
| Resta Um, Campo Minado, Sudoku, Caça-Palavras, Palavras Cruzadas, Hanoi, Caminho Numérico, Paciência, Paciência Spider, Onde Está o Ás, Video Poker | Locais. Geração, embaralhamento, solução, tempo e resultado ficam no dispositivo. Video Poker usa fichas da própria mesa. Biblioteca Rust carregada no aplicativo também é código local. |

## Regras das salas de internet

No [protocolo 4](salas.md) a conexão define o jogador. A sequência do aparelho
elimina reenvios. O número da partida separa revanches e a revisão pública
separa lances. Duas escolhas da mesma etapa podem chegar com a mesma revisão.
O servidor fecha essa janela quando muda a rodada da Purrinha ou da Batalha de
Dados, ou quando muda a etapa do STOP. A Copa de Sinuca controla também o
número da tacada em cada mesa. A retomada filtra o histórico pelo destinatário.

Aplicativo e serviço de salas precisam ser publicados de forma coordenada.
Clientes com o protocolo anterior recebem `version` nas salas comuns. Uma
falha de versão deve interromper a entrada na sala. Redirecionar a partida
para Wi-Fi direto mudaria as garantias de privacidade e de apuração.

No STOP, a apresentação e o envio têm 3 segundos de tolerância além dos 45
segundos de escrita. O limite de 48 segundos começa no servidor. Folha ausente
fica em branco. Cada categoria tem até 30 segundos. A revisão termina antes se
todos confirmarem. Um voto só conta depois da confirmação e a cédula permanece
privada. A rejeição precisa de maioria absoluta de quem estava na categoria
quando ela abriu, com no mínimo dois votos. Empate e abstenção preservam a
validação da inicial. Com duas pessoas, ambas precisam rejeitar. O servidor
calcula 10 pontos para resposta exclusiva e 5 para repetida, ignorando caixa,
espaços e acentos. Resposta inválida vale zero. A classificação semântica
depende dos participantes. A votação não protege contra conluio.

## Gamificação e créditos

O [progresso oficial](progresso.md) usa o resultado assinado da sala, um evento por partida em cada carteira e placares derivados desses eventos. O serviço rejeita relatórios locais, inclusive quando assinados pelo dispositivo. A proteção abrange XP, missões, conquistas, moedas, liga e classificações. As rotas legadas de placar da RicaGames precisam ser publicadas com o bloqueio dos envios diretos do PlayTable. O histórico dessas rotas não alimenta o índice oficial.

## Como conferir localmente

```sh
cargo test --manifest-path rust/rooms/Cargo.toml --locked
cargo test --manifest-path rust/Cargo.toml --locked --no-default-features --features server
python3 tests/run_rooms_network.py stop purrinha batalha_dados poker --door server --people 3 --rounds 1 --batch
```

O [teste de catálogo](../../rust/rooms/src/matches/tests.rs) abre cada jogo
de rede em todos os tamanhos aceitos. Os [testes de sala](../../rust/rooms/src/authority_tests.rs)
exercitam os comandos, prazos, estados privados e reenvios. A suíte do cassino
inclui validação de recibos e recuperação de sorteios. A integração Godot usa
servidor local e perfis temporários quando executada como acima. Ela compara
o placar do STOP e da Batalha de Dados, os palitos restantes na Purrinha e
o estado final da mesa de Poker entre os três clientes. Acrescente `--cut 2`
para interromper a conexão de um deles depois de duas jogadas.

### Falhas de rede e reinício nos 28 jogos

```sh
python3 tests/run_rooms_resilience.py --all --jobs 3
python3 tests/run_rooms_resilience.py jogo_da_velha --after 4 --outage 65 --menu
```

Cada partida usa dois processos Godot com perfis temporários e um servidor Rust
local. Uma ponte na conexão do segundo jogador acrescenta 220 ms por sentido
na abertura e nas primeiras mensagens. Ela descarta um a cada quatro datagramas
e retransmite em ordem após 250 ms. É uma simulação de perda com retransmissão
entre as duas pontas TCP, restrita ao teste.

Os pilotos param de enviar jogadas enquanto a ponte corta o segundo cliente
por 30 s. O relógio do servidor continua. Após confirmar a reconexão, o teste
encerra o segundo processo Godot, abre outro com o mesmo perfil e verifica
sala, jogo, cadeira e revisão. Em seguida encerra o servidor por SIGTERM,
abre outro na mesma porta e exige que ambos reconectem. Os pilotos voltam
a jogar até o veredito. O teste compara a revisão, o resumo da mesa e os
resultados individuais. Consulte [recuperação e limites](salas.md#quedas).

O segundo comando interrompe o Jogo da Velha na quarta jogada durante 65 s.
Também abre um processo Godot sem piloto pelo menu inicial. O primeiro jogador
precisa observar a volta da cadeira antes que o teste feche o aplicativo de
novo e retome a partida com o piloto. No Blackjack a interrupção ocorre após
a distribuição, antes da primeira escolha. Mãos encerradas na distribuição
não contam como teste de reconexão.

#### Resultado local de 02/01/2027

Os 28 jogos terminaram com revisão e mesa iguais nos dois clientes e com
vereditos compatíveis. O resultado reúne 20 partidas do lote principal e
oito repetidas depois das correções. O teste adicional de 65 s terminou na
revisão 9 do Jogo da Velha, com 18 tentativas bloqueadas durante a queda.
Foram usados Godot 4.7.2 sem interface gráfica e o servidor Rust em macOS.
O ensaio não mede a rede móvel, o proxy de produção ou a perda da máquina.

A revisão conta mudanças públicas da rodada. A primeira coluna numérica
mostra a revisão do segundo aparelho na pausa e a revisão final comum.
As duas últimas contam os descartes simulados na ponte e as tentativas de
reconexão que ela recusou nos 30 segundos de interrupção.

| Jogo | Revisão | Descartes | Tentativas recusadas |
|---|---:|---:|---:|
| Stop | 1 → 32 | 1 | 10 |
| Memória | 1 → 48 | 1 | 10 |
| Sinuca | 1 → 16 | 2 | 10 |
| Dominó | 1 → 43 | 1 | 10 |
| Batalha Naval | 1 → 187 | 2 | 10 |
| Quatro em Linha | 1 → 18 | 1 | 10 |
| Jogo da Velha | 1 → 7 | 2 | 10 |
| Xadrez | 1 → 179 | 3 | 10 |
| Damas | 1 → 57 | 1 | 10 |
| Reversi | 1 → 60 | 1 | 10 |
| Mancala | 1 → 53 | 1 | 10 |
| Nim | 1 → 5 | 1 | 10 |
| Ludo | 1 → 271 | 1 | 10 |
| Gamão | 1 → 128 | 1 | 10 |
| Senet | 1 → 283 | 1 | 10 |
| Dados de Blefe | 1 → 32 | 1 | 10 |
| Batalha de Dados | 1 → 17 | 1 | 10 |
| Purrinha | 1 → 49 | 1 | 10 |
| Truco Paulista | 1 → 45 | 2 | 10 |
| Truco Mineiro | 1 → 17 | 2 | 10 |
| Fodinha | 1 → 92 | 2 | 10 |
| Buraco | 1 → 76 | 2 | 10 |
| Cacheta | 1 → 95 | 2 | 10 |
| Pife | 1 → 40 | 1 | 10 |
| UnoLike | 1 → 46 | 1 | 10 |
| Texas Hold'em | 1 → 22 | 1 | 10 |
| Blackjack | 0 → 2 | 1 | 9 |
| Sete e Meio | 1 → 32 | 1 | 10 |

### Queda e reconexão nos outros 24 jogos

Na verificação local de 02/01/2027, os cinco lotes abaixo completaram
48 rodadas, com uma reconexão confirmada em cada um dos 24 jogos. Os
clientes concordaram sobre a revisão e o resumo final de cada rodada.
As execuções adicionais variaram o número de participantes. A simulação
cobre a perda do WebSocket com o aplicativo aberto. Não cobre reinício do
processo, troca de rede em aparelho físico nem a infraestrutura de produção.

Cada cliente Godot roda em um processo com perfil temporário. Os comandos
abaixo usam o servidor Rust local pela mesma conexão WebSocket das salas
de internet. O lugar 2 fecha o socket sem enviar uma despedida. O teste
exige que esse cliente detecte a queda e volte à mesma sala e cadeira antes
de concluir a rodada. Cada jogo do lote precisa cumprir essa sequência.
A revanche ocorre na mesma sala. O corte é feito uma vez por jogo.

| Jogos | Clientes testados |
|---|---|
| Jogo da Velha, Quatro em Linha, Nim, Mancala, Reversi, Damas, Batalha Naval, Senet, Gamão e Xadrez | 2 |
| Blackjack, Dominó, UnoLike, Memória, Truco Paulista e Truco Mineiro | 3 e 4 |
| Dados de Blefe, Sete e Meio, Fodinha, Buraco, Cacheta e Pife | 3 e 4 |
| Sinuca e Ludo | 2, 3 e 4 |

```sh
python3 -B -m unittest discover -s tests/python -p test_rooms_network.py
python3 tests/run_rooms_network.py jogo_da_velha quatro_em_linha nim mancala reversi damas --door server --batch --people 2 --rounds 2 --cut 2 --seed 23
python3 tests/run_rooms_network.py batalha_naval senet gamao xadrez --door server --batch --people 2 --rounds 2 --cut 3 --seed 23 --limit 340
python3 tests/run_rooms_network.py blackjack domino unolike memoria truco_paulista truco_mineiro --door server --batch --people 4 --rounds 2 --cut 1 --seed 23
python3 tests/run_rooms_network.py dados_blefe sete_e_meio fodinha buraco cacheta pife --door server --batch --people 3 --rounds 2 --cut 2 --seed 23 --limit 330
python3 tests/run_rooms_network.py sinuca ludo --door server --batch --people 4 --rounds 2 --cut 1 --seed 17 --limit 360
```

O [verificador](../../tests/run_rooms_network.py) compara a revisão final
e o resumo público que cada piloto produz. Também confere se o conjunto
dos vereditos individuais é possível. No Truco e no Buraco os parceiros
precisam concordar. No Blackjack cada resultado deve coincidir com o da
cadeira contra a banca. No Ludo a cor que completou os quatro peões pode
pertencer à máquina. As mãos e escolhas privadas continuam separadas.

A opção `--seed` orienta os pilotos. Os sorteios da sala continuam aleatórios.
Uma mão de Blackjack pode terminar sem nenhuma decisão do lugar 2. Se
isso acontecer em todas as mãos, a execução acusa falta do corte. Rode
novas mãos para comprovar a reconexão. Use `--verbose` para conferir os
eventos e os diagnósticos do Godot.
