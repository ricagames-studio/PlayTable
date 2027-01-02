# 02 · Identidade permanente e permissões

[← 1](01-experiencia.md) · [Índice](README.md) · [Avançar para 3 →](03-chaves.md)

**Decisão proposta.** Separar o registro da conta, a prova de controle, o perfil de jogo e a autorização financeira. O identificador da conta permanece mesmo após perda, rotação ou substituição de credenciais.

| Elemento | Quem mantém | Para que serve |
|---|---|---|
| ID opaco da conta | Serviço de identidade do RicaGames | Relacionar métodos e dispositivos sem expor e-mail ou endereço de carteira. |
| Identificador de perfil por jogo | Jogo e serviço de perfil | Isolar dados entre títulos. Uma pessoa pode escolher como aparecer em cada um. |
| Chave pública de recuperação e versão | Diretório de credenciais | Verificar a posse da frase ativa. Preservar a sequência das alterações e revogações. |
| Credencial de dispositivo | Aparelho e serviço de sessão | Acesso diário revogável e limitado ao público e ao aplicativo de destino. |
| Identidade pública opcional | Jogador e futuro registro independente | Provar o controle fora do portal, mediante consentimento. |
| Referência financeira | Operador elegível em domínio separado | Relacionar titular verificado, obrigações, restrições e permissões próprias. |

Não publicar um identificador global que correlacione automaticamente os títulos, os amigos e o histórico financeiro. Não exigir nome civil para o jogo casual. Mudar o apelido não altera a identidade.

## Limites de autoridade

| Prova apresentada | Ação permitida | Exige outra autorização |
|---|---|---|
| Sessão comum | Jogar, consultar o próprio perfil | Mudar a recuperação, ver as palavras, reservar dinheiro |
| Passe de TV | Assistir ao conteúdo autorizado | Jogar, consultar o perfil privado, baixar a cópia |
| Chave temporária de partida | Assinar jogadas daquela mesa e turno | Entrar noutra mesa ou movimentar valores |
| Frase ativa | Recuperar a conta e iniciar revisão de dispositivos | Assinar por uma carteira externa ou movimentar fundos |
| Assinatura de carteira para login | Demonstrar controle do endereço vinculado | Transferir, aprovar gasto ou obter elegibilidade |
| Autorização financeira | Uma operação definida por titular, finalidade, valor, ativo, rede, destino e prazo | Toda operação diferente, inclusive troca de destino |

## Divisão de trabalho

- **RicaGames** mantém o diretório inicial, desafios, sessões e revogações. Emite permissões específicas por serviço. Os jogos verificam destinatário, alcance, validade e revogação.
- **jogos-core** fornece a experiência compartilhada e as integrações do aparelho. Preserva a porta de identidade das lojas para conquistas e placares.
- **PlayTable** conserva regras e progresso por perfil. As salas recebem permissões de jogo. A TV recebe apenas a visão autorizada.
- **Serviço financeiro futuro** revalida o titular e a operação. Acesso de administrador do portal não concede autoridade de tesouraria.

**Aceite.** Trocar a chave preserva o mesmo perfil. Um passe de TV falha ao solicitar ações de jogador. O serviço de conta funciona com todos os serviços financeiros e de blockchain desligados.
