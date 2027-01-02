# 14 · Livro financeiro e conciliação

[← 13](13-elegibilidade.md) · [Índice](README.md) · [Avançar para 15 →](15-apostas.md)

**Hipótese contábil para o laboratório.** O livro registra fatos econômicos com partidas dobradas. A primeira versão do login não tem esse livro. Cada lançamento pertence a uma entidade, titular, operação, unidade, rede quando aplicável e referência externa conciliável. Registrar valores em unidades mínimas inteiras. Separar moedas e redes mesmo quando o símbolo é igual.

## Exemplo contínuo sem valor real

UM significa unidade monetária fictícia. Para conferir a aritmética, o laboratório inicia com 100 UM disponíveis para Ana e 20 UM de cobertura do operador, com origens e controles separados. Nenhuma UM é PT. O exercício usa uma obrigação de 10 UM com pagamento bruto possível de 18 UM. A diferença de 8 UM exige cobertura do operador.

| Evento de teste | Débito | Crédito | Valor |
|---|---|---|---:|
| Reconhecer aporte confirmado | Ativo sob guarda de clientes | Obrigação disponível de Ana | 100 UM |
| Registrar cobertura própria | Ativo próprio | Cobertura livre | 20 UM |
| Reservar participação | Obrigação disponível de Ana | Obrigação reservada de Ana | 10 UM |
| Comprometer a diferença máxima | Cobertura livre | Cobertura comprometida | 8 UM |
| Decisão final favorável a Ana | Obrigação reservada de Ana | Obrigação disponível de Ana | 10 UM |
| Reconhecer a parcela própria devida | Cobertura comprometida | Obrigação a liberar para Ana | 8 UM |
| Reforçar a guarda após transferência confirmada | Ativo sob guarda de clientes | Ativo próprio | 8 UM |
| Liberar a diferença após conciliação | Obrigação a liberar para Ana | Obrigação disponível de Ana | 8 UM |

Ao final há 108 UM de obrigação disponível com Ana e 12 UM de cobertura livre. Os ativos são 108 UM sob guarda e 12 UM próprios. A movimentação entre controles depende de regra, autorização e confirmação. Enquanto o reforço estiver pendente, distinguir valor devido de valor liberado para retirada. A conta de cobertura é uma simplificação de laboratório. O plano contábil e fiscal de produção requer validação profissional por entidade.

**Caminhos alternativos a partir da reserva.** Em cancelamento, reverter as duas reservas e retornar a 100 e 20. Em desfecho desfavorável, baixar a reserva de Ana conforme a regra acordada, reconhecer o resultado do operador e liberar a cobertura. Sem taxas, a posição econômica final seria 90 e 30, com transferência entre controles conciliada. Cada cenário começa do mesmo ponto, sem acumular desfechos.

## Invariantes

- Débitos e créditos se equivalem em cada unidade. Um evento de conversão tem duas pernas associadas por referência e contrapartidas próprias. Uma equivalência cambial não fecha débitos de moedas diferentes.
- Disponível, reservado, contestado, em trânsito e devido ainda não liberado ocupam posições distintas. O mesmo montante não aparece em duas delas. Uma reserva em contrato retira a disponibilidade no livro.
- Pedidos repetidos com a mesma referência e os mesmos termos devolvem o resultado anterior. Reutilizar referência com termos diferentes gera conflito. Dois pedidos simultâneos disputam o mesmo saldo de forma indivisível.
- Correções são lançamentos compensatórios com motivação, autor e referência. Nunca editar silenciosamente um histórico encerrado.
- Segregar ativos de clientes, cobertura do operador, taxas, obrigações e valores em investigação. Saldo visível em carteira não equivale automaticamente ao valor disponível de uma pessoa.

## Fechamento

Conciliar continuamente e no encerramento de cada período o livro, o extrato do prestador e as evidências de rede pertinentes. Comparar por unidade, titular, rede, contrato, evento e estado de confirmação. Divergências abrem caso com responsável, prazo e bloqueio seletivo. Conferir que o saldo inicial mais os movimentos explica o saldo final e que as obrigações estão cobertas.

**Aceite.** Reconstruir as posições a partir do histórico. Repetir a decisão e a confirmação externa sem crédito novo. Simular ausência da cobertura de 8 UM e rejeitar a reserva antes da aceitação. Continuar o cenário favorável em [conversão](16-conversao.md).
