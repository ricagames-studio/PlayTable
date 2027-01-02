# Salas online (protocolo 4)

De 2 a 8 aparelhos na mesma mesa, no Wi-Fi ou pela internet. As modalidades compartilham a conexão e têm regras de confiança diferentes.

| | Onde roda | Código |
|---|---|---|
| Rede local | no aparelho de quem abriu a sala | `core/net/LanHub.gd` |
| Internet | servidor em Rust, partidas em memória e recibos em fila privada | `rust/rooms` |

`core/net/RoomLink.gd` cuida do transporte e `core/net/NetworkManager.gd` entrega os eventos em ordem. Na internet a sala Rust identifica a cadeira pela conexão, sorteia, valida, executa as regras e determina o resultado. Os clientes enviam escolhas e animam a resposta. Um aplicativo modificado pode falsificar a tela local, mas não define a mesa dos outros.

A LAN funciona sem internet e exige confiança nos aparelhos. Nela o anfitrião coordena as máquinas e os jogadores compartilham sementes. Nenhuma dessas partidas aposta moedas. O cassino com saldo virtual usa o servidor próprio descrito em [Cassino](cassino.md).

## Regras dos 28 jogos

O registro em `rust/rooms/src/matches/mod.rs` liga cada jogo à sua lotação e ao motor que processa as escolhas. A sala compartilha o controle de acesso, o histórico de reconexão e a distribuição das respostas em `rust/rooms/src/authority.rs`.

| Módulo em `matches/` | Jogos | O que o servidor decide |
|---|---|---|
| `boards.rs` | Jogo da Velha, Quatro em Linha, Damas, Xadrez, Reversi, Mancala e Nim | Lances válidos, capturas, trocas de vez e desfecho |
| `racing.rs` | Ludo, Senet e Gamão | Lançamentos, movimentos e chegada |
| `hidden.rs` | Batalha Naval e Memória | Frotas, disposição das peças e informações reveladas |
| `cards.rs` e `cards/` | Dominó, Unolike, Blackjack e Pôquer | Distribuição, compras, apostas da partida e comparação de mãos |
| `pool.rs` | Sinuca | Física de cada tacada, faltas e avanço na chave com o motor de `rust/src/pool` |
| Adaptadores de `rust/src/social` | Stop, Purrinha, Batalha de Dados, Dados de Blefe, Truco Paulista e Mineiro, Fodinha, Buraco, Cacheta, Pife e Sete e Meio | Sorteios, escolhas simultâneas, prazos de Stop e pontuação |

Uma posição pública pode ser serializada uma vez para toda a mesa. Com informação oculta, cada cadeira recebe sua própria visão, inclusive ao voltar de uma queda. A Sinuca envia as mesas alteradas e as recém-criadas.

## Endereços

| Chamada | Para quê |
|---|---|
| `GET /api/v2/rooms?v=4` | salas públicas com vaga de todos os jogos, as mais novas primeiro, até 200; `&game=<id>` traz só as de um. Sem `v`, a lista antiga fica vazia. `{"rooms":[{"code","game","host","players","cap"}]}` |
| `GET /api/v2/rooms/play` (WebSocket) | abrir, encontrar, jogar e voltar |
| `GET /health` | contagens, só para a máquina do servidor |

A sala comum exige o protocolo 4. Com [progresso oficial](progresso.md), inclua o passe `profile` em `create`, `join` e `quick`. A sala confirma `ranked: true`. Um cliente antigo recebe `version`. Atualize o servidor e os aplicativos de forma coordenada. Os bilhetes assinados de campeonato têm versão própria e não habilitam salas comuns antigas.

## Conversa

A primeira mensagem é texto, em até 10 s:

```json
{"op":"create","v":4,"game":"ludo","name":"Ana","seats":4,"min":2,"public":false}
{"op":"quick","v":4,"game":"ludo","name":"Ana","seats":4,"min":2}
{"op":"join","v":4,"code":"K7PQM","name":"Bia"}
{"op":"resume","v":4,"code":"K7PQM","token":"…","seen":41}
```

