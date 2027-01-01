# Giro de Palavras

[Catálogo](../CATALOGO_JOGOS.md) · [Treine seu cérebro](../GAMIFICACAO.md#treine-seu-cérebro) · [Vocabulário e créditos](../../rust/src/crosswords/CREDITS.md)

Em **Jogos**, procure por **Giro de Palavras** ou **palavras cruzadas**. A campanha e as definições são em português. Os controles e as regras acompanham o idioma do PlayTable.

## Primeira partida

1. Deslize de **M** para **A** e termine em **R**. Solte para preencher MAR. Cada tentativa precisa de pelo menos três peças. Durante o gesto, volte até a peça anterior para desfazer a última letra. Também dá para tocar nas letras uma por uma e confirmar no centro.
2. Ligue **A**, **R** e **O**. ARO rende moedas como palavra extra. Repetir uma palavra não altera o saldo.
3. Toque no **A** de MAR para ler as pistas de MAR e AMOR. Consultar uma pista é grátis. O botão **Dica** revela uma letra por 12 moedas, dando preferência à palavra consultada. Toque no centro da roda sem letras selecionadas para embaralhar.
4. Complete AMOR e RAMO. Consulte as grafias em **Dicionário** ou avance. A roda ignora os acentos e usa C no lugar de Ç. Por exemplo, SOFA vale SOFÁ. Cada peça pode ser usada uma vez por tentativa.

## Recompensas

Comece com 36 moedas de dica. Cada resposta vale uma moeda, cada extra vale três e concluir uma fase rende mais cinco. A sequência acrescenta uma moeda por acerto anterior, até quatro por palavra. Um erro ou uma dica interrompe a sequência.

Toque no saldo para assistir à prévia opcional de oito segundos de um jogo do PlayTable. A cada fase, a demonstração alterna entre Caça-Palavras, Sudoku e Jogo da Memória. Ela usa as peças desses jogos e funciona em modo avião. Assistir até o fim rende 24 moedas. Fechar antes cancela o crédito.

Os bônus aparecem no primeiro acerto da grade a partir da segunda fase. O OVNI rende seis moedas por um toque em dez segundos. A dinamite rende oito se você acertar outra palavra da grade em até três tentativas. O monstro rende dez por dois toques em dez segundos. Perder um bônus permite continuar normalmente.

## Placar, treino e retomada

Cada resposta da grade vale dois pontos por letra, mais o bônus de sequência de zero a quatro. Se uma dica revelou qualquer casa da palavra, cada letra dessa resposta vale um ponto. Uma dica em um cruzamento afeta as duas respostas que ainda faltam. A palavra extra vale sempre dois pontos e aumenta a sequência para a próxima resposta.

**Exemplo da primeira fase** · Comece com 36 moedas e siga esta ordem sem usar dicas, ver prévias ou errar.

| Jogada | Pontos da jogada | Saldo de dicas |
|---|---:|---:|
| MAR | 6 | 37 |
| ARO (extra) | 2 | 41 |
| AMOR | 8 + 2 | 44 |
| RAMO e conclusão da fase | 8 + 3 | 53 |

O resultado é **29 pontos de placar e 41 de treino**. As três respostas da grade dão nível de treino 1. Some 2 pelo nível e 10 pela vitória ao placar. Veja a [fórmula completa](../GAMIFICACAO.md#treine-seu-cérebro) para erros e limites. A primeira vitória libera **Primeiro giro** (100 XP base). Usar uma dica impede a vitória perfeita, mas ainda permite ganhar treino. As moedas de dica só valem na campanha.

Ao sair durante a fase, retome no mesmo aparelho. Se a fase já terminou, reabrir o jogo leva à próxima sem repetir o crédito da vitória. Na fase 21.000, o resumo permanece disponível e **Jogar desde o início** volta à primeira fase com o saldo de dicas atual.

## O que aparece na TV

Jogar e consultar o dicionário funcionam offline. Nas versões com [TV por convite](../RICAGAMES_TV_JOGOS.md), **Permitir por link** inicia o compartilhamento pela internet. Quem recebe o link pode repassá-lo enquanto estiver ativo. Use **Parar** para encerrar.

A [projeção do Giro](../../core/spectator/TVSolo.gd) mostra o formato da grade, as casas abertas por dica ou por acerto, a quantidade de respostas encontradas, o total de respostas e o placar. Letras, roda, definições, soluções, extras e saldo de dicas ficam no aparelho. Para conferir, abra uma casa com uma dica e compare a tela do jogador com a do espectador.

## Campanha offline

| Fases | Peças | Respostas |
|---|---:|---:|
| 1 a 45 | 4 | 3 |
| 46 a 475 | 5 | 4 |
| 476 a 2.800 | 6 | 5 |
| 2.801 a 7.800 | 7 | 6 |
| 7.801 a 14.200 | 8 | 7 |
| 14.201 a 17.200 | 8 | 8 |
| 17.201 a 21.000 | 9 | 9 |

O [motor Rust](../../rust/src/crosswords/mod.rs) incorpora o [dicionário](../../rust/src/crosswords/pt.tsv) e as [grades](../../rust/src/crosswords/levels.txt) na extensão. Cada linha de fase começa pela ordem das peças e continua com as respostas, orientação horizontal ou vertical e coordenadas x e y em hexadecimal, a partir de zero. Cada grade cabe em 11 × 11. A [cena](../../games/palavras_cruzadas/CrosswordsGame.gd) guarda o progresso em `crosswords_pt_v1`. Para trocar a ordem das grades ou a grafia das respostas, preserve a correspondência dos índices dos salvamentos existentes ou crie uma nova edição da campanha.

### Preparação e testes

A compilação normal só usa as duas tabelas versionadas. Para preparar uma nova edição, o [filtro editorial](../../tools/crosswords/lexicon.py) lê o arquivo local do Wiktextract e requer `wordfreq==3.1.1`. Revise o resultado antes de substituir `pt.tsv`. O [gerador](../../tools/crosswords/campaign.rs) usa apenas a biblioteca padrão de Rust. Estes comandos conferem a reprodutibilidade em uma pasta temporária.

```sh
saida="$(mktemp -d)"
rustc --edition=2024 -O tools/crosswords/campaign.rs -o "$saida/gerar"
"$saida/gerar" > "$saida/fases.txt"
cmp "$saida/fases.txt" rust/src/crosswords/levels.txt
cargo test --locked --manifest-path rust/Cargo.toml --lib crosswords
scripts/build_casino.sh
tools/test_only.sh test_crosswords test_catalog test_coin_games test_hub
tools/one_godot.sh giro -- --path . -s tools/crosswords/showcase.gd -- "$saida"
```

O [teste nativo](../../rust/src/crosswords/tests.rs) reconstitui todas as sequências horizontais e verticais, verifica a conectividade, rejeita conjuntos de respostas ou rodas repetidos e joga uma palavra extra e todas as respostas em cada fase. O [teste de cena](../../tests/gdscript/integration/test_crosswords.gd) usa toque e mouse simulados e confere o progresso. O [roteiro visual](../../tools/crosswords/showcase.gd) abre fases específicas em perfil temporário. No aparelho, confira também o teclado na pesquisa, a retomada após segundo plano, os bônus e o modo avião.
