# RicaGames · Viabilidade do login e da liquidação em USDC

**2 de janeiro de 2027 · Etapa 2 · 24 de 24 casos aprovados em laboratório, com 72 execuções no lote final.** A recuperação com 12 palavras funcionou entre dois clientes locais sem blockchain. Os modelos B e C conservaram os saldos fictícios. A diferença decisiva apareceu quando o árbitro ficou indisponível.

| Frente | Resultado | Decisão |
|---|---|---|
| Conta | O segundo cliente recuperou a identidade e a fase 85 sem acesso ao provedor original. A fase 86 ficou no aparelho que ainda precisava sincronizar. | Avançar com piloto sem blockchain e conferir a troca em aparelhos reais. |
| B · Custódia | O livro conservou os valores. A reserva permaneceu pendente durante a ausência do decisor. | Manter como referência de controle contábil e dependência do operador. |
| C · Reserva em contrato | Após o prazo, um terceiro acionou a devolução na EVM local. Cada participante voltou de 7 disponíveis para 10. | Priorizar esta hipótese para garantir saída independente. Ainda exige uma chamada e o resultado competitivo depende de arbitragem. |
| B e C nas partidas | As 12 posições conferiram com o Godot. Seis provas de finais específicos foram validadas e as seis alterações de entrada foram recusadas. | Prosseguir com arbitragem e provas em paralelo. A prova de jogo ainda não está conectada ao contrato. |
| A · Arquivado | Conversão somente no pagamento e execução de cada jogada em blockchain ficaram fora do piloto. | [Limitações e condições para retomar no futuro distante](arquivo-modelo-a.md). |

[Comparar os modelos](modelos.md) · [Quedas de serviços](continuidade.md) · [Reproduzir](reproducao.md) · [Resultados em JSON](resultados.json) · [Manifesto dos arquivos](manifesto.sha256) · [Plano original](../ricagames-web3/README.md)

## O que foi executado

Os códigos são os do [caderno de 24 ensaios](../ricagames-web3/21-ensaios.md). A1 a A8 tratam de conta e independem do modelo A arquivado. A sequência começou pelo login com rede bloqueada. Depois vieram o livro e as rotas de USDC fictício, o contrato na EVM, os jogos e a continuidade. Cada ficha informa o critério, as entradas, o resultado, as três durações, a localização do teste e seu limite.

| Caso | Hipótese ensaiada | Aprovado | Mediana em ms |
|---|---|---:|---:|
| [A1](casos/A1.md) | Recuperação sem o provedor | 3/3 | 706,863 |
| [A2](casos/A2.md) | Compatibilidade das 12 palavras | 3/3 | 942,152 |
| [A3](casos/A3.md) | Guarda pessoal e login social | 3/3 | 272,780 |
| [A4](casos/A4.md) | Interrupção na mudança de guarda | 3/3 | 741,987 |
| [A5](casos/A5.md) | Revogação, web e TV | 3/3 | 334,585 |
| [A6](casos/A6.md) | Separação de perfis offline | 3/3 | 0,036 |
| [A7](casos/A7.md) | Migração de Amigos, PT e campeonatos | 3/3 | 95,852 |
| [A8](casos/A8.md) | Perda de fatores e telemetria | 3/3 | 47,527 |
| [B1](casos/B1.md) | Separação entre acesso e elegibilidade | 3/3 | 17,518 |
| [B2](casos/B2.md) | Conservação do livro de 120 UM | 3/3 | 0,139 |
| [B3](casos/B3.md) | Reservas simultâneas | 3/3 | 18,386 |
| [B4](casos/B4.md) | Contestação e retificação | 3/3 | 1,152 |
| [B5](casos/B5.md) | Recuperar progresso não autoriza saque | 3/3 | 0,055 |
| [B6](casos/B6.md) | Falha do portal e do árbitro | 3/3 | 0,084 |
| [B7](casos/B7.md) | Quatro desfechos da reserva em USDC | 3/3 | 0,244 |
| [C1](casos/C1.md) | Conversão, preço e execução parcial | 3/3 | 0,127 |
| [C2](casos/C2.md) | Depósito por rede e evento | 3/3 | 0,068 |
| [C3](casos/C3.md) | Retirada com resposta perdida | 3/3 | 0,049 |
| [C4](casos/C4.md) | Transferência entre redes | 3/3 | 0,365 |
| [C5](casos/C5.md) | Pausa e retomada financeira | 3/3 | 34,396 |
| [D1](casos/D1.md) | Partidas assinadas e reexecução | 3/3 | 51,355 |
| [D2](casos/D2.md) | Adulteração, tempo e abandono | 3/3 | 191,685 |
| [E1](casos/E1.md) | Queda de sete serviços | 3/3 | 1679,690 |
| [E2](casos/E2.md) | Histórico e autoridade atual | 3/3 | 367,739 |