A sala responde com a visão de quem entrou e a repete a cada mudança antes do começo:

```json
{"op":"room","code":"K7PQM","game":"ludo","cap":4,"min":2,"public":false,"started":false,"authority":true,
 "seat":2,"token":"…","got":0,"host":1,"wait":null,"players":[{"name":"Ana","on":true,"gone":false}]}
```

* A partida começa quando a mesa enche ou quando o anfitrião manda `{"op":"start"}` com o mínimo presente. `started` vira `true` e `state` traz a posição inicial visível para aquela cadeira. A semente não sai do servidor.
* Na partida rápida a mesa espera 20 s por mais gente depois do mínimo e começa sozinha. `wait` traz os segundos que faltam.
* `{"op":"seat","seat":3,"on":false}` avisa que alguém caiu ou voltou.
* `{"op":"leave"}` devolve o lugar na hora.

Depois do começo, o quadro binário leva um cabeçalho de cinco bytes e JSON em UTF-8. O cliente envia `[255, n: u32 LE]` e a sala devolve `[0, seq: u32 LE]`. O corpo do comando tem até 2.048 bytes. No Ludo, o primeiro lançamento pode começar com o seguinte pedido.

```json
{"r":1,"s":0,"p":{"t":"roll"}}
```

* `r` identifica a rodada e `s` a revisão pública. O servidor escolhe o valor do dado. `play` informa `from`, a ação pública `p`, a revisão nova e `state`. Quem pediu o lance também espera esse retorno.
* `private` chega apenas ao autor, por exemplo ao pedir uma sugestão de frota. `denied` libera o próximo toque sem alterar a partida. O log de reconexão aplica a mesma máscara de destinatários.
* `left` anuncia a saída e `departed` atualiza a posição após a saída. Quando as regras permitem, a sala assume a cadeira.
* Depois do veredito, `{"restart":true}` em `p` pede uma revanche. O evento `round` traz outra distribuição, reinicia a revisão e remove os aceites da TV.

## Quedas

O lugar fica guardado por 90 s na partida. Antes do começo são 5 min em sala por código e 20 s em sala pública. Com o aplicativo aberto, quem volta diz o último `seq` que recebeu. A sala devolve o que faltou e, em `got`, o último `n` que recebeu dele. O aparelho reenvia só as intenções ainda pendentes.

Ao abrir de novo o aplicativo, a sala comum já iniciada usa `{"op":"reopen","v":4,"code":"ABCDE","token":"…"}`. O aparelho guarda em `user://room-return.json` o endereço da API, o jogo, o código e a credencial da cadeira. Só tenta a mesma API. A saída voluntária e o veredito apagam a credencial. Uma intenção que nunca chegou ao servidor precisa ser feita de novo após fechar o processo.

O servidor recupera a cadeira pelo token, confere o prazo e informa a rodada `r`. No Stop e nos jogos sociais manda a visão privada atual com a revisão `s`. Nos demais manda a visão inicial da rodada e os eventos destinados à cadeira. O cliente espera receber até `through`, começando em `seen`, e aplicar a fila antes de jogar. Uma conexão anterior da mesma cadeira perde a vez de enviar comandos.

O histórico guarda até 2048 mensagens ou 256 KiB. Uma queda que passe disso encerra o lugar com `desync`.

Fechamento com código **1008** é definitivo e traz o motivo: `room_not_found`, `room_full`, `room_started`, `version`, `bad_request`, `rate`, `busy`, `desync`, `idle`, `host_left`. Qualquer outro fechamento é queda, e se volta com `resume`.

## Limites

Quadro de até 16 KiB. Por conexão, 30 mensagens por segundo com folga de 120. Por endereço, 256 conexões e 240 entradas por minuto. Sala sem começar vive 20 min; partida sem nenhuma jogada, 45 min.

## Mesa reservada

Partida de campeonato entre duas contas. O RicaGames decide quem joga, em que mesa e em que lugar, e assina um bilhete para cada lugar. O servidor de salas valida o bilhete e registra os lances dos duelos oficiais de Jogo da Velha e Quatro em Linha. O RicaGames recebe a prova assinada para apurar o resultado. O código fica em `rust/rooms/src/reserved.rs`.

