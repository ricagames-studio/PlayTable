# Conta RicaGames e caminho para Web3

**Proposta de produto e arquitetura · 2 de janeiro de 2027**

[Resultados da etapa 2](../blockchain/README.md) · [Modelos B e C](../blockchain/modelos.md) · [Modelo A arquivado para o futuro distante](../blockchain/arquivo-modelo-a.md)

Uma pessoa começa no PlayTable pelo Google, guarda uma cópia de 12 palavras e usa essa cópia para voltar no iPhone mesmo depois de perder o Google. Anos depois, pode associar uma carteira própria e levar os registros verificáveis para outro cliente. A autorização para mover valores continua separada durante todo o percurso.

**Primeira versão proposta.** Identidade comum ao portal, aos jogos e à TV. Criação, login, recuperação, dispositivos e sincronização funcionam sem blockchain, carteira externa, consulta a nó, taxa de rede ou saldo. Os jogos locais preservam o modo visitante. Entrar em aparelho novo e buscar dados remotos requer conexão ao RicaGames.

**Prioridade futura.** Deixar o dinheiro das apostas e sua liquidação verificáveis e independentes da economia do jogo, inclusive com conversão para USDC e movimentação entre redes onde permitidas. É possível testar esse caminho antes de descentralizar a execução das partidas. Nenhum país, ativo, operador ou meio de pagamento está liberado por este plano. [Situação do Brasil e condições de uso](13-elegibilidade.md).

## O que muda em cada etapa

| Etapa do trabalho | Entrega | Como decidir se avançamos |
|---|---|---|
| 1 · Agora | Este conjunto de decisões, alternativas e casos de teste. | Conferir as escolhas de guarda, autoridade e recuperação, inclusive o que se perde. |
| 2 · Viabilidade | Quatro worktrees criadas. Os 24 casos passaram em laboratório. | [Ver evidências, limites e testes pendentes em aparelhos reais](../blockchain/README.md). |
| 3 · Primeira entrega candidata | Conta e migração voluntária em um jogo, depois integração com o portal e os demais títulos. | Restaurar a mesma conta com acesso a redes blockchain bloqueado. Preservar o visitante e o legado. |
| 4 · Expansão opcional | Controle público, dados e resultados portáveis. Em trilha separada, estudo de liquidação financeira. | Verificar cada poder transferido e cada dependência que permaneceu. Qualquer operação real depende de decisão própria. |

## Quatro caminhos independentes

~~~text
Pessoa → métodos de acesso → Conta RicaGames → perfis por jogo, amigos e dispositivos
                                 │
                                 ├─ prova de controle → identidade pública opcional
                                 └─ pedido de acesso → análise de elegibilidade financeira

Partida → histórico verificável → apuração → contestação → decisão final
                                                               │
Titular verificado → autorização específica → livro financeiro ←┘
                                                 │
                        tesouraria e conciliação por ativo e rede
                                                 │
                         conversão ↔ USDC nativo ↔ outra rede
~~~

As setas representam pedidos ou evidências. Uma sessão do jogo não assina pagamentos. A TV observa uma projeção limitada. Uma decisão de partida pode justificar a apuração de uma obrigação já aceita, nunca criar uma retirada por conta própria.

## Roteiro de leitura

Para ver a experiência, comece em [01](01-experiencia.md). Para analisar o dinheiro, siga de [12](12-economia.md) a [18](18-transferencias.md). Para preparar a segunda etapa, comece em [20](20-worktrees.md).

### Identidade sem blockchain

