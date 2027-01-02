# 16 · Conversão entre dinheiro e USDC

[← 15A](15a-reserva-em-usdc.md) · [Índice](README.md) · [Avançar para 17 →](17-usdc.md)

**Três decisões diferentes.** Comprar ou vender USDC exige cotação e liquidez. Retirar USDC para outra carteira na mesma rede exige uma transferência. Mover USDC entre redes exige controle de origem e destino. Cada ação tem recibo e autorização próprios.

## Cotação de exemplo

Valores inteiramente fictícios, sem relação com câmbio atual. A pessoa possui 108 UM liberadas no [exemplo contábil](14-livro-financeiro.md). A cotação já incorpora a margem de câmbio. O preço do prestador e a taxa explícita devem ser discriminados sem duplicação.

~~~text
Converter saldo de teste                      Simulação
Origem                                       108,00 UM
Preço da compra                         5,00 UM por USDC
Valor convertido                              50,00 UM
Tarifa de conversão                            0,50 UM
Débito total                                  50,50 UM
Crédito após liquidação                10,000000 USDC de teste
Rede escolhida                                Base de teste
Saldo restante                                57,50 UM
Retirada externa                              Não incluída
~~~

O exemplo presume um prestador que entrega 10 USDC na rede acordada e liquidação completa das duas pernas. A tarifa de retirada, se houver, será apresentada em outra operação. O ativo não é depósito bancário nem promessa de conversão pelo preço exibido em outra plataforma.

## Caminho inverso

Em um cenário alternativo, vender as 10 unidades de teste a 4,90 UM por USDC gera 49,00 UM brutas. Descontar 0,50 UM de tarifa deixa 48,50 UM líquidas. O saldo final é 106,00 UM e zero USDC. A diferença de 2,00 UM resulta de preços diferentes e das duas tarifas. Esta alternativa consome as mesmas 10 unidades que seriam usadas no [estudo de retirada](17-usdc.md). Escolher apenas um caminho por execução.

## Controles da operação

1. O prestador habilitado devolve uma proposta identificada com titular, sentido, preço, fonte, montante, precisão, arredondamento, tarifas, total, rede, prazo exato e quantidade líquida garantida ou mínima.
2. Confirmar a proposta visível com autorização financeira independente. Mudança de preço, ativo, destino, rede ou prazo invalida o aceite. Evitar recotação automática em prejuízo da pessoa.
3. Reservar o débito e validar liquidez do prestador. Registrar a saída em UM contra a liquidação com o prestador e a tarifa em separado. Em USDC, reconhecer o ativo recebido e a obrigação do titular após confirmação adequada.
4. Distinguir cotação expirada antes do envio, execução recusada, execução parcial, resultado desconhecido e liquidação confirmada. Sem execução comprovada, liberar a reserva apenas após afastar uma execução tardia. Se uma perna liquidou, manter a diferença em conciliação sem inventar a outra.
5. Interromper novas cotações diante de perda de paridade, ausência de liquidez, divergência relevante de preço ou indisponibilidade do prestador. Informar as obrigações em aberto e registrar a resolução.

**Limites.** Não converter PT, XP ou créditos de loja. Não presumir acesso do jogador a resgate direto pelo emissor. O prestador e a operação precisam passar pela [análise de elegibilidade](13-elegibilidade.md) e pelos [termos aplicáveis do USDC](https://www.circle.com/legal/usdc-terms).

**Aceite.** Repetir a mesma cotação não gera duas compras. Uma taxa nova exige nova confirmação. O livro fecha em cada unidade e o extrato explica a diferença entre o preço de compra e o de venda.