Liga com a variável `CHAMPIONSHIPS_SECRET`, com o mesmo valor nos dois serviços (no servidor de salas, em `/etc/playtable-rooms.env`). Sem ela, `seat` é recusado com `bad_request` e nada mais muda. O valor não aparece em log nem em `Debug`. `ROOMS_MAX_TABLES` (padrão 1024) é o teto de mesas reservadas vivas.

### Bilhete

`base64url(JSON) + "." + base64url(HMAC-SHA256(segredo, "champ-ticket.v1." + corpo))`, sem preenchimento, com até 1024 caracteres. O JSON:

```json
{"k":"seat","v":3,"table":"<partida>-<tentativa>","game":"quatro_em_linha","seat":1,"reg":"<inscrição>",
 "names":["Lobo 1234","Raposa 5678"],"opens":1899998400,"deadline":1899999600,"exp":1900000000}
```

* `v` é a versão do aplicativo que a divisão exige. `table` e `reg` têm de 1 a 64 caracteres entre letras, algarismos, `-` e `_`. `seat` é 1 ou 2. `names` são os apelidos dos lugares 1 e 2.
* `opens`, `deadline` e `exp` são hora Unix em segundos. `deadline` é o prazo para a primeira entrada de cada lugar; `opens` só é repetido no registro.
* O bilhete não traz a conta: `reg` é a inscrição.

### Entrada

```json
{"op":"seat","v":3,"ticket":"<corpo>.<selo>","seen":0}
```

`seen` é o último `seq` que o aparelho já tem desta mesa; zero, ou ausente, quando não tem nada. `name` não existe aqui. A assinatura é conferida antes de qualquer outra coisa do bilhete. As recusas:

| Fechamento 1008 | Quando |
|---|---|
| `bad_request` | serviço sem `CHAMPIONSHIPS_SECRET` |
| `ticket` | assinatura errada, bilhete vencido (`exp` menor ou igual à hora do servidor), fora do formato, de outro jogo para a mesma mesa, ou de outra inscrição num lugar que já tem dono |
| `version` | `v` da apresentação diferente do `v` do bilhete, ou diferente da versão da mesa |
| `closed` | a mesa teve partida neste processo e o registro dela já saiu da memória |
| `busy` | teto de mesas reservadas ou de salas |
| `late` | primeira entrada do lugar com a hora da mesa depois de `deadline`. No próprio segundo do prazo ainda entra. Quem já entrou volta depois do prazo |
| `desync` | `seen` maior do que o último `seq` da mesa. O aparelho tem estado de outra vida da mesa (o serviço reiniciou): descarta e entra de novo com `seen` em 0 |

O primeiro bilhete válido de uma `table` abre a sala, e o outro a encontra pelo nome da mesa. Por isso não há rota de criação, e depois de um reinício os mesmos bilhetes abrem a mesa de novo, vazia.

### Lugares e começo

* A sala nasce com os dois lugares. `players` tem sempre duas entradas, com os nomes do bilhete; quem ainda não entrou aparece com `"on": false, "gone": false`. O lugar é o do bilhete, não a ordem de chegada. `host` é sempre 1, mesmo depois de o lugar 1 abandonar. A visão traz `"reserved": true`.
* Antes do começo, queda ou `leave` só desliga o lugar (`on: false`): ninguém é removido nem muda de número e a sala não fecha. `{"op":"start"}` é ignorado.
* A partida começa sozinha quando os dois lugares têm conexão ao mesmo tempo, e só começa uma vez: mesa que teve partida nunca recomeça neste processo.
* Depois do começo, `leave` é abandono, definitivo. Queda segue a regra de toda sala: 90 s para voltar, depois abandono.
* Ninguém mais entra. `join` com o código e partida rápida respondem como se a sala não existisse (`room_not_found`), a lista não a mostra e não existe bilhete para um terceiro lugar.
* `code` e `token` continuam na visão e servem só para a volta de queda.

### Volta ao lugar

