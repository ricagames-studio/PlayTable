# 04 · Quem guarda o segredo

[← 3](03-chaves.md) · [Índice](README.md) · [Avançar para 5 →](05-acessos.md)

**Pergunta para o jogador.** Se você perder o telefone, quem ainda consegue reconstruir seu segredo de recuperação?

| Modalidade | Cópia recuperável | Benefício e risco |
|---|---|---|
| Visitante | Nenhuma na plataforma | Começa sem cadastro. Se perder os dados locais antes de vincular, pode perder o progresso. |
| Gerenciada | Cofre do RicaGames, com cópia pessoal opcional | Login simples. O serviço autorizado tem capacidade técnica de reconstruir o segredo. |
| Pessoal | Somente o jogador | O serviço conserva a chave pública. Perder a frase pode impedir alterações de controle mesmo com um login auxiliar. |
| Compartilhada, em estudo | Política de aprovação entre responsáveis independentes | Reduz dependência de um participante. Requer desenho e auditoria próprios antes de oferecer. |

## Guarda gerenciada

O cofre isolado gera e protege o material original de recuperação, incluindo a entropia necessária para reconstituir as palavras e a versão do formato. Guardar somente uma chave derivada não permite oferecer uma cópia fiel da frase.

Cifrar cada segredo com chave própria, protegida por um serviço de chaves separado do diretório de contas. Isolar acesso à aplicação, operação do cofre e auditoria. Prever cópia de segurança e ensaio de restauração. Uma indisponibilidade impede exportação e troca de controle, preservando o jogo local. [OWASP sobre gestão de chaves](https://cheatsheetseries.owasp.org/cheatsheets/Key_Management_Cheat_Sheet.html) e [criptografia por envelope](https://docs.cloud.google.com/kms/docs/envelope-encryption).

Exibir a frase somente no cliente confiável após nova autenticação forte, com aviso aos outros dispositivos. Se o único acesso veio de e-mail ou de recuperação recente, exigir confirmação independente ou análise reforçada antes de liberar a cópia. Atendimento não recebe a frase. Registrar o ato e seu responsável sem registrar o segredo.

## Troca de modalidade

- **Gerenciada → pessoal.** Gerar uma raiz nova no aparelho, confirmar o backup, verificar a nova chave e trocar o vínculo de forma indivisível. Revogar a anterior e seus poderes de recuperação. Desativar e expurgar o material antigo conforme retenção documentada. Exportar uma cópia antiga mantém a modalidade gerenciada.
- **Pessoal → gerenciada.** Exigir prova da raiz ativa, consentimento e nova raiz protegida pelo cofre. Não solicitar o envio da frase anterior. Explicar a invalidação de cópias antigas para a conta.
- **Adicionar Google à pessoal.** Autorizar um acesso de jogo. A frase continua exclusiva. A remoção ou troca da raiz segue a política de controle, não apenas a sessão social.

Em ambas as trocas, a chave anterior continua válida até a conclusão. Uma interrupção posterior à confirmação deve consultar a versão ativa antes de repetir. Se houver dados cifrados, preservar o acesso às chaves de dados antes de revogar a raiz.

**Estudo futuro.** Uma política de duas aprovações entre três participantes poderia combinar dispositivo, recuperação do jogador e serviço independente. Testar perda de um participante e comprometimento de um único provedor. Dois fatores recuperáveis pelo mesmo e-mail contam como uma dependência. A política de recuperação do perfil não se estende à tesouraria.
