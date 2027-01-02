# RicaGames TV · publicação web de 30/12/2026

[TV em produção](https://games.ricasolucoes.com.br/tv/) · [Checklist](RICAGAMES_TV_PILOTO.md) · [Sessões e testes anteriores](RICAGAMES_TV_EXECUCAO.md) · [Modalidades](RICAGAMES_TV_JOGOS.md)

## Preparação da versão 0.17.0 em 02/01/2027

- [x] Conferir Android 27, iOS 39, notas em 27 localidades do Google Play e oito da App Store, três roteiros do TestFlight e política de privacidade. A [CI da preparação](https://github.com/ricagames-studio/PlayTable/actions/runs/53251754914) passou no commit `8984271`.
- [x] Publicar a atualização de atividade da TV e do portal com as salas em execução. A API de atividade devolve a lista pública e um indicador de presença. Não divulga a quantidade ou a identidade dos participantes.
- [x] Conferir as três páginas do portal nos três idiomas no Chrome. Verificar 12 caminhos HTTP, 45 leitores com 257 posições e a [prova por WSS dos 45 jogos](RICAGAMES_TV_45.md).
- [ ] Concluir a [validação física](app-store-connect/physical-device-qa.md) da versão assinada e os testes com controle remoto de TV. A preparação não distribui o aplicativo.

## Atualização dos 45 jogos em 01/01/2027

- [x] Publicar os leitores web e os serviços de TV e de salas. As duas verificações anteriores à troca encontraram zero conexões, jogadores e espectadores. Cópias para retorno e registro técnico ficam no guia de operação do RicaGames.
- [x] Abrir a versão do domínio de produção no Chrome e montar as 45 mesas com as 257 posições de teste, carregadas em memória no navegador. Confirmar 28 modalidades que podem ser listadas e 17 exclusivas de convite. Oito rotas responderam HTTP 200, sem erros de página.
- [x] Em produção, abrir uma sala temporária de Sinuca com dois clientes sintéticos. Esperar os dois aceites, comparar três posições por WSS e conferir o fechamento 4410 quando um dos participantes retirou a autorização.
- [x] Abrir um convite privado temporário de Sudoku no Chrome. Conferir a atualização da mesa, a ausência do convite no catálogo, a remoção do tabuleiro e HTTP 410 após encerrar. O servidor confirmou cinco estados entregues, duas revogações e zero sessões e espectadores restantes.
- [x] Validar localmente as 257 posições em quatro resoluções no Chrome, Firefox e WebKit. Exercitar o leitor, a recarga, os idiomas, o canal, a arena e o pareamento em seis resoluções nos três motores. Conferir os testes de integração de [45 jogos](RICAGAMES_TV_45.md) e a [CI do PlayTable](https://github.com/ricagames-studio/PlayTable/actions/runs/53088748091) no commit `de27d61`.
- [ ] Completar os cenários de partida de cada título da [matriz de aceite](RICAGAMES_TV_JOGOS.md). Os dois fluxos iniciais foram complementados por transmissões dos 45 jogos com posições de teste. Os cenários de partida completa continuam separados.

| Serviço atualizado | SHA-256 |
|---|---|
| ricagames-tv | `4c0c0691e4d3277811dacd41218092e01c5363e41a0c8631d019e1186cd73982` |
| playtable-rooms | `461874e125c6ed5e8cb4764b2769d2ec3c8ef5883626eb474b31c7150f27ef22` |

A lista de artefatos no fim deste documento identifica a publicação anterior. Só os dois executáveis acima foram substituídos nesta atualização.

## O que está disponível

- [x] Em 01/01/2027, publicar o menu da TV no [RicaGames](https://games.ricasolucoes.com.br/) e o botão na [página do PlayTable](https://games.ricasolucoes.com.br/games/playtable). Verificar a página inicial, o catálogo e o PlayTable em português, inglês e espanhol. As nove páginas responderam HTTP 200 na origem e no Chrome. O botão preservou o idioma nos três percursos.

- [x] Servir a aplicação web e o catálogo por HTTPS, com leitura e publicação por WSS. O endereço funciona em navegador de computador, celular ou TV compatível.
- [x] Ativar a integração com o serviço de salas. Uma partida compatível precisa de um cliente PlayTable que contenha a TV. Todos os participantes precisam concordar. Para aparecer no catálogo, todos também precisam permitir a listagem.
- [x] Confirmar uma sala privada de Quatro em Linha no domínio real com dois clientes sintéticos e um leitor independente. Em uma segunda sala, executar o PlayTable em dois processos Godot com perfis descartáveis. Conferir as 42 casas no Chrome contra os dois jogadores depois de cada uma de seis jogadas e confirmar que o tabuleiro desapareceu ao revogar. Ninguém ocupava uma cadeira na hora da atualização.
- [x] Conferir o acompanhamento privado de simulações no serviço publicado. O convite é temporário, revogável e fica fora do catálogo.
- [ ] Distribuir a nova versão dos clientes PlayTable. A atualização dos serviços não acrescenta o botão de TV a uma instalação antiga.
- [ ] Validar hardware real, controle remoto e suspensão em Smart TV. As medições abaixo usam navegadores automatizados no macOS. O aplicativo de TV e as lojas continuam separados.

## Recorte das simulações

Esta seção registra a publicação do protocolo v1. Para o cliente v2, que inclui a vista da mesa mediante consentimento, consulte a [matriz atual](RICAGAMES_TV_JOGOS.md). A evidência abaixo vale para os artefatos identificados neste relatório.

As sete cenas usam uma sessão optativa por link. A tela mostra a modalidade e uma das fases de espera, rodada em andamento ou rodada concluída. Não há câmera, captura de tela, histórico público, nome do jogador, identificador da mesa, operação financeira, saldo, escolhas, cartas ou resultado. Quem tem o link pode repassá-lo enquanto estiver ativo. Encerrar, sair da cena ou suspender o aplicativo encerra o acompanhamento. Para compartilhar em outro aplicativo no celular, observar que a suspensão pode invalidar o convite antes do envio.

O emissor nativo inicia em `/api/tv/v1/private` com aceite explícito. O serviço valida a lista de campos, gera o identificador opaco e mantém a credencial da fonte somente no servidor. Cada atualização contém apenas a fase. O navegador recebe a versão, a categoria fixa, a geração, a sequência, a modalidade e a fase. A sessão dura no máximo 30 minutos, com renovação a cada 3 segundos e expiração após 10 segundos sem contato. A tela descarta o estado nos encerramentos 4408 e 4410.

As duas sessões adicionais do Claude Opus via terminal foram `319cd4ca-dadc-4f9b-a8d9-0d6ea9ab6755` para o serviço e `f16d6e86-0305-4aec-ac3e-381c108573f0` para o cliente. A revisão incluiu revogação no leitor, limites de processo, transporte, estado do perfil e controle de acesso.

## Evidência dos testes

| Escopo | Resultado |
|---|---|
| jogos-core | 31 testes Python, 23 testes Rust e seis de instalação do núcleo nativo opcional, 107 testes GUT com 398 asserções, 452 verificações de espectador e 482 de replay. No encerramento do GUT, o Godot registrou 140 instâncias de ObjectDB e três recursos em uso |
| PlayTable | 36 testes Python, 57 documentos e 493 links locais conferidos, quatro checagens de rastreabilidade, 59 testes Rust de salas, 110 do motor e 18 do servidor na base atualizada. O teste extra de desempenho de xadrez marcado como ignorado também passou em execução separada |
| RicaGames | 69 testes Rust da TV, 164 testes JavaScript e um teste unitário isolado de links do portal. Formatação e Clippy da TV passaram |
| PlayTable e jogos-core | Doze scripts Godot de transmissão, privacidade, controles, projeções, rede local, replays e consentimento. O ensaio de dez tabuleiros conferiu 72 estados de ponta a ponta |
| Perfil de quem assiste | Comparação profunda antes e depois da leitura na rede local e de um replay completo. XP, nível, sequências, progresso, missões, conquistas e carteira permaneceram iguais. O replay passou nas 248 verificações |
| Simulações | 165 verificações de protocolo e controles, além de 348 nas sete cenas reais. Sete convites, 21 estados e sete revogações no percurso local Godot → TV → leitor. Nova execução das sete modalidades com estados sintéticos do emissor Godot e Chrome no endereço publicado. Todas as 21 fases apareceram e os sete encerramentos retiraram a visualização |
| Rede de jogos | Damas, Dominó e Truco Paulista com interrupção na LAN e no servidor. Stop e Uno com saída do anfitrião. Passaram também os cenários de seis clientes em Roleta, Dragão x Tigre e Dados do Blefe e a recuperação dos quatro modos individuais após reinício do serviço de teste |
| Navegadores locais | Chrome, Firefox e WebKit em seis dimensões entre 390 × 844 e 1920 × 1080. Partida, recarga, idiomas, canal, arena, pareamento, convite e retirada do consentimento |
| Domínio publicado | Os três navegadores abriram TV, página de jogo, canal e arena com HTTP 200. Na sala temporária, três estados coincidiram com o emissor. A sessão privada sintética também passou pelas três fases. Os dois convites ficaram fora da lista. Ambos fecharam o leitor com 4410 e passaram a responder HTTP 410 para a consulta de estado |

### Suíte completa do PlayTable

**Resultado final em 01/01/2027.** Passaram os 1.314 testes dos 89 scripts com 51.399 asserções e zero falhas no XML do GUT. A execução levou 385,231 segundos e incluiu os oito testes da cena do Giro de Palavras e a regressão do cartão sem capa. O teste de conexão inválida provocou a recusa de cabeçalho pelo WebSocket, prevista e conferida pelo teste. Não houve erro de script. O GUT relatou 66 nós órfãos. No encerramento, o Godot informou 1.196 instâncias de ObjectDB, 24 recursos e identificadores de renderização em uso. A origem desses avisos ainda precisa ser isolada.

Na primeira execução do GUT 9.7.1 com Godot 4.7.2, 1.280 de 1.286 testes passaram. A camada do próprio GUT interceptou o toque em Damas. O modo compacto corrigiu a sobreposição e a repetição de toque e pôquer passou nos 39 casos. O General verificava a medida de retrato em uma janela de 960 × 960. As asserções de 88 px agora usam um viewport de 720 × 1280. Um teste novo cobre as dez categorias no modo compacto de 1706 × 960. Os 33 testes do General passaram.

O primeiro encerramento informou 66 nós órfãos, 1.173 instâncias ObjectDB e 24 recursos em uso. O GUT mede o conjunto inteiro, inclusive cenas e serviços fora da TV. Na segunda execução, 1.285 dos 1.287 testes passaram. Os dois casos foram a sequência de saltos do Resta Um e a referência da Sinuca nas regras. A execução seguinte incluiu Sinuca e passou em 1.302 dos 1.305 testes. As três divergências eram do Giro de Palavras, que entrou nos arquivos de conquistas, tradução e regras depois que o processo havia carregado o catálogo.

Os testes dos links em três páginas e três idiomas com a TV ligada e desligada passaram em 18 combinações. A verificação de idioma desconhecido passou. As três cópias SQLite de leitura permaneceram idênticas à referência. Na suíte geral do portal, `an_empty_category_says_so` falhou porque os dados locais continham seis jogos de cartas ativos e o teste exige uma categoria vazia. No domínio publicado, a página 99 da categoria de cartas exibiu a mensagem esperada de lista vazia. Os nove testes com inserções não foram executados por falta de autorização individual. Nenhuma migração foi criada ou aplicada.

## Desempenho e recuperação

Em 02/01/2027, o [ensaio comparativo](../tests/spectator/measure.py) usou dois clientes sintéticos, uma sala do protocolo 4 e os binários Rust de desenvolvimento em loopback. Cada execução fez 160 jogadas de Quatro em Linha a 5 Hz. Os dois clientes conferiram a confirmação da sala. Cada revanche com TV exigiu dois novos aceites e outro convite. Os percentis medem o tempo desde o envio até a confirmação no aparelho adversário. A CPU é o tempo acumulado do processo até o encerramento. O pico de memória é residente.

| Cenário | Duração | P50 / P95 / P99 do jogador em ms | CPU das salas | Pico das salas | CPU da TV | Pico da TV |
|---|---:|---|---:|---:|---:|---:|
| Sem TV | 32,01 s | 1,236 / 14,186 / 52,702 | 104,76 ms | 6.176 KiB | — | — |
| Com TV | 32,01 s | 0,914 / 6,748 / 66,057 | 117,92 ms | 6.224 KiB | 400,82 ms | 9.632 KiB |

A TV entregou 3.200 de 3.200 estados, com 599.360 bytes de conteúdo e média de 18.727 bytes/s, sem cabeçalhos. O P95 até o último dos 20 leitores foi 16,961 ms. Depois de desligar a TV, as 16 jogadas seguintes da sala chegaram na ordem esperada. A máquina estava sob carga variável. A diferença de latência entre as duas rodadas não demonstra melhoria. Faltam o orçamento prévio e o ensaio em aparelhos para o aceite definitivo.

Em `RicaGames/rust`, `node tests/tv/loopback.mjs --capacity` entregou os 89.008 estados esperados, somando grupos de 1, 5, 20, 100, 1.000 e 10.000 leitores. No último grupo, cinco transmissões simultâneas entregaram 80.000 estados com P95 entre 568,350 e 767,618 ms por mesa. O pico residente de 1.361.412.096 bytes inclui o gerador. O teste ocorreu fora do ambiente público.

## Verificação após a publicação do portal

Em 01/01/2027, repeti o teste de produção com duas instâncias do PlayTable e o Chrome. Em uma sala temporária de Quatro em Linha, comparei a grade inteira após cada uma das seis jogadas. A mesma posição foi exibida em 1440 × 900, 1920 × 1080, 390 × 844 e 844 × 390. A revogação retirou o tabuleiro. Os dois processos encerraram com código zero, sem erros de script. A transmissão não foi listada.

Durante a revalidação, a base mudou para PlayTable `c986b52` e jogos-core `5cd6837`. A atualização concorrente trouxe Sinuca enquanto o processo do GUT usava o catálogo anterior. O primeiro teste complementar ainda carregava uma extensão nativa sem essa classe. Após a atualização dos recursos e da extensão, os 18 testes de Sinuca e os sete de regras passaram. No Resta Um, o teste de desfazer revelou que uma esfera no ar interceptava o segundo destino. A seleção agora considera a casa lógica durante o salto. Os 24 testes passaram, incluindo a nova asserção que confere o destino antes de pousar.

As quatro partidas de integração do piloto passaram novamente na base atualizada. O leitor retomou no quarto lance nos cenários de Jogo da Velha, conclusão normal, retirada do consentimento e indisponibilidade da TV. O contrato dos dez tabuleiros repetiu as 72 posições. As sete sessões privadas passaram pelas 21 fases e sete revogações.

No Chrome e em curl, os oito endereços de consulta do portal, da TV e do catálogo ao vivo responderam 200. O Cloudflare respondeu 403 a `urllib` com a configuração padrão. O guia de operação do RicaGames discrimina as rotas e os clientes.

A sessão Opus `81b55956-476b-43f3-a7ff-def472024c37` acrescentou [a verificação das sete cenas](../tests/spectator/tv_private_scenes.gd). As telas passaram por consentimento, cópia, encerramento, reabertura e saída. O teste controla as fases dos jogos e usa conexão simulada. As mensagens conferidas continham somente o aceite com modalidade e as mudanças de fase. Nenhuma aposta foi feita e o estado da carteira de teste permaneceu idêntico.

### Revisão do catálogo de 45 jogos

A sessão Opus `d74215e7-56bf-44bf-a8b5-72ab81715722` acrescentou a projeção local do Giro de Palavras na E13. A revisão incluiu a cena real, a abertura de uma casa por dica e a troca das respostas, das pistas e do saldo sem alterar a vista. A suíte dos tabuleiros individuais passou em 331 verificações, a de cartas em 126. Esta projeção não publica dados na rede.

No menu, o carregador de capa podia pedir um caminho vazio antes de o Godot removê-lo no fim do quadro. A sessão Opus `772c1698-5cd2-4d8f-aff3-fe93a45d445b` corrigiu o processamento durante a remoção. O teste de regressão monta um jogo fictício sem imagem, confere a ausência de erro e aciona o cartão. A execução que carregou o menu antes dessa correção passou em 1.303 de 1.305 testes. Depois da correção, os 102 testes das seis suítes de cartão, menu, catálogo, palavras cruzadas, conquistas e regras passaram com 2.985 asserções.

## Operação

O host compartilhado tem menos de 1 GiB de RAM. A unidade de produção limita a TV a 50 transmissões e 500 leitores no total, com 80 MiB de memória preferencial e 112 MiB como teto. A primeira tentativa de publicação reverteu na verificação do proxy. A repetição esperou a recarga, validou os hashes, comprovou a ausência de conexões nas salas e só então reiniciou o serviço. Na conferência posterior havia zero jogadores, zero salas e zero reinícios automáticos da TV. O procedimento de retorno fica em `RicaGames/rust/RICAGAMES_TV_OPERACAO.md`.

As referências locais na montagem eram PlayTable `a10aa43`, RicaGames `423c8ed` e jogos-core `d092ec8`, com alterações locais. Os hashes dos artefatos identificam exatamente o que foi instalado. A conferência no host após a publicação do portal verificou os sete arquivos, os quatro serviços ativos, nenhuma sessão restante dos testes e nenhum reinício automático da TV.

| Artefato publicado | SHA-256 |
|---|---|
| ricagames-tv | `afb0107a33b565816208393937734270aa1f3fc24b4c4ceb21930077015cc914` |
| ricagames-tv.service | `f482eaf394f0b061ef362ae0f4805a5febdfb72c981760260316460ce1ac4895` |
| playtable-rooms | `40140c24c95f8a5ecf9d085434baa840ec84d41027a188ada9dfe21c1a6cfe3b` |
| nginx-locations.conf | `8a188b3be700e569c806be9fe7e827e4ff25278a5f236ecdfcf38b8ff279a46c` |
| ricagames | `5165e25d6cc718082830f2ec57d2beb0cbdcefc55112c1c3cfdce1b4081c086d` |
| show.html | `cf0948aac9e910c41cbacdc8c7116d942cfc3be9d3d25cd988e984b9d4248074` |
| app.html | `04fa132b7df4341f1c265ff94c7b63d937bcbf2959ada30f712bf570b537d0cf` |
