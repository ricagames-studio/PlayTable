# 19 · Segurança e resposta a incidentes

[← 18](18-transferencias.md) · [Índice](README.md) · [Avançar para 20 →](20-worktrees.md)

**Objetivo.** Impedir que um problema de login vire perda de dinheiro e que uma falha financeira deixe o público sem acesso aos jogos locais.

## Controles independentes

| Papel | Pode | Não pode sozinho |
|---|---|---|
| Suporte | Abrir caso, orientar e solicitar suspensão preventiva | Ver frase, mudar controlador ou aprovar retirada |
| Identidade | Emitir e revogar sessões, validar prova | Liberar saldo ou redefinir uma carteira externa |
| Operação do cofre | Manter chaves protegidas, restauração e auditoria | Assumir livremente uma conta ou inspecionar o segredo em texto puro |
| Árbitro | Emitir decisão fundamentada sobre uma disputa atribuída | Alterar termos aceitos, mudar beneficiário ou enviar valores |
| Operador financeiro | Aplicar limites e registrar uma obrigação aceita | Criar progressão, autorizar em nome do titular ou apagar a trilha |
| Tesouraria | Executar uma instrução aprovada e limitada | Aprovar o próprio ajuste ou mudar a instrução |
| Conciliação e auditoria | Identificar diferenças e revisar evidências | Reescrever registros ou movimentar o caixa |

O poder técnico de uma aplicação autorizada a recuperar segredos gerenciados continua sendo um risco. Limitar o acesso por identidade de serviço, contexto e finalidade. Separar as chaves do cofre de recuperação das futuras chaves da tesouraria em domínios independentes. Exigir dupla aprovação para alterações críticas, rotação, correções manuais e mudanças de limites.

## Procedimentos a ensaiar

| Incidente | Primeira resposta | Evidência antes de retomar |
|---|---|---|
| Frase possivelmente exposta | Suspender mudanças críticas e avisar canais anteriores. Verificar a política de troca da raiz. | Nova autoridade comprovada, versão anterior revogada e dados legíveis. |
| Perda do cofre ou indisponibilidade de chaves | Impedir novas exportações e operações de controle dependentes do cofre. Preservar acesso permitido e modo local. | Restauração segregada em ambiente seguro, sem perda de revogações. |
| Dispositivo recuperado e destino recém-alterado | Interromper a liberação automática. Rever titular, operação e alerta aos dispositivos conhecidos. | Novo aceite específico após análise independente. |
| Prova de partida conflitante | Congelar apenas a apuração afetada. Preservar registros e versões. | Decisão fundamentada, saldo reconciliado e direito de recurso observado. |
| Prestador ou blockchain indisponível | Suspender novos envios na rota, localizar operações incertas e informar pendências. | Confirmar cada referência antes da retomada. |
| Bloqueio do emissor, falta de liquidez ou divergência de paridade | Suspender novas conversões afetadas e avaliar cobertura por ativo e rede. | Inventário conciliado, tratamento das obrigações e decisão registrada. |

A autorização de transação deve apresentar ao titular os dados exatos que produzirão efeito, invalidando aprovações antigas quando mudarem. [OWASP sobre autorização de transações](https://cheatsheetseries.owasp.org/cheatsheets/Transaction_Authorization_Cheat_Sheet.html). A Circle prevê bloqueio de endereços nos [termos de USDC](https://www.circle.com/legal/usdc-terms).

**Evidência mínima.** Guardar referência, data, decisão, motivo, versão, autorizações e conciliação com acesso restrito. Não registrar frases, tokens de acesso, códigos de pareamento utilizáveis, chaves privadas ou documentos pessoais na telemetria. Testar alertas, expiração, indisponibilidade e restauração. Definir limites de perda de dados e metas de retomada por serviço antes de um piloto real.
