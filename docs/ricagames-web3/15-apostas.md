# 15 · Apostas, apuração e contestação

[← 14](14-livro-financeiro.md) · [Índice](README.md) · [Avançar para 15A →](15a-reserva-em-usdc.md)

**Hipótese futura.** Separar o resultado esportivo ou de jogo do contrato econômico aceito pelo titular. A mesma partida pode ser inteiramente recreativa. Cada serviço mantém sua competência, e o operador deve comprovar autorização para a modalidade e o território. [Elegibilidade](13-elegibilidade.md).

## Ciclo de uma obrigação

| Momento | Condição e evidência | Se falhar |
|---|---|---|
| Proposta | Identificar evento, modalidade, versão das regras, participantes, unidade, valor em risco, pagamento bruto possível, taxas, encerramento, empate, abandono e recurso. | Não reservar com termos incompletos ou expirados. |
| Confirmação | Validar titular, limites, local, política vigente e consentimento vinculado aos termos. Uma sessão de jogo sozinha não basta. | Recusar alterações de última hora e pedir nova confirmação. |
| Reserva e aceite | Tornar indisponíveis a participação e a cobertura máxima necessárias. Emitir recibo único após a confirmação das reservas. | Se houver falha parcial, reconciliar e liberar a parte sem obrigação. Não iniciar por saldo esperado. |
| Evento em curso | Fixar a versão das regras e fechar o aceite no limite previsto. Manter provas da ordem e tempo. | Indisponibilidade segue a regra divulgada de retomada, suspensão ou cancelamento. |
| Resultado provisório | Verificador independente confere identidade dos participantes, integridade, regras e desfecho. | Evidências inconsistentes abrem análise. Guardar os valores sem crédito sacável. |
| Contestação | Informar prazo, responsável e acesso à decisão fundamentada. Separar quem analisou o resultado de quem libera dinheiro. | Tratar ausência de resposta, suspeita de conluio e falha do árbitro conforme política prévia. |
| Encerramento | Uma decisão final reconhece pagamento, perda ou devolução. Confirmar cobertura e conciliação antes da disponibilidade. | Uma repetição devolve o mesmo recibo. Retificação posterior gera ajuste auditável. |

## Recibo do cenário fictício

~~~text
Operação de laboratório  0042       Sem valor real
Valor reservado                    10,00 UM
Cobertura adicional                 8,00 UM
Pagamento bruto possível           18,00 UM
Ganho líquido possível              8,00 UM
Perda máxima do participante       10,00 UM
Situação                            Em contestação
Crédito liberado neste momento      0,00 UM
~~~

No cenário favorável do [livro](14-livro-financeiro.md), a liberação bruta de 18 UM leva o disponível de 90 a 108 UM. O valor da participação já está incluído nesse pagamento. A conversão para outra unidade é uma escolha posterior com autorização própria.

## Se a reserva estiver em blockchain

Registrar a rede e o ativo da reserva, condição de saída, prazo de disputa, verificador responsável, política de atualização e limite de paralisação. Definir quem pode apresentar prova quando o portal cair. O contrato não conhece por si só a verdade de uma partida ocorrida fora da rede.

Para o piloto, testar um operador que desaparece, um participante que para de assinar e um árbitro que apresenta decisões contraditórias. Uma versão em contrato só avança se evitar liquidação dupla e retenção indefinida, inclusive sem interface oficial. Nenhuma transmissão, replay, arquivo local ou voto isolado decide pagamentos.

**Aceite.** Uma obrigação tem um único desfecho econômico efetivo. Cancelar e pagar o mesmo compromisso simultaneamente precisa resultar em conflito controlado. Uma autoexclusão bloqueia novos compromissos e encaminha os anteriores para resolução cabível.
