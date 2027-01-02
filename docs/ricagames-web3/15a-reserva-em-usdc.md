# 15A · Reserva em USDC e controle dos fundos

[← 15](15-apostas.md) · [Índice](README.md) · [Avançar para 16 →](16-conversao.md)

**Primeira hipótese Web3 a testar na área financeira.** Uma pessoa consegue verificar quanto está comprometido, quais regras liberam a reserva e como reivindicar o que lhe cabe mesmo se o portal parar? A fase de viabilidade compara modelos locais com valores fictícios. Não há depósito, aposta real ou publicação de contrato.

## Onde a blockchain faria diferença

| Modelo | Autoridade sobre o saldo | O que um terceiro consegue verificar | Dependência restante |
|---|---|---|---|
| Conversão apenas na saída | Operador mantém a dívida na moeda acordada. | Entrega externa em USDC quando houver transferência. | O operador precisa reconhecer a obrigação, ter liquidez e cumprir a cotação. |
| Saldo denominado em USDC sob custódia | Custodiante detém os ativos e o livro separa as obrigações por titular. | Movimentos públicos dos endereços identificados. | Saber o saldo de uma carteira coletiva não revela o total devido aos clientes. |
| Reserva específica em contrato | Regras do contrato controlam os valores comprometidos durante o evento. | Ativo, rede, montante, condições de saída e liquidação associada à reserva. | Verificador do resultado, administração do contrato, disponibilidade da rede e controles do emissor. |

**Decisão da etapa 2.** [Comparar B e C](../blockchain/modelos.md), o segundo e o terceiro modelos da tabela. A conversão somente na saída ficou [arquivada para o futuro distante](../blockchain/arquivo-modelo-a.md). O estudo de conversão continua separado da garantia do pagamento.

## Alternativas de produto que não devem ser confundidas

- **Operador cobre o pagamento.** A reserva precisa cobrir a exposição máxima acordada e a parte do participante. Provar que a mesma cobertura não foi comprometida duas vezes.
- **Participantes comprometem valores entre si.** Cada pessoa confirma a própria contribuição. Falta de uma das reservas até o encerramento da janela impede o início com valor. Exige classificação jurídica específica.
- **Prêmio patrocinado.** Identificar o financiador, a disponibilidade do prêmio e as regras de atribuição. Não pressupor que uma inscrição, uma promoção ou um prêmio tenha o mesmo enquadramento de outro modelo.

Nenhum desses formatos constitui autorização para operar. Aplicar a [avaliação de mercado e modalidade](13-elegibilidade.md) individualmente.

## Caso de laboratório sem câmbio durante a partida

Usar cenário independente dos exemplos em UM. Duas identidades fictícias começam com 10 unidades simuladas de USDC cada, na mesma rede. Cada uma reserva 3. Antes da decisão, há 7 disponíveis de cada lado e 6 comprometidas. Sem taxas neste caso, o total permanece 20.

| Desfecho simulado | Pessoa A | Pessoa B | Em reserva | Prova necessária |
|---|---:|---:|---:|---|
| Falta confirmação de B e expira o prazo de adesão | 10 | 10 | 0 | Cancelamento e retorno da reserva de A. |
| Resultado em disputa | 7 | 7 | 6 | Referência da contestação, prazo e regra aplicável. |
| Decisão final favorável a A | 13 | 7 | 0 | Prova validada, prazo observado e liberação única. |
| Empate com devolução prevista | 10 | 10 | 0 | Devolução individual, sem crédito adicional. |

O participante que deseja outra rede recebe primeiro uma posição liquidada na rede acordada. Só depois pode solicitar uma [transferência separada](18-transferencias.md). Uma falha da segunda rede não reabre o resultado do jogo.

## Critérios para considerar a reserva independente

1. Antes do aceite, ambos conhecem o ativo, o contrato, a versão das regras, os limites de tempo, a autoridade de disputa e os poderes de pausa e atualização. Alterações administrativas não podem redirecionar livremente uma reserva existente.
2. Um terceiro autorizado consegue verificar a cobertura e a decisão sem obter uma chave secreta do servidor. Uma assinatura unilateral da sala é insuficiente.
3. Com o portal indisponível, outro cliente consegue localizar as provas e exercer a saída prevista. Na ausência de prova válida até o limite final, simular devolução conforme a regra previamente aceita. Distinguir demora operacional de bloqueio legal.
4. Nenhum administrador, login recuperado ou serviço de TV consegue substituir o destinatário. Uma decisão repetida não libera o mesmo valor de novo.
5. Documentar o que continua sujeito ao emissor, inclusive possível [bloqueio de endereços pela Circle](https://www.circle.com/legal/usdc-terms). Se uma restrição impedir a saída, preservar o direito registrado e encaminhar a resolução cabível. Não afirmar disponibilidade incondicional.