**Por `resume`, com `code` e `token`.** É a volta normal de uma queda e funciona como em toda sala: a visão, com `got`, e o que a sala entregou àquele lugar depois de `seen`. A diferença é que a conexão anterior, se ainda existir, recebe o fechamento 1008 `replaced` em vez de só cair.

**Por bilhete.** Segundo toque, outro aparelho ou aplicativo reaberto sem memória.

* Cada entrada por bilhete troca o `token` do lugar. O anterior deixa de valer: `resume` com ele responde `room_not_found`.
* A conexão anterior recebe o fechamento 1008 `replaced`, definitivo.
* A sala manda a visão e, se a partida já começou, todos os quadros da prova com `seq` maior que `seen`, inclusive os que o próprio lugar enviou (com `de` igual ao lugar dele). Com `seen` em 0 o aparelho recebe a partida inteira e reconstrói a posição.
* `got` na visão é o último `n` que a sala aceitou do lugar e não é zerado. O aparelho que chega continua a contagem a partir dele: um quadro com `n` menor ou igual a `got` é tomado por reenvio e ignorado em silêncio.

### Mesa encerrada

A mesa está encerrada quando um lugar abandonou. A partir daí:

* quem continua conectado segue na sala, e pode pedir o registro;
* `seat` com bilhete válido da mesa, de qualquer dos dois lugares, não senta ninguém: a conexão recebe o texto `{"op":"record","record":"..."}` com o registro daquele instante e, 500 ms depois, o fechamento 1008 `closed`. A conexão que já estava na mesa não é substituída. A pausa existe porque o cliente do Godot descarta o que ainda não leu quando o fechamento chega.

### Guarda e teto

* A sala reservada não fecha quando os dois saem, nem pelo prazo de 20 min das salas sem começar, nem pelos 45 min sem jogada. Ela fica, com a prova, até 20 min depois do maior entre o `exp` e o `deadline` dos bilhetes apresentados. Esse relógio não corre enquanto houver alguém conectado ou dentro do prazo de queda: conta a partir do último instante com alguém na mesa. `exp` ou `deadline` mais de 24 h à frente contam como 24 h.
* Vencida a guarda, a sala some. Se não houve partida, um bilhete novo abre a mesa outra vez (com o prazo antigo ele é `late`). Se houve, o nome da mesa fica marcado e todo `seat` dela recebe `closed`, sem registro. O processo lembra os últimos 16 384 nomes.
* Cada mesa reservada viva, inclusive a encerrada que só guarda a prova, ocupa uma vaga de `ROOMS_MAX_TABLES` e uma de `ROOMS_MAX_ROOMS`. No teto, a mesa nova é recusada com `busy`; a sala comum não disputa o primeiro. No pior caso uma mesa segura perto de 60 KiB.
* Em `/health`, que não mudou de formato, a mesa reservada conta em `rooms` enquanto existe e em `playing` só entre o começo e o primeiro abandono.

### Tetos da prova

A prova é um log próprio da sala reservada, separado do histórico de volta de queda, e nunca descarta nada. Por isso cada lugar tem teto:

| Teto, por lugar | Valor |
|---|---|
| carga de um quadro | 256 bytes |
| quadros aceitos | 128 |
| soma das cargas | 13 KiB |

A jogada dos jogos oficiais tem 92 bytes e uma partida inteira de Quatro em Linha usa 21 quadros de cada lugar. O terceiro teto não está no contrato: sem ele, 256 quadros de 256 bytes passariam do tamanho máximo do registro.

O quadro que passa de um teto não é numerado, não entra na prova e não é entregue. A sala grava o evento `flood` (uma vez por lugar) e fecha a conexão de quem mandou com 1008 `flood`. O lugar continua dele: pode voltar dentro dos 90 s, e `got` não conta o quadro recusado.

Entram na prova os quadros que a sala entregou ao adversário, ou guardou para ele enquanto estava caído. Ficam de fora os avisos da própria sala e o quadro que só voltou a quem mandou (`para` igual ao próprio lugar, ou `255` depois de o adversário abandonar).

