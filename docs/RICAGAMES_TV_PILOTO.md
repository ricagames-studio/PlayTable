# Piloto, marcos e validação da RicaGames TV

[Plano principal do PlayTable](RICAGAMES_TV.md) · [Matriz de jogos](RICAGAMES_TV_JOGOS.md)

Este documento coordena as entregas. Cada projeto tem seu próprio RICAGAMES_TV.md, em docs no PlayTable e no jogos-core e em rust no RicaGames. E00 a E15 são as etapas do produto. TV-001 a TV-030 detalham apenas o primeiro piloto. O [registro de implementação](RICAGAMES_TV_EXECUCAO.md) distingue execução local, validação em aparelhos e publicação.

## Dependências e marcos

| Marco | Caminho | Saída | Esforço preliminar |
|---|---|---|---|
| M1 | E00 → E01 | Biblioteca opcional e exemplos de contrato | 8–15 dias-pessoa |
| M2 | E02 e preparação de E03 em paralelo → E04 | Quatro em Linha acompanhado por link | 12–25 dias-pessoa |
| M3 | E05 e E06 em paralelo → primeiros lotes de E07 | Portal, Xadrez e Damas | 15–30 dias-pessoa |
| M4 | Restante de E07, E08 e E09 | Tabuleiros, cartas e festa com privacidade | 25–50 dias-pessoa |
| M5 | E10 → E11 | Pareamento, TV, Cast e sala familiar | 20–40 dias-pessoa |
| M6 | E12 → E13 | Replays, VOLTA e batalha de servidor | 25–50 dias-pessoa |
| M7 | E14 → E15 | Canais, Arena e produção de eventos | 35–70 dias-pessoa |

As faixas são aproximações para planejamento, não datas. Não somar como prazo corrido. Estimar lojas adicionais, títulos de ação completos e vídeo em escala separadamente. O formato de replay nasce em E01. Sua leitura pode evoluir após E04. E10 pode começar com a web após E05 e E06. E11 depende da validação de dados privados. E14 pode começar com conteúdo autorizado do PlayTable antes de chegar todo o catálogo externo.

## Primeiras 30 tarefas

Cada bloco identifica o responsável e as entradas necessárias. Guardar os exemplos de validação com as versões de cada produto.

### E00 · Preparação

- [x] TV-001 · Todos · Consolidar a matriz de jogos, modos, fontes e graus de exposição.
- [x] TV-002 · jogos-core · Identificar versões de origem e divergências por consumidor.
- [x] TV-003 · jogos-core · Preparar atualização seletiva repetível e validar a preservação das cópias.

### E01 · Fundação, após TV-001 a TV-003

- [x] TV-004 · Todos · Especificar as identidades e a versão do protocolo universal.
- [x] TV-005 · jogos-core · Definir o ciclo de vida, troca de fonte, revogação e encerramento.
- [x] TV-006 · jogos-core · Definir estado público, sequência, tempo e exemplos de referência.
- [x] TV-007 · jogos-core · Fixar permissões por finalidade e campos permitidos.
- [x] TV-008 · jogos-core · Criar gerenciamento de sessões com biblioteca opcional.
- [x] TV-009 · jogos-core · Criar publicação e sincronização com limites de fila.
- [x] TV-010 · jogos-core · Recuperar estado após interrupção e recusar gerações antigas.

### E02 · Serviço, após contrato e exemplos

- [x] TV-011 · RicaGames · Criar o serviço Rust independente de partidas e portal.
- [x] TV-012 · RicaGames · Manter sessões temporárias, estado e expiração em memória.
- [x] TV-013 · RicaGames · Distribuir por WebSocket com isolamento dos leitores lentos.
- [x] TV-014 · RicaGames · Validar acesso por papel, motivo, origem e consentimento.

### E03 · Cliente e salas, em paralelo com E02 após E01

