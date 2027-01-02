# 21 · Caderno de testes de viabilidade

[← 20](20-worktrees.md) · [Índice](README.md)

**Etapa 2 · 24 casos aprovados em laboratório.** Consulte os [resultados e as pendências por plataforma](../blockchain/README.md). Este roteiro mantém os critérios originais. As letras dos blocos identificam grupos de testes. A arquitetura A foi [arquivada](../blockchain/arquivo-modelo-a.md).

## A · Conta e recuperação

| Caso | Cenário | Evidência para aprovação |
|---|---|---|
| A1 | Bloquear o acesso a blockchain e provedores de carteira. Criar conta gerenciada com provedor simulado, fazer cópia e recuperar no segundo cliente sem o provedor original. | Mesma identidade, nenhuma consulta blockchain e apenas o progresso confirmado. |
| A2 | Recuperar com vetores públicos BIP-39 em dois clientes independentes. Variar ordem, normalização, versão e frase desconhecida. | Chaves públicas coincidem para entrada válida. Não abrir outra conta diante de falha. |
| A3 | Criar conta pessoal, vincular e remover login social. Tentar exportar a frase pelo método social. | O método autorizado abre somente o perfil. O serviço não obtém a raiz pessoal. |
| A4 | Interromper troca de guarda antes e depois da confirmação, depois repetir. | Uma raiz ativa por vez, dados legíveis e nenhum retorno ao controlador revogado. |
| A5 | Repetir desafio e código de TV. Revogar o telefone antigo e pedir privilégio de jogador com passe de espectador. | Nenhuma elevação de acesso. TV sem permissão de jogar ou assinar. |
| A6 | Alternar contas no mesmo tablet com filas offline, expiração 401 e falha temporária 503. | Sem vazamento entre perfis, exclusão indevida ou perda de itens ainda não enviados. |
| A7 | Migrar Amigos, PT e campeonatos duas vezes, com interrupção e conflito de instalações. | Mesmos vínculos e saldo oficial. Conflitos explícitos. Nenhum crédito novo. |
| A8 | Perder todos os fatores, tentar atendimento e inspecionar telemetria de teste. | Política de recuperação respeitada. Nenhuma frase, token ou credencial em relatório. |

Repetir a troca Android → iOS, iOS → desktop e desktop → celular. Verificar acesso web com passkey ou aprovação pelo aparelho e TV apenas como espectadora. Se uma plataforma não for exercitada, marcar pendente, inclusive quando o simulador passou.

## B · Reservas e liquidação

| Caso | Cenário | Evidência para aprovação |
|---|---|---|
| B1 | Login válido, perfil sem elegibilidade, mercado bloqueado, autoexclusão ou autorização vencida. | Nenhum compromisso novo. Preservar consulta e resolução de obrigações existentes. |
| B2 | Simular o [livro de 100 + 20 UM](14-livro-financeiro.md) por caminhos independentes. | Vitória termina em 108 + 12, cancelamento em 100 + 20 e perda em 90 + 30. Soma de controle igual a 120 em todos. |
| B3 | Duas reservas simultâneas incompatíveis, cobertura insuficiente e mesma decisão entregue várias vezes. | Sem saldo disponível negativo, compromisso sem cobertura ou pagamento duplicado. |
| B4 | Contestar, tentar pagar e cancelar simultaneamente e receber uma retificação posterior. | Um efeito econômico por decisão vigente. Correção rastreável. Nenhuma liberação durante disputa. |
| B5 | Restaurar PT, XP e saves. Tentar autorizar retirada usando login recuperado ou resultado transmitido pela TV. | Zero movimentações financeiras. |
| B6 | Comparar operador e reserva simulada em contrato. Derrubar portal e árbitro em momentos diferentes. | Verificar regra de saída e prazo. Não contar a reserva nos dois lados. Documentar eventual dependência sem solução. |
| B7 | Reproduzir os quatro [desfechos em USDC simulado](15a-reserva-em-usdc.md) com duas pessoas, depois tentar alterar o destinatário. | Total de controle de 20 em todas as fases, sem segunda liberação. Uma troca de rede posterior não reabre a partida. |

## C · Conversão e redes

| Caso | Cenário | Evidência para aprovação |
|---|---|---|
| C1 | Comprar e vender conforme [cotação fictícia](16-conversao.md), depois testar preço vencido, execução parcial e tarifa alterada. | Compra deixa 57,50 UM e 10 USDC simulados. Caminho de venda termina em 106 UM. Mudança de termos exige novo aceite. |
| C2 | Testar eventos duplicados, dois eventos no mesmo envio, rede errada, token homônimo e reorganização. | Um crédito por evento confirmado e válido. Itens ambíguos em investigação. |
| C3 | Em cópia independente da posição de compra, retirar 5 incluindo taxa de 0,10 e perder a confirmação. | Extrato mostra 4,90 entregues, 0,10 de tarifa e 5 disponíveis. Nenhum reenvio indevido. |
| C4 | Em outra cópia, interromper a [transferência entre redes](18-transferencias.md) em cada etapa e aplicar eventos fora de ordem. | Origem 4, destino 5,98 e tarifa 0,02 após confirmação. Nenhum crédito duplo ou nova queima. |
| C5 | Suspender fonte de preço, atestação, consulta de destino ou prestador. Simular bloqueio do ativo. | Preservar pendências e alarmes. Cada retomada reconcilia a referência original. Login continua disponível. |

## D e E · Resultados e continuidade

| Caso | Cenário | Evidência para aprovação |
|---|---|---|
| D1 | Reexecutar Jogo da Velha e Quatro em Linha com verificador independente. | Mesma sequência, regras e resultado sem segredo do servidor de salas. |
| D2 | Variar ordem, participante, versão, posição ocupada, tempo limite, abandono e estado final. | Recusar prova inconsistente ou produzir disputa justificada. Nenhum prêmio baseado só no placar. |
| E1 | Desligar separadamente diretório, cofre, rede, portal, sala, indexador e réplica de dados. | Matriz de continuidade, recuperação e paradas seguras por serviço. |
| E2 | Restaurar exportação em outro cliente e verificar prova histórica, revogação posterior e versão defasada. | Distinguir validade histórica de autoridade atual. Não aceitar um arquivo para reconstruir saldo. |

## Como registrar e decidir

Para cada caso, anotar revisão dos repositórios, ambiente, dispositivo, hipótese, preparação, entradas fictícias, resultado esperado e observado, repetição, duração, evidência sem segredos e limitações. Usar **aprovado**, **reprovado**, **bloqueado** ou **pendente**. Um ensaio local não mede taxas reais nem comprova disponibilidade de rede pública.

Medir tempo de login e restauração, atraso de revogação, divergência entre verificadores, tempo de reserva e conciliação, taxa por rota, pendências e recuperação após falha. Informar tamanho da amostra e separar tempo simulado de tempo observado.

Qualquer acesso indevido, segredo exposto, crédito duplicado ou diferença contábil inexplicada reprova a frente afetada. Registrar recomendação de continuar, redesenhar ou interromper por hipótese. Aprovação técnica não autoriza oferta de apostas, lançamento, transação ou operação financeira.

[Voltar ao plano](README.md) · [Preparação das worktrees](20-worktrees.md)