### Registro

```json
{"op":"record"}
{"op":"record","record":"<corpo>.<selo>"}
```

O selo é `HMAC-SHA256(segredo, "champ-record.v1." + corpo)`, e o corpo é `base64url` deste JSON, com os campos nesta ordem e nenhum a mais:

```json
{"k":"record","v":3,"table":"<partida>-<tentativa>","game":"quatro_em_linha","boot":"<32 hex>","boot_at":1899990000,
 "opens":1899998400,"deadline":1899999600,
 "seats":[{"seat":1,"reg":"<inscrição>","joined_at":1899999000,"on":true},{"seat":2,"reg":null,"joined_at":null,"on":false}],
 "opened":1899999000,"started":null,"issued":1899999100,
 "frames":[[1,1,1899999010,"<carga>"],[2,2,1899999020,"<carga>"]],
 "events":[["left",2,1899999030],["back",2,1899999040],["gone",2,1899999050],["flood",1,1899999060]]}
```

* `v` é a versão da mesa, a do bilhete. `boot` é sorteado quando o serviço sobe e `boot_at` é a hora em que ele subiu: registro com `boot_at` depois de `opens` não prova ausência, porque a mesa pode ter renascido vazia.
* `opens` e `deadline` são os do bilhete mais recente apresentado à mesa, que é o de maior `exp`.
* `seats[].reg` é a inscrição do bilhete que ocupou o lugar e `joined_at` a hora da primeira entrada; os dois ficam `null` enquanto o lugar nunca entrou. `on` diz se o lugar tem conexão no instante de `issued`.
* `started` é a hora em que os dois estiveram conectados ao mesmo tempo pela primeira vez; `null` antes disso. Sem `started` não há quadro nem `gone`.
* `frames` traz `[seq, lugar, hora, carga]` na ordem oficial; a carga é a do quadro, sem o cabeçalho, em `base64url` sem preenchimento. `seq` cresce sempre, com saltos onde a sala numerou algo que não é prova.
* `events`: `left` é queda, ou saída antes do começo; `back` é a volta; `gone` é o abandono; `flood` é o quadro acima do teto. Troca de conexão com o lugar ocupado não gera evento. Cabem 64: `gone` e `flood` entram sempre, `left` e `back` param de entrar em 60.
* As horas saem do relógio da mesa, que parte da hora Unix do instante em que ela abriu e pode ficar até um segundo atrás do relógio do sistema.
* O registro tem no máximo 64 KiB; com os tetos acima o pior caso fica abaixo de 59 KiB.

Quando o registro sai:

* **A pedido**, com `{"op":"record"}`, só para quem pediu e só em sala com `reserved` (em sala comum é um controle desconhecido e fecha com `bad_request`). Um a cada 2 s por lugar; pedido antes disso é ignorado, sem resposta e sem derrubar a conexão. Vale antes do começo (prova de quem estava presente), durante a partida e depois do abandono do adversário.
* **Sem pedido, quando um lugar abandona**: cada lugar conectado recebe o registro logo depois do aviso `left`.
* **Sem pedido, quando o serviço vai parar**: cada lugar conectado recebe o registro e, 500 ms depois, o fechamento 1012. Depois do reinício a prova não existe mais.
* **Em resposta a `seat` numa mesa encerrada**, como descrito acima.

A sala só assina esse formato, montado por ela. Do cliente entram apenas as cargas das jogadas, sempre codificadas dentro de `frames`.

### O que não muda

O campeonato usa `seat` e `record`. A rede local e as salas comuns não recebem bilhetes nem emitem provas de campeonato.

## Pôr um jogo em rede

