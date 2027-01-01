# RicaGames TV no PlayTable

[Verificação dos 45 jogos](RICAGAMES_TV_45.md) · [Publicação web e evidências](RICAGAMES_TV_PUBLICACAO.md) · [Abrir a TV](https://games.ricasolucoes.com.br/tv/)

> Este guia registra o piloto da TV. O repositório inclui o [cliente](../core/spectator/), o [consentimento nas salas](../rust/rooms/src/room_tv.rs) e os [testes locais](../tests/spectator/). Cada caixa marcada vale apenas para o escopo descrito na etapa. Consulte o [histórico de execução](RICAGAMES_TV_EXECUCAO.md) e a [distribuição dos clientes](RICAGAMES_TV_PUBLICACAO.md#o-que-está-disponível).

O primeiro objetivo é permitir que duas pessoas joguem Quatro em Linha enquanto uma terceira acompanha a partida em outro dispositivo por um link. O espectador não ocupa vaga. O jogo continua se a TV ficar indisponível.

**Pontos de partida.** O [servidor de salas](server/salas.md) ordena quadros e coordena cadeiras. A lógica da partida roda nos aparelhos. O [protocolo de sala](../rust/rooms/src/wire.rs) atende versões 2 e 3 no recorte consultado, na API v2. A [implantação documentada](../deploy/rooms/README.md) desativou os relays v1. A TV usa um [protocolo próprio](../addons/jogos_core/spectator/jogos_spectator_protocol.gd).

**Integração.** Usar [NetworkManager](../core/net/NetworkManager.gd) para as mudanças de anfitrião, rodada e ligação, [BaseGame](../shared/BaseGame.gd) para o ciclo e o [catálogo](../core/configs/GameCatalog.gd) para declarar capacidades. A projeção de cada modalidade deve nascer no ponto onde a regra aceita a ação. O resultado de gamificação é relativo ao jogador e pode modificar carteira e progresso. A apresentação pública precisa de um resultado neutro por cadeira ou equipe.

**Entregas deste projeto.** [Matriz de jogos e experiências](RICAGAMES_TV_JOGOS.md) e [piloto, 30 tarefas, marcos e validação](RICAGAMES_TV_PILOTO.md). Consultar o [registro das 16 revisões independentes](RICAGAMES_TV_REVISOES.md).

## Como coordenar os projetos

- [jogos-core](https://github.com/ricagames-studio/jogos-core) · `docs/RICAGAMES_TV.md`
- **PlayTable** · `docs/RICAGAMES_TV.md`
- [RicaGames](https://github.com/ricagames-studio/RicaGames) · `rust/RICAGAMES_TV.md`

A numeração é comum aos três documentos. E00 a E15 formam 16 etapas. Em cada etapa, execute a lista deste repositório e consulte a etapa correspondente nos demais. A liderança coordena a entrega. O aceite exige evidência integrada. O índice do piloto no PlayTable reúne TV-001 a TV-030 e o cronograma. O contrato de referência pertence ao jogos-core. O RicaGames mantém a operação do serviço.

| Etapa | Dependências | Liderança |
|---|---|---|
| [E00 Inventário e atualização segura](#e00) | Início | Todos |
| [E01 Contrato universal e biblioteca opcional](#e01) | E00 | jogos-core |
| [E02 Serviço de espectadores em memória](#e02) | E01 | RicaGames |
| [E03 Salas, consentimento e fonte única](#e03) | E01 e E02 para integração | PlayTable |
| [E04 Piloto de Quatro em Linha](#e04) | E02 e E03 | Todos |
| [E05 Portal público e descoberta](#e05) | E04 | RicaGames |
| [E06 Famílias de visualizadores](#e06) | E04, em paralelo com E05 | RicaGames |
| [E07 Tabuleiros e jogos com dados](#e07) | E06, E05 para publicação | PlayTable |
| [E08 Cartas, informação oculta e atraso](#e08) | E03 e E06, lotes preparados em E07 | Todos |
| [E09 Central de transmissão e espectador no aplicativo](#e09) | E04 e E05, E08 para jogos com segredos | PlayTable |
| [E10 Desktop, televisão e pareamento](#e10) | E05 e E06, E09 para controle e bloqueios pelo jogo | RicaGames |
| [E11 Sala de Estar e rede local](#e11) | E08, E09 e E10 | PlayTable |
| [E12 Histórico, replays e melhores momentos](#e12) | E01 e E04 para leitura local, E05 para publicar, E08 para jogos com segredos | Todos |
| [E13 Catálogo ampliado e outras engines](#e13) | E06, E08 para jogos com segredos, E12 para replays e E10 para nível 4 | Todos |
| [E14 Canais contínuos e programação](#e14) | E05, E08 e E12, E13 para canais externos | RicaGames |
| [E15 Arena, direção automática e produção](#e15) | E08, E12 e E14, E13 conforme o jogo | RicaGames |

## Regras para toda entrega

- Transmissão desligada por padrão. Separar autorização para assistir, descobrir no catálogo, gravar, destacar e exibir em canais. Respeitar retirada de permissão e bloquear exposição quando houver dúvida.
- Manter jogadores e espectadores independentes. As telas recebem apenas dados públicos já liberados. Jogos locais continuam funcionando sem internet.
- Registrar revisão do código, versões envolvidas, exemplo reproduzível, testes, dispositivos, falhas e forma de desativar. Validar em ambiente isolado antes da liberação gradual.
- A criação de migração, alteração de esquema, carga ou mutação de dados depende de aprovação individual prévia no chat, com SQL ou migration exatos, objetivo e impacto. A primeira entrega usa memória.

## E00

### Inventário e atualização segura

**Dependências** · Início  |  **Coordenação** · Todos

- [x] Conferir catálogo em disco e na revisão destinada à entrega. Identificar os modos de cada cena, o responsável pelo turno e os pontos de revelação.
- [x] Preservar o botão de toque, o carregamento de cenas, a área segura e o localizador. Listar partidas individuais, LAN, online e mesas em serviço próprio.
- [x] Avaliar a seleção de mesa da Copa de Sinuca na revisão que a inclui. Separar o direito de um participante eliminado do acesso de um visitante externo.

**Aceite conjunto.** Uma matriz por jogo e versão identifica fonte, visibilidade, capacidades e lacunas. O ensaio de atualização preserva adaptações locais e não gera diferenças na segunda aplicação.

**Verificação adicional.** Testar primeiro a adoção no PlayTable e representar conflitos com arquivos sintéticos, sem copiar o repositório. Exigir interrupção sem escrita e relatório de caminhos. Inventariar também VOLTA, TWFS, Woof Honey e CampanhaPrototype, com adoção posterior. Em E13 testar VOLTA e TWFS e manter os demais como encaminhamentos próprios. Conferir mapeamento sem ambiguidade, registrar páginas faltantes e medir jogadores sem TV com ambiente, revisão, carga, duração, P50, P95 e P99.

**Execução local.** Inventário reproduzível (`tools/tv_inventory.py`) em 9467c51 com alterações locais. 43 entradas, 27 em rede. Na referência local b5ac24fb são 44 e 28 com Sinuca. A seleção interna de mesas da Copa não concede acesso externo. Prévia do sincronizador preservou as três adaptações e os dois arquivos extras.

## E01

### Contrato universal e biblioteca opcional

**Dependências** · E00  |  **Coordenação** · jogos-core

- [x] Definir capacidades por jogo e modo, independentes de networked. Mapear a sessão de sala, a partida, a rodada interna e a revanche.
- [ ] Fornecer exemplos de jogada aceita, tentativa inválida e resultado do Quatro em Linha. Acrescentar exemplos de segredo proibido em cartas e Batalha Naval.

**Aceite conjunto.** Os mesmos exemplos produzem o mesmo tabuleiro e resultado no produtor e no leitor. Uma extensão desconhecida não pode introduzir dados privados.

**Verificação adicional.** Antes de integrar, fixar em CONTRACTS.md os limites de bytes, frequência, fila e retenção para cada perfil. Produtor, serviço e leitor devem concordar em exemplos no limite e logo acima. Recusar a mensagem inteira com campo ou extensão não acordados e rejeitar versão estrutural desconhecida. Oferecer placar só por formato compatível negociado à parte.

**Execução local.** A capacidade por modalidade fica em `GameDefinition.TV_GAMES`. A revanche invalida a autorização. Os vetores do piloto ficam em jogos-core e os de sigilo em `tests/spectator/test_tv_hidden.gd`.

## E02

### Serviço de espectadores em memória

**Dependências** · E01  |  **Coordenação** · RicaGames

- [x] Preparar o intercâmbio de autorização da sala com o serviço de TV. Simular indisponibilidade, recusa e perda da conexão de publicação.
- [x] Garantir que o processamento de jogadas e a finalização local sobrevivam a todas as falhas da TV.

**Aceite conjunto.** Uma fonte autorizada atende vários leitores. Uma segunda fonte concorrente é recusada. Reiniciar a TV ou saturar um leitor não interrompe o jogo.

**Verificação adicional.** Simular uma conexão de envio perdida sem fechamento. Exigir nova geração da autoridade de origem na substituição, troca atômica e recusa da conexão anterior. Medir retomada a partir da nova concessão com meta de até 3 s em rede normal. Após reinício do serviço, negar todas as concessões anteriores, inclusive revogadas ainda dentro da validade. Exigir reautorização e nova base antes de servir audiência.

**Execução local.** O serviço de salas passou em 59 testes. Em `pilot.py outage`, desligar o processo de TV no quarto lance preservou as sete jogadas nos dois aparelhos.

## E03

### Salas, consentimento e fonte única

**Dependências** · E01 e E02 para integração  |  **Coordenação** · PlayTable

- [ ] Integrar LobbyScreen, RoomLink, RoomWire, NetworkManager, BaseGame e rust/rooms sem entregar mensagens binárias dos jogadores ao público.
- [x] Negociar capacidade e registrar o aceite dos participantes por finalidade. Desativar TV em salas incompatíveis. Preservar o jogo com clientes legados.
- [ ] Delegar a publicação ao anfitrião autorizado. Tratar queda transitória, saída definitiva, troca de cadeira, robô, revanche e perda de autorização.
- [x] Separar os papéis de jogador e observador. Garantir que o espectador não conte para vagas, começo, presença, reconexão ou encerramento da sala.

**Aceite conjunto.** Uma queda breve permite retomada. A saída do anfitrião só transfere a publicação se o jogo continuar e houver sucessor autorizado. Eventos atrasados da origem anterior são descartados.

**Verificação adicional.** A saída é decidida por rust/rooms. No recorte atual, testar retorno antes e depois dos 90 s de reserva em partida, saída voluntária e posse pelo sucessor. Preservar geração apenas se o mesmo vínculo de publicação permanecer válido. Propor para o piloto concessão de até 10 s, renovável a cada 3 s. Revogação recebida interrompe imediatamente emissão, entrega e listagem. Em falha de comunicação, cortar até o vencimento sem renovação.

**Execução local.** O servidor v3 só oferta a TV quando configurado. A sala exige unanimidade e entrega a credencial apenas à fonte. `RoomLink` preserva clientes legados. Mudanças de cadeira e lobby seguem sob validação.

## E04

### Piloto de Quatro em Linha

**Dependências** · E02 e E03  |  **Coordenação** · Todos

- [ ] Produzir grade 7 × 6, cores, lado da vez, coluna, linha de chegada e combinação vencedora. Publicar depois que a regra confirmar a ação, uma vez por mudança.
- [ ] Expor autorização e link exclusivo para assistir. Cobrir coluna cheia, clique durante animação, jogada remota, empate, abandono e revanche.
- [x] Estender os testes de rede do piloto com observador independente, comparando cada posição pública contra a grade da partida.

**Aceite conjunto.** Dois jogadores terminam a partida. Um visitante entra no meio, outro se reconecta e ambos veem a mesma grade e resultado. Encerrar a TV não altera a sala.

**Verificação adicional.** No piloto, o link vale por uma partida. Aba aberta e recarga mostram encerramento e nunca a nova grade. Nova disputa exige novo aceite e convite. Antes de TV-023 fixar orçamento, duração e carga por métrica contra E00. TV-030 requer resultados dentro dos limites, sem exceção para vazamento, interferência ou divergência.

**Execução local.** `python3 -B tests/spectator/pilot.py` passou em finish, revoke e outage. Dois Godot, dois servidores Rust e um leitor externo. As posições entregues foram iguais às duas mesas, inclusive na retomada no lance 4. Linha de vitória e coluna são deriváveis da diferença entre grades, sem campo extra.

## E05

### Portal público e descoberta

**Dependências** · E04  |  **Coordenação** · RicaGames

- [x] Integrar a entrada Assistir e o compartilhamento da mesa ao piloto. Mostrar status e alcance antes de publicar.
- [ ] Oferecer pseudônimos por partida. Revisar textos de consentimento e política antes da descoberta pública.

**Aceite conjunto.** Visitante anônimo chega a uma partida pública pelo portal. Uma partida não listada só abre pelo convite válido e não aparece em pesquisa, prévia ou mapa do site.

**Verificação adicional.** Exigir política revisada e consentimento específico de descoberta antes de ligar o catálogo. Sem esse aceite, testar ausência na página inicial, listas e página do jogo. No vencimento ou revogação, negar o convite sem metadados e retirar cartões e prévias no limite de E03. Não servir conteúdo restrito de cache compartilhado.

**Execução local.** O autoload `TVPanel` abre o catálogo e oferece aceite por link ou listado. Sem identidade nominal no piloto. Publicação do portal e revisão de política continuam pendentes.

## E06

### Famílias de visualizadores

**Dependências** · E04, em paralelo com E05  |  **Coordenação** · RicaGames

- [ ] Fornecer posições, dimensões, recursos autorizados e exemplos visuais para grade, trilha, cartas, peças e dados.
- [ ] Validar lado de cada jogador, distinção por forma, enquadramento e movimento reduzido. Evitar que uma animação determine o resultado.

**Aceite conjunto.** O mesmo estado aparece corretamente em dois tamanhos de tela e com animações desativadas. Trocar câmera, perfil ou orientação não muda a partida.

**Verificação adicional.** Usar a matriz de famílias do contrato. Simular visualizador ausente, recurso indisponível e versão visual incompatível. Se houver formato textual negociado, mostrar turno, placar e resultado já públicos, caso contrário exibir indisponibilidade. Sem animação, aplicar a última posição confirmada. Registrar o aceite ou a etapa que receberá cada família.

**Execução local.** Dez perfis de posição foram exercitados de ponta a ponta no contrato. Permanecem pendentes os recursos para todas as famílias e a validação visual em aparelhos.

## E07

### Tabuleiros e jogos com dados

**Dependências** · E06, E05 para publicação  |  **Coordenação** · PlayTable

- [x] Integrar Jogo da Velha, Nim, Damas, Xadrez, Reversi e Mancala à sala, ao distribuidor e à leitura web.
- [x] Integrar Ludo, Gamão, Senet e Batalha de Dados. Distinguir o resultado público do sorteio da semente privada.
- [x] Preparar Dominó, Batalha Naval e Memória sob configuração desligada até E08. Planejar a transmissão de [Sinuca](gameplay/sinuca.md) por mesa e confronto.

**Aceite conjunto.** Cada jogo habilitado passa por início, jogadas especiais, entrada tardia, queda, final e revanche. O desligamento de um jogo preserva os demais.

**Verificação adicional.** Jogar Dominó, Batalha Naval e Memória até o fim com TV desligada. Exigir zero publicação e ausência no catálogo. Registrar por modalidade a fonte de confirmação de resultado. Uma vitória declarada apenas pelo cliente, inclusive uma falsa em teste, fica sem verificação e sem efeito competitivo até homologação.

**Execução local.** `TVBoards` e `TVBoardTracks` alimentam uma fonte autorizada. O teste `board_contract.py` passou com 72 estados dos dez jogos em Godot, Rust e JavaScript. O Jogo da Velha completou cinco lances com duas mesas idênticas e um observador independente. Nove jogos ainda precisam de partidas completas. A lista de salas não oferece modalidades com segredos. Sinuca está ausente deste checkout.

## E08

### Cartas, informação oculta e atraso

**Dependências** · E03 e E06, lotes preparados em E07  |  **Coordenação** · Todos

- [x] Integrar as vistas de Dominó, Batalha Naval e Memória. Validar contagens, tiros conhecidos e cartas visíveis apenas no intervalo correto.
- [x] Integrar as vistas de Cores & Cartas, dos dois Trucos, Fodinha, Blackjack, Sete e Meio, Poker, Cacheta, Pife e Buraco. Respeitar equipes, descartes e revelações parciais.
- [x] Cobrir Dados do Blefe, Purrinha e Stop na sala geral. O serviço de mesa dedicado permanece separado.
- [x] Manter as sete simulações em fluxo separado, com consentimento, por convite. O [formato original](RICAGAMES_TV_PUBLICACAO.md#recorte-das-simulações) envia modalidade e fase. A v2 mostra a mesa já revelada, sem carteira ou dados de identificação.

**Aceite conjunto.** Duas execuções com segredos diferentes conservam a mesma representação antes da revelação. Recarregar, solicitar sequência futura ou reconectar não adianta informação.

**Verificação adicional.** Antes da ativação definir atraso por modalidade. Usar relógio controlado desde o recebimento pelo serviço e pedir uma sequência ainda futura. Conferir ao vivo, retomada, placar, miniatura e diretório. Nesta etapa usar só histórico temporário. Repetir os pares de segredos nas reprises persistentes em E12.

**Execução local.** 357 verificações de projeção em `test_tv_hidden.gd`, incluindo segredos diferentes, atraso, revogação, limite e fim. Os testes cobrem Dominó, Naval e Memória. A integração pública continua bloqueada até haver atraso no servidor e validação por jogo.

## E09

### Central de transmissão e espectador no aplicativo

**Dependências** · E04 e E05, E08 para jogos com segredos  |  **Coordenação** · PlayTable

- [ ] Expor Assistir no início e em Amigos quando autorizado. Na sala separar quem joga de quem assiste. Durante a partida oferecer convite, link, QR, privacidade e encerramento.
- [ ] Abrir a observação com controles de câmera e leitura. Bloquear jogadas, dicas táticas privadas, revanche, XP, ranking, missões, moedas e conquistas.
- [ ] Distinguir resultado do jogador, final de transmissão e convite para jogar outra partida. Indicar quem transmite e permitir retirar o consentimento.

**Aceite conjunto.** Assistir dentro do aplicativo e voltar ao menu mantém perfil, carteira, ranking e progresso intactos. Um bloqueio corta a autorização correspondente.

**Verificação adicional.** Revalidar amizade, identidade e bloqueios durante a sessão. Cortar o acesso afetado nos prazos de E03, limpar dados em espera e testar o leitor ao vivo, pausado e reconectando. Recusar tela sem identidade exigida. Testar a TV pareada em E10.

**Execução local.** 154 verificações em `test_tv_controls.gd`, incluindo altura de toque e fonte dos três botões do menu. O autoload separa o link de leitura dos dados da sala. O navegador acompanha a mesa. Amigos, câmera dedicada e QR permanecem pendentes.

## E10

### Desktop, televisão e pareamento

**Dependências** · E05 e E06, E09 para controle e bloqueios pelo jogo  |  **Coordenação** · RicaGames

- [ ] Expor Conectar televisão, digitação de código, QR, confirmação do aparelho, seleção de transmissão e desconexão.
- [x] Validar que a tela escolhida recebe apenas a visão autorizada. Oferecer alternativa manual ao QR sem exigir permissão de câmera.

**Aceite conjunto.** Uma TV se conecta por código ou QR, abre diretamente a partida e perde o acesso ao desvincular. O controle remoto alcança todas as ações sem mouse.

**Verificação adicional.** Na volta da suspensão, revalidar antes de desenhar e descartar a cópia local se o acesso for negado. Testar a TV ativa e suspensa com revogação e bloqueio de E09. Exigir modo web em uma Smart TV física identificada para o aceite mínimo. Registrar Cast e cada aplicativo em entregas distintas, separando protótipo, teste físico e loja.

**Execução local.** O teste do portal conectou uma tela emissora a uma receptora com código manual e confirmação, nos três navegadores. Não há fluxo de QR ou app instalado na televisão.

## E11

### Sala de Estar e rede local

**Dependências** · E08, E09 e E10  |  **Coordenação** · PlayTable

- [x] Usar LanHub para coordenar a sala local. Investigar visualizador e recursos disponíveis offline antes de anunciar suporte sem internet.
- [ ] Validar Quatro em Linha, Ludo, Dominó, Truco, Dados do Blefe, Poker e Stop por lotes. Manter mãos e ações individuais nos celulares.
- [ ] Simular troca de rede, suspensão do anfitrião e retirada de consentimento. Exibir aviso quando a mesa coletiva perder a conexão.

**Aceite conjunto.** Quatro jogadores usam seus celulares e uma TV sem revelar mãos. O teste sem internet só passa com a rede externa desligada desde a abertura e sem envio ao portal.

**Verificação adicional.** Na LAN, o anfitrião via LanHub emite, confirma e revoga o acesso local de leitura. Com internet desligada desde a abertura, testar código vencido, reutilizado, tela não confirmada e revogação. Registrar aparelho, versão e origem local dos recursos. Se nenhum receptor passar, liberar apenas o modo pela internet e manter LAN pendente.

**Execução local.** O anfitrião abre a TV da sala e confirma a tela após parear. `lan_tv.gd` e `lan_tv_match.gd` passaram em loopback com Quatro em Linha, inclusive retirada e revanche. Os quadros de LAN trafegam sem criptografia em rede local. Troca de rede física e outros jogos pendentes.

## E12

### Histórico, replays e melhores momentos

**Dependências** · E01 e E04 para leitura local, E05 para publicar, E08 para jogos com segredos  |  **Coordenação** · Todos

- [ ] Oferecer histórico pessoal, rever partida, voltar à jogada, comparar e compartilhar trecho autorizado. Guardar a escolha por finalidade.
- [x] Reproduzir sem disparar placares, moedas ou progressão. Definir o que ocorre quando o aparelho fica sem espaço ou a gravação é interrompida.

**Aceite conjunto.** Avançar até uma jogada gera o mesmo estado da reprodução desde o começo. Um replay sem permissão de publicação não aparece no portal nem gera clipes.

**Verificação adicional.** Repetir os casos de segredo de E08 no arquivo e nos clipes. Com o portal de E05 disponível, comparar replay publicado e privado na lista, busca e link. Revogar e expirar em ensaios separados. Propor bloqueio de leitura em até 10 s e purga verificada dos caches próprios em até 60 s, incluindo cancelamento de trabalhos pendentes. Registrar cópias externas fora de controle.

**Execução local.** Quatro em Linha contra a IA permite optar por gravar durante uma partida. Retenção de 7 ou 30 dias e até 50 arquivos no aparelho. 247 verificações do menu e replay local. A suíte do addon simula erro de escrita. Não há comparação, compartilhamento nem gravação de partida em rede.

## E13

### Catálogo ampliado e outras engines

**Dependências** · E06, E08 para jogos com segredos, E12 para replays e E10 para nível 4  |  **Coordenação** · Todos

- [x] Cobrir os dez desafios individuais sem a marca `networked`, incluindo Giro de Palavras. Manter a partida offline quando o jogador não solicitar TV.
- [x] Validar o acompanhamento privado por convite nas sete simulações. A [validação inicial em produção](RICAGAMES_TV_PUBLICACAO.md) cobriu as 21 combinações de modalidade e fase da v1 e sete revogações. A [matriz de cobertura](RICAGAMES_TV_JOGOS.md) distingue o que o cliente v2 mostra em cada modo.
- [x] Conferir a mesa de cada simulação com convite privado, respeitando o instante de revelação e a retirada do consentimento. Manter as sete fora da programação pública.

**Aceite conjunto.** Um jogo contínuo e uma batalha produzida pelo servidor podem ser acompanhados sem alterar o contrato de uma mesa do PlayTable. A oferta só apresenta o nível comprovado de cada título.

**Verificação adicional.** E13 exige evidência de VOLTA e The War for Survival, cada um com responsável do projeto, revisão, nível e registro de execução. Demais títulos sem evidência ficam fora da oferta e marcados como não comprovados. Nível 4 depende de E10 e E12. Nível 5 é avaliado somente em E15.

**Execução local.** 331 verificações dos desafios de tabuleiro e 126 dos de cartas. As dez projeções locais não publicam nem geram resultados. Faltam envio autorizado e apresentação de cada perfil no portal.

## E14

### Canais contínuos e programação

**Dependências** · E05, E08 e E12, E13 para canais externos  |  **Coordenação** · RicaGames

- [ ] Produzir sequências de demonstração com as IAs disponíveis, sem carteira, placar, missões ou resultados pessoais.
- [ ] Fornecer eventos de captura, rodada decisiva, última pedra e final, respeitando a janela pública.

**Aceite conjunto.** Um canal segue funcionando quando uma partida termina ou perde autorização. Sem fonte válida, nenhum conteúdo privado ou gravado é apresentado como ao vivo.

**Verificação adicional.** Indicar exatamente uma origem, Ao vivo, Reprise ou Demonstração. Comentada é marca adicional. Testar as seis combinações. Em fim, falha ou revogação, interromper conforme E03, descartar fila e retirar da grade. Propor substituto autorizado ou aviso em até 5 s após a interrupção. Ensaiar com leitores ativos e pausados.

**Execução local.** A demonstração de Quatro em Linha roda no canal web, isolada de contas e recompensas. Faltam os destaques e os produtores de demonstração específicos do aplicativo.

## E15

### Arena, direção automática e produção

**Dependências** · E08, E12 e E14, E13 conforme o jogo  |  **Coordenação** · RicaGames

- [ ] Associar uma partida ao confronto indicado pelo organizador. Enviar apenas eventos observáveis e resultado de origem identificada.
- [ ] Validar troca de mesa, saída de jogador e exceções de competição. Usar as regras para sugerir momentos importantes, sem enviar análise ao competidor.

**Aceite conjunto.** Um torneio de ensaio chega à final com placar verificável. A troca de mesa e a falha do vídeo não alteram jogadores, classificação ou controle de acesso.

**Verificação adicional.** Identificar confronto, resultado e revisão. O RicaGames homologa resultados provisórios. Em contestação, suspender progressão afetada e corrigir com histórico. Reenviar um resultado e corrigir outro após o avanço sem duplicar pontos. Conferir com visitante anônimo que sugestões, comentários e multitelas respeitam a liberação de cada confronto mesmo depois de trocar de mesa.

**Execução local.** O simulador local de evento fica no RicaGames. Não há no aplicativo vínculo assinado de confronto, validação arbitral ou envio oficial de resultados.

## Fechamento de cada etapa

- [ ] Anexar o resultado do teste de aceite e os identificadores das revisões usadas pelos produtores e leitores.
- [ ] Revisar o trabalho com uma sessão Opus restrita à etapa, classificar os achados e conferir as correções. Para a revisão documental, registrar lacunas sem marcar desenvolvimento concluído.
- [ ] Registrar pendências e decidir se a etapa dependente pode avançar. Em caso de falha, desligar apenas a capacidade afetada, repetir o teste e conservar as evidências.
