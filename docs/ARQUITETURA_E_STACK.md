# PlayTable · Arquitetura e responsabilidades

[Índice](INDEX.md) · [Catálogo](CATALOGO_JOGOS.md) · [Gamificação](GAMIFICACAO.md) · [Evolução do produto](ESTAGIOS_E_ROADMAP.md)

O aplicativo usa o [Godot fixado pelo projeto](../.godot-version). O GDScript conecta cenas, interface, entrada e serviços. Módulos antigos também mantêm regras em GDScript. Para regras novas, geração de tabuleiros, simulação e IA, a referência é o [motor Rust](../rust/src/) exposto por GDExtension.

## Onde investigar

| Se o problema aparece em… | Comece aqui | Responsabilidade |
|---|---|---|
| Busca, filtro, categoria ou modo | [GameCatalog](../core/configs/GameCatalog.gd), [GameDefinition](../core/configs/GameDefinition.gd) e [telas](../core/telas/) | Nome, cena, categoria, gênero, modos e número de lugares. O menu pode apontar duas vezes para a mesma cena. |
| Troca de tela ou interface da partida | [SceneManager](../core/navegacao/SceneManager.gd), [BaseGame](../shared/BaseGame.gd) e [shared](../shared/) | Carregamento, navegação, área segura, ajuda, placar, reinício e resultado. |
| Regra, IA ou sorteio | [Jogos](../games/), [ponte Rust](../rust/src/lib.rs) e [descritor da extensão](../rust/casino.gdextension.in) | Cada modalidade valida ações. O Caça-Palavras precisa da extensão. Xadrez mantém uma alternativa em GDScript. |
| Textos, regras e som | [Traduções](../core/i18n/), [regras](../core/configs/rules.json) e [áudio](../core/audio/) | Traduções para português, inglês e espanhol, instruções e efeitos. |
| Progresso, repetição de bônus ou recorde | [Eventos](../core/services/GameEventBus.gd), [serviços](../core/services/) e [guia de pontuação](GAMIFICACAO.md) | O jogo informa fatos. O perfil calcula o treino e o XP. A carteira apura PT separadamente. |
| Retomada ou troca de aparelho | [SaveManager](../core/save/SaveManager.gd), [PlayerProfile](../core/services/PlayerProfile.gd) e [CloudSaveSync](../core/save/CloudSaveSync.gd) | Configurações, partidas e estatísticas locais. O que entra na sincronização depende do formato exportado pelo perfil. |
| Partida entre aparelhos | [NetworkManager](../core/net/NetworkManager.gd), [RoomLink](../core/net/RoomLink.gd) e [protocolo](../core/net/RoomWire.gd) | [Salas](server/salas.md) coordenam presença e ordem. As regras rodam nos clientes. |
| Convite, amizade ou bloqueio | [FriendsService](../core/services/FriendsService.gd) e [Amigos](server/amigos.md) | Conta opcional do aparelho, relações, presença e convites. |
| Saldo ou rodada de simulador | [WalletService](../core/services/WalletService.gd), [CasinoConnection](../core/services/CasinoConnection.gd) e [cassino](server/cassino.md) | Diário de PT e recibos. As mesas compartilhadas de simulação têm serviço próprio. |

## Caminhos de execução

```mermaid
flowchart TD
    Menu["Catálogo e ficha"] --> Cena["Cena da modalidade"]
    Cena --> Regras["Regra local ou extensão Rust"]
    Sala["Sala LAN ou internet"] -->|ordem das ações| Cena
    Regras -->|resultado clássico| Fim["BaseGame.report_match_result"]
    Fim --> Evento["GameEventBus.match_completed"]
    Evento --> Perfil["Perfil, treino, XP e conquistas"]
    Fim -->|crédito elegível| PT["Diário de PT"]
    PT <--> Sim["Serviço do cassino simulado"]
    Regras -.->|projeção autorizada| TV["RicaGames TV"]
```

