# Gamificação e economia do PlayTable

[Índice](INDEX.md) · [Arquitetura](ARQUITETURA_E_STACK.md) · [Caça-Palavras](gameplay/caca-palavras.md) · [Carteira do cassino](server/cassino.md)

Uma vitória pode mudar vários números. Use **Perfil → Resumo** para consultar o progresso global e **Treine seu cérebro → Jogos** para encontrar as modalidades que contam para a meta. O placar da partida, o treino, o XP e as moedas PT têm cálculos próprios.

## Perfil oficial

Nos aplicativos distribuídos, o [serviço de progresso em Rust](server/progresso.md) decide o XP, as conquistas, as moedas e a classificação. O perfil mostra os dados confirmados pelo servidor. O ranking reúne a posição do jogador e os dez primeiros, com filtros por métrica e por jogo. Consulte o guia do serviço para os requisitos de publicação e a política de dados antigos.

## Referência da simulação local no editor

As seções seguintes descrevem a simulação com o editor desconectado. Os valores dessa simulação ficam fora do perfil oficial.

### O que cada número representa

| Indicador | Como muda | Onde conferir no código |
|---|---|---|
| Placar e recorde | A modalidade define a unidade. Maior pontuação em Caça-Palavras, menor tempo no Campo Minado, menos jogadas em Memória. | [Métricas e direção do placar](../core/services/LeaderboardSync.gd) |
| Dificuldade | O resultado ajusta o próximo nível nos modos elegíveis. Uma partida retomada pode ter começado em outro nível. | [Dificuldade](../core/services/DifficultyManager.gd) e [fim da rodada](../shared/BaseGame.gd) |
| XP do perfil | A base usual é 50 por vitória, 25 por empate ou 15 por derrota. O jogo pode informar outra base. Aplicam-se escala da dificuldade e bônus de vitória perfeita, sequência e primeira vitória do dia. | [Cálculo](../core/services/GamificationManager.gd), [concessão](../core/services/RewardSystem.gd) e [limites](../core/services/SecurityManager.gd) |
| Maestria | Por jogo. Uma partida comum concede 10, uma vitória 50 e uma vitória perfeita 150. A subida de nível pode conceder XP de perfil. | [Maestria](../core/services/MasteryEngine.gd) |
| Liga | Vitória soma 25, empate soma 5 e derrota desconta 15 até o piso da liga. Ao trocar de temporada, o ELO anterior cai pela metade. | [Liga](../core/services/LeagueSystem.gd) e [temporadas](../core/services/LiveOpsManager.gd) |
| Missões e conquistas | As missões mudam por janela diária ou semanal. As conquistas reconhecem condições persistentes. | [Missões](google-play/quests.md), [regras](../core/configs/quests.json) e [matriz de conquistas](google-play/achievement-matrix.md) |
| Coleção e próximos objetivos | Condições de progresso liberam itens. O perfil apresenta o próximo marco. A abertura diária também tem bônus próprio e a sequência pode ganhar proteções. | [Coleções](../core/services/CollectionSystem.gd) e [marcos](../core/services/EngagementManager.gd) |
| Treino | Soma pontos de partidas elegíveis. A meta pode ser cumprida uma vez por data. | [Regras de treino](#treine-seu-cérebro) e [resumo do perfil](../core/telas/PerfilScreen.gd) |
| Moedas PT | Uma conclusão válida de um clássico pode gerar crédito na carteira de simulação. As fichas específicas de uma mesa têm regras próprias. | [Carteira](../core/services/WalletService.gd) e [política de recompensas](../rust/src/economy.rs) |

## Treine seu cérebro

Abra **Início → Treine seu cérebro** para acompanhar a meta e jogar o desafio do dia. Cada dia local oferece um dos dez jogos individuais em rodízio. Vença uma partida que renda pontos nesse jogo para concluir o desafio. A sequência cresce no primeiro treino pontuado de cada dia consecutivo, mesmo abaixo de 100 pontos. Ao pular um dia, o próximo treino inicia outra sequência. Essas duas marcas são pessoais e não concedem XP nem moedas adicionais.

**Por habilidade** mostra pontos de hoje e acumulados para Palavras, Lógica, Números e Memória e atenção. O histórico anterior permanece no total do perfil. A divisão por habilidade começa com a primeira partida pontuada após a atualização. Stop é uma atividade em grupo e fica fora da pontuação individual. O atalho para o último treino abre o próprio jogo, que retoma o progresso quando oferece salvamento.

O perfil mostra **hoje / 100**, total acumulado, melhor treino em uma partida e quantidade de dias em que a meta foi cumprida. O jogador continua acumulando pontos depois de chegar à meta.

| Jogos elegíveis | Regra de treino |
|---|---|
| [Caça-Palavras](gameplay/caca-palavras.md) | Ao concluir a grade com placar positivo, some o placar pessoal, limitado a 200, mais 2 por nível jogado e 10 pela vitória. Desconte 2 por erro, até 20. O mínimo é 1. Duelo também pontua em empate ou derrota, sem o bônus de vitória. |
| [Giro de Palavras](gameplay/giro-de-palavras.md) | Usa a fórmula do Caça-Palavras. A dificuldade de treino vai de 1 a 7 e equivale à quantidade de palavras da grade menos duas. O saldo de dicas pertence apenas à campanha. |
| [Cruzadinha Express](gameplay/cruzadinha-express.md) | Usa a fórmula do Caça-Palavras com nível igual ao número de palavras menos sete. A grade começa com 100 pontos e cada letra revelada custa 5. A miniatura, as partidas em dupla e as partidas com placar zerado não rendem treino individual. |
| [Sudoku](../games/sudoku/), [Memória](../games/memoria/), [Campo Minado](../games/campo_minado/), [Caminho Numérico](../games/caminho_numerico/), [Solitário · Resta Um](../games/solitario/), [Torres de Hanói](../games/hanoi/) e [Onde está o Ás?](../games/onde_esta_as/) | Vitória vale 30 mais 2 por nível jogado. Acrescente 10 quando a modalidade enviar `perfect`. Outros resultados valem zero. |

O filtro em `training_points()` aceita `solo` e `ai`, considera `solo` quando o modo falta e exclui `abandoned` ou `assisted`. A dica normal do Caça-Palavras reduz o valor da palavra e impede uma partida perfeita. Ela ainda permite pontuar. A fórmula usa `training_level` da grade quando disponível, ou recupera o nível jogado por `difficulty - difficulty_delta`.

**Exemplo no Caça-Palavras.** Uma vitória de 52 pontos no nível 3 sem erros rende **68 de treino** (52 + 6 + 10). Se já havia 45 hoje, o perfil passa a 113 e ganha um dia de meta. Se a vitória também foi a primeira no jogo, **Olhar atento** concede 150 XP base. No sétimo dia de meta, **Mente ativa** concede 350 XP base. Esses dias podem ser intercalados. A sequência de dias jogados é outro contador.

**Exemplo no Giro de Palavras.** A [primeira fase com uma palavra extra](gameplay/giro-de-palavras.md#placar-treino-e-retomada) rende 41 de treino e a conquista **Primeiro giro** na primeira vitória. O bônus de sequência da grade recomeça a cada fase.

## Do fim da partida até o perfil

1. [BaseGame](../shared/BaseGame.gd) abre a rodada em `_begin_round()`. No encerramento, `finish_game()` chama `report_match_result()`. Cenas com painel próprio podem reportar diretamente. A trava `_result_reported` impede um segundo crédito na mesma rodada.
2. A cena informa vitória, empate, modo e fatos como `score`, `errors` e `perfect`. O cálculo de treino para exibição é puro. A carteira prepara o resultado antes da emissão de `match_completed`.
3. A [ordem dos serviços](../project.godot) coloca o [GamificationManager](../core/services/GamificationManager.gd) antes dos consumidores do perfil. Ele atualiza o dia, contadores, recordes, treino, sequência e XP. Os demais serviços avaliam o evento e o perfil atualizado.
4. A carteira fecha o resultado após os consumidores, incluindo as recompensas elegíveis da rodada. Reabrir o painel, consultar um replay ou assistir à futura TV deve manter o perfil e a carteira intactos.

## Persistência e diagnóstico

- [PlayerProfile](../core/services/PlayerProfile.gd) mantém `training_today`, `training_points`, `training_best` e `training_days`. A mudança de `daily_date` zera o contador de hoje. A contagem de dias sobe ao cruzar a meta de baixo para cima.
- [CloudSaveSync](../core/save/CloudSaveSync.gd) compara contadores pelo maior valor e descarta `training_today` de outra data. Jogar em dois aparelhos desconectados não garante soma dos dois progressos. A carteira PT tem [diário e sincronização próprios](server/cassino-instalacoes.md).
- [Play Games](../core/services/PlayGamesManager.gd) depende do [mapa de IDs](../core/configs/play_games_ids.json). Um recorde local ou uma conquista na matriz não confirma publicação externa. Os [placares por modalidade](google-play/game-stats-schema.md) usam o recorde da grade.
- **Teste de mudança.** Confira vitória, derrota, empate, assistência, abandono, reabertura, data seguinte, uma segunda partida no mesmo dia e uma tentativa de reportar duas vezes. Rode `tools/test_only.sh test_word_search test_crosswords test_gamificacao test_difficulty test_coin_games test_result_panel` após preparar o [ambiente](../README.md).
