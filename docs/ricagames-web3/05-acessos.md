# 05 · Logins, sessões e dispositivos

[← 4](04-guarda.md) · [Índice](README.md) · [Avançar para 6 →](06-recuperacao.md)

**Entrada cotidiana.** Depois da criação, o jogador usa uma sessão por dispositivo. As 12 palavras ficam reservadas à recuperação e à comprovação de controle.

| Método | Regra de vínculo | Resultado |
|---|---|---|
| Google ou Apple | Validar no servidor a resposta do provedor, emissor, destinatário, validade e vínculo ao pedido. Usar o identificador do emissor junto com o do usuário. | Acesso ao perfil vinculado. E-mails iguais, inclusive aliases Apple, nunca fundem contas. |
| E-mail | Código ou link de uso único, curto e limitado em tentativas, com resposta que não revele outros cadastros. | Acesso básico. Por si só não revela a frase nem substitui o controlador. |
| Passkey | Cadastrar com a conta autenticada, validar a origem, o domínio e o desafio. Permitir mais de uma credencial. | Entrada pelo desbloqueio do dispositivo. O RicaGames não recebe a biometria. |
| Dispositivo pareado | Código curto e QR temporário. Comparar dispositivo, código e permissões nos dois lados. Aguardar consentimento explícito. | Sessão restrita ao aparelho solicitante. QR sozinho não autentica. |
| Carteira futura | Provar a posse de endereço previamente vinculado, indicando domínio, rede, intenção, prazo e desafio único. | Entrada opcional. Nunca solicitar autorização de gasto para fazer login. |

Usar o navegador do sistema e PKCE para o fluxo de autorização de aplicativos nativos. Na web, restringir sessões ao domínio do serviço e proteger ações contra requisições de terceiros. [OpenID Connect](https://openid.net/specs/openid-connect-core-1_0.html#ClaimStability), [RFC 8252](https://www.rfc-editor.org/rfc/rfc8252), [WebAuthn](https://www.w3.org/TR/webauthn-3/) e [RFC 8628](https://www.rfc-editor.org/rfc/rfc8628).

## Adicionar, remover e revogar

1. Para novo vínculo, confirmar o controlador atual de acordo com a modalidade e provar o novo método. Se o vínculo já existir em outra conta, interromper sem revelar dados dela.
2. Para remover, comprovar que outro acesso funcional permanece. O último método de recuperação exige substituição verificada antes da remoção.
3. Emitir permissões curtas para cada serviço e renovar a sessão com rotação ou vínculo ao dispositivo. Detectar reutilização e invalidar a família comprometida. [RFC 9700](https://www.rfc-editor.org/rfc/rfc9700).
4. Em **Dispositivos**, distinguir “Sair aqui”, “Encerrar outras sessões” e “Apagar conta”. Revogar renovações, passes delegados e pareamentos pendentes. As ações sensíveis consultam a revogação no servidor.
5. Uma expiração inicia renovação controlada e, se necessário, pede novo login. Indisponibilidade preserva dados locais. Só uma exclusão confirmada remove permanentemente o vínculo.

**Aceite.** Recusar código vencido, aprovação repetida e mudança de permissão durante o pareamento. Uma TV revogada perde a transmissão protegida sem desconectar o celular. O Play Games e o Game Center conservam suas funções de loja ao trocar a conta RicaGames.
