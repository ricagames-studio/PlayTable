# Caça-Palavras

[Catálogo](../CATALOGO_JOGOS.md) · [Treine seu cérebro](../GAMIFICACAO.md#treine-seu-cérebro) · [Índice](../INDEX.md)

Em **Jogos**, procure por **Caça-Palavras** ou digite `caca palavras`. Abra a ficha e toque em **Jogar**. O botão **?** reabre as regras. O jogo funciona offline com a extensão nativa.

## Como jogar

- **Solo.** Encontre todas as palavras da lista, sem relógio. Arraste de uma ponta à outra em qualquer sentido ou toque nas duas extremidades. Soltar fora da grade cancela. Uma repetição não pontua nem conta como erro.
- **Duelo.** Você começa. A cada acerto, Clara pode marcar uma palavra ainda livre. A cor identifica quem marcou. Ganha quem fizer mais pontos. A chance de Clara escolher o maior valor cresce com a dificuldade. A disputa é local contra a IA.
- **Pontuação.** Cada letra vale 1. Uma diagonal acrescenta 2. Cruzar uma ou mais palavras já marcadas acrescenta 3 uma única vez. A lista atualiza o valor das palavras livres depois de cada acerto. Uma palavra diagonal de seis letras que cruza outra vale 11.
- **Dicas.** Há três por grade, uma ativa de cada vez. A dica destaca a primeira letra e divide o valor da palavra por dois, arredondando para cima. No exemplo anterior, ela passa a valer 6. Clara evita a palavra com dica enquanto houver outra opção.
- **Temas e retomada.** Trocar o tema inicia uma grade e pede confirmação se já houve acerto ou dica. Alternar entre Solo e Duelo preserva as duas partidas. Ao voltar, retome a grade daquele modo e idioma ou avance após concluir.

## Progressão

| Níveis | Grade | Palavras | Direções usadas para montar a grade |
|---|---|---|---|
| 1–2 | 7 × 7 | 6 | Direita e baixo |
| 3–4 | 8 × 8 | 8 | Acrescenta as duas diagonais descendentes |
| 5–6 | 9 × 9 | 8 | Acrescenta esquerda e cima |
| 7–8 | 10 × 10 | 10 | Oito direções |
| 9–10 | 11 × 11 | 12 | Oito direções |

A lista conserva a grafia. Na grade, **ÂNCORA** aparece como **ANCORA**. Em espanhol, **Ñ** continua distinta de **N**. Os 12 temas são Mar, Floresta, Cozinha, Música, Espaço, Frutas, Viagem, Esportes, Jardim, Cidade, Cores e Clima. Cada tema tem 20 entradas por idioma.

## Manutenção e compatibilidade

| Parte | Responsabilidade |
|---|---|
| [Motor Rust](../../rust/src/word_search.rs) e [ponte nativa](../../rust/src/lib.rs) | `PlayTableWordSearch` gera a grade pela semente, verifica uma única posição válida por palavra escolhida, valida extremos, calcula bônus, controla turnos e reconstrói a partida. |
| [Vocabulário](../../rust/src/words.tsv) | Um bloco por tema, com títulos separados por tabulação e três linhas de palavras em maiúsculas na ordem português, inglês, espanhol. Separar blocos por linha vazia. O arquivo é incorporado ao compilar. |
| [Cena](../../games/caca_palavras/WordSearchGame.tscn) e [controle](../../games/caca_palavras/WordSearchGame.gd) | Tema, modo, dificuldade, salvamento, temporizador de Clara e resultado. Sem a classe nativa, aparece o aviso de indisponibilidade. |
| [Grade](../../games/caca_palavras/WordSearchBoard.gd) e [lista](../../games/caca_palavras/WordList.gd) | Um gesto por vez, descarte do mouse emulado, cancelamento e animação. A lista identifica palavras encontradas e pontos. |
| [Regras](../../core/configs/rules.json) e [textos](../../core/i18n/translations.csv) | Chaves `RULES_WORD_SEARCH_*`, `WS_*`, `GAME_WORD_SEARCH` e `TRAINING_*`. |

O [SaveManager](../../core/save/SaveManager.gd) guarda `word_search_duel` e `word_search_v1_<idioma>_<solo|duel>`. Os idiomas usam 0, 1 e 2 na ordem acima. A receita guarda idioma, tema, nível, modo e semente. O motor reaplica dicas e acertos e recupera a contagem de erros. Remove-se a partida ao terminar. Se a restauração falhar, o jogo começa outra.

**Ao mudar o gerador ou a ordem das palavras**, teste uma receita da versão anterior. Alterar o vocabulário pode mudar a grade reproduzida para a mesma semente. Preserve a versão compatível ou defina a transição do salvamento antes de distribuir.

## Validação

```sh
scripts/build_casino.sh
cargo test --locked --manifest-path rust/Cargo.toml --lib word_search
tools/test_only.sh test_word_search
```

O teste nativo combina três idiomas, 12 temas, dez níveis e quatro sementes, totalizando 1.440 grades. O [teste de integração](../../tests/gdscript/integration/test_word_search.gd) cobre mouse, toque, segundo dedo, cancelamento, dicas, retomada, duelo, pontuação, conquistas e layout.

Para testar no aparelho, encontre uma palavra, use uma dica, saia e reabra. Confira uma palavra marcada e duas dicas restantes. Gire a tela, alterne o modo, volte, conclua e compare a recompensa com o perfil. Teste o próximo nível e repita em outro idioma. Em uma futura [transmissão](../RICAGAMES_TV_JOGOS.md), mostre as letras públicas e acertos. Exclua a semente, o histórico privado e as coordenadas das respostas pendentes.
