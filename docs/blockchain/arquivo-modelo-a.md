# Modelo A arquivado para o futuro distante

[Resultados](README.md) · [Caderno de ensaios](../ricagames-web3/21-ensaios.md) · [Comparação ativa de B e C](modelos.md)

**Decisão em 2 de janeiro de 2027.** Retirar A do plano ativo nas duas frentes. Preservar a hipótese e as condições de revisão. Não há data prevista para retomada. Os códigos A1 a A8 continuam designando testes de conta.

## A financeiro · Converter somente na saída

No desenho do [estudo de reserva](../ricagames-web3/15a-reserva-em-usdc.md), o operador reconhece internamente quanto deve e converte para USDC no pagamento. Durante a partida, o participante não tem uma reserva específica verificável que possa exercer por conta própria. Uma transferência no fim comprovaria aquela entrega. Continuariam faltando a prova de cobertura antes da partida e uma forma de resolver a obrigação caso o operador deixe de atender.

**Evidência disponível.** Em B6, desligar o decisor manteve a obrigação de custódia aberta. C1 e C5 mostraram que preço vencido, indisponibilidade de prestador ou pausa do ativo interrompem etapas da conversão. Essas dependências ajudam a explicar a decisão sobre A. Não houve uma implantação de A nem medição de câmbio real. Os testes em UM verificam o livro e a cotação separadamente.

**Só reabrir se for possível demonstrar em conjunto**

- Cobertura segregada e verificável antes do aceite, sem reutilizar a mesma garantia.
- Direito recuperável e opção de saída exercível mesmo se o operador desaparecer.
- Regras aceitas para vencimento da cotação, falta de liquidez, bloqueio do ativo e reconciliação de entregas parciais.
- Benefício mensurável sobre B e C para o mercado escolhido. Se a solução exigir reserva específica em contrato, classificá-la como C.

## A em partidas · Executar cada jogada na blockchain

A proposta exigiria que o andamento da mesa acompanhasse a disponibilidade e o tempo de confirmação da rede. Também seria preciso definir custo por ação, tratamento de interrupções, privacidade das informações escondidas e reprodução exata das regras em diferentes motores.

**Evidência disponível.** A comparação local exigiu cinco lances no Jogo da Velha e sete no Quatro em Linha até a vitória. A hipótese de uma transação por lance exigiria cinco e sete envios nesses exemplos, fora a preparação e o encerramento. A reexecução local já comparou todos os estados. Os circuitos atuais só cobrem dois finais específicos com lances públicos. Esses achados não medem taxas ou latência de uma blockchain. O motivo do arquivo é a falta de vantagem demonstrada para a experiência pretendida e as dependências ainda abertas.

**Só reabrir com um piloto que demonstre**

- Custo por partida inteira e tempo por lance, inclusive sob carga e instabilidade, dentro de limites definidos pelo produto antes da medição.
- Política reproduzível de relógio, interrupção, abandono, contestação e retomada sem perda de direitos.
- Proteção das informações ocultas quando aplicável e equivalência das regras ao motor do jogo em todas as plataformas alvo.
- Ganho de independência observável frente a B e C que compense a complexidade adicional.

O arquivo registra uma decisão de prioridade. Não há um teste reprovado de A sendo contabilizado como aprovado.