| Documento | Pergunta tratada |
|---|---|
| [01 · Como o jogador entra e troca de aparelho](01-experiencia.md) | Fluxos do visitante, do jogador e da TV. |
| [02 · Identidade permanente e permissões](02-identidade.md) | O que identifica uma pessoa dentro do produto e quem pode agir em seu nome. |
| [03 · Doze palavras e compatibilidade](03-chaves.md) | Recuperação reproduzível em clientes diferentes e separação das chaves. |
| [04 · Quem guarda o segredo](04-guarda.md) | Conta gerenciada, guarda pessoal e mudança de modalidade. |
| [05 · Logins, sessões e dispositivos](05-acessos.md) | Google, Apple, e-mail, passkeys, QR e revogação. |
| [06 · Perda, roubo e recuperação](06-recuperacao.md) | O que fazer em cada perda, incluindo a perda de todos os fatores. |
| [07 · Migração de contas existentes](07-migracao.md) | Amigos, Play Games, perfil, PT e campeonatos sem duplicação. |
| [08 · Dados, privacidade e portabilidade](08-dados.md) | Exportar, restaurar e apagar. O que continua disponível fora do serviço. |

### Evolução para Web3

| Documento | Pergunta tratada |
|---|---|
| [09 · Partidas verificáveis e campeonatos](09-partidas.md) | Histórico, regras, privacidade e arbitragem. |
| [10 · Da conta local ao controle em rede](10-conta-web3.md) | Vincular uma carteira e migrar o controle sem trocar de perfil. |
| [11 · Serviços independentes e governança](11-rede.md) | Operadores, publicação de regras, armazenamento e teste de desligamento. |

### Dinheiro das apostas e liquidação

| Documento | Pergunta tratada |
|---|---|
| [12 · O que tem valor e quem pode movimentar](12-economia.md) | Separar PT, conquistas, direitos, dinheiro e USDC. |
| [13 · País, modalidade e proteção do jogador](13-elegibilidade.md) | Restrições brasileiras, provedores, lojas e decisões de liberação. |
| [14 · Livro financeiro e conciliação](14-livro-financeiro.md) | Saldos disponíveis, reservados e em trânsito com exemplo de partidas dobradas. |
| [15 · Apostas, apuração e contestação](15-apostas.md) | Aceite, exposição, reserva, decisão, cancelamento e devolução. |
| [15A · Reserva em USDC e controle dos fundos](15a-reserva-em-usdc.md) | Quem controla o valor e como verificar a saída se o portal ficar indisponível. |
| [16 · Conversão entre dinheiro e USDC](16-conversao.md) | Cotação nos dois sentidos, custos, liquidez e falhas. |
| [17 · USDC nativo em cada rede](17-usdc.md) | Depósito e retirada, identificação do ativo, confirmações e rede incorreta. |
| [18 · Transferências entre redes](18-transferencias.md) | Base e Arbitrum como primeiro estudo, CCTP e recuperação de pendências. |

### Segurança e viabilidade

| Documento | Pergunta tratada |
|---|---|
| [19 · Segurança e resposta a incidentes](19-seguranca.md) | Separação de poderes, perda de chaves e paralisação segura. |
| [20 · Segunda etapa e worktrees](20-worktrees.md) | Escopo autorizado, isolamento, dependências e ordem dos estudos. |
| [21 · Caderno de testes de viabilidade](21-ensaios.md) | Cenários, medidas, provas e critérios de decisão. [Resultados por caso](../blockchain/README.md). |

## Decisões propostas e limites

- A conta permanece estável ao trocar uma chave. A frase recupera o controle do perfil. Chaves financeiras têm origem e política próprias.
- Google, Apple, passkey e e-mail são acessos vinculáveis. O jogador pode iniciar sem entregar dados a um provedor social.
- Começar pelo PlayTable, com Jogo da Velha e Quatro em Linha para verificar resultados. A conta pertence ao ecossistema inteiro.
- Comparar primeiro USDC nativo em Base e Arbitrum, com unidades fictícias. A escolha de rede, jurisdição, operador, prestador financeiro, política de taxas e modelo de custódia de valores permanece em aberto.
- Medir descentralização pelo que um terceiro consegue recuperar, verificar e operar diante da queda do RicaGames. A existência de uma carteira, isoladamente, não mantém o serviço disponível.

[Plano anterior do PlayTable](../ESTAGIOS_E_ROADMAP.md#conta-web-e-apostas-reais) · [Documentação do jogo](../INDEX.md). As referências ao código descrevem a pasta local durante o estudo. Não atestam publicação nas lojas ou em produção.