## Medidas do lote final

- **Conta.** A mediana de restauração foi 657,834 ms com criação do processo Node, cálculo da chave, resposta ao desafio e verificação. O login fictício em memória levou 8,334 µs e a revogação local com primeira recusa levou 6 µs.
- **Livro.** Reservar levou 5,667 µs na trajetória de vitória, 6,208 µs no cancelamento e 10,417 µs na perda. Reconciliar a retirada após perda da resposta levou 6,458 µs. São medianas de três medições em memória.
- **Conversão.** Partindo de 108 UM, a compra deixou 57,50 UM e 10 USDC fictícios. A revenda terminou em 106 UM. Em cópias independentes, a retirada de 5 entregou 4,90 com tarifa de 0,10 e a rota Base → Arbitrum terminou com 4 na origem, 5,98 no destino e 0,02 de tarifa. Todos os preços e taxas foram definidos para o teste.
- **Contrato.** Cinco trajetórias em três repetições na EVM, 273 chamadas com leituras e 144 reversões esperadas. Os parâmetros de tempo são instantes virtuais. Não medimos custo público.
- **Provas.** Geração e verificação medianas de 259,43 e 138,07 ms no Jogo da Velha e 284,73 e 191,59 ms no Quatro em Linha. As seis provas serializadas ocuparam de 720 a 723 bytes cada. Três por modalidade. Os circuitos representam apenas as condições descritas na [comparação](modelos.md).

As medidas são do Mac compartilhado. As medianas da tabela cobrem cada caso completo. As medidas de operação acima isolam um trecho do caso ou um ensaio complementar. Não são tempos de resposta de usuários, benchmarks de produção ou estimativas para uma rede pública.

## O que permanece pendente

| Validação | Estado |
|---|---|
| Android → iOS, iOS → desktop e desktop → celular | **Pendente.** Nenhum Android conectado na verificação e iPhone indicado como offline. Python e Node rodaram no mesmo Mac. |
| Navegador, passkeys, login real de Google, Apple ou e-mail e TV física | **Pendente.** Provedor, aprovação e permissões simulados. |
| Integração da conta com o PlayTable e o portal | **Pendente.** O [serviço atual de Amigos](../../core/services/FriendsService.gd) chama `_forget()` no 401. A6 demonstrou uma fila que preserva dados. É preciso distinguir sessão vencida de conta excluída antes da integração. |
| Campeonatos, migração e continuidade distribuída | **Pendente.** O módulo de campeonatos estava fora do histórico usado. A7 usou registros fictícios. E1 simulou indisponibilidade, sem desligar infraestrutura. |
| Custódia e liquidação reais | **Fora do ensaio.** Nenhum banco, fundo real, contrato publicado, carteira patrimonial, rede de teste pública ou operação de produção. A avaliação de mercado e a revisão de segurança permanecem separadas. |

**Destino do código.** Os testes e protótipos ficam nas quatro worktrees de [viabilidade](reproducao.md). Os serviços do produto não receberam a implementação. O resultado justifica um próximo piloto de integração com aparelhos, sem autorizar implantação ou operação financeira.
