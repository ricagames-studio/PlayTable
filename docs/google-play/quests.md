# Missões Diárias e Semanais (Quests)

O PlayTable possui um sistema rotativo de Quests focado na geração de loop diário e variação de exploração. O catálogo vive em `core/configs/quests.json` e é interpretado por `core/services/QuestEngine.gd`.

## Categorias de Missões

Cada entrada do catálogo tem `id`, `type`, `target` e `xp`; três entradas (`d_board_2`, `d_cards_2`, `w_win_all_cat`) têm também `category`. A coluna "Regra (type)" traz o valor de `type` do JSON, mais uma frase curta explicando o que ele conta.

### Diárias (11)

| ID | Regra (type) | Alvo (target) | XP | Ciclo | Categoria |
| --- | --- | --- | --- | --- | --- |
| `d_play_3` | `play` — jogar partidas, qualquer jogo | 3 | 300 | Diária | — |
| `d_play_5` | `play` — jogar partidas, qualquer jogo | 5 | 450 | Diária | — |
| `d_win_1` | `win` — vencer partidas | 1 | 400 | Diária | — |
| `d_win_3` | `win` — vencer partidas | 3 | 700 | Diária | — |
| `d_distinct_2` | `distinct_games` — jogar jogos diferentes | 2 | 350 | Diária | — |
| `d_distinct_3` | `distinct_games` — jogar jogos diferentes | 3 | 550 | Diária | — |
| `d_board_2` | `win_category` — vencer partidas de uma categoria | 2 | 500 | Diária | board |
| `d_cards_2` | `win_category` — vencer partidas de uma categoria | 2 | 500 | Diária | cards |
| `d_fast_1` | `fast_win` — vencer em partida rápida | 1 | 600 | Diária | — |
| `d_perfect_1` | `perfect` — vencer sem erro/derrota parcial | 1 | 800 | Diária | — |
| `d_mastery_100` | `mastery_xp` — subir de nível de maestria | 1 | 400 | Diária | — |

### Semanais (6)

| ID | Regra (type) | Alvo (target) | XP | Ciclo | Categoria |
| --- | --- | --- | --- | --- | --- |
| `w_play_20` | `play` — jogar partidas, qualquer jogo | 20 | 2000 | Semanal | — |
| `w_win_10` | `win` — vencer partidas | 10 | 2500 | Semanal | — |
| `w_distinct_6` | `distinct_games` — jogar jogos diferentes | 6 | 2200 | Semanal | — |
| `w_win_all_cat` | `win_category` — vencer partidas de uma categoria | 5 | 2400 | Semanal | board |
| `w_mastery_800` | `mastery_xp` — subir de nível de maestria | 2 | 2600 | Semanal | — |
| `w_perfect_3` | `perfect` — vencer sem erro/derrota parcial | 3 | 3000 | Semanal | — |

## Rotação e Ciclo de Vida

- O [QuestEngine](../../core/services/QuestEngine.gd) seleciona 3 das 11 missões diárias e, com a opção semanal ativa, 2 das 6 semanais. As quantidades vêm do [catálogo](../../core/configs/quests.json).
- O lote diário usa a data local. O semanal usa blocos de sete dias calculados pelo tempo Unix, com virada na segunda-feira UTC. Reabrir o aplicativo na mesma janela mantém a seleção.
- Apesar do nome `mastery_xp`, o motor soma uma unidade por evento `mastery_leveled`. O XP bruto da partida não é o valor desse incremento.

Uma missão concluída emite `quest_completed` no [barramento](../../core/services/GameEventBus.gd). O envio de `EV_QUEST_DONE` depende do [mapeamento do Play Games](game-stats-schema.md). A [meta de treino](../GAMIFICACAO.md#treine-seu-cérebro) tem contador próprio e independe do sorteio de missões.
