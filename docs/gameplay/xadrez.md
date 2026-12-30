# PlayTable · Xadrez

[Catálogo](../CATALOGO_JOGOS.md) · [Índice](../INDEX.md)

Na partida contra a máquina, toque no nível da IA no rodapé e escolha a cor e a dificuldade. Confirme em **Nova partida**. O nível 0 é para treino. O nível 10 usa até 3,5 segundos por lance e escolhe a melhor continuação encontrada na última busca completa. O PlayTable ajusta a dificuldade após cada vitória ou derrota. O botão **Desfazer** volta ao início do seu último turno.

Execute `scripts/build_casino.sh` antes de abrir o editor para usar o [motor de xadrez em Rust](../../rust/src/chess/). Ele faz parte da extensão nativa compartilhada e joga offline. Sem a extensão, o jogo usa uma busca mais simples em GDScript.

## Como testar

```sh
cargo test --locked --manifest-path rust/Cargo.toml --release --lib chess
tests/run_gut.sh -gselect=test_chess
```
