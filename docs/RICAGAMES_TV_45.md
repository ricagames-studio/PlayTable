# RicaGames TV · verificação dos 46 jogos

[Inventário por modalidade](RICAGAMES_TV_JOGOS.md) · [Implantação e clientes](RICAGAMES_TV_PUBLICACAO.md)

## Como assistir

Abra uma partida no PlayTable atualizado e use a opção de TV da mesa. Quem recebe o link abre o navegador no computador, no celular ou numa televisão compatível. A página acompanha as jogadas sem ocupar cadeira. A imagem é uma reconstrução da mesa com os dados visíveis da partida. Não há transmissão de tela, câmera ou microfone.

| Caminho | Quantidade | Quem autoriza | Onde aparece |
|---|---:|---|---|
| Sala de internet | 28 | Cada participante a cada partida | Link e, se todos aceitarem a listagem, catálogo da TV |
| Desafio individual | 11 | Quem joga, no botão de TV da partida | Só por convite |
| Simulação do modo cassino | 7 | Quem joga, nos ajustes da mesa ou no botão do Video Poker | Só por convite |

O endereço de convite pode ser repassado por quem o recebe. A retirada da autorização encerra o acesso. Nos jogos individuais e nas simulações, sair da cena ou suspender o aplicativo encerra a sessão. O limite é de 30 minutos por convite. Uma instalação antiga continua com o comportamento da versão instalada.

## Ampliação para 46 jogos em 02/01/2027

- [x] Adicionar a [Cruzadinha Express](gameplay/cruzadinha-express.md) aos convites privados. A TV mostra o estado de cada casa, o número de palavras resolvidas, o total de palavras e os pontos. As letras, as pistas, as respostas e o histórico pessoal ficam no aparelho.
- [x] Comparar 263 posições dos 46 jogos com o serviço local e os leitores web. Verificar a montagem em Chrome, Firefox e WebKit nas dimensões de 390 × 844, 844 × 390, 1440 × 900 e 1920 × 1080.
- [x] Verificar no Godot o envio e a revogação dos 18 convites nativos, incluindo os sete simuladores. Conferir a mudança de uma casa após o pedido de dica.
- [x] Comparar 137 posições no domínio público via WSS com partidas sintéticas privadas. As 28 salas usaram dois clientes com autorização individual. Os outros 18 jogos usaram convites. Nas 46 sessões a revogação encerrou o leitor com código 4410 e invalidou a consulta do estado.
- [x] Abrir a Cruzadinha no Chrome em produção, digitar, recarregar a última posição e solicitar uma dica. Após a revogação, a grade saiu da tela e o endereço do estado respondeu HTTP 410.

Os registros de 45 jogos abaixo documentam a rodada anterior. O nome do arquivo continua o mesmo para preservar links existentes.

## Como chegam as jogadas

- [x] E04–E08. No [publicador de sala](../core/net/TVPublisher.gd), manter o formato original de Quatro em Linha. Nos 27 outros jogos da internet, ler [a vista da mesa](../core/spectator/TVNetworkView.gd) a cada 100 ms quando houver uma fonte autorizada e enviar as mudanças. Na Sinuca, incluir as posições das bolas durante a tacada.
- [x] E08. Reter peças, frotas, cartas e respostas ainda ocultas. No Poker, retirar as fichas do placar e esperar a última distribuição para revelar o que a mesa permite.
- [x] E13. Usar a [projeção individual](../core/spectator/TVSolo.gd) para os onze desafios. Não enviar soluções, anotações ou estoque de cartas fechadas.
- [x] E13. Nas [sete simulações](../core/spectator/TVSimTable.gd), transmitir a posição dos elementos da mesa, os números, símbolos ou faces já revelados e a fase. Não enviar identificação, carteira, valores, seleções ou resultado futuro.
- [x] E13. Fazer o [emissor privado](../core/spectator/TVPrivateSession.gd) enviar as mudanças com pelo menos 150 ms entre envios. A confirmação de atividade ocorre a cada 3 s. Manter a leitura do protocolo antigo de fase.
- [ ] E14–E15. Homologar em aparelhos de TV reais, validar os controles físicos e comprovar a disponibilidade do cliente atualizado em cada canal de distribuição.

Os intervalos medem o envio no aplicativo. A latência vista por quem assiste também depende da rede e da exibição no aparelho. Algumas mesas aguardam a confirmação visual de uma jogada antes de enviá-la. A sala geral de Dados do Blefe e o serviço de mesa dedicado são caminhos diferentes. A cobertura dos 28 jogos vale para a sala geral de internet. Na LAN, o piloto é de Quatro em Linha.

## Repetição local

Compile os binários de desenvolvimento das salas e da TV. No diretório do PlayTable, use Godot, Python com `websockets`, Node 22 ou posterior, Playwright e `ws` 8. Deixe os dois módulos disponíveis no `NODE_PATH` se estiverem instalados em outro diretório. Escolha um arquivo novo para as posições. A gravação recusa um caminho já existente.