- [x] TV-015 · PlayTable · Vincular a concessão à sala e ao publicador vigente, integrado a TV-014.
- [x] TV-016 · PlayTable · Coordenar ativação, queda, retomada e troca pelo NetworkManager.
- [x] TV-017 · PlayTable · Integrar o retorno pelo BaseGame e [verificar o perfil, as conquistas e a carteira de quem observa](RICAGAMES_TV_PUBLICACAO.md#evidência-dos-testes) em LAN e replay.
- [x] TV-018 · PlayTable · Declarar capacidades no catálogo por modalidade e versão.

### E04 · Piloto integrado, após E02 e E03

- [x] TV-019 · PlayTable · Projetar o Quatro em Linha após aceitação de cada lance.
- [x] TV-020 · RicaGames · Desenhar e animar a mesa usando as amostras de TV-006.
- [ ] TV-021 · RicaGames · Publicar em homologação a página individual por convite. A [validação em produção por link privado](RICAGAMES_TV_PUBLICACAO.md#verificação-após-a-publicação-do-portal) está registrada separadamente.
- [x] TV-022 · PlayTable · Exibir consentimento, link e encerramento da transmissão.
- [x] TV-023 · Todos · Rodar partida real com observadores independentes.
- [x] TV-024 · Todos · Testar perdas, retomada, revogação e fim da partida.
- [x] TV-025 · Todos · Validar compatibilidade com versões anteriores e ausência de aceite.
- [x] TV-026 · Todos · Desligar a TV durante o jogo e medir o isolamento.
- [x] TV-027 · Todos · Registrar navegadores, aparelhos e limitações efetivamente testados.
- [x] TV-028 · Todos · [Medir CPU, memória, bytes entregues, latência e recuperação em loopback](RICAGAMES_TV_PUBLICACAO.md#desempenho-e-recuperação). Falta validar os limites em aparelhos para TV-030.
- [x] TV-029 · Todos · Comparar o conteúdo efetivamente entregue com a lista pública permitida.
- [ ] TV-030 · Todos · Revisar achados, repetir testes afetados e decidir sobre liberação controlada.

## Roteiro do piloto

**Configuração proposta.** Usar dois aparelhos com o PlayTable e ao menos dois navegadores independentes para observar. Priorizar Android e iPhone como jogadores. Como leitores, testar Windows, Mac, navegador de celular e TV disponível. Registrar qualquer lacuna de hardware. O teste automatizado existente de [Quatro em Linha](../tests/net/quatro_em_linha.gd) expõe a grade para comparação. Estender a conferência à projeção sem reaproveitar credenciais de jogadores. Antes de TV-023 preencher a linha de base e congelar os limites com a equipe. Usar o mesmo hardware, revisão, perfil de rede, número de mesas, duração e taxa de jogadas nos dois cenários.

| Passo | Ação | Resultado que permite avançar |
|---|---|---|
| 1 | Criar sala privada, entrar e iniciar com TV desativada | Jogo normal sem publicação |
| 2 | Solicitar transmissão por link e recusar em um aparelho | Sem sessão acessível. Partida continua. |
| 3 | Em nova tentativa, todos autorizam e o anfitrião compartilha | Link de leitura diferente do código da sala. Não aparece no diretório. |
| 4 | Entrar com primeiro espectador e alternar colunas 1, 2, 1, 2 | Duas peças em cada coluna. Mesma vez e orientação acordada. |
| 5 | Entrar com o segundo leitor, pausar um e continuar no outro | Estado inicial correto, sem travar a partida |
| 6 | Cortar a rede de um leitor e jogar nas colunas 1 e 2 | Após a volta, seis fichas, sem duplicação |
| 7 | Interromper temporariamente um jogador e retomar dentro da janela da sala | Nenhum observador assume a cadeira |
| 8 | Jogar na coluna 1 | Primeira cor vence com quatro na vertical. Mesmo vencedor e um único resultado. |
| 9 | Pedir revanche | A aba anterior e o link recarregado mostram encerramento. A nova disputa requer novo aceite e link. |
| 10 | Em rodadas separadas, provocar coluna cheia, empate e abandono | Sem evento de tentativa rejeitada. Resultados distinguíveis. |
| 11 | Revogar o acesso, repetir o link e tentar novamente com aba já aberta | Entregas cessam e não há retomada indevida |
| 12 | Derrubar apenas o serviço de TV | Jogadores concluem a partida sem alteração de regras ou tempo indevido |

**Cenários adicionais.** Testar troca de anfitrião em mesa que continua após a saída, como Ludo com três participantes. Em jogos de dois participantes que terminam após abandono, esperar encerramento. Validar clientes antigos em combinações suportadas e o comportamento de recusa já previsto em versões incompatíveis.

## Metas propostas e evidência

Usar uma ficha para cada execução. Informar revisão, aparelho, navegador, rede, duração, mesas, observadores, frequência de ações e método de medição. Para CPU, memória, banda e latência P50/P95/P99 dos jogadores, preencher valor sem TV, valor com TV, limite previamente aceito, diferença e decisão. TV-030 continua pendente se faltarem a referência de E00 ou os orçamentos.

| Medição | Alvo a validar |
|---|---|
| Primeira posição útil | Até 3 s em rede adequada, separando a espera intencional |
| Atraso adicional | Até 1 s no P95 para turno casual, descontado o atraso configurado |
| Retomada | Até 3 s após recuperação em condições normais |
| Divergências de estado e resultado | Zero nos cenários executados |
| Exposição de campos proibidos | Zero nos pacotes, páginas, prévias, logs e gravações avaliadas |
| Interferência do espectador | Zero mudanças de partida, vagas, perfil, XP, saldo e ranking |
| Crescimento de audiência | 100, 1.000 e 10.000 observadores em rodadas isoladas e progressivas |

Repetir em português, inglês e espanhol, com teclado, toque, controle remoto e redução de movimento. Guardar evidências de desktop largo, tablet deitado e em pé, celular deitado e em pé e TV em 720p, Full HD e 4K conforme disponibilidade. Distinguir aparelho real, simulador, navegador e aplicativo instalado.

## Sequência de liberação e reversão

1. Publicar contrato compatível e adotar a biblioteca seletivamente. Habilitar exemplos no ambiente de validação.
2. Disponibilizar o serviço de TV sem descoberta pública. Atualizar o suporte opcional das salas sem reiniciar partidas em andamento.
3. Disponibilizar página e visualizador no ambiente de testes. Distribuir o cliente com a função desativada.
4. Ligar apenas o piloto por convite para o grupo de testes. Conferir carga, consentimentos, política de privacidade e registros de revisão.
5. Liberar descoberta de um jogo por vez. Separar controles por modalidade, plataforma, versão, replay, canais e LAN.
6. Na falha, desativar a capacidade afetada, revogar somente os acessos necessários, impedir novas admissões e repetir o cenário com os jogadores preservados.

### Registro para cada revisão futura

| Campo | Preencher no encerramento |
|---|---|
| Etapa e responsável | Identificador, dependências concluídas e decisão |
| Alterações | Projetos, revisões e arquivos envolvidos |
| Parecer independente | Sessão Opus, problema, impacto, decisão e correção |
| Evidência | Testes executados, versões, dispositivos, ambiente e limitações |
| Resultado | Aprovado para próxima etapa, pendente ou bloqueado |
| Publicação | Separar teste, artefato, homologação, envio à loja e disponibilidade pública |

Uma revisão de texto não substitui a revisão do código produzido nem testes físicos. Deixar as caixas de implementação abertas até existir evidência.
