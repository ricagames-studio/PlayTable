# PlayTable · Guia de documentação

[Rodar o projeto](../README.md) · [Jogos](CATALOGO_JOGOS.md) · [Módulos](ARQUITETURA_E_STACK.md) · [Progresso](GAMIFICACAO.md) · [Planos](ESTAGIOS_E_ROADMAP.md)

**Para entender uma partida**, comece pelo catálogo, siga a cena até o resultado e confira o que muda no perfil. **Para avaliar uma novidade**, consulte os planos antes de assumir que o recurso está disponível. Uma cena no repositório não comprova publicação nas lojas.

## Onde encontrar cada resposta

| Assunto | O que consultar |
|---|---|
| [Catálogo](CATALOGO_JOGOS.md) | Jogos por categoria, salas, exceções do cassino e ideias ainda fora do aplicativo. |
| [Arquitetura](ARQUITETURA_E_STACK.md) | Qual módulo decide cada ação, quem guarda os dados e onde testar uma mudança. |
| [Gamificação](GAMIFICACAO.md) | XP, dificuldade, treino, maestria, missões, conquistas, liga, coleção, recordes e moedas. |
| [Caça-Palavras](gameplay/caca-palavras.md) | Gestos, duelo, dicas, geração e retomada. Veja também [Spider](gameplay/paciencia-spider.md) e [Caminho Numérico](caminho_numerico/PROJETO.md). |
| [Giro de Palavras](gameplay/giro-de-palavras.md) | Cruzadas, dicionário, bônus e verificação das 21.000 fases. |
| [Sinuca](gameplay/sinuca.md) | Tacada, efeito, treino, Copa e testes em rede. Consulte também [Xadrez](gameplay/xadrez.md). |
| [Multiplayer](server/salas.md) | Salas LAN e internet, [Amigos](server/amigos.md), [jogos sociais](server/jogos-sociais.md) e [operação das salas](../deploy/rooms/README.md). |
| [RicaGames TV](RICAGAMES_TV.md) | [Como assistir e verificar os 45 jogos](RICAGAMES_TV_45.md), [publicação web e limites da versão](RICAGAMES_TV_PUBLICACAO.md), dependências e testes do piloto. |
| [TV no celular](ESTAGIOS_E_ROADMAP.md#tv-no-celular) | Meta de qualidade, [visão por jogo](RICAGAMES_TV_JOGOS.md), [piloto](RICAGAMES_TV_PILOTO.md) e [revisões](RICAGAMES_TV_REVISOES.md). |
| [Cassino simulado](server/cassino.md) | Carteira PT, [identidade da instalação](server/cassino-instalacoes.md), [Keno](keno.md) e [operação do serviço](../deploy/casino/README.md). |
| [Conta web e apostas reais](ESTAGIOS_E_ROADMAP.md#conta-web-e-apostas-reais) | Direção futura, limites da simulação e decisões em aberto. |

## Antes de distribuir

- **Experiência** · [Direção visual](DIRECAO_VISUAL.md), [revisão de telas](gameplay/PROMPT_REVISAO_LAYOUT_UX.md), [guia de jogo](gameplay/game-knowledge.md) e [áudio](../core/audio/AUDIO_LICENSES.md).
- **Android** · [Integração do Play Games](../android/pgs/README.md), [identificadores e lançamento](google-play/play-console-checklist.md), [matriz de conquistas](google-play/achievement-matrix.md), [missões](google-play/quests.md), [eventos](google-play/game-stats-schema.md) e [testes](google-play/testing.md).
- **iOS** · [Preparação do pacote](app-store-connect-release.md) e [teste físico para revisão](app-store-connect/physical-device-qa.md).
- **Dados e distribuição** · [Diretrizes do produto](DIRETRIZES_SEM_ANUNCIOS_E_LEGAIS.md), [política de privacidade](../PRIVACY_POLICY.md) e [histórico de versões](../CHANGELOG.md).

## Como manter este guia

Atualize a regra no guia do módulo e use links nas demais páginas. Ao incluir um jogo, confira [o roteiro de integração](ARQUITETURA_E_STACK.md#como-adicionar-um-jogo). O [verificador](../tools/check_docs.py) confere os dados locais sem regravar os guias. Veja [como reproduzir o job de documentação do CI](../README.md#conferir-a-documentação).

Os estudos de [portabilidade](GUIA_ARQUITETURA_E_PORTABILIDADE.md), [unificação do ciclo de vida](CICLO_DE_VIDA_DOS_JOGOS.md), [integração inicial do Sidekick](PLAY_GAMES_SIDEKICK.md) e [API original](server/api-contract.md) registram decisões da época. Para comportamento atual, use os guias acima e o código da versão em análise.
