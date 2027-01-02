# O que descentralizar no RicaGames

[Caderno de ensaios](../ricagames-web3/21-ensaios.md) · [Modelo A arquivado](arquivo-modelo-a.md) · [Condições de continuidade](../ricagames-web3/21-ensaios.md#d-e-e--resultados-e-continuidade)

**Decisão da etapa 2, em 2 de janeiro de 2027.** Manter B e C em avaliação nas duas frentes. A letra do modelo identifica a arquitetura. Os códigos A1 a E2 identificam testes do [caderno original](../ricagames-web3/21-ensaios.md). Os oito testes de acesso seguem necessários em todas as arquiteturas.

## Conta e recuperação

A pessoa cria o perfil com um provedor fictício. O cofre em memória gera o segredo e libera uma cópia de 12 palavras mediante autorização separada. Perdido o provedor, o outro cliente deriva a chave, assina um desafio e recupera a mesma identidade. No ensaio [A1](../ricagames-web3/21-ensaios.md#a--conta-e-recuperação), a fase 85 reapareceu e a 86 continuou na fila do primeiro aparelho. O diretório continua necessário para conferir revogações e buscar progresso.

Na guarda pessoal, o servidor recebe a chave pública. Adicionar um provedor abre o perfil. A conta não ganha uma cópia recuperável no cofre. Trocar de guarda exige uma nova raiz. Uma frase conhecida pelo RicaGames fica restrita à identidade. Para valores futuros, prever uma carteira independente e uma autorização específica.

## Dinheiro comprometido antes da partida

| Questão | B · Custódia com saldo em USDC | C · Reserva específica em contrato |
|---|---|---|
| Onde está o compromisso? | No livro do operador, com posições por titular e ativo. | No estado de uma reserva com participantes, prazos e saídas definidos. |
| Quem altera o saldo? | O serviço do operador executa a decisão. | O código aceita a decisão da autoridade simulada na janela ou uma chamada de devolução no limite. |
| O que acontece sem árbitro? | A reserva segue pendente até a volta da autoridade. | Qualquer chamador do ensaio pôde acionar a devolução após o prazo. É preciso executar essa chamada. |
| O que falta provar? | Lastro frente ao total de obrigações, recuperação durável, segregação, governança e saída na falha do operador. | Token, cobertura, verificação da decisão, administração, bloqueios, relógio, custos e execução externa. |

Em [B6](../ricagames-web3/21-ensaios.md#b--reservas-e-liquidação), uma comparação usou participante e cobertura do operador em B e dois participantes em C. Em [B7](../ricagames-web3/21-ensaios.md#b--reservas-e-liquidação), repetimos os mesmos quatro desfechos com duas pessoas também no livro de custódia para comparar as posições. Cada modelo usou um conjunto independente de 20 unidades fictícias. Somar os dois livros duplicaria o valor do exemplo.

| Cenário de B7 | Pessoa 1 | Pessoa 2 | Reserva | Total |
|---|---:|---:|---:|---:|
| Falta a segunda adesão e o prazo vence | 10 | 10 | 0 | 20 |
| Disputa aberta | 7 | 7 | 6 | 20 |
| Vitória da primeira pessoa | 13 | 7 | 0 | 20 |
| Empate | 10 | 10 | 0 | 20 |

**Verificação adicional de C.** O compilador Solidity gerou 3.113 bytes de código de execução. A EVM executou cinco trajetórias três vezes, com 267 chamadas incluindo leituras e 138 recusas esperadas. A adesão terminou no instante 10. A decisão foi permitida a partir de 50 e antes de 100. Sem decisão até 100, uma conta externa ao par pediu a devolução. Na disputa revisada com vitória da segunda pessoa, as posições terminaram em 7 e 13. Os números são instantes fictícios.

O contrato de laboratório fixa dois participantes e um árbitro. Ele trata saldos como contadores internos, sem movimentar ERC-20. O executor fornece remetente e tempo. O árbitro informa a revisão. Ainda não há verificador de prova dentro do contrato. Os protótipos Python e Solidity compartilham cenários, com níveis de detalhe distintos. Por exemplo, o contrato exige contestação antes de 50. O simulador Python permite abrir a disputa durante a partida sem conferir esse limite. Unificar essa regra antes de integrar.

## Partidas

| Questão | B · Lances assinados e arbitragem | C · Computação verificável |
|---|---|---|
| Evidência | Participantes assinam lances encadeados. Um verificador independente refaz as jogadas e compara com o Godot. | Dois circuitos específicos aceitam entradas públicas de partidas curtas e geram provas Groth16 locais. |
| Resultado | Nenhuma divergência nas 12 posições. Histórico incompleto, ordem inválida ou encerramento conflitante impedem a decisão. | Seis provas válidas aceitas. Trocar o último lance público invalidou as seis verificações correspondentes. |
| Limite | Falta uma fonte de tempo confiável, garantia de disponibilidade da última jogada e política de contestação com operadores separados. | Jogo da Velha cobre vitória no quinto lance. Quatro em Linha cobre vitória vertical no sétimo. As jogadas são públicas. Faltam partidas gerais, autorização, tempo, empate e abandono. |

O circuito de Jogo da Velha representa oito linhas de vitória. O de Quatro em Linha exige as quatro peças de quem começou em uma mesma coluna, com as peças adversárias nas demais. A geração das provas usa parâmetros efêmeros. O ensaio não demonstra uma máquina virtual de uso geral, sigilo de cartas, determinismo de física, custo público ou viabilidade de todo o catálogo.

## Decisão de produto

1. **Conta.** Prosseguir com um piloto sem blockchain. Medir recuperação com provedores e dispositivos reais e adequar as filas do cliente existente.
2. **B.** Usar a custódia como referência de conciliação e a reexecução assinada como referência de resultado. Exigir avaliação separada da dependência do operador.
3. **C.** Priorizar a reserva com saída independente quando essa garantia for requisito. Continuar medindo provas para jogos de regras pequenas. A arquitetura permite combinar a arbitragem B com a reserva C.
4. **Antes de juntar os pilotos**, vincular reserva, matéria da disputa, versão de regras, titulares, prazo e decisão verificada. Um placar ou um arquivo de recuperação jamais deve bastar para pagar. Separar a [decisão de elegibilidade](../ricagames-web3/13-elegibilidade.md) de qualquer êxito técnico.

A evolução para Web3 pode ocorrer por função. Hoje ainda dependemos do diretório para a conta, dos dados disponíveis para a partida e de um decisor para o vencedor. A devolução por prazo resolve uma indisponibilidade específica. Ela não apura quem venceu.
