# 17 · USDC nativo em cada rede

[← 16](16-conversao.md) · [Índice](README.md) · [Avançar para 18 →](18-transferencias.md)

**Proposta de estudo.** Começar por uma única rede por operação. Comparar Base e Arbitrum separadamente em simulação e só depois testar a mudança entre elas. O cadastro do jogador funciona mesmo quando todas as rotas estão suspensas.

## Redes candidatas

| Rede | Ambiente futuro de teste | Domínio CCTP | O que comparar |
|---|---|---:|---|
| Base | Base Sepolia | 6 | Primeira entrada e saída EVM, confirmação, custo e dependência de provedores. |
| Arbitrum | Arbitrum Sepolia | 3 | Segunda implementação EVM, interrupção e retomada entre redes. |
| Ethereum | Ethereum Sepolia | 0 | Referência para comparar custo e tempo de confirmação. |
| Polygon PoS | Polygon PoS Amoy | 7 | Diferença entre USDC nativo e representações de pontes, disponibilidade das rotas. |
| Solana | Solana Devnet | 5 | Identificador de mint, conta destinatária e comprovação de eventos fora do modelo EVM. |

O domínio CCTP é um identificador do protocolo de transferência. Manter separados domínio, identificador da blockchain e ambiente. Revalidar os [contratos e mints oficiais](https://developers.circle.com/stablecoins/usdc-contract-addresses) e a [matriz de redes da Circle](https://developers.circle.com/crosschain-transfers/supported-blockchains) antes de qualquer teste conectado. A tabela registra a consulta de 02/01/2027. Não contém destinos de depósito.

## Catálogo controlado de ativos

Para cada ambiente e rede, identificar emissor, contrato ou mint, precisão, unidade de tarifa, política de confirmação, limites, prestador, versão e situação das entradas e saídas. Tratar USDC nativo e representações de pontes como ativos distintos. Comparar símbolo ou aparência do token é insuficiente. No exemplo de seis casas decimais, 1 USDC corresponde a 1.000.000 de unidades mínimas. Validar a precisão da implantação efetiva. [Exemplo de precisão da Circle](https://developers.circle.com/gateway/quickstarts/unified-balance-evm).

## Entrada futura onde autorizada

1. Validar produto, titular, prestador, origem, território e rede. Informar ativo nativo, rede, destinatário, mínimo e eventuais identificadores extras. Isolar os ambientes.
2. Detectar o evento efetivo no ativo esperado. Conferir destinatário, quantia, sucesso, bloco e posição do evento. Identificar unicamente a movimentação pela rede, transação e índice do evento ou instrução equivalente.
3. Mostrar “Detectado” e “Aguardando confirmação” sem liberar o saldo. Conferir a política de finalidade da rede e a situação do prestador. Em reorganização, voltar à análise. Não aplicar um número universal de blocos.
4. Conciliar com o titular e creditar uma única vez. Token parecido, rede errada, envio incompatível ou origem sem identificação ficam em investigação. Não garantir resgate nem devolver automaticamente ao remetente, que pode ser uma instituição intermediária.

## Retirada na mesma rede

A partir das 10 unidades do [exemplo de conversão](16-conversao.md), uma retirada de teste debita 5,000000 USDC, inclui uma tarifa fictícia de 0,100000 e entrega 4,900000. Restam 5,000000 disponíveis. A tarifa foi descontada do total, uma única vez. Um custo em outro ativo exigiria uma linha separada.

Exibir rede, endereço integral, custo, líquido e finalidade. Validar titularidade e risco do destino, pedir aprovação independente vinculada aos termos, reservar o total e registrar um identificador durável antes do envio. Marcar como concluída somente após confirmação e conciliação. Se faltar resposta após o envio, procurar o resultado original antes de liberar ou repetir. Uma transferência confirmada pode não ser reversível.

**Aceite.** Um evento entregue dez vezes credita uma vez. Dois eventos distintos da mesma transação permanecem distinguíveis. Reorganização, endereço alterado, tarifa nova, ativo incorreto e prestadores divergentes impedem liberação automática. Nenhuma rede recebe valores reais durante o estudo.
