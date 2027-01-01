# RicaGames TV · execução e revisão do código

[Checklists](RICAGAMES_TV.md) · [Piloto](RICAGAMES_TV_PILOTO.md) · [Cobertura por jogo](RICAGAMES_TV_JOGOS.md) · [Revisão anterior do plano](RICAGAMES_TV_REVISOES.md)

> Os resultados abaixo registram a revisão inicial do piloto. Para reproduzir a parte do PlayTable, consulte os [testes de projeção e replay](../tests/spectator/) e os [testes de consentimento das salas](../rust/rooms/tests/tv.rs). Os testes de ponta a ponta também exigem o serviço de TV do RicaGames.

## Decisão de liberação na primeira revisão

> A [publicação de 30/12/2026](RICAGAMES_TV_PUBLICACAO.md) substitui a decisão inicial para a TV web e as salas. O relatório abaixo preserva os resultados da etapa local.

**Teste local autorizado por partida. Manter a distribuição externa desligada.** Os resultados abaixo são da cópia de trabalho desta execução. Não houve atualização de banco, implantação, promoção para loja ou publicação. O serviço de TV só escuta em loopback. A oferta de internet nas salas depende de configuração explícita e da lista de jogos permitidos.

| Quero testar | Caminho disponível |
|---|---|
| Assistir no computador, telefone ou navegador da TV | Abrir Assistir no menu do PlayTable ou `/tv/` no host de teste. Usar a lista pública ou o link de leitura. |
| Transmitir uma partida | Criar uma mesa compatível pela internet. Na partida, cada jogador escolhe o alcance no botão da TV. A lista pública exige que todos a autorizem. Qualquer pessoa que receber o link não listado pode repassá-lo. |
| Enviar para outra tela | No destino abrir Conectar telas e escolher receber. No navegador da partida escolher enviar. Comparar os números e confirmar no destino. Retirar o consentimento na mesa para cancelar a transmissão. |
| Assistir pela rede local | No Quatro em Linha, o anfitrião liga a TV da sala na interface de rede escolhida. O receptor PlayTable abre TV da sala. Informar endereço e código, confirmar a tela no anfitrião e autorizar em cada lugar. O fluxo LAN usa rede privada sem criptografia de transporte. |
| Rever uma partida | No Quatro em Linha contra a IA, abrir a gravação pela barra e escolher 7 ou 30 dias. Rever pelo menu de gravações deste aparelho. Não há gravação automática nem de outras pessoas. |
| Abrir um canal ou ensaiar um evento | `/tv/?channel=1` ou `/tv/?arena=1`. A direção e a apuração são locais. Não usar esse painel para resultados oficiais. |

Para iniciar os servidores, consultar `RicaGames/rust/RICAGAMES_TV_OPERACAO.md`. O portal depende da versão da TV que incorpora os arquivos web. Definir `PLAYTABLE_TV_BASE` nos clientes de teste para que a porta Assistir abra o serviço local. O endereço padrão do produto ainda não foi homologado.

## Implementação pelo terminal

As 20 execuções de implementação devolveram código zero e modelo `claude-opus-5-6` na CLI. Foram 16 sessões, uma para cada etapa, e quatro complementares. O Opus escreveu código e testes em caminhos delimitados. A revisão, a integração entre as entregas, as correções e a execução dos testes ficaram com o Codex. Houve sobreposição de sessões em partes independentes. O aceite é separado por etapa e depende das verificações abaixo. A CLI foi usada sem persistência do histórico. Os identificadores distinguem essas implementações das 16 revisões exclusivamente documentais anteriores.

