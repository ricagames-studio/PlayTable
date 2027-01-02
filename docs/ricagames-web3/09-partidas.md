# 09 · Partidas verificáveis e campeonatos

[← 8](08-dados.md) · [Índice](README.md) · [Avançar para 10 →](10-conta-web3.md)

**Piloto recomendado.** Jogo da Velha primeiro, Quatro em Linha em seguida. São jogos de informação aberta com regras que podem ser reexecutadas de forma independente. Nenhum teste precisa envolver aposta ou prêmio de valor.

## O que já existe

Nas [mesas reservadas](../../rust/rooms/src/reserved.rs), o RicaGames emite bilhetes, a sala autentica o histórico com um segredo compartilhado e o módulo `rust/src/championships/proof` do repositório RicaGames reexecuta os lances. O módulo integra trabalho em andamento. O segredo compartilhado limita a verificação independente da origem. Uma imagem de TV ou um placar enviado pelo aparelho não substitui o registro.

## Evolução proposta

1. Fixar antes da partida a modalidade, versão das regras, configuração inicial, participantes, política de tempo, abandono, empate e árbitro aplicável.
2. Delegar a cada dispositivo uma autorização curta, exclusiva daquela partida. Vincular cada lance à mesa, jogador, ordem, estado anterior e versão das regras. Conservar recibo de aceite ou recusa.
3. Distribuir aos participantes evidência suficiente para verificar a ordem e detectar omissões. Registrar o relógio e sua autoridade. A assinatura isolada de um jogador não prova que chegou a tempo.
4. Reexecutar em outro cliente, sem segredo da sala. Comparar cada estado e o resultado. Se um jogador não assinar o encerramento, oferecer contestação com prazo e evidência. A sala não ganha autoridade unilateral de pagamento.
5. Classificar o resultado como provisório, contestado, final ou anulado. Vincular a decisão ao histórico exato. A [apuração financeira](15-apostas.md) exige outra decisão e obrigação prévia.

## Estratégias por família

| Família | Primeiro teste | Principal obstáculo |
|---|---|---|
| Tabuleiros abertos | [Comparar B e C](../blockchain/modelos.md) com reexecução de lances assinados e provas de computação. A execução de cada lance na blockchain ficou [arquivada](../blockchain/arquivo-modelo-a.md). | Ordem, relógio, disponibilidade do último estado e abandono. |
| Ludo e jogos com dados | Definir o evento aleatório e a regra para desistência antes de revelar o sorteio. | Impedir escolha de resultado pelo último participante a revelar. |
| Poker, Truco, Dominó e Batalha Naval | Estudar distribuição privada de informação e prova das ações permitidas. | Aleatoriedade pública sozinha expõe cartas ou peças. |
| Sinuca | Medir determinismo dos motores em arquiteturas diferentes. | Física, arredondamento e custo de verificar a simulação. |
| Treino e fases offline | Exportar progresso pessoal com rótulo de origem. | O cliente controla o ambiente. Um save não comprova desempenho competitivo. |

Canais de estado exigem que alguém tenha o estado atualizado e consiga contestar dentro do prazo. Dados de contratos públicos são observáveis. [Canais de estado no Ethereum](https://ethereum.org/en/developers/docs/scaling/state-channels/) e [privacidade em Solidity](https://docs.soliditylang.org/en/latest/security-considerations.html#private-information-and-randomness).

**Limite da prova.** Uma partida válida pode envolver conluio, contas sob o mesmo controle ou automação. Avaliar integridade competitiva separadamente. Rejeitar replay duplicado, turno impossível, regra divergente e encerramento sem prova suficiente.
