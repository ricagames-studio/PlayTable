# 20 · Segunda etapa e worktrees

[← 19](19-seguranca.md) · [Índice](README.md) · [Avançar para 21 →](21-ensaios.md)

**Etapa 2 executada em laboratório.** As quatro worktrees autorizadas foram criadas na pasta proposta. Consulte as [revisões e instruções para reproduzir](../blockchain/reproducao.md) e o [resultado dos 24 casos](../blockchain/README.md). O roteiro abaixo documenta a preparação.

## Organização sugerida para a etapa 2

Reservar uma pasta irmã dedicada, `Jogos/RicaGames-viabilidade-web3/`, com uma worktree por repositório que participar do estudo. Os nomes abaixo são propostas para a futura execução. Verificar disponibilidade dos caminhos, permissões e referências na ocasião.

| Pasta proposta | Repositório de origem | Responsabilidade |
|---|---|---|
| `identidade/` | `jogos-core` | Portabilidade da frase, autenticação, armazenamento local e pareamento. |
| `servicos/` | `RicaGames` | Diretório em memória, controle de sessões, exportação e verificação de partidas. |
| `cliente/` | `PlayTable` | Visitante, troca de perfis, migração fictícia e jogos piloto. |
| `financeiro/` | `RicaGames`, segunda worktree se necessária | Livro em memória, prestadores fictícios e simulação isolada de USDC. |
| `evidencias/` | Fora das worktrees | Relatórios sem segredos, versões, medidas e decisões por ensaio. |

Não colocar as worktrees dentro da pasta de documentos ou no projeto Godot ativo. Não trocar a branch da pasta compartilhada. Antes do ensaio, verificar a propriedade dos processos, portas, diretórios de dados, consumo de recursos e mudanças concorrentes.

## Escolha da base

1. Registrar o repositório, remoto, branch, revisão e estado da pasta de origem. Usar revisões identificadas e uma branch experimental distinta por worktree. Evitar dependência implícita de um nome de branch que muda.
2. Verificar se os módulos necessários existem nas revisões escolhidas. Durante este estudo, `rust/src/championships/` no RicaGames apareceu como trabalho local fora do histórico. Uma worktree não o recebe automaticamente. Se ainda estiver ausente, separar o teste de contrato do teste de integração e marcar a integração pendente.
3. Preservar integralmente os arquivos de outras sessões. Não copiar o repositório ou sincronizar automaticamente o addon sobre diferenças locais. Comparar os contratos e as versões de `jogos-core` e de seus consumidores.
4. Usar perfis descartáveis, filas em memória, credenciais de teste, domínios locais e portas livres. Confirmar que os endereços padrão de produção do PlayTable não serão usados pelo laboratório.
5. Registrar resultados e destino de cada experimento. Manter a árvore principal intacta. Publicação, integração, remoção de worktrees e operação real ficam fora desta etapa.

## Ordem de execução

| Bloco | O que demonstrar | Dependência |
|---|---|---|
| A · Conta sem blockchain | Recuperar em dois clientes, revogar, trocar guarda e isolar perfis. | Nenhuma rede blockchain, carteira externa ou infraestrutura financeira. |
| B · Reservas e liquidação | Reservar, contestar, apurar e reconciliar posições fictícias. | Titular e decisão simulados. Pode avançar sem integração do jogo. |
| C · USDC | Repetir conversão, depósito, retirada e troca de rede com interrupções. | Invariantes do bloco B. Primeiro modelo local. Uma testnet pública é estudo posterior separado. |
| D · Provas de jogo | Verificar partidas dos dois pilotos sem segredo compartilhado. | Histórico de referência, regras e revisões compatíveis. |
| E · Independência | Trocar operador e derrubar serviços um por vez. | Evidência dos componentes que se pretende substituir. |

**Limites.** Não usar dinheiro, ativos reais, segredos de usuários, cadastros reais, contratos públicos ou serviços de produção. Não utilizar o banco existente nem criar bancos para o laboratório. Qualquer alteração de banco, inclusive migration ou seeder, depende da autorização individual prevista nas instruções do projeto. A alternativa inicial é manter os cenários em memória.

[Casos e critérios das provas](21-ensaios.md) · [Voltar aos objetivos](README.md)
