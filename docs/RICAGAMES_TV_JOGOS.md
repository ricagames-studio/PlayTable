# Inventário de jogos e experiência do telespectador

[Plano por etapa](RICAGAMES_TV.md) · [Piloto e QA](RICAGAMES_TV_PILOTO.md)

## Referência da análise

O [catálogo](../core/configs/GameCatalog.gd) em disco, incluindo trabalho em andamento no checkout 9467c51, continha 43 entradas e 27 marcações de rede. A referência Git local origin/master em b5ac24fb continha 44 entradas e 28 marcações, incluindo Sinuca. Isso descreve duas bases de análise, sem afirmar o que está publicado nas lojas. Na revalidação de 01/01/2027, o catálogo local continha 45 jogos, com Sinuca e Giro de Palavras. Dos 45, 28 têm marcação de rede, dez são desafios individuais e sete são simulações. A [publicação web](RICAGAMES_TV_PUBLICACAO.md) descreve o alcance real da transmissão.

A marcação de rede do [GameDefinition](../core/configs/GameDefinition.gd) indica capacidade de jogar. A capacidade de assistir precisa ser definida por modalidade e modo. As sete simulações do cassino têm regras próprias. A segunda entrada de menu para Poker leva ao mesmo jogo.

### O que já foi exercitado

Em 02/01/2027, a [verificação dos 45 jogos](RICAGAMES_TV_45.md) comparou 134 posições em transmissões de teste no domínio público. Cada uma das 45 revogações encerrou a conexão do espectador. No Chrome local, a conferência também cobriu a mudança visual da mesa e a recarga do link. As caixas de partida completa abaixo exigem os cenários específicos de cada modalidade.

A [verificação de 46 jogos](RICAGAMES_TV_45.md) inclui agora a [Cruzadinha Express](gameplay/cruzadinha-express.md). O total passou a 28 jogos de sala e 18 por convite, incluindo os sete simuladores.

A tabela detalhada abaixo mantém o aceite integral por modalidade. A implementação e a validação parcial estão separadas aqui para deixar claro o que se pode testar agora.