1. No catálogo, `.networked(mínimo, máximo, máquina)`. O terceiro valor diz se a máquina assume a cadeira de quem sai; sem isso a saída encerra a partida.
2. Em `_start_new_game()`, leia `net_active()`. Quem abriu a sala é o lugar 1. A cena já nasce em rede, e a revanche chama este método de novo em todos os aparelhos.
3. Registre o identificador e a lotação em `rust/rooms/src/matches/mod.rs`. Implemente `Game` na família de regras correspondente ou adapte o motor compartilhado. A dependência do servidor desativa a extensão Godot.
4. Valide a cadeira e a fase antes de alterar o estado. Sorteie em Rust. Projete apenas a própria mão e dados públicos em `view`. A opção `public_position` exige visões idênticas para todas as cadeiras durante o jogo.
5. Envie a intenção com `net_send`. Quando `net_server()` for verdadeiro, espere a resposta e use `NetworkManager.server_view`. Reserve a semente compartilhada e a máquina local para LAN. O módulo `authority.rs` cuida das rodadas, revisões, recusas e distribuição das respostas.
6. Se a jogada anima antes de a mesa aceitar a próxima, sobrescreva `net_busy()` para devolver `true` nesse tempo. As jogadas que chegarem esperam na fila.
7. Várias pessoas agindo ao mesmo tempo: `NetworkManager.send_ordered()`, e só aplique quando a ação voltar.
8. Diga em `net_waiting_me()` quando a mesa espera a pessoa daqui: quem passa 3 minutos parado sai. Em mesa de duas pessoas use `net_side()`, que alterna quem abre, e não o lugar.
9. Em rede não há desfazer, dica, troca de modo nem ajuste de dificuldade no meio da partida. O resultado usa `{"mode": "online"}`.
10. Escreva `tests/net/<jogo>.gd` e rode `python3 tests/run_rooms_network.py <jogo>`, também com `--cut 2` e, se a máquina assume cadeiras, `--people 3 --quit 2`.

O exemplo de duas pessoas é `games/damas/CheckersGame.gd`.

## Servidor

```sh
cargo test --manifest-path rust/rooms/Cargo.toml --locked
cargo run --manifest-path rust/rooms/Cargo.toml
```

| Variável | Padrão | |
|---|---|---|
| `ROOMS_HOST`, `ROOMS_PORT` | `127.0.0.1`, `8092` | |
| `ROOMS_WORKERS` | `1` | mais de uma thread só em máquina com CPU sobrando |
| `ROOMS_TRUST_PROXY` | `0` | `1` atrás do Nginx, que preenche `X-Real-IP` |
| `ROOMS_MAX_ROOMS`, `ROOMS_MAX_LINKS` | `10000`, `20000` | |
| `ROOMS_LINKS_PER_IP`, `ROOMS_HELLOS_PER_MINUTE` | `256`, `240` | |
| `ROOMS_RESTART_DIR` | desligado sem configuração | diretório exclusivo da instância, modo 0700, já criado pela unidade systemd do projeto |

Com `ROOMS_RESTART_DIR`, SIGTERM ou Ctrl+C entrega as rodadas das salas comuns ao processo seguinte. O serviço grava `rooms-v4.handoff` com modo 0600, por troca atômica. O arquivo inclui credenciais, comandos, sorteios já consumidos, prazos e o histórico filtrado por lugar. O sucessor reconstrói a partida, confere a visão de cada cadeira, desconta o tempo de parada e remove o arquivo. Esse material é privado do servidor e não deve ser publicado.

Salas de espera e campeonatos ficam fora da entrega. A sala também é descartada se a reprodução divergir, se o registro da rodada superar 8192 ações ou 512 KiB de orçamento, se o modo de progresso mudar ou se a parada durar 90 s. Sem o diretório, com encerramento forçado do servidor ou perda da máquina, a partida em memória se perde. Consulte a [unidade de serviço](../../deploy/rooms/README.md).

### Medida

O exemplo usa partidas de Memória em loopback. Mede a entrega da resposta ao último jogador. A segunda medição abre cem mesas por jogo na lotação máxima e inclui a serialização das visões. Use uma máquina sem carga concorrente para comparar tempos.

```sh
cargo run --manifest-path rust/rooms/Cargo.toml --release --example load -- 20 4 6 3
cargo test --manifest-path rust/rooms/Cargo.toml --release --lib profile_catalog -- --ignored --nocapture
python3 tests/run_rooms_network.py --door server --batch --people 2 --rounds 1 --all
```
