# Revisões independentes do plano da RicaGames TV

[Plano por etapa](RICAGAMES_TV.md) · [30 tarefas do piloto](RICAGAMES_TV_PILOTO.md)

Foram realizadas 16 sessões independentes pelo terminal com Claude Code, uma por etapa, usando o alias Opus. A CLI informou `claude-opus-5-6` nas 16 respostas. Todas terminaram sem erro. Cada sessão recebeu o texto da respectiva etapa nos três projetos, o índice geral e excertos de apoio, sem ferramentas de edição ou acesso ao repositório. Os identificadores abaixo servem para rastreabilidade. O histórico local de conversa não foi persistido.

Cada parecer trouxe dois pontos. Os resumos abaixo registram a decisão editorial após conferência. Os planos principais incorporam os critérios adicionais na própria etapa. O parecer avaliou os textos anteriores aos ajustes. A conferência posterior verificou os documentos e a coerência entre os projetos. Nenhuma revisão documental substitui os testes da futura implementação.

| Etapa | Sessão informada pela CLI | Pontos examinados |
|---|---|---|
| [E00](RICAGAMES_TV.md#e00) | `ff9ddccd-6b2e-46bd-8551-adc56f7b9782` | O levantamento não comprovava a linha de base nem a preservação em conflito. |
| [E01](RICAGAMES_TV.md#e01) | `b963853b-70ed-4edf-bcac-4c869d41cb8c` | Faltavam limites comuns e uma decisão reproduzível para campos e versões inválidos. |
| [E02](RICAGAMES_TV.md#e02) | `83a39a21-235e-450d-a5f9-919dfe5303b6` | Uma conexão antiga ou uma concessão anterior ao reinício poderia disputar a mesma transmissão. |
| [E03](RICAGAMES_TV.md#e03) | `caf5a76a-70e3-45a6-adf8-3525f4fe0022` | A janela de retorno do jogador e o limite da autorização da TV eram indistintos. |
| [E04](RICAGAMES_TV.md#e04) | `9737106c-cf91-4faa-9fc4-7bc7f1369ab9` | O link poderia atravessar a revanche e faltava condicionar o avanço às medições. |
| [E05](RICAGAMES_TV.md#e05) | `e0cc13d8-5698-4324-b619-3504ed0dee38` | A autorização de mostrar a partida poderia ser confundida com a de aparecer em buscas. |
| [E06](RICAGAMES_TV.md#e06) | `c3152055-16ca-4a64-86e5-cbfcf1c84350` | Não havia aceite uniforme para famílias de visualizadores ou falhas de carregamento. |
| [E07](RICAGAMES_TV.md#e07) | `cbece1bf-09c6-4b0e-8f89-9bb865f097e6` | Os jogos desligados e a origem de um resultado competitivo ficaram fora do teste. |
| [E08](RICAGAMES_TV.md#e08) | `193c5286-1d75-4591-99a7-1c5cfc1ac1c9` | O aceite dependia de reprises futuras e o atraso não tinha prova temporal. |
| [E09](RICAGAMES_TV.md#e09) | `8c446720-c5b2-4423-8fe7-a61c471d6ce6` | A regra de bloqueio não cobria leitores ativos e o aceite exigia TV antes do pareamento. |
| [E10](RICAGAMES_TV.md#e10) | `3bf78672-661c-4ae6-aa6a-c3f9527ad5fa` | A retomada da TV poderia exibir uma sessão revogada e faltava definir a plataforma mínima. |
| [E11](RICAGAMES_TV.md#e11) | `d031d6c6-4bc5-4bfe-a0af-d5e20aa364ba` | A LAN não tinha autoridade de pareamento definida nem critério para suporte offline parcial. |
| [E12](RICAGAMES_TV.md#e12) | `11babe5f-2859-47fa-bfe1-1e2a42868a5f` | Faltava comprovar que o portal mostra o replay permitido e retira clipes já publicados. |
| [E13](RICAGAMES_TV.md#e13) | `db32a3a1-5bcc-4694-b841-7f43fc0e1aa4` | Faltavam responsáveis dos produtores externos e dependências reais para os níveis avançados. |
| [E14](RICAGAMES_TV.md#e14) | `6c123aa6-5593-4015-a679-ae4abdd5eedf` | O selo de comentário confundia a origem e faltava prazo de troca de programação. |
| [E15](RICAGAMES_TV.md#e15) | `0a3b513d-e1bd-431e-b3b0-e6e90c4438e5` | O torneio não previa correção após avanço de chave nem controle de comentários entre mesas. |

## Decisões incorporadas

### E00 · Inventário e atualização segura

Testar primeiro a adoção no PlayTable e representar conflitos com arquivos sintéticos, sem copiar o repositório. Exigir interrupção sem escrita e relatório de caminhos. Inventariar também VOLTA, TWFS, Woof Honey e CampanhaPrototype, com adoção posterior. Em E13 testar VOLTA e TWFS e manter os demais como encaminhamentos próprios. Conferir mapeamento sem ambiguidade, registrar páginas faltantes e medir jogadores sem TV com ambiente, revisão, carga, duração, P50, P95 e P99.

### E01 · Contrato universal e biblioteca opcional

Antes de integrar, fixar em CONTRACTS.md os limites de bytes, frequência, fila e retenção para cada perfil. Produtor, serviço e leitor devem concordar em exemplos no limite e logo acima. Recusar a mensagem inteira com campo ou extensão não acordados e rejeitar versão estrutural desconhecida. Oferecer placar só por formato compatível negociado à parte.

### E02 · Serviço de espectadores em memória

Simular uma conexão de envio perdida sem fechamento. Exigir nova geração da autoridade de origem na substituição, troca atômica e recusa da conexão anterior. Medir retomada a partir da nova concessão com meta de até 3 s em rede normal. Após reinício do serviço, negar todas as concessões anteriores, inclusive revogadas ainda dentro da validade. Exigir reautorização e nova base antes de servir audiência.

### E03 · Salas, consentimento e fonte única

A saída é decidida por rust/rooms. No recorte atual, testar retorno antes e depois dos 90 s de reserva em partida, saída voluntária e posse pelo sucessor. Preservar geração apenas se o mesmo vínculo de publicação permanecer válido. Propor para o piloto concessão de até 10 s, renovável a cada 3 s. Revogação recebida interrompe imediatamente emissão, entrega e listagem. Em falha de comunicação, cortar até o vencimento sem renovação.

### E04 · Piloto de Quatro em Linha

No piloto, o link vale por uma partida. Aba aberta e recarga mostram encerramento e nunca a nova grade. Nova disputa exige novo aceite e convite. Antes de TV-023 fixar orçamento, duração e carga por métrica contra E00. TV-030 requer resultados dentro dos limites, sem exceção para vazamento, interferência ou divergência.

### E05 · Portal público e descoberta

Exigir política revisada e consentimento específico de descoberta antes de ligar o catálogo. Sem esse aceite, testar ausência na página inicial, listas e página do jogo. No vencimento ou revogação, negar o convite sem metadados e retirar cartões e prévias no limite de E03. Não servir conteúdo restrito de cache compartilhado.

### E06 · Famílias de visualizadores

Usar a matriz de famílias do contrato. Simular visualizador ausente, recurso indisponível e versão visual incompatível. Se houver formato textual negociado, mostrar turno, placar e resultado já públicos, caso contrário exibir indisponibilidade. Sem animação, aplicar a última posição confirmada. Registrar o aceite ou a etapa que receberá cada família.

### E07 · Tabuleiros e jogos com dados

Jogar Dominó, Batalha Naval e Memória até o fim com TV desligada. Exigir zero publicação e ausência no catálogo. Registrar por modalidade a fonte de confirmação de resultado. Uma vitória declarada apenas pelo cliente, inclusive uma falsa em teste, fica sem verificação e sem efeito competitivo até homologação.

### E08 · Cartas, informação oculta e atraso

Antes da ativação definir atraso por modalidade. Usar relógio controlado desde o recebimento pelo serviço e pedir uma sequência ainda futura. Conferir ao vivo, retomada, placar, miniatura e diretório. Nesta etapa usar só histórico temporário. Repetir os pares de segredos nas reprises persistentes em E12.

### E09 · Central de transmissão e espectador no aplicativo

Revalidar amizade, identidade e bloqueios durante a sessão. Cortar o acesso afetado nos prazos de E03, limpar dados em espera e testar o leitor ao vivo, pausado e reconectando. Recusar tela sem identidade exigida. Testar a TV pareada em E10.

### E10 · Desktop, televisão e pareamento

Na volta da suspensão, revalidar antes de desenhar e descartar a cópia local se o acesso for negado. Testar a TV ativa e suspensa com revogação e bloqueio de E09. Exigir modo web em uma Smart TV física identificada para o aceite mínimo. Registrar Cast e cada aplicativo em entregas distintas, separando protótipo, teste físico e loja.

### E11 · Sala de Estar e rede local

Na LAN, o anfitrião via LanHub emite, confirma e revoga o acesso local de leitura. Com internet desligada desde a abertura, testar código vencido, reutilizado, tela não confirmada e revogação. Registrar aparelho, versão e origem local dos recursos. Se nenhum receptor passar, liberar apenas o modo pela internet e manter LAN pendente.

### E12 · Histórico, replays e melhores momentos

Repetir os casos de segredo de E08 no arquivo e nos clipes. Com o portal de E05 disponível, comparar replay publicado e privado na lista, busca e link. Revogar e expirar em ensaios separados. Propor bloqueio de leitura em até 10 s e purga verificada dos caches próprios em até 60 s, incluindo cancelamento de trabalhos pendentes. Registrar cópias externas fora de controle.

### E13 · Catálogo ampliado e outras engines

E13 exige evidência de VOLTA e The War for Survival, cada um com responsável do projeto, revisão, nível e registro de execução. Demais títulos sem evidência ficam fora da oferta e marcados como não comprovados. Nível 4 depende de E10 e E12. Nível 5 é avaliado somente em E15.

### E14 · Canais contínuos e programação

Indicar exatamente uma origem, Ao vivo, Reprise ou Demonstração. Comentada é marca adicional. Testar as seis combinações. Em fim, falha ou revogação, interromper conforme E03, descartar fila e retirar da grade. Propor substituto autorizado ou aviso em até 5 s após a interrupção. Ensaiar com leitores ativos e pausados.

### E15 · Arena, direção automática e produção

Identificar confronto, resultado e revisão. O RicaGames homologa resultados provisórios. Em contestação, suspender progressão afetada e corrigir com histórico. Reenviar um resultado e corrigir outro após o avanço sem duplicar pontos. Conferir com visitante anônimo que sugestões, comentários e multitelas respeitam a liberação de cada confronto mesmo depois de trocar de mesa.

## Limites da revisão

- O parecer de E00 sugeria uma cópia para testar conflito. O plano usa arquivos sintéticos isolados e preserva o checkout compartilhado.
- Os prazos de concessão, retomada, invalidação de cópias e substituição de canal são propostas para homologação. A equipe deve medi-los e registrar as decisões antes de liberar o produto.
- E10 distingue o aceite mínimo do modo web da conclusão dos aplicativos por plataforma. E11 separa a comprovação de LAN do modo pela internet. E13 não certifica jogos que ainda não forneceram um produtor testado.
- Os responsáveis dos projetos, aparelhos físicos, limites de capacidade e homologação de resultados ainda precisam ser definidos ou demonstrados nas etapas indicadas.
- O desenvolvimento futuro precisa de nova revisão do código, testes e evidências ao fim de cada etapa.