```sh
cargo build --locked --manifest-path rust/rooms/Cargo.toml
cargo build --locked --manifest-path ../RicaGames/rust/tv/Cargo.toml
python3 -B tests/spectator/all_games.py --export .gut_report/mesas.json
python3 -B tests/spectator/visual_loop.py .gut_report/mesas.json
node tests/spectator/preview45.mjs .gut_report/mesas.json
node tests/spectator/tv_watch_catalog.mjs .gut_report/mesas.json chromium
```

[O teste de contrato](../tests/spectator/all_games.py) compara as chaves das amostras com o catálogo do PlayTable, usa o servidor local, confere os estados, valida os leitores e testa a retirada dos convites. [A verificação no navegador](../tests/spectator/preview45.mjs) monta as mesas com os componentes da TV, percorre as posições e confere os rótulos, o tamanho e a ausência de comandos nas mesas privadas. São amostras de posições, incluindo estados controlados e vetores do jogos-core. Para executar partidas com dois processos do PlayTable, consulte [o piloto de integração](../tests/spectator/pilot.py).

## Aceite da versão 0.17.0 em 02/01/2027

- [x] Abrir as 45 [páginas de quem assiste](../tests/spectator/tv_watch_catalog.mjs) no Chrome, no Firefox e no WebKit com o servidor local. Comparar a posição recebida por WebSocket, o conteúdo do tabuleiro e duas capturas após estabilizar a imagem. Recarregar na posição mais recente e revogar o acesso. Alternar as salas entre listadas e privadas. Manter os 17 convites fora da lista.
- [x] Repetir a montagem das 257 posições em quatro tamanhos de tela nos três motores e o envio de 109 posições nos 17 jogos por convite pelo emissor do PlayTable.
- [x] Conferir em produção 134 posições recebidas por WSS em 45 transmissões sintéticas privadas. Verificar o encerramento 4410 nas 45. As 28 salas usaram dois participantes de teste. As dez modalidades individuais e as sete de cassino usaram a versão 2 do convite.
- [x] No Chrome em produção, conferir as 45 modalidades pela página real do espectador, incluindo alteração da mesa, recarga com a posição mais recente, ausência no catálogo e retirada da mesa após encerrar. Ao final, havia zero sessões e espectadores. Nenhum convite temporário foi guardado como exemplo.
- [x] Validar a [política do PlayTable](https://games.ricasolucoes.com.br/games/playtable/privacy/#tv) no site da RicaGames em português, inglês e espanhol e conferir os endereços regionais dos metadados da App Store.

O teste de página inicia um serviço local e aceita também `webkit` ou `firefox`. O emissor usa `ws` para se comportar como o aplicativo. O navegador mantém a conexão de espectador. A sessão Opus `90043937-1e6d-4375-980d-f54df1907e0a` iniciou o teste. A revisão corrigiu a abertura nativa do convite e isolou a consulta de presença.

## Evidência local em 01/01/2027

- [x] Confirmar a igualdade dos 45 identificadores e testar 257 posições com o serviço local e o validador web. O total de estados distintos varia com as cartas e a animação das cenas.
- [x] No [emissor nativo de convites](../tests/spectator/visual_loop.gd), comparar 109 posições recebidas por WebSocket e HTTP nos 17 jogos. [O leitor de teste](../tests/spectator/visual_loop.py) conferiu que cada convite ficou fora da lista, terminou com 4410 e deixou de fornecer a mesa.
- [x] Conferir o envio, a retirada de consentimento e o limite de uma partida nas 28 modalidades de sala. Conferir os controles da TV em 154 verificações, os convites em 266 e os painéis privados em 634 verificações de simulações e 600 de jogos individuais.
- [x] Validar as 257 posições no Chrome, no WebKit e no Firefox em 390 × 844, 844 × 390, 1440 × 900 e 1920 × 1080. A varredura verifica a montagem e a atualização de cada mesa, sem substituir a homologação em aparelho.

Durante a revisão, o teste de Poker usava o projetor antes da retirada das fichas. Tanto o serviço como o navegador recusaram a amostra. O ensaio passou a usar a saída da sala e confirmar o placar anonimizado. As partidas de teste terminadas também passaram a ter concessões independentes. Nenhuma regra de privacidade ou de frequência foi relaxada.

## Sessões do Claude Opus no terminal em 01/01/2027

| Escopo | Sessão | Ponto revisto |
|---|---|---|
| Mesa das simulações | `4c1fec80-a613-42d7-ade2-46a2b6286749` | Instante de revelação e independência do saldo |
| Projeções adicionais | `3cfcbbf0-f059-4ebf-9dfa-24e93381f371` | Movimento, descarte e mãos fechadas |
| Salas | `d6a08ba4-93dc-4af0-9cfc-95f306a5b78c` | Consentimento, seleção da cena e compatibilidade |
| Convites | `e7c33bec-eed9-4a1b-bfe8-db44b1065189` | Integração com a TV, saída e intervalo entre envios |
| Distribuidor | `8f4f60f8-6366-4931-8d84-c10bb14f0d83` | Perfis permitidos, listagem e recusa de dados extras |
| Leitor privado | `fca65666-f260-4cfa-8f2a-3b48794da4f3` | Momento em que o conteúdo aparece e ausência de ações |
| Leitor de mesas | `77991e62-5d9d-40af-87a7-90e6a7beb062` | Registro dos jogos, posições e resoluções |
