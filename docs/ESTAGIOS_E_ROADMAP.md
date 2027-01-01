# PlayTable · Produto e próximos passos

[Índice](INDEX.md) · [Catálogo atual](CATALOGO_JOGOS.md) · [Arquitetura](ARQUITETURA_E_STACK.md) · [Plano da TV](RICAGAMES_TV.md)

| Frente | Situação no projeto | Como saber que avançou |
|---|---|---|
| Jogos locais e treino | Implementados. O perfil e a carteira de simulação são independentes. | [Critérios de partida e progresso](GAMIFICACAO.md) |
| Salas, Amigos e cassino simulado | Há código para os serviços opcionais. A disponibilidade depende do pacote e do ambiente. | [Salas](server/salas.md), [Amigos](server/amigos.md) e [carteira](server/cassino-instalacoes.md) |
| RicaGames TV | [TV web publicada](RICAGAMES_TV_PUBLICACAO.md), acessível também no navegador móvel. Distribuição dos clientes PlayTable compatíveis e aceite visual em aparelhos continuam pendentes. | [Piloto de Quatro em Linha](RICAGAMES_TV_PILOTO.md) com observadores independentes. |
| Login pela web e apostas reais | Direção futura. Faltam definições de produto, operação, elegibilidade e distribuição. | Decisões e evidências próprias para cada frente, descritas abaixo. |

Estas etapas não têm data de lançamento definida. Validar uma frente não libera automaticamente as demais.

## TV no celular

**Objetivo de produto.** Assistir pelo celular deve ter qualidade de apresentação superior à experiência de jogar a mesma partida. O espectador pode dedicar a tela à ação. O jogador ainda precisa de controles e informações particulares. A direção visual da transmissão deve aproveitar essa diferença.

