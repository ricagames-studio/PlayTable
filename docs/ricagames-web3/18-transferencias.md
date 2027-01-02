# 18 · Transferências entre redes

[← 17](17-usdc.md) · [Índice](README.md) · [Avançar para 19 →](19-seguranca.md)

**Pergunta.** Como uma pessoa com saldo em USDC nativo na Base poderia receber USDC nativo na Arbitrum sem ficar com crédito disponível em duas redes?

A primeira hipótese é o [Cross-Chain Transfer Protocol da Circle](https://developers.circle.com/cctp), com transferência padrão e sem adiantamento. O protocolo destrói as unidades na origem e permite emiti-las no destino mediante uma mensagem atestada. Há dependência do serviço de atestação da Circle. [Guia técnico](https://developers.circle.com/cctp/references/technical-guide) e [políticas de confirmação](https://developers.circle.com/cctp/concepts/finality-and-block-confirmations).

## Exemplo de simulação

Cenário alternativo à retirada e à venda. Ana tem 10 unidades fictícias na Base, quer mover 6 para Arbitrum e manter 4 na origem. A tarifa fictícia de serviço de 0,02 está incluída no débito total. Neste exemplo, o operador retém essa tarifa na origem e absorve os demais custos. Não é uma tabela de tarifas do protocolo.

| Momento | Disponível na Base | Reservado | Em trânsito | Disponível na Arbitrum | Tarifa separada |
|---|---:|---:|---:|---:|---:|
| Antes | 10,00 | 0 | 0 | 0 | 0 |
| Aceite | 4,00 | 6,00 | 0 | 0 | 0 |
| Queima de 5,98 confirmada | 4,00 | 0 | 5,98 | 0 | 0,02 |
| Atestação recebida | 4,00 | 0 | 5,98 | 0 | 0,02 |
| Emissão confirmada e conciliada | 4,00 | 0 | 0 | 5,98 | 0,02 |

A coluna “Em trânsito” representa obrigação em processamento. O total de controle em cada linha é 10. Se o destino for uma carteira externa, a quantia entregue aparece no recibo de saída, sem criar também um saldo interno.

## Quem decide cada transição

1. O titular confirma origem, destino, ativo, beneficiário, tarifas, prazo estimado, quantidade líquida e tratamento de falhas. O serviço verifica disponibilidade em ambas as redes e reserva o valor.
2. O operador registra a referência da operação e observa a queima na origem. Confere ativo, valor, domínio, destinatário e finalidade antes de avançar.
3. A atestação corresponde exatamente à mensagem e à rota esperadas. Atestação recebida sozinha não comprova entrega.
4. O observador do destino confirma evento de emissão, beneficiário e valor líquido. A conciliação liga as evidências dos dois lados à mesma obrigação e impede crédito repetido.

## Se a operação parar no meio

| Falha | Decisão |
|---|---|
| Cancelamento antes da transmissão | Liberar reserva após confirmar que nada foi enviado. |
| Transmissão com resultado incerto | Consultar origem e prestador. Manter pendente. Não repetir a queima. |
| Queima confirmada, sem atestação | Manter obrigação em trânsito, acompanhar a mesma mensagem, notificar e escalar por prazo. Não recriar fundos na origem. |
| Atestação vencida ou destino indisponível | Confirmar o estado original e retomar pela mesma mensagem conforme o protocolo. Nunca redirecionar o beneficiário silenciosamente. |
| Emissão ocorreu, resposta se perdeu | Reconciliar pelo evento de destino e identidade da mensagem, sem segunda emissão ou crédito. |
| Endereço bloqueado, rede suspensa ou inconsistência | Pausar a rota, preservar provas e encaminhar ao responsável. Não prometer prazo ou reversão sem confirmação. |

**Alternativa para comparação.** Um prestador com liquidez própria no destino pode quitar a mesma obrigação por outra infraestrutura. Isso introduz risco de contraparte e tesouraria. Nunca combinar os dois caminhos para a mesma solicitação sem prova de cancelamento definitivo da primeira execução.

**Aceite.** Interromper o exercício em cada linha, reiniciar e recuperar uma única posição econômica. Medir custo integral, tempo até confirmação de origem, atestação, disponibilidade final e duração das pendências. Uma rota paralisada não afeta login e partidas recreativas.