| Etapa | Projeto principal | Entrega e revisão | Identificador da sessão |
|---|---|---|---|
| [E00](RICAGAMES_TV.md#e00) | jogos-core | Atualização seletiva e inventário. O modo de prévia preservou adaptações do consumidor. Ajustei a descoberta do VOLTA em subpasta e as instruções antes de aplicar só `spectator`. | `b98d4495-1897-4d3a-872e-cda25e8b3479` |
| [E01](RICAGAMES_TV.md#e01) | jogos-core | Protocolo e leitura. Substituí o validador duplicado do PlayTable pelo protocolo comum. A entrada do produtor ainda exige inteiros nativos. | `076a5eb1-835c-414f-84ab-c5feac9e91ee` |
| [E02](RICAGAMES_TV.md#e02) | RicaGames | Serviço de TV em memória. Conferi limites, recusa de formatos inválidos, leitura tardia, geração e encerramento. Integrei rotas, arquivos web e isolamento dos caminhos internos no modelo de proxy. | `9d93cd7c-2138-4eaa-afb6-9daf0c04c1fa` |
| [E03](RICAGAMES_TV.md#e03) | PlayTable | Negociação das salas. Conferi ausência de TV sem configuração, unanimidade e credencial só do publicador. Testei clientes legados e a queda do serviço. | `20437d00-e8a6-4747-8e55-5e3fe3bd9f88` |
| [E04](RICAGAMES_TV.md#e04) | PlayTable | Publicação de Quatro em Linha. Criei o ensaio com dois clientes e leitor independente. Corrigi o início da partida e a espera indevida pelo sinal de revogação nos outros cenários. | `adaa0ae4-0a54-4a17-83b1-8645a1058644` |
| [E05](RICAGAMES_TV.md#e05) | RicaGames | Catálogo e convite. Conectei o portal e as rotas, com links controlados por `RICAGAMES_TV`. Verifiquei recarga, idioma e seis dimensões em cada navegador. | `a217eecb-9c96-44a5-9527-ce65ec2721ae` |
| [E06](RICAGAMES_TV.md#e06) | RicaGames | Visualizadores de tabuleiro. Registrei os leitores no portal e ajustei a interpretação das posições do Ludo, das varetas do Senet e dos dados anulados. | `062c796e-d89b-4d6d-b434-b2e736f2ab7d` |
| [E07](RICAGAMES_TV.md#e07) | PlayTable | Projeções de dez jogos. Conectei a coleta de posições estáveis à fonte autorizada e testei as cenas no serviço real. | `6c653e61-d095-40b2-9e59-7f64f2f50a5f` |
| [E08](RICAGAMES_TV.md#e08) | PlayTable | Visões com segredos. Conferi equivalência de visões com segredos diferentes e limites da fila. Mantive as concessões públicas desses jogos desativadas. | `98dafca9-128d-42c1-8fbb-2ced5bcd256c` |
| [E09](RICAGAMES_TV.md#e09) | PlayTable | Menu e controles de consentimento. Registrei o autoload, integrei o retorno nas telas e explicitei o alcance da lista pública, do canal e da multivisão. | `85bb8edc-e1a4-40ff-887f-6c2c0b388c36` |
| [E10](RICAGAMES_TV.md#e10) | RicaGames | Pareamento entre telas. Conectei as rotas, o manifesto e o módulo web. O teste confirma o mesmo número nos dois aparelhos virtuais antes de liberar a grade. | `aece4790-2a09-4c36-8e72-d75a163889d5` |
| [E11](RICAGAMES_TV.md#e11) | PlayTable | TV na rede local. Conectei anfitrião, autorização e receptor ao aplicativo. Corrigi o identificador que impedia a compilação do teste da partida local. | `e1b77b41-881c-4089-9c12-c3a7c3f3af49` |
| [E12](RICAGAMES_TV.md#e12) | jogos-core | Replay e recorte locais. Verifiquei limites, descarte, expiração e recusa de versão. Atualizei seletivamente os oito arquivos do módulo no PlayTable. | `874ac647-88e5-4f17-be3b-52f13a7442d9` |
| [E13](RICAGAMES_TV.md#e13) | RicaGames | Outros produtores. Registrei leitores para VOLTA e The War for Survival. As amostras são controladas. Nenhum jogo externo foi liberado. | `f040c7b4-454c-4662-95e0-b3aa58a2694f` |
| [E14](RICAGAMES_TV.md#e14) | RicaGames | Programação contínua. Liguei o canal ao catálogo, verifiquei a demonstração e removi a consulta duplicada do catálogo oculto. | `308d573f-edda-42ec-8d23-e1135053580d` |
| [E15](RICAGAMES_TV.md#e15) | RicaGames | Central de evento. Liguei a arena ao catálogo e à janela de exibição. Revisei os testes de chave, contestação, direção e separação dos papéis locais. | `80270b9a-48d6-474b-81e4-793fe45f39a6` |
| [E07B](RICAGAMES_TV.md#e07) | RicaGames | Contrato Rust de tabuleiros. Reforcei a prova de rejeição com Poker e jogo desconhecido após habilitar Damas. O teste integrado exercitou 72 estados. | `17d66822-b53a-4278-ba92-9dd96f6432fc` |
| [E12B](RICAGAMES_TV.md#e12) | PlayTable | Biblioteca de replays. Integrei os controles à partida contra IA e ao menu. Corrigi o descarte da tela nos testes e acrescentei validações do botão na cena real. | `c3805099-d7de-4e6a-acd4-fd1682d6f29a` |
| [E13B](RICAGAMES_TV.md#e13) | PlayTable | Nove desafios individuais. Conferi os adaptadores com cenas reais e proteções de conteúdo. Não estão habilitados para publicação remota. | `9691e0d8-a9fc-4d4b-a3f1-003c217f3759` |
| [E02B](RICAGAMES_TV.md#e02) | RicaGames | Validação de origem nos pedidos de navegador. Conferi o repasse de Host no modelo de proxy e acrescentei um teste do roteador para catálogo, posição, leitura e publicação. | `805262b0-9bde-46c1-acbc-d8f616b98d64` |

## Base usada

PlayTable em `9467c51`, RicaGames em `423c8ed` e jogos-core em `d092ec8`, todos com alterações locais. Os identificadores referem-se à base anterior aos novos arquivos. A cópia do PlayTable estava dez commits atrás da referência local de master. O inventário identificou 43 jogos locais, dos quais 27 em rede. A referência mais nova inclui Sinuca. Não houve troca de branch ou incorporação de trabalho externo. O HEAD local do PlayTable passou para `367a269` durante a validação por um commit concorrente de metadados da loja. As alterações de TV permanecem na cópia de trabalho. No término, `origin/master` apontava para `db0210c`, 11 commits à frente. A matriz continua identificando a referência consultada no inventário inicial.

O manifesto na raiz do PlayTable cobre o módulo `spectator`. A segunda prévia encontrou 14 arquivos idênticos, sem escrita. A revisão antiga do restante do addon permanece registrada separadamente.

## Ensaios reproduzíveis

Usar perfis descartáveis nos testes Godot. Conferir a ausência de erros de script, mesmo se a engine terminar com código zero. Os testes de sala abrem conexões locais. Os testes de navegador usam Playwright com binários compatíveis e o próprio processo temporário da TV.

| Local | Verificação | Resultado local |
|---|---|---|
| jogos-core | `python3 -B tests/test_sync_to_game.py` | 31 testes do sincronizador |
| jogos-core | Godot 4.7.2 com `-s tests/spectator/test_tv.gd` e `-s tests/spectator/replay_test.gd` | 452 verificações de protocolo e 482 de replay |
| PlayTable | `rust/rooms` com Cargo em modo offline | 59 testes. Formatação e Clippy sem falhas |
| RicaGames | `rust/tv` com Cargo em modo offline | 50 testes. Formatação e Clippy sem falhas |
| RicaGames | `cargo check --lib --locked --offline` na pasta `rust` | Biblioteca do portal compilada. O portal com banco não foi iniciado |
| RicaGames | `node --test tests/tv/*.test.mjs` em `rust` | 161 testes web |
| PlayTable | Publicação (`tests/net/tv_publisher.gd`) e consentimento (`tests/net/tv_consent.gd`) | Testes do cliente com salas e serviço de teste, incluindo queda, repetição e revanche |
| PlayTable | Piloto (`tests/spectator/pilot.py`) | Dois Godot e dois servidores Rust reais, leitura por WebSocket independente. Quatro em Linha com sete jogadas nos cenários de fim normal, revogação e serviço desligado. Jogo da Velha público com cinco jogadas. Reconexão após o lance 4. Para Quatro em Linha, a comparação exige exatamente `v`, `game`, `generation`, `seq`, `board`, `turn` e `result` em cada posição recebida |
| PlayTable | Contrato por jogo (`tests/spectator/board_contract.py`) | Dez modalidades, 72 estados do produtor validados pelo serviço e aceitos pelo leitor JS. O script abre uma concessão independente por vetor. Não comprova a sequência de uma partida completa nesses dez jogos |
| PlayTable | Tabuleiros (`tests/spectator/test_tv_boards.gd`), sigilo (`tests/spectator/test_tv_hidden.gd`) e controles (`tests/spectator/test_tv_controls.gd`) | 81, 357 e 154 verificações |
| PlayTable | Desafios de tabuleiro (`tests/spectator/solo_tv_boards.gd`) e cartas (`tests/spectator/solo_tv_cards.gd`) | 256 e 126 verificações em nove jogos solo |
| PlayTable | Rede local (`tests/spectator/lan_tv.gd`) e partida LAN (`tests/spectator/lan_tv_match.gd`) | Aprovação, retirada, limpeza de estado e nova autorização em loopback |
| PlayTable | Gravação e reprodução (`tests/spectator/replay_tv.gd`) | 247 verificações, incluindo recusa de gravação em rede, exclusão com confirmação, expiração, pausa, busca e retorno pela cena real |
| RicaGames | `node tests/tv/browser.e2e.mjs` | Chromium, Firefox e WebKit. Acesso pelo catálogo, grade, recarga, troca de idioma, contraste, canal, arena e pareamento completo em duas páginas |

No navegador foram verificados os tamanhos 390 × 844, 844 × 390, 768 × 1024, 1024 × 768, 1440 × 900 e 1920 × 1080. Uma captura em 844 × 390 revelou a borda inferior cortada. Ajustei o espaço reservado ao cabeçalho e aos números das colunas. A verificação agora mede a posição da grade completa e a rolagem horizontal com 13 fichas em 42 casas. Para registrar imagens, definir `TV_TEST_CAPTURES` com o caminho de uma pasta nova e vazia antes de rodar o teste. Os controles e o pareamento foram acionados por automação. A primeira passagem também usou o Chrome instalado. Não houve teste com controle remoto físico, aparelho 4K, instalação da PWA ou revisão visual de cada modalidade.

## Regressão do PlayTable

A execução conjunta do GUT 9.7.1 em Godot 4.7.2 passou em 116 de 125 testes. Os nove casos que falharam passaram nas repetições direcionadas. Não houve uma segunda rodada única dos 125. Rodar o GUT em perfil descartável com as suítes abaixo. Para a porta de internet de `test_rooms.gd`, apontar `PLAYTABLE_API` para um servidor de salas de teste ativo em loopback com o sufixo `/api/v2`.

| Suíte | Primeira rodada | Correção e repetição |
|---|---|---|
| [Quatro em Linha](../tests/gdscript/unit/test_connect_four.gd) | 37/37 | Sem falha |
| [Rede](../tests/gdscript/unit/test_network.gd) | 30/30 | Sem falha |
| [Salas](../tests/gdscript/unit/test_rooms.gd) | 4/11 | O endereço reservado ao isolamento dos testes não tinha servidor. Repeti com o Rust de salas em porta temporária e o caminho LAN. Passaram 11/11, com 122 asserções |
| [Idiomas](../tests/gdscript/unit/test_i18n.gd) | 16/16 | Sem falha |
| [Menu](../tests/gdscript/integration/test_hub.gd) | 21/22 | Os botões de TV local e gravações davam 78 unidades de altura. Passei a usar o componente do menu. O teste de layout em todas as telas passou isoladamente |
| [Layout móvel](../tests/gdscript/integration/test_layout_mobile.gd) | 8/9 | O mesmo ajuste corrigiu a verificação de toque mínimo de 48 dp. Passaram as 26 asserções do teste repetido |

O GUT sinalizou 32 nós órfãos no conjunto. Na saída do processo houve avisos de 545 instâncias ObjectDB e 24 recursos ainda em uso, além de identificadores de renderização. A repetição isolada de salas ainda informou 115 instâncias e um recurso na saída. Esses avisos de encerramento ficam registrados para investigação. A origem não foi isolada e não se pode atribuí-los todos à TV.

Após a revisão de E02B, repeti as quatro partidas do piloto, os testes do serviço e a verificação nos três navegadores. Um erro de acesso no WebKit durante troca de página levou a retirar a interceptação das respostas locais pelo teste e aguardar a conexão ao vivo antes de navegar. O teste final conferiu as três passagens pelo estado ao vivo e a ausência de erros de página. O pareamento exige origem e confirmação. O acesso por link permite repasse e não identifica cada observador.

## Ensaio curto de distribuição

Em `RicaGames/rust`, executar `/usr/bin/time -l node tests/tv/loopback.mjs`. O ensaio cria uma transmissão por grupo, envia oito estados de Quatro em Linha com intervalo de pelo menos 125 ms, confere o conteúdo em cada leitor e revoga. Os tempos vão do envio à recepção pela API WebSocket do Node. Os bytes cobrem somente o corpo dos estados recebidos.

| Leitores | Entregas | Bytes | P50 | P95 | P99 |
|---:|---:|---:|---:|---:|---:|
| 1 | 8/8 | 1.492 | 10,537 ms | 282,316 ms | 282,316 ms |
| 5 | 40/40 | 7.460 | 2,214 ms | 7,971 ms | 8,103 ms |
| 20 | 160/160 | 29.840 | 6,849 ms | 164,961 ms | 410,044 ms |

O comando durou 11,63 s e informou 0,41 s de CPU em usuário, 0,14 s em sistema e pico residente de 87.834.624 bytes. Inclui o gerador. A máquina compartilhada estava sob carga alta. O ensaio de E00 mediu o servidor de salas com outra carga e outro binário. Esses números não permitem calcular o atraso adicional dos jogadores. Faltam ensaios A/B em ambiente isolado, recuperação cronometrada e cargas a partir de 100 leitores.

## Pendências que limitam a entrega

- **Privacidade.** Antes de habilitar jogos com informações ocultas, conferir os campos públicos de todos os modos e aplicar o atraso no servidor em todas as rotas. A fila local, sozinha, não autoriza exposição.
- **Catálogo.** Concluir partidas integrais dos nove tabuleiros adicionais, os modos com segredos e a adoção pelos nove jogos solo. Os leitores externos de VOLTA e The War for Survival usam amostras controladas. Faltam capturas dos produtores, outros títulos e Sinuca.
- **TV e desktop.** A entrega web funciona nos navegadores testados. O manifesto não prova instalação. Faltam aparelhos físicos, receptores de transmissão, aplicativos de TV, certificações e lojas.
- **Replay.** Sem compartilhamento, publicação remota, edição de vídeo ou biblioteca no servidor. Avaliar backup do aparelho e espaço real insuficiente. Uma interrupção de energia pode perder os últimos dados ainda em memória.
- **Eventos.** Sem autenticação de operadores, calendário durável, apuração oficial, transporte de vídeo, áudio, HLS ou CDN. A saída limpa é uma página destinada à captura.
- **Operação.** Não aplicar migrações ou mutações de banco sem autorização prévia individual com o conteúdo exato e impacto. Validar proxy, capacidade, custos e revogação antes de homologar. O teste com cliente Godot relatou avisos de frequência de XP e seis instâncias de ObjectDB na saída em dois cenários. O leitor web independente não recebe eventos de XP.