O primeiro ensaio é [Quatro em Linha por convite](RICAGAMES_TV.md#e04). O espectador entra pelo link sem ocupar lugar. A experiência dentro do PlayTable pertence à [etapa E09](RICAGAMES_TV.md#e09). Parear uma televisão e usar o celular como controle pertencem às [etapas E10](RICAGAMES_TV.md#e10) e [E11](RICAGAMES_TV.md#e11). Replays persistentes e produção de eventos têm [etapas próprias](RICAGAMES_TV.md#e12).

**Estado do piloto.** A equipe registrou os testes locais no [relatório de execução](RICAGAMES_TV_EXECUCAO.md). O piloto exige aceite dos participantes humanos. Os resultados locais e os [critérios de liberação](RICAGAMES_TV_PILOTO.md#metas-propostas-e-evidência) são acompanhados separadamente.

### O que aparece em Assistir

| Momento | Em pé | Deitado |
|---|---|---|
| Entrada no meio da partida | Nome do jogo, participantes autorizados, placar, vez e última ação. | Mesa em destaque com placar compacto na lateral. |
| Lance decisivo | A câmera acompanha a jogada e preserva o contexto. O último lance ganha destaque temporário. | Visão geral com opção de detalhe e retorno ao enquadramento automático. |
| Interrupção | Indicar atraso ou reconexão. Manter a última posição confirmada com o horário. | Recuperar a posição pública mais recente sem repetir animações nem alterar o resultado. |
| Encerramento | Mostrar a jogada decisiva e o resultado por lado. | Oferecer reprise quando autorizada. Uma revanche precisa de novo convite. |

**Exemplos de direção.** No Quatro em Linha, acompanhar a queda sem perder a grade e iluminar as quatro casas vencedoras. Na Sinuca, enquadrar a mesa inteira antes da tacada e usar outro ângulo para a caçapa após a confirmação. Em cartas, mostrar a mesa pública e a quantidade de cartas por pessoa. No Caça-Palavras, acompanhar o traço confirmado e a mudança no placar sem enviar o mapa das soluções.

### Como avaliar se ficou melhor

Critérios propostos para a [validação do piloto](RICAGAMES_TV_PILOTO.md#metas-propostas-e-evidência) e da experiência móvel. Ainda não há aceite visual.

1. Capturar **o mesmo lance no mesmo aparelho** nas visões Jogar e Assistir. Comparar celular em pé e deitado, tablet nas duas posições e desktop. Registrar versão, resolução, rede e qualidade selecionada.
2. Comparar legibilidade do placar, área útil da mesa, compreensão da última jogada e fluidez da câmera. Pedir que o observador identifique quem jogou, o que mudou e quem está na frente. Guardar as duas capturas e registrar qual melhoria ficou demonstrada.
3. Oferecer boa iluminação, materiais, som e transições próprios para a transmissão. Medir tempo por quadro, quadros perdidos, uso de memória, aquecimento e bateria em aparelhos de capacidades diferentes. Reduzir efeitos antes de comprometer o placar ou a leitura das peças. Respeitar redução de movimento.
4. Comparar a partida com TV ligada e desligada. Usar as metas e a ficha do piloto para latência, retomada e carga. Reprovar se houver alteração da partida, exposição de segredo ou crédito de XP, treino, ranking ou moedas ao espectador.

O [inventário por modalidade](RICAGAMES_TV_JOGOS.md) define o que pode ser mostrado. Publicar somente eventos autorizados após a regra confirmar cada ação. O leitor não recebe o estado privado da mesa. Consentimento para assistir, divulgar, gravar e exibir destaques deve ser tratado por finalidade. A indisponibilidade da TV preserva a partida.

## Conta web e apostas reais

São duas decisões de produto separadas. A direção futura prevê que a pessoa entre pela web e possa acessar apostas reais quando o produto estiver autorizado e disponível para ela. Hoje o PlayTable permite jogar localmente sem login web. As moedas **PT** continuam fictícias, sem compra, transferência, saque ou conversão em dinheiro.

| Área | Decisão a registrar antes de implementar | Caso de aceitação proposto |
|---|---|---|
| Conta web | Definir onde a pessoa entra e sai, como recupera acesso e se quer vincular um dispositivo. Definir o que acontece com progresso local, Amigos e contas já existentes. | Trocar de conta em um aparelho compartilhado preserva os perfis separados. Cancelar o vínculo mantém o jogo offline disponível. |
| Produto com dinheiro real | Definir modalidades, canal de acesso, operador, territórios, elegibilidade e responsáveis pelas revisões jurídica, de privacidade e de distribuição. | Uma conta autenticada sem elegibilidade continua sem acesso à operação. O simulador permanece autônomo. |
| Saldos e resultados | Projetar registro financeiro e apuração próprios, com histórico, contestação, conciliação e tratamento de interrupções. | Restaurar um save, repetir um resultado, ganhar XP, receber PT ou assistir a um replay nunca cria dinheiro nem liquida uma aposta. |
| Proteção do jogador | Definir verificações de identidade e idade, limites, autoexclusão, suporte, tratamento de dados e respostas a incidentes. | Documentar testes de recusa, suspensão e recuperação antes da ativação. |
| Relação com TV | Decidir separadamente quais partidas podem ser transmitidas e com qual atraso. | Um link de TV permite apenas assistir ao conteúdo autorizado. A imagem exibida não decide um resultado financeiro. |

A identidade de [Amigos](server/amigos.md), a [credencial por instalação](server/cassino-instalacoes.md) e o Play Games já têm finalidades próprias. Não há decisão de unificá-los. A [sala de jogos clássicos](server/salas.md) ordena mensagens e os aparelhos simulam a partida. Esse fluxo, os saves e a carteira PT ficam fora de qualquer futura apuração financeira.

## Distribuição

Acompanhe versões no [histórico](../CHANGELOG.md). Separe a preparação do pacote, os testes em aparelho, a submissão, a análise da loja e a disponibilidade pública. Os procedimentos de uma versão antiga valem como histórico.

- [ ] **Ideia para a Coreia do Sul (KR)** — Avaliar uma edição do PlayTable só com jogos de mesa, sem cassino nem outras simulações de apostas. Manter a edição dos demais países intacta. Excluir da compilação regional os modos restritos, recursos, atalhos e convites para essas partidas. Testar também offline, com outros idiomas e com partidas salvas. Antes de solicitar a distribuição em KR, confirmar com as lojas a forma de entrega regional, revisar a ficha e verificar as exigências de classificação do GRAC. Manter KR fora da distribuição até a aprovação.
