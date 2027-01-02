# Cruzadinha Express

[Catálogo](../CATALOGO_JOGOS.md) · [Treine seu cérebro](../GAMIFICACAO.md#treine-seu-cérebro) · [Créditos do vocabulário](../../rust/src/crosswords/CREDITS.md)

Abra **Treine seu cérebro → Palavras → Cruzadinha Express** ou procure o nome em **Jogos**. As pistas e respostas são em português. Os comandos e a ajuda acompanham o idioma do PlayTable.

## Uma partida de 3 a 6 minutos

Toque numa casa numerada ou em **Pistas**. A seta indica a direção e a faixa informa o tamanho da resposta. Toque novamente na casa onde duas palavras se cruzam para alternar entre elas. Use as setas da faixa para trocar de pista.

Digite no teclado da tela ou no teclado físico. Escreva sem acentos e use C para Ç. O jogo aceita, por exemplo, PAO e mostra PÃO na lista de respostas. No computador, as setas movem o cursor, espaço alterna a direção no cruzamento, Tab avança uma pista, Shift+Tab volta e Enter confere as letras. Não há limite de tempo.

Em **Temas → Miniatura**, digite SOL, depois U e A para completar LUA. O A já começa AMOR. Digite MOR e, por último, AR para terminar MAR. Essa prática tem quatro palavras e pode ser repetida à vontade.

Em **Temas → Dupla no mesmo aparelho**, resolvam a mesma grade com um placar compartilhado. O aviso de vez indica quem deve continuar depois de cada acerto. O progresso fica no perfil do aparelho. O placar da dupla fica fora da meta de treino individual.

## Pistas, pontos e sequência

- **Conferir** fixa os acertos em verde e marca cada erro com X. Corrija a letra ou apague com a tecla à direita do M. Uma palavra inteira correta é confirmada automaticamente.
- **Revelar letra** preenche a casa selecionada em lilás com um ponto de interrogação. Cada letra revelada desconta 5 dos 100 pontos iniciais. A ajuda continua disponível no zero. Uma letra já correta só é confirmada, sem custo.
- **Limpar** pede confirmação antes de apagar as respostas. Preserva as letras reveladas, o custo das dicas e os erros já conferidos.
- Conclua **Cruzadinha de hoje** em dias consecutivos para aumentar sua sequência. A data segue o calendário local do aparelho. Só a diária conta para a sequência. Cada pacote mantém a própria grade ao trocar de tema.
- Uma grade de 10 palavras com duas revelações e um erro conferido termina com 90 pontos. O nível é 3 e o [treino](../GAMIFICACAO.md#treine-seu-cérebro) soma 104 pontos. Conferir o mesmo erro sem mudar a letra não desconta de novo. Reabrir a grade concluída não repete o crédito.

## Conteúdo e testes

Há 730 grades em rotação diária e 16 em cada pacote de Futebol, Comida, Cinema e Brasil. As 794 grades têm de 7 × 7 a 9 × 9 casas e de 8 a 14 respostas. A miniatura fica separada. Todas rodam offline.

O [gerador](../../tools/crosswords/express.rs) usa o [vocabulário do Giro](../../rust/src/crosswords/pt.tsv) e [pistas próprias por tema](../../rust/src/crosswords/express/clues.txt). A ordem das [grades](../../rust/src/crosswords/express/boards.txt) faz parte do salvamento local `cruzadinha_pt_v1`. Preserve os índices e as posições das casas ao atualizar essa edição. Cada linha registra o pacote, a largura e os termos com tema, chave do vocabulário, direção e coordenadas a partir de zero.

```sh
saida="$(mktemp -d)"
rustc --edition=2024 -O tools/crosswords/express.rs -o "$saida/gerar"
"$saida/gerar" > "$saida/grades.txt"
cmp "$saida/grades.txt" rust/src/crosswords/express/boards.txt
cargo test --locked --manifest-path rust/Cargo.toml --lib crosswords::express
scripts/build_casino.sh
tools/test_only.sh test_express test_catalog test_coin_games test_rules test_i18n
tools/one_godot.sh express -- --path . -s tools/crosswords/express_showcase.gd -- "$saida"
```
