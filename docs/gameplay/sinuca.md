# PlayTable · Sinuca

[Catálogo](../CATALOGO_JOGOS.md) · [Salas](../server/salas.md) · [Índice](../INDEX.md)

A mesa usa a extensão nativa do PlayTable. Execute `scripts/build_casino.sh` e abra `games/sinuca/PoolGame.tscn` no Godot. Também dá para entrar por **Tabuleiro → Sinuca**.

## Mira, força e efeito

- Segure o taco com o mouse ou o dedo e gire ao redor da branca para mirar. Sem soltar, afaste o taco para aumentar a força ou aproxime para reduzi-la. Você pode corrigir a direção o tempo todo. Solte quando aparecer **Solte para tacar**. Volte à distância inicial para cancelar o disparo e manter a nova mira.
- Também dá para tocar no pano para mirar, refinar o ângulo nas setas, regular a força na barra e tocar em **Tacar**. Dois toques ampliam o ponto escolhido.
- No teclado, use as setas para mirar e ajustar a força. A barra de espaço dispara.
- Em **Efeito**, escolha onde atingir a branca. Na jogada da 8, marque a caçapa antes de bater.

## Modos de jogo e progressão

- Em **Mesa**, escolha o treino livre, a partida local, o duelo com a máquina ou a Copa de três fases. No treino, as linhas mostram o percurso da branca e da primeira bola atingida com a força e o efeito escolhidos. Desfazer recupera a preparação da última tacada.
- A posição das bolas varia entre partidas e é igual para todos os participantes da mesma mesa. No treino a montagem é fixa para comparar as tacadas.
- Em **Mesa → Carreira e tacos**, escolha seu taco e acompanhe os resultados das partidas completas contra a máquina ou em rede. A primeira vitória libera o Jade, três tacadas seguidas com acerto liberam o Aurora e um título de Copa libera o Coroa. Todos têm a mesma física.
- Em **Online → Novo jogo**, escolha Sinuca e defina o número de lugares. Com duas pessoas, o jogo é um duelo. Com três a oito, a Copa sorteia os confrontos e as mesas jogam ao mesmo tempo. Quem fica sem adversário passa à próxima fase. Quem está de folga ou foi eliminado pode escolher uma mesa ao vivo no botão **Copa**.

## Como testar

Depois da importação, execute na raiz do projeto.

```sh
cargo test --locked --manifest-path rust/Cargo.toml --lib pool::
tools/test_only.sh test_pool
python3 tests/run_rooms_network.py --door lan --people 2 sinuca
python3 tests/run_rooms_network.py --door server --people 8 --rounds 1 --limit 1400 sinuca
```

No aparelho, faça a primeira tacada com um único arrasto. Mude a direção com o taco recuado e observe a força antes de soltar. Na segunda tentativa, cancele o disparo e confira se a mira foi mantida. Na Copa, verifique se a saída de um participante preserva as demais mesas.