O diagrama acompanha uma partida clássica. A linha pontilhada representa a transmissão opcional nas [modalidades compatíveis](RICAGAMES_TV_JOGOS.md). O PlayTable seleciona os [dados públicos](../core/spectator/), o [jogos-core](../addons/jogos_core/spectator/) define o contrato e o RicaGames opera a [TV web](RICAGAMES_TV_PUBLICACAO.md). A futura conta web e as apostas reais estão descritas no [plano de produto](ESTAGIOS_E_ROADMAP.md#conta-web-e-apostas-reais).

### Qual serviço decide

- **Clássicos em rede.** [LanHub](../core/net/LanHub.gd) ou [rust/rooms](../rust/rooms/) ordena mensagens. Os aparelhos reproduzem a partida. Uma sala de jogadores não concede acesso a espectadores.
- **Mesas de simulação.** O serviço do cassino determina o resultado compartilhado de Roleta e Dragão x Tigre. A conexão de Dados do Blefe também pode usar esse serviço, sem consumir PT. Consulte [jogos sociais](server/jogos-sociais.md).
- **Conta e progresso.** O perfil local, Amigos, Play Games e a carteira por instalação têm identificadores e políticas de persistência diferentes. Um apelido local não identifica uma carteira. O [guia de dados](DIRETRIZES_SEM_ANUNCIOS_E_LEGAIS.md) aponta os fluxos atuais.

## Como adicionar um jogo

1. Escolha um identificador estável, crie a cena em `games/<id>/` e registre o modo real em [GameCatalog](../core/configs/GameCatalog.gd). Use a categoria de cassino para as simulações. Revise busca, filtros, capa e ficha.
2. Isole as regras da apresentação. Para um motor nativo, registre a classe em [lib.rs](../rust/src/lib.rs), atualize os artefatos da plataforma e defina o que a cena mostra se faltar a extensão.
3. Adicione regras e traduções. Revise a [direção visual](DIRECAO_VISUAL.md), a [lista de capturas](../core/debug/DeviceShots.gd) e a interação por mouse e toque nas duas orientações.
4. Escolha o que é retomável e como tratar saves anteriores. Publique o resultado uma vez. Confira os efeitos em [gamificação](GAMIFICACAO.md) e na carteira, inclusive em derrota, abandono, assistência e repetição.
5. Avalie em separado rede, exposição de dados, treino e TV. Para rede, siga o [procedimento de salas](server/salas.md). Para TV, registre o que permanece oculto na [matriz de espectadores](RICAGAMES_TV_JOGOS.md).
6. Atualize [catálogo](CATALOGO_JOGOS.md) e testes. Rode `tools/test_only.sh test_catalog test_coin_games test_hub` e os testes da modalidade. Se mudar conquistas, regenere a [matriz](google-play/achievement-matrix.md). Execute `python3 tools/check_docs.py`.

**Exemplo completo** · [Caça-Palavras](gameplay/caca-palavras.md) liga regras Rust, uma cena Godot, entrada, salvamento e pontuação.

## 🌟 Referências Open Source de Alta Qualidade

1. **CardsWithCats ([GitHub](https://github.com/dozingcat/CardsWithCats)):**
   - Implementação em Flutter de jogos de cartas clássicos (Hearts, Spades, etc.) para Android e iOS.
   - Excelente referência para animação de cartas, IAs determinísticas e gerenciamento de estado sem servidores.

2. **The Deck ([GitHub](https://github.com/xajik/thedeck)):**
   - Engine/agregador de jogos de cartas em Flutter, totalmente offline e focado em múltiplas plataformas.
   - Modelo ideal para modularizar regras de baralho e reutilizar o motor de renderização de cartas.

---

## Histórico de decisões

O [estudo de portabilidade](GUIA_ARQUITETURA_E_PORTABILIDADE.md) compara modelos de implementação. A [unificação do ciclo de vida](CICLO_DE_VIDA_DOS_JOGOS.md) registra o conjunto original de jogos. Consulte [project.godot](../project.godot) para a ordem efetiva dos serviços atuais.
