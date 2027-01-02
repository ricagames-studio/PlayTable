# 11 · Serviços independentes e governança

[← 10](10-conta-web3.md) · [Índice](README.md) · [Avançar para 12 →](12-economia.md)

**Teste de independência.** Se os serviços do RicaGames pararem, um cliente de terceiro deve conseguir verificar uma partida concluída, localizar os direitos públicos e escolher outra sala. A primeira versão ainda depende do serviço central para sincronizar. A evolução precisa medir a independência função por função.

| Função | Evolução desejada | Experimento de desligamento |
|---|---|---|
| Descoberta e salas | Diretórios múltiplos, protocolo documentado, operadores independentes e identidade dos nós verificável. | Desligar o diretório principal e abrir nova mesa em outro operador. |
| Consenso sobre jogadas | Regras versionadas e recibos verificáveis por participantes e árbitros. | Remover o operador no meio da partida. Retomar do último estado comum ou aplicar a política de encerramento. |
| Dados e indexação | Pacote exportável, cópias cifradas e índices reconstruíveis. | Remover a API e uma réplica. Verificar o que ainda pode ser localizado e lido. |
| TV e replays | Distribuidores substituíveis, filtragem antes da transmissão, permissão por finalidade. | Trocar distribuidor sem expor cartas, identificadores ou saldo. Interromper novos acessos após revogação. |
| Direitos e conquistas | Emissor, regra, origem e revogações publicamente verificáveis quando autorizados. | Um cliente externo distingue um resultado histórico válido de um direito ainda vigente. |
| Financeiro | Operação e custódia sob responsáveis habilitados, recibos auditáveis, conciliação independente. | Indisponibilidade paralisa novas movimentações afetadas. Histórico e obrigações persistem. |

## Quem pode mudar o protocolo

Publicar a especificação, exemplos de referência, versões do motor e matriz de compatibilidade. Uma partida iniciada permanece vinculada às regras aceitas. Divulgar alterações com prazo de revisão, revisão independente e caminho para operadores que não atualizarem. Não exigir votação por token para o piloto.

Separar poderes de publicar cliente, admitir operador, arbitrar, pausar componente, alterar contratos e movimentar dinheiro. Nas decisões críticas, exigir responsáveis distintos, registro das razões, prazo e revisão posterior. Uma pausa emergencial deve ter alcance limitado e procedimento de retomada. O poder de alterar um contrato também é uma forma de controle.

## Dependências que precisam ficar visíveis

- O aplicativo pode ser aberto e a hospedagem ainda depender de um domínio ou loja. Verificar distribuição, integridade dos pacotes e licenças dos recursos gráficos.
- Acesso ao histórico exige dados disponíveis. Um resumo criptográfico sozinho não permite reconstruí-los. [Disponibilidade de dados](https://ethereum.org/en/developers/docs/data-availability/).
- Uma rede pública pode depender de um operador de ordenação, de uma ponte ou de um provedor de consulta. Avaliar saída independente e falha de cada prestador.
- O emissor de USDC e o serviço de atestação continuam sendo dependências externas. [Estudo de transferências](18-transferencias.md).

**Aceite.** Produzir uma matriz indicando por função se houve continuidade completa, apenas leitura, parada segura ou perda. Uma nova interface que depende integralmente da API original não comprova descentralização.