| Cobertura local | Modalidades | Evidência e limite |
|---|---|---|
| Partida pela internet simulada em loopback | Quatro em Linha, Jogo da Velha | Dois jogadores e leitor externo (`tests/spectator/pilot.py`). A primeira mesa é restrita por link e a segunda aparece no catálogo. |
| Transporte de tabuleiro | Jogo da Velha, Nim, Damas, Xadrez, Reversi, Mancala, Ludo, Gamão, Senet e Batalha de Dados | Projeções Godot (`tests/spectator/test_tv_boards.gd`) e verificação de contrato (`tests/spectator/board_contract.py`) com 72 posições aceitas em Rust e JavaScript. Os testes usam nove cenas reais e uma mesa controlada de dados. A prova de contrato não cobre partidas completas de todos os jogos. |
| Mesa local e gravação individual | Quatro em Linha | Pareamento LAN, revogação, revanche, replay contra IA em arquivo local. A LAN não fornece um link público. |
| Salas de internet | As 28 modalidades de rede, incluindo Sinuca | O [servidor](../rust/rooms/src/room_tv.rs) exige consentimento por partida. Quatro em Linha tem protocolo próprio. A [seleção de vistas](../core/spectator/TVNetworkView.gd) encaminha as demais aos projetores de tabuleiros, de [informação oculta](../tests/spectator/test_tv_hidden.gd) e de [outras mesas](../tests/spectator/tv_extra.gd). |
| Desafios por convite | Resta Um, Campo Minado, Sudoku, Caça-Palavras, Giro de Palavras, Hanói, Caminho Numérico, Paciência, Spider e Onde Está o Ás? | O [painel de convite](../core/spectator/TVSoloPanel.gd) requer aceite. Confira [tabuleiros](../tests/spectator/solo_tv_boards.gd) e [cartas](../tests/spectator/solo_tv_cards.gd). |
| Simulações por convite | Sete simulações | A [publicação inicial](RICAGAMES_TV_PUBLICACAO.md#recorte-das-simulações) cobriu a fase da rodada. O [cliente v2](../core/spectator/TVSimTable.gd) inclui elementos já revelados na mesa. |

[Registro de execução e restrições](RICAGAMES_TV_EXECUCAO.md)

## Matriz de cobertura

A coluna **Vista** registra a posição filtrada recebida pelo distribuidor e exibida nos três navegadores na [verificação de 01/01/2027](RICAGAMES_TV_45.md). O **aceite integral** exige também os cenários descritos na última coluna e a conferência durante a partida. Nos convites, a vista só fica disponível para quem tem o link.

Cada linha é uma tarefa de integração ou avaliação. A última coluna descreve um teste de aceitação adicional aos cenários comuns. Os lotes são indicativos e podem ser desativados separadamente.

### E04 e E07 · Tabuleiros, trilhas, dados e física

| Vista | Aceite integral | Modalidade | Exibição pública e caso especial |
|---|---|---|---|
| [x] | [ ] | Quatro em Linha | Grade, queda confirmada e quatro casas vencedoras. Recusar coluna cheia sem emitir evento. |
| [x] | [ ] | Jogo da Velha | Células e linha final. Confirmar resultado que passa pelo modal próprio. |
| [x] | [ ] | Nim | Pilhas e remoções. Verificar quantidade após cada jogada e última retirada. |
| [x] | [ ] | Damas | Sequência de capturas e coroação. Manter a vez durante a captura múltipla. |
| [x] | [ ] | Xadrez | Orientação, relógio quando existir, roque, promoção, captura en passant, xeque, mate e empate. Sem avaliações privadas. |
| [x] | [ ] | Reversi | Aplicar todas as viradas de uma jogada de forma coerente. Verificar passe obrigatório. |
| [x] | [ ] | Mancala | Distribuição de sementes, captura e turno extra. Reconciliar os totais. |
| [x] | [ ] | Ludo | Cor, cadeira, dado público, percurso, captura e chegada. Trocar responsável sem repetir a rolagem. |
| [x] | [ ] | Gamão | Dados, movimentos, barra e saída. Testar jogada composta e duplas. |
| [x] | [ ] | Senet | Sorteio revelado, caminho, troca de peças e chegada. Ocultar sorteios seguintes. |
| [x] | [ ] | Batalha de Dados | Rodada, dados liberados e pontuação. Atualizar todos os lados antes do placar final. |
| [x] | [ ] | [Sinuca](gameplay/sinuca.md) | Mesa, tacada, trajetórias, correção após repouso, bolas encaçapadas e falta. Isolar as mesas da Copa e distinguir eliminado interno de visitante externo. |

Avaliar `PoolGame.watch_table` e `PoolTournament` antes de implementar seleção externa. A visualização interna de outra mesa por quem já está na Copa não concede permissão para transmitir publicamente. Medir o custo por mesa e recuperar uma posição física consistente após troca de câmera.

### E07–E08 · Ocultação, mãos e respostas

| Vista | Aceite integral | Modalidade | Exibição pública e caso especial |
|---|---|---|---|
| [x] | [ ] | Dominó | Pedras jogadas, pontas, quantidades e equipes. Nunca enviar pedras nas mãos ou no monte. |
| [x] | [ ] | Batalha Naval | Tiros confirmados e resultados conhecidos. Nunca encaminhar o pacote de frota de [BattleshipGame](../games/batalha_naval/BattleshipGame.gd). |
| [x] | [ ] | Memória | Cartas abertas durante o intervalo permitido e pares conquistados. Retomar com as demais fechadas. |
| [x] | [ ] | Jogo de Cores & Cartas | Descarte, cor efetiva, contagens e efeitos. Não revelar compra ou ordem do baralho. |
| [x] | [ ] | Truco Paulista | Equipes, viradas públicas, pedidos, respostas e pontos da mão. Testar mão especial sem abrir cartas privadas. |
| [x] | [ ] | Truco Mineiro | Mesmo componente visual com regras e valores próprios. Conferir escalada da rodada. |
| [x] | [ ] | Fodinha | Palpites públicos, vazas e pontos. Verificar ordem e encerramento. |
| [x] | [ ] | Blackjack | Cartas abertas e total permitido. Esconder carta fechada e total que a revele. |
| [x] | [ ] | Sete e Meio | Apenas as cartas liberadas pela mesa. Preservar o que fica oculto até a decisão. |
| [x] | [ ] | Poker Texas Hold’em | Mesa e ações visíveis, sem fichas ou valores. Abrir somente cartas efetivamente mostradas. Descarte permanece secreto. |
| [x] | [ ] | Cacheta | Descarte e jogos baixados. Manter compra e mão privadas. |
| [x] | [ ] | Pife | Quantidades e combinações publicamente baixadas. Testar batida e resultado. |
| [x] | [ ] | Buraco | Equipes, jogos, canastras e pontuação. Verificar aquisição do morto sem revelar seu conteúdo. |
| [x] | [ ] | Dados do Blefe | Quantidades, declarações e dados após o desafio. Diferenciar sala comum e serviço de mesa, conforme o modo. |
| [x] | [ ] | Purrinha | Palpites e soma na revelação. Não enviar valores individuais antes dela. |
| [x] | [ ] | Stop | Categoria, tempo e progresso. Respostas apenas após fechamento e política de conteúdo. Sem moderação, mostrar somente placar agregado. |

### E13 · Dez jogos sem a marca de rede

Usar uma fonte individual voluntária, com transferência desligada por padrão. Distinguir tentativa casual, treino e recorde verificado. O modo pessoal continua utilizável sem internet.

| Vista | Aceite integral | Modalidade | Exibição pública e caso especial |
|---|---|---|---|
| [x] | [ ] | Resta Um | Saltos, peças restantes e desfazer autorizado. Reproduzir o caminho correto após desfazer. |
| [x] | [ ] | Campo Minado | Casas reveladas, bandeiras e relógio. Ocultar minas ainda desconhecidas. |
| [x] | [ ] | Sudoku | Grade visível, progresso e tempo. Excluir solução e anotações privadas. |
| [x] | [ ] | Caça-palavras | Letras visíveis e palavras já encontradas. Preservar posições ainda não reveladas. |
| [x] | [ ] | [Giro de Palavras](gameplay/giro-de-palavras.md#o-que-aparece-na-tv) | Conferir a forma da grade, as casas abertas, a contagem de respostas e os pontos. Trocar letras, pistas e saldo sem alterar a vista. Validar a revogação no aparelho de quem assiste. |
| [x] | [ ] | Torre de Hanói | Discos, pinos, movimentos válidos e tempo. Verificar conclusão. |
| [x] | [ ] | Caminho Numérico | Células conhecidas e trajetória. Não entregar solução futura. |
| [x] | [ ] | Paciência | Pilhas, descarte e cartas abertas. Não revelar estoque ou faces ocultas. |
| [x] | [ ] | Paciência Spider | Colunas, movimentos e sequências completas. Ocultar faces fechadas. |
| [x] | [ ] | Onde Está o Ás? | Animação pública e escolha. Remover da atualização qualquer marcador de localização secreta. |

### E13 · Sete simulações com acompanhamento por convite

- [x] Entregar o acompanhamento da fase da rodada nas sete cenas. O [contrato privado](../core/spectator/TVPrivateProtocol.gd) distingue a v1, limitada à modalidade e à fase, da v2, com a vista dos elementos já revelados. As caixas abaixo registram o aceite por modalidade.

Revisar [regras do cassino](server/cassino.md), restrições de público e a [política de privacidade](../PRIVACY_POLICY.md). Observar uma rodada dentro de uma mesa existente não equivale a transmiti-la a um público externo. A decisão pode ser manter a modalidade desligada.

| Vista | Aceite integral | Modalidade | Limite a avaliar |
|---|---|---|---|
| [x] | [ ] | Roleta Americana | Resultado somente após liberação pela mesa. Sem escolhas ou saldos individuais. |
| [x] | [ ] | Keno | Números públicos já sorteados. Sem informações futuras. |
| [x] | [ ] | Baccarat | Cartas abertas e desfecho. Sem carteira. |
| [x] | [ ] | Caça-níqueis | Somente apresentação autorizada da rodada encerrada. |
| [x] | [ ] | Roda da Fortuna | Segmento liberado no instante correto. |
| [x] | [ ] | Dragão x Tigre | Par revelado pelo servidor no tempo correto em todos os leitores. |
| [x] | [ ] | Video Poker | Mostrar apenas as faces que já viraram. Excluir fichas, descarte futuro e marcações de retenção. |

## Experiência no PlayTable

### Acesso e controle

| Tela | Ação do jogador | Resultado observável |
|---|---|---|
| Início | Abrir RicaGames TV | Ver partidas disponíveis ou programação alternativa |
| Criar sala | Escolher quem joga e, separadamente, quem assiste | Começar com transmissão desligada |
| Confirmação | Aceitar ou recusar audiência, gravação e destaques | A partida continua mesmo com TV recusada |
| Mesa | Abrir indicador discreto de transmissão | Ver alcance, contagem, compartilhar, conectar TV e encerrar |
| Amigos | Selecionar Assistir em um convite válido | Ver somente as partidas autorizadas |
| Observação | Girar, ampliar, usar som e consultar regras | Mudar só a apresentação local |
| Fim | Rever, compartilhar trecho ou jogar | Usar nova sessão e permissões se iniciar outra disputa |

### Sala de Estar

1. A TV apresenta um código de pareamento. O anfitrião confirma a tela e escolhe a partida.
2. Cada celular mostra apenas a própria mão e seus comandos. A TV recebe mesa, peças abertas, ações, placar e vez.
3. Encaminhar áudio coletivo para a TV e manter avisos individuais e vibração no celular. Evitar duplicação de som.
4. Em LAN, validar descoberta e abertura com internet desligada. Se o dispositivo depender do portal para iniciar, registrar essa limitação. Nunca publicar a mesa doméstica automaticamente.
5. Ao desconectar ou revogar, fechar a visão compartilhada. Os jogadores mantêm suas cadeiras.

### Como integrar cada cena

- [ ] Registrar modos de produção, tipo de visualizador, restrições, suporte a replay, tela coletiva e versão mínima.
- [ ] Gerar uma posição pública de referência, uma transição aceita, outra recusada e o resultado final. Incluir abandono e empate onde existirem.
- [ ] Reutilizar a mesma origem de regras para ações locais, remotas e automáticas. Emitir somente após aceitação e nunca em duplicidade pelo fim de uma animação.
- [ ] Capturar a projeção a partir de uma perspectiva neutra. Mapear lado de jogo para cadeira a cada revanche.
- [ ] Testar conteúdo do pacote antes da exibição. Verificar que o arquivo de replay, a miniatura e as estatísticas não revelam segredos adicionais.
- [ ] Rodar o conjunto de rede, a verificação de progresso inalterado e o roteiro do piloto. Registrar quais aparelhos e versões passaram.
- [ ] Liberar por modalidade e manter opção de desligar somente essa integração.
