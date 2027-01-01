# Play Games · Eventos e placares

[Gamificação](../GAMIFICACAO.md) · [Checklist](play-console-checklist.md) · [Matriz de conquistas](achievement-matrix.md)

Os CSVs de [eventos](game-stats/PlayerGameEvent.csv) e [progressão](game-stats/ProgressionStatConfig.csv) são referências de configuração. A marca `PUBLISHED` em um arquivo local não comprova publicação ou recebimento de dados no Console.

## O que o código solicita

O [PlayGamesManager](../../core/services/PlayGamesManager.gd) resolve os identificadores no [mapa](../../core/configs/play_games_ids.json). A chave sem ID externo fica sem envio. O nível de perfil é a métrica proposta no CSV de progressão. Os placares globais declarados pelo aplicativo são XP total, vitórias, sequência e ELO.

| Evento interno | Nome simbólico no CSV | Origem |
|---|---|---|
| `EV_MATCH_PLAYED` | `event_match_completed` | Conclusão da partida |
| `EV_MATCH_WON` | `event_match_won` | Vitória |
| `EV_LEVEL_UP` | `event_level_up` | Mudança de nível do perfil |
| `EV_QUEST_DONE` | `event_quest_finished` | Missão concluída |
| `EV_ITEM_COLLECTED` | `event_item_collected` | Desbloqueio no [CollectionSystem](../../core/services/CollectionSystem.gd) |

## Como manter a integração

- Ao criar um evento, atualize o código, o mapa, a tabela acima e o CSV. O nome simbólico serve para localizar a linha no CSV. Preencha o mapa apenas com o ID fornecido pelo Console.
- Para placares por jogo, defina a métrica em [LeaderboardSync](../../core/services/LeaderboardSync.gd) e inclua a chave no mapa. Caminho Numérico usa `LB_NUMBER_PATH_SCORE`. Caça-Palavras usa `LB_WORD_SEARCH_SCORE` e [Giro de Palavras](../gameplay/giro-de-palavras.md) usa `LB_CROSSWORDS_SCORE`. Cada um registra o melhor placar de uma grade. O total de treino é separado.
- Ao encerrar uma partida, apenas o recorde pessoal alimenta o placar da modalidade. A fila offline conserva o menor tempo, número de jogadas ou peças restantes nos placares invertidos e o maior valor nos demais. Ela soma ocorrências de eventos e guarda o maior progresso de cada conquista incremental.
- O CI acusa chaves ausentes e informa quantos IDs ainda estão vazios. A publicação e o recebimento dos dados exigem a [validação no Console](play-console-checklist.md).
- As metas de jogos distintos e de primeiras leituras de regras são fixas. Confira os valores na [matriz](achievement-matrix.md) e mantenha as descrições nos três idiomas alinhadas às regras.
